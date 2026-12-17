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

    interfaces.sort((a, b) => scoreInterface(a.name).compareTo(scoreInterface(b.name)));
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

class LanTransport implements GameTransport {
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

  final _stateController = StreamController<TransportConnectionState>.broadcast();
  final _peersController = StreamController<List<DiscoveredPeer>>.broadcast();
  final _incomingController = StreamController<String>.broadcast();
  final _logController = StreamController<String>.broadcast();

  TransportConnectionState _state = TransportConnectionState.idle;
  ServerSocket? _serverSocket;
  Socket? _clientSocket;
  StreamSubscription<List<int>>? _socketSub;
  RawDatagramSocket? _udpSocket;
  Timer? _beaconTimer;
  Timer? _pruneTimer;
  final Map<String, DiscoveredPeer> _peers = <String, DiscoveredPeer>{};
  final List<int> _rxBuffer = <int>[];
  bool _disposed = false;

  int? get boundPort => _serverSocket?.port;

  @override
  TransportKind get kind => TransportKind.lan;

  @override
  TransportConnectionState get currentState => _state;

  @override
  Stream<TransportConnectionState> get connectionStateStream => _stateController.stream;

  @override
  Stream<List<DiscoveredPeer>> get discoveredPeersStream => _peersController.stream;

  @override
  Stream<String> get incomingMessages => _incomingController.stream;

  @override
  Stream<String> get logStream => _logController.stream;

  void _setState(TransportConnectionState next) {
    if (_disposed) return;
    _state = next;
    _stateController.add(next);
  }

  void _log(String msg) {
    if (_disposed) return;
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
      final bindAddr =
          bindIp != null ? InternetAddress(bindIp!) : InternetAddress.anyIPv4;
      _serverSocket = await ServerSocket.bind(bindAddr, tcpPort, shared: true);
      final actualPort = _serverSocket!.port;
      _setState(TransportConnectionState.hosting);
      _log('Servidor LAN ativo na porta TCP $actualPort.');

      _serverSocket!.listen(
        (Socket incoming) {
          _log('Jogador conectado de ${incoming.remoteAddress.address}:${incoming.remotePort}.');
          _stopBeacon();
          _closeServerOnly();
          _attachSocket(incoming);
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

      final beaconBytes = utf8.encode(jsonEncode(<String, dynamic>{
        'app': 'retrolink_arcade',
        'name': playerName,
        'game': gameTitle,
        'port': port,
      }));

      Future<void> sendPulse() async {
        if (_disposed || _udpSocket == null) return;
        final targets = <InternetAddress>{InternetAddress('255.255.255.255')};
        final localIps = await detectLocalIpv4Addresses();
        for (final ip in localIps) {
          final parts = ip.split('.');
          if (parts.length == 4) {
            targets.add(InternetAddress('${parts[0]}.${parts[1]}.${parts[2]}.255'));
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
      _log('Descoberta automática UDP indisponível ($e). Use conexão por IP/Código.');
    }
  }

  void _emitPeers() {
    if (_disposed) return;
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
    _log('Conectando em $host:$targetPort${peerName != null ? " ($peerName)" : ""}...');

    try {
      final socket = await Socket.connect(
        host,
        targetPort,
        timeout: const Duration(seconds: 6),
      );
      _log('Conectado ao host $host:$targetPort.');
      _attachSocket(socket);
    } catch (e) {
      _log('Falha ao conectar em $host:$targetPort -> $e');
      _setState(TransportConnectionState.disconnected);
      rethrow;
    }
  }

  void _attachSocket(Socket socket) {
    try {
      socket.setOption(SocketOption.tcpNoDelay, true);
    } catch (_) {}

    _clientSocket = socket;
    _rxBuffer.clear();
    _setState(TransportConnectionState.connected);

    _socketSub = socket.listen(
      (List<int> chunk) {
        for (final byte in chunk) {
          if (byte == 10) {
            if (_rxBuffer.isNotEmpty) {
              final line = utf8.decode(_rxBuffer, allowMalformed: true).trim();
              _rxBuffer.clear();
              if (line.isNotEmpty && !_disposed) {
                _incomingController.add(line);
              }
            }
          } else if (byte != 13) {
            _rxBuffer.add(byte);
          }
        }
      },
      onError: (Object err) {
        _log('Erro de socket LAN: $err');
        _cleanupActiveSocket(emitDisconnected: true);
      },
      onDone: () {
        _log('Conexão LAN encerrada pelo outro aparelho.');
        _cleanupActiveSocket(emitDisconnected: true);
      },
      cancelOnError: true,
    );
  }

  @override
  Future<void> send(String encodedMessage) async {
    final socket = _clientSocket;
    if (socket == null) return;
    try {
      socket.add(utf8.encode('$encodedMessage\n'));
    } catch (e) {
      _log('Erro ao enviar dados LAN: $e');
      await _cleanupActiveSocket(emitDisconnected: true);
    }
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

  Future<void> _cleanupActiveSocket({required bool emitDisconnected}) async {
    await _socketSub?.cancel();
    _socketSub = null;
    final sock = _clientSocket;
    _clientSocket = null;
    if (sock != null) {
      try {
        await sock.close();
      } catch (_) {
        sock.destroy();
      }
    }
    _rxBuffer.clear();
    if (emitDisconnected && !_disposed) {
      _setState(TransportConnectionState.disconnected);
    }
  }

  @override
  Future<void> disconnect() async {
    _pruneTimer?.cancel();
    _pruneTimer = null;
    _stopBeacon();
    await _closeServerOnly();
    await _cleanupActiveSocket(emitDisconnected: false);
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
    await _logController.close();
  }
}
