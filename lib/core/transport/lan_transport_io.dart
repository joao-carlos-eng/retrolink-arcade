import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'game_transport.dart';

Future<List<String>> detectLocalIpv4Addresses() async {
  try {
    final interfaces = await NetworkInterface.list(
      includeLoopback: false,
      type: InternetAddressType.IPv4,
    );
    int scoreInterface(String name) {
      final lower = name.toLowerCase();
      if (lower.startsWith('ap') || lower.contains('swlan')) return 0;
      if (lower.startsWith('wlan') || lower.startsWith('en0')) return 1;
      if (lower.startsWith('eth') || lower.startsWith('en')) return 2;
      if (lower.contains('rndis') || lower.contains('usb')) return 3;
      return 4;
    }

    interfaces
        .sort((a, b) => scoreInterface(a.name).compareTo(scoreInterface(b.name)));
    final ips = <String>[];
    for (final iface in interfaces) {
      for (final addr in iface.addresses) {
        if (!addr.isLoopback && !addr.address.startsWith('169.254.')) {
          if (!ips.contains(addr.address)) {
            ips.add(addr.address);
          }
        }
      }
    }
    return ips;
  } catch (_) {
    return <String>[];
  }
}

class _LanClientPeer {
  final String id;
  final Socket socket;
  final List<int> rxBuffer = <int>[];
  StreamSubscription<List<int>>? subscription;

  _LanClientPeer({
    required this.id,
    required this.socket,
  });
}

class LanTransport implements GameTransport {
  static const int maxClients = 3;

  final int tcpPort;
  final int udpDiscoveryPort;
  final bool enableUdpDiscovery;
  final String? bindIp;

  LanTransport({
    this.tcpPort = 45455,
    this.udpDiscoveryPort = 45454,
    this.enableUdpDiscovery = true,
    this.bindIp,
  });

  final _stateController =
      StreamController<TransportConnectionState>.broadcast();
  final _peersController = StreamController<List<DiscoveredPeer>>.broadcast();
  final _incomingController = StreamController<String>.broadcast();
  final _incomingPeerController =
      StreamController<IncomingPeerMessage>.broadcast();
  final _peerEventController = StreamController<PeerLinkEvent>.broadcast();
  final _logController = StreamController<String>.broadcast();

  TransportConnectionState _state = TransportConnectionState.idle;
  ServerSocket? _serverSocket;
  final Map<String, _LanClientPeer> _hostClients = <String, _LanClientPeer>{};
  int _clientSeq = 0;
  bool _acceptingNewPeers = true;

  Socket? _clientSocket;
  StreamSubscription<List<int>>? _clientSub;
  final List<int> _clientRxBuffer = <int>[];

  RawDatagramSocket? _udpSocket;
  Timer? _beaconTimer;
  Timer? _pruneTimer;
  final Map<String, DiscoveredPeer> _peers = <String, DiscoveredPeer>{};
  bool _disposed = false;

  int? get boundPort => _serverSocket?.port;

  @override
  TransportKind get kind => TransportKind.lan;

  @override
  TransportConnectionState get currentState => _state;

  @override
  Stream<TransportConnectionState> get connectionStateStream =>
      _stateController.stream;

  @override
  Stream<List<DiscoveredPeer>> get discoveredPeersStream =>
      _peersController.stream;

  @override
  Stream<String> get incomingMessages => _incomingController.stream;

  @override
  Stream<IncomingPeerMessage> get incomingPeerMessages =>
      _incomingPeerController.stream;

  @override
  Stream<PeerLinkEvent> get peerEvents => _peerEventController.stream;

  @override
  Stream<String> get logStream => _logController.stream;

  @override
  int get connectedPeerCount {
    if (_serverSocket != null || _hostClients.isNotEmpty) {
      return _hostClients.length;
    }
    return _clientSocket != null ? 1 : 0;
  }

  void _setState(TransportConnectionState next) {
    if (_disposed || _state == next) return;
    _state = next;
    if (!_stateController.isClosed) {
      _stateController.add(next);
    }
  }

  void _log(String msg) {
    if (_disposed || _logController.isClosed) return;
    _logController.add(msg);
  }

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<void> startHosting({
    required String playerName,
    required String gameTitle,
  }) async {
    await disconnect();
    if (_disposed) return;

    try {
      _acceptingNewPeers = true;
      final bindAddr =
          bindIp != null ? InternetAddress(bindIp!) : InternetAddress.anyIPv4;
      _serverSocket = await ServerSocket.bind(bindAddr, tcpPort, shared: true);
      final actualPort = _serverSocket!.port;
      _setState(TransportConnectionState.hosting);
      _log('Servidor LAN aberto na porta TCP $actualPort (até 4 jogadores).');

      _serverSocket!.listen(
        (Socket incoming) {
          if (_disposed ||
              !_acceptingNewPeers ||
              _hostClients.length >= maxClients) {
            _log(
                'Sala cheia ou fechada para novos jogadores — conexão recusada.');
            try {
              incoming.destroy();
            } catch (_) {}
            return;
          }
          _log(
              'Jogador conectado de ${incoming.remoteAddress.address}:${incoming.remotePort}.');
          _attachHostClient(incoming);
        },
        onError: (Object err) {
          _log('Erro no servidor LAN: $err');
          _setState(TransportConnectionState.error);
        },
      );

      if (enableUdpDiscovery) {
        await _startBeacon(
          playerName: playerName,
          gameTitle: gameTitle,
          port: actualPort,
        );
      }
    } catch (e) {
      _log('Falha ao abrir sala LAN: $e');
      _setState(TransportConnectionState.error);
      rethrow;
    }
  }

  Future<void> _startBeacon({
    required String playerName,
    required String gameTitle,
    required int port,
  }) async {
    try {
      final udp = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        0,
        reuseAddress: true,
      );
      udp.broadcastEnabled = true;
      _udpSocket = udp;

      Future<void> sendPulse() async {
        if (_disposed ||
            _udpSocket == null ||
            !_acceptingNewPeers ||
            _hostClients.length >= maxClients) {
          return;
        }
        final playerCount = 1 + _hostClients.length;
        final beaconBytes = utf8.encode(jsonEncode(<String, dynamic>{
          'app': 'retrolink_arcade',
          'name': '$playerName ($playerCount/4)',
          'game': gameTitle,
          'port': port,
          'players': playerCount,
          'maxPlayers': maxClients + 1,
        }));

        final targets = <InternetAddress>{InternetAddress('255.255.255.255')};
        final localIps = await detectLocalIpv4Addresses();
        for (final ip in localIps) {
          final parts = ip.split('.');
          if (parts.length == 4) {
            targets
                .add(InternetAddress('${parts[0]}.${parts[1]}.${parts[2]}.255'));
          }
        }
        for (final target in targets) {
          try {
            _udpSocket?.send(beaconBytes, target, udpDiscoveryPort);
          } catch (_) {}
        }
      }

      await sendPulse();
      _beaconTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        sendPulse();
      });
    } catch (e) {
      _log('Beacon UDP indisponível (use IP/Código manual): $e');
    }
  }

  @override
  Future<void> startDiscovery() async {
    await stopDiscovery();
    if (_disposed) return;

    _peers.clear();
    _peersController.add(const <DiscoveredPeer>[]);
    _setState(TransportConnectionState.discovering);

    if (!enableUdpDiscovery) return;

    try {
      final localIps = (await detectLocalIpv4Addresses()).toSet();
      final udp = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        udpDiscoveryPort,
        reuseAddress: true,
      );
      udp.broadcastEnabled = true;
      _udpSocket = udp;
      _log('Escutando salas na rede local (UDP $udpDiscoveryPort)...');

      udp.listen(
        (RawSocketEvent event) {
          if (event != RawSocketEvent.read) return;
          final datagram = udp.receive();
          if (datagram == null) return;
          final senderIp = datagram.address.address;
          if (localIps.contains(senderIp)) return;

          try {
            final decoded = jsonDecode(utf8.decode(datagram.data));
            if (decoded is! Map<String, dynamic>) return;
            if (decoded['app'] != 'retrolink_arcade') return;
            final port = (decoded['port'] as num?)?.toInt() ?? tcpPort;
            final name = (decoded['name'] as String?) ?? 'Arcade Host';
            final game = (decoded['game'] as String?) ?? 'Arcade';
            final id = '$senderIp:$port';
            _peers[id] = DiscoveredPeer(
              id: id,
              name: name,
              kind: TransportKind.lan,
              address: senderIp,
              port: port,
              gameTitle: game,
              lastSeen: DateTime.now(),
            );
            _emitPeers();
          } catch (_) {}
        },
        onError: (Object e) {
          _log('Erro na descoberta UDP: $e');
        },
      );

      _pruneTimer = Timer.periodic(const Duration(seconds: 2), (_) {
        final cutoff = DateTime.now().subtract(const Duration(seconds: 5));
        final before = _peers.length;
        _peers.removeWhere((_, p) => p.lastSeen.isBefore(cutoff));
        if (_peers.length != before) {
          _emitPeers();
        }
      });
    } catch (e) {
      _log(
          'Descoberta automática UDP indisponível ($e). Use conexão por IP/Código.');
    }
  }

  void _emitPeers() {
    if (_disposed || _peersController.isClosed) return;
    final list = _peers.values.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    _peersController.add(list);
  }

  @override
  Future<void> stopDiscovery() async {
    _pruneTimer?.cancel();
    _pruneTimer = null;
    _stopBeacon();
    if (_state == TransportConnectionState.discovering) {
      _setState(TransportConnectionState.idle);
    }
  }

  void _stopBeacon() {
    _beaconTimer?.cancel();
    _beaconTimer = null;
    try {
      _udpSocket?.close();
    } catch (_) {}
    _udpSocket = null;
  }

  @override
  Future<void> connect(DiscoveredPeer peer) async {
    final host = peer.address;
    if (host == null || host.isEmpty) {
      throw ArgumentError('Peer LAN sem endereço IP.');
    }
    await connectByAddress(host, port: peer.port ?? tcpPort, peerName: peer.name);
  }

  Future<void> connectByAddress(
    String host, {
    int? port,
    String? peerName,
  }) async {
    await disconnect();
    if (_disposed) return;
    final targetPort = port ?? tcpPort;
    _setState(TransportConnectionState.connecting);
    _log(
        'Conectando em $host:$targetPort${peerName != null ? " ($peerName)" : ""}...');

    try {
      final socket = await Socket.connect(
        host,
        targetPort,
        timeout: const Duration(seconds: 6),
      );
      _log('Conectado ao host $host:$targetPort.');
      _attachClientSocket(socket);
    } catch (e) {
      _log('Falha ao conectar em $host:$targetPort -> $e');
      _setState(TransportConnectionState.disconnected);
      rethrow;
    }
  }

  void _attachHostClient(Socket incoming) {
    try {
      incoming.setOption(SocketOption.tcpNoDelay, true);
    } catch (_) {}

    final peerId = 'lan-${++_clientSeq}';
    final client = _LanClientPeer(id: peerId, socket: incoming);
    _hostClients[peerId] = client;

    client.subscription = incoming.listen(
      (List<int> chunk) {
        _consumeChunk(
          chunk: chunk,
          buffer: client.rxBuffer,
          onLine: (line) {
            if (!_disposed) {
              if (!_incomingController.isClosed) {
                _incomingController.add(line);
              }
              if (!_incomingPeerController.isClosed) {
                _incomingPeerController
                    .add(IncomingPeerMessage(peerId: peerId, data: line));
              }
            }
          },
        );
      },
      onError: (Object err) {
        _log('Erro no socket do jogador $peerId: $err');
        _cleanupHostClient(peerId, emitEvent: true);
      },
      onDone: () {
        _log('Jogador $peerId saiu da sala.');
        _cleanupHostClient(peerId, emitEvent: true);
      },
      cancelOnError: true,
    );

    if (!_peerEventController.isClosed) {
      _peerEventController.add(PeerLinkEvent(peerId: peerId, connected: true));
    }
    _setState(TransportConnectionState.connected);
  }

  void _attachClientSocket(Socket socket) {
    try {
      socket.setOption(SocketOption.tcpNoDelay, true);
    } catch (_) {}

    _clientSocket = socket;
    _clientRxBuffer.clear();

    _clientSub = socket.listen(
      (List<int> chunk) {
        _consumeChunk(
          chunk: chunk,
          buffer: _clientRxBuffer,
          onLine: (line) {
            if (!_disposed) {
              if (!_incomingController.isClosed) {
                _incomingController.add(line);
              }
              if (!_incomingPeerController.isClosed) {
                _incomingPeerController
                    .add(IncomingPeerMessage(peerId: 'lan-host', data: line));
              }
            }
          },
        );
      },
      onError: (Object err) {
        _log('Erro de socket LAN: $err');
        _cleanupClientSocket(emitDisconnected: true);
      },
      onDone: () {
        _log('Conexão LAN encerrada pelo anfitrião.');
        _cleanupClientSocket(emitDisconnected: true);
      },
      cancelOnError: true,
    );

    if (!_peerEventController.isClosed) {
      _peerEventController
          .add(const PeerLinkEvent(peerId: 'lan-host', connected: true));
    }
    _setState(TransportConnectionState.connected);
  }

  void _consumeChunk({
    required List<int> chunk,
    required List<int> buffer,
    required void Function(String line) onLine,
  }) {
    for (final byte in chunk) {
      if (byte == 10) {
        if (buffer.isNotEmpty) {
          final line = utf8.decode(buffer, allowMalformed: true).trim();
          buffer.clear();
          if (line.isNotEmpty) {
            onLine(line);
          }
        }
      } else if (byte != 13) {
        buffer.add(byte);
      }
    }
  }

  @override
  Future<void> send(String encodedMessage) async {
    final bytes = utf8.encode('$encodedMessage\n');
    if (_hostClients.isNotEmpty) {
      final targets = _hostClients.values.toList();
      for (final client in targets) {
        try {
          client.socket.add(bytes);
        } catch (e) {
          _log('Erro ao enviar para ${client.id}: $e');
          await _cleanupHostClient(client.id, emitEvent: true);
        }
      }
      return;
    }

    final socket = _clientSocket;
    if (socket == null) return;
    try {
      socket.add(bytes);
    } catch (e) {
      _log('Erro ao enviar dados LAN: $e');
      await _cleanupClientSocket(emitDisconnected: true);
    }
  }

  @override
  Future<void> sendToPeer(String peerId, String encodedMessage) async {
    final bytes = utf8.encode('$encodedMessage\n');
    if (peerId == 'lan-host') {
      final socket = _clientSocket;
      if (socket == null) return;
      try {
        socket.add(bytes);
      } catch (e) {
        _log('Erro ao enviar para anfitrião: $e');
        await _cleanupClientSocket(emitDisconnected: true);
      }
      return;
    }

    final client = _hostClients[peerId];
    if (client == null) return;
    try {
      client.socket.add(bytes);
    } catch (e) {
      _log('Erro ao enviar para $peerId: $e');
      await _cleanupHostClient(peerId, emitEvent: true);
    }
  }

  @override
  Future<void> sendExceptPeer(
      String excludedPeerId, String encodedMessage) async {
    final bytes = utf8.encode('$encodedMessage\n');
    if (_hostClients.isNotEmpty) {
      final targets = _hostClients.values
          .where((c) => c.id != excludedPeerId)
          .toList();
      for (final client in targets) {
        try {
          client.socket.add(bytes);
        } catch (e) {
          _log('Erro ao encaminhar para ${client.id}: $e');
          await _cleanupHostClient(client.id, emitEvent: true);
        }
      }
      return;
    }

    if (_clientSocket != null && excludedPeerId != 'lan-host') {
      await send(encodedMessage);
    }
  }

  @override
  Future<void> setAcceptingNewPeers(bool accepting) async {
    _acceptingNewPeers = accepting;
  }

  Future<void> _closeServerOnly() async {
    final server = _serverSocket;
    _serverSocket = null;
    if (server != null) {
      try {
        await server.close();
      } catch (_) {}
    }
  }

  Future<void> _cleanupHostClient(
    String peerId, {
    required bool emitEvent,
  }) async {
    final client = _hostClients.remove(peerId);
    if (client == null) return;
    await client.subscription?.cancel();
    client.subscription = null;
    try {
      await client.socket.close();
    } catch (_) {
      client.socket.destroy();
    }
    client.rxBuffer.clear();

    if (emitEvent && !_disposed && !_peerEventController.isClosed) {
      _peerEventController
          .add(PeerLinkEvent(peerId: peerId, connected: false));
    }
    if (!_disposed && _hostClients.isEmpty) {
      if (_serverSocket != null) {
        _setState(TransportConnectionState.hosting);
      } else if (_state != TransportConnectionState.idle) {
        _setState(TransportConnectionState.disconnected);
      }
    }
  }

  Future<void> _cleanupAllHostClients() async {
    final ids = _hostClients.keys.toList();
    for (final id in ids) {
      await _cleanupHostClient(id, emitEvent: false);
    }
  }

  Future<void> _cleanupClientSocket({required bool emitDisconnected}) async {
    await _clientSub?.cancel();
    _clientSub = null;
    final sock = _clientSocket;
    _clientSocket = null;
    if (sock != null) {
      try {
        await sock.close();
      } catch (_) {
        sock.destroy();
      }
    }
    _clientRxBuffer.clear();
    if (emitDisconnected && !_disposed) {
      if (!_peerEventController.isClosed) {
        _peerEventController
            .add(const PeerLinkEvent(peerId: 'lan-host', connected: false));
      }
      _setState(TransportConnectionState.disconnected);
    }
  }

  @override
  Future<void> disconnect() async {
    _pruneTimer?.cancel();
    _pruneTimer = null;
    _stopBeacon();
    await _closeServerOnly();
    await _cleanupAllHostClients();
    await _cleanupClientSocket(emitDisconnected: false);
    if (!_disposed && _state != TransportConnectionState.idle) {
      _setState(TransportConnectionState.disconnected);
    }
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    await disconnect();
    await _stateController.close();
    await _peersController.close();
    await _incomingController.close();
    await _incomingPeerController.close();
    await _peerEventController.close();
    await _logController.close();
  }
}
