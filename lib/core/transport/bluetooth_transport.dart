import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

import 'game_transport.dart';

class BluetoothTransport implements GameTransport {
  static const MethodChannel _method =
      MethodChannel('com.retrolink.arcade/bluetooth');
  static const EventChannel _events =
      EventChannel('com.retrolink.arcade/bluetooth_events');

  static final RegExp _macPattern =
      RegExp(r'^([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$');

  final StreamController<TransportConnectionState> _stateController =
      StreamController<TransportConnectionState>.broadcast();
  final StreamController<List<DiscoveredPeer>> _peersController =
      StreamController<List<DiscoveredPeer>>.broadcast();
  final StreamController<String> _messagesController =
      StreamController<String>.broadcast();
  final StreamController<IncomingPeerMessage> _incomingPeerController =
      StreamController<IncomingPeerMessage>.broadcast();
  final StreamController<PeerLinkEvent> _peerEventController =
      StreamController<PeerLinkEvent>.broadcast();
  final StreamController<String> _logController =
      StreamController<String>.broadcast();
  final StreamController<String> _errorController =
      StreamController<String>.broadcast();

  final Map<String, DiscoveredPeer> _peersById = <String, DiscoveredPeer>{};
  final Set<String> _connectedPeerIds = <String>{};
  StreamSubscription<dynamic>? _eventSub;
  TransportConnectionState _state = TransportConnectionState.idle;
  bool _disposed = false;

  static Future<bool> checkAvailable() async {
    if (kIsWeb) return false;
    try {
      return await _method.invokeMethod<bool>('isAvailable') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> checkEnabled() async {
    if (kIsWeb) return false;
    try {
      return await _method.invokeMethod<bool>('isEnabled') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<String?> getLocalName() async {
    if (kIsWeb) return null;
    try {
      final name = await _method.invokeMethod<String>('getLocalName');
      if (name == null || name.trim().isEmpty) return null;
      return name.trim();
    } catch (_) {
      return null;
    }
  }

  static Future<bool> openBluetoothSettings() async {
    if (kIsWeb) return false;
    try {
      return await _method.invokeMethod<bool>('openSettings') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<List<DiscoveredPeer>> fetchBondedDevices() async {
    if (kIsWeb) return const <DiscoveredPeer>[];
    try {
      final rawList =
          await _method.invokeMethod<List<dynamic>>('getBondedDevices');
      if (rawList == null) return const <DiscoveredPeer>[];
      final peers = <DiscoveredPeer>[];
      for (final item in rawList) {
        if (item is Map) {
          final peer = _peerFromMap(item, defaultBonded: true);
          if (peer != null) {
            peers.add(peer);
          }
        }
      }
      return sortPeers(peers);
    } catch (_) {
      return const <DiscoveredPeer>[];
    }
  }

  static bool looksLikeMacAddress(String value) {
    final trimmed = value.trim();
    return trimmed.isEmpty || _macPattern.hasMatch(trimmed);
  }

  static List<DiscoveredPeer> sortPeers(Iterable<DiscoveredPeer> input) {
    final list = input.toList();
    list.sort((a, b) {
      if (a.bonded != b.bonded) {
        return a.bonded ? -1 : 1;
      }
      final aHasName = !looksLikeMacAddress(a.name) && a.name != a.address;
      final bHasName = !looksLikeMacAddress(b.name) && b.name != b.address;
      if (aHasName != bHasName) {
        return aHasName ? -1 : 1;
      }
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return list;
  }

  static DiscoveredPeer? _peerFromMap(
    Map<dynamic, dynamic> map, {
    bool defaultBonded = false,
  }) {
    final id = (map['id'] ?? map['address'])?.toString().trim();
    if (id == null || id.isEmpty) return null;
    final address = map['address']?.toString().trim() ?? id;
    final rawName = map['name']?.toString().trim();
    final name = (rawName != null && rawName.isNotEmpty) ? rawName : address;
    final bonded = map['bonded'] is bool ? map['bonded'] as bool : defaultBonded;

    return DiscoveredPeer(
      id: id,
      name: name,
      kind: TransportKind.bluetooth,
      address: address,
      bonded: bonded,
      lastSeen: DateTime.now(),
    );
  }

  @override
  TransportKind get kind => TransportKind.bluetooth;

  @override
  TransportConnectionState get currentState => _state;

  @override
  Stream<TransportConnectionState> get connectionStateStream =>
      _stateController.stream;

  @override
  Stream<List<DiscoveredPeer>> get discoveredPeersStream =>
      _peersController.stream;

  @override
  Stream<String> get incomingMessages => _messagesController.stream;

  @override
  Stream<IncomingPeerMessage> get incomingPeerMessages =>
      _incomingPeerController.stream;

  @override
  Stream<PeerLinkEvent> get peerEvents => _peerEventController.stream;

  @override
  Stream<String> get logStream => _logController.stream;

  Stream<String> get errorStream => _errorController.stream;

  @override
  int get connectedPeerCount => _connectedPeerIds.length;

  @override
  Future<bool> isAvailable() => checkAvailable();

  Future<bool> isEnabled() => checkEnabled();

  Future<bool> requestPermissions() async {
    if (kIsWeb) return false;
    try {
      return await _method.invokeMethod<bool>('requestPermissions') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> requestEnable() async {
    if (kIsWeb) return false;
    try {
      final enabled = await _method.invokeMethod<bool>('requestEnable');
      return enabled ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> requestDiscoverable() async {
    if (kIsWeb) return false;
    try {
      return await _method.invokeMethod<bool>('requestDiscoverable') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<List<DiscoveredPeer>> getBondedDevices() => fetchBondedDevices();

  void _ensureEventListener() {
    if (_eventSub != null || kIsWeb || _disposed) return;
    _eventSub = _events.receiveBroadcastStream().listen(
      _handlePlatformEvent,
      onError: (Object error) {
        final message = 'Erro no canal Bluetooth: $error';
        _log(message);
        if (!_errorController.isClosed) {
          _errorController.add(message);
        }
      },
    );
  }

  void _handlePlatformEvent(dynamic raw) {
    if (_disposed || raw is! Map) return;
    final eventType = raw['event']?.toString();
    switch (eventType) {
      case 'peer_connected':
        final peerId = raw['peerId']?.toString() ?? 'bt-peer';
        final peerName = raw['peerName']?.toString();
        _connectedPeerIds.add(peerId);
        if (!_peerEventController.isClosed) {
          _peerEventController.add(
            PeerLinkEvent(
              peerId: peerId,
              peerName: peerName,
              connected: true,
            ),
          );
        }
        _setState(TransportConnectionState.connected);
        break;
      case 'peer_disconnected':
        final peerId = raw['peerId']?.toString() ?? 'bt-peer';
        _connectedPeerIds.remove(peerId);
        if (!_peerEventController.isClosed) {
          _peerEventController.add(
            PeerLinkEvent(peerId: peerId, connected: false),
          );
        }
        break;
      case 'state':
        final stateName = raw['state']?.toString();
        final peerName = raw['peerName']?.toString();
        final peerId = raw['peerId']?.toString();
        switch (stateName) {
          case 'hosting':
            _setState(TransportConnectionState.hosting);
            _log('Sala Bluetooth aberta — aguardando oponente.');
            break;
          case 'connecting':
            _setState(TransportConnectionState.connecting);
            _log('Conectando via Bluetooth a ${peerName ?? 'aparelho'}...');
            break;
          case 'connected':
            if (peerId != null && _connectedPeerIds.add(peerId)) {
              if (!_peerEventController.isClosed) {
                _peerEventController.add(
                  PeerLinkEvent(
                    peerId: peerId,
                    peerName: peerName,
                    connected: true,
                  ),
                );
              }
            }
            _setState(TransportConnectionState.connected);
            _log('Conectado via Bluetooth a ${peerName ?? 'oponente'}!');
            break;
          case 'disconnected':
            if (_connectedPeerIds.isNotEmpty) {
              for (final id in _connectedPeerIds.toList()) {
                if (!_peerEventController.isClosed) {
                  _peerEventController
                      .add(PeerLinkEvent(peerId: id, connected: false));
                }
              }
              _connectedPeerIds.clear();
            }
            if (_state != TransportConnectionState.idle) {
              _setState(TransportConnectionState.disconnected);
              _log('Conexão Bluetooth encerrada.');
            }
            break;
        }
        break;
      case 'peer_found':
        final peer = _peerFromMap(raw);
        if (peer != null) {
          _mergePeer(peer);
          _emitSortedPeers();
        }
        break;
      case 'message':
        final data = raw['data']?.toString();
        final peerId = raw['peerId']?.toString() ??
            (_connectedPeerIds.isNotEmpty ? _connectedPeerIds.first : 'bt-peer');
        if (data != null && data.isNotEmpty) {
          if (!_messagesController.isClosed) {
            _messagesController.add(data);
          }
          if (!_incomingPeerController.isClosed) {
            _incomingPeerController
                .add(IncomingPeerMessage(peerId: peerId, data: data));
          }
        }
        break;
      case 'error':
        final msg = raw['message']?.toString() ?? 'Falha na conexão Bluetooth.';
        _log('Erro Bluetooth: $msg');
        if (!_errorController.isClosed) {
          _errorController.add(msg);
        }
        break;
      case 'discovery_finished':
        _log('Busca de aparelhos Bluetooth concluída.');
        if (_state == TransportConnectionState.discovering) {
          _setState(TransportConnectionState.idle);
        }
        break;
    }
  }

  void _mergePeer(DiscoveredPeer incoming) {
    final existing = _peersById[incoming.id];
    if (existing == null) {
      _peersById[incoming.id] = incoming;
      return;
    }
    final incomingHasRealName =
        !looksLikeMacAddress(incoming.name) && incoming.name != incoming.address;
    final existingHasRealName =
        !looksLikeMacAddress(existing.name) && existing.name != existing.address;

    _peersById[incoming.id] = incoming.copyWith(
      name: (!incomingHasRealName && existingHasRealName)
          ? existing.name
          : incoming.name,
      bonded: existing.bonded || incoming.bonded,
      lastSeen: DateTime.now(),
    );
  }

  void _emitSortedPeers() {
    if (_peersController.isClosed) return;
    _peersController.add(sortPeers(_peersById.values));
  }

  void _setState(TransportConnectionState next) {
    if (_disposed || _state == next) return;
    _state = next;
    if (!_stateController.isClosed) {
      _stateController.add(next);
    }
  }

  void _log(String msg) {
    if (!_logController.isClosed) {
      _logController.add(msg);
    }
  }

  Future<void> _ensureReady({required bool forHosting}) async {
    if (kIsWeb) {
      throw StateError(
        'Bluetooth nativo não está disponível no navegador. Use o APK Android ou conecte via Wi-Fi.',
      );
    }
    final available = await isAvailable();
    if (!available) {
      throw StateError('Este aparelho não possui hardware Bluetooth.');
    }
    final permsOk = await requestPermissions();
    if (!permsOk) {
      throw StateError(
        'Permissão de Bluetooth negada. Libere "Dispositivos próximos" (ou Localização) nas configurações do celular.',
      );
    }
    var enabled = await isEnabled();
    if (!enabled) {
      await requestEnable();
      enabled = await isEnabled();
    }
    if (!enabled) {
      throw StateError(
        'O Bluetooth está desligado. Ligue o Bluetooth para ${forHosting ? 'abrir a sala' : 'procurar aparelhos'}.',
      );
    }
  }

  @override
  Future<void> startHosting({
    required String playerName,
    required String gameTitle,
  }) async {
    _ensureEventListener();
    await _ensureReady(forHosting: true);

    try {
      await _method.invokeMethod<bool>('startHosting', <String, dynamic>{
        'playerName': playerName,
        'gameTitle': gameTitle,
      });
      _setState(TransportConnectionState.hosting);
      _log('Sala Bluetooth pronta para $gameTitle.');
    } on PlatformException catch (e) {
      final msg = e.message ?? 'Não foi possível abrir a sala Bluetooth.';
      _log('Erro ao abrir sala Bluetooth: $msg');
      throw StateError(msg);
    }
  }

  @override
  Future<void> startDiscovery() async {
    _ensureEventListener();
    await _ensureReady(forHosting: false);

    _peersById.clear();
    final bonded = await getBondedDevices();
    for (final peer in bonded) {
      _mergePeer(peer);
    }
    _emitSortedPeers();

    _setState(TransportConnectionState.discovering);
    try {
      final started = await _method.invokeMethod<bool>('startDiscovery');
      if (started == false) {
        _setState(TransportConnectionState.idle);
        _log('Não foi possível iniciar a varredura ativa; exibindo pareados.');
      } else {
        _log('Procurando celulares próximos e pareados via Bluetooth...');
      }
    } on PlatformException catch (e) {
      _setState(TransportConnectionState.idle);
      final msg = e.message ?? 'Erro ao buscar aparelhos Bluetooth.';
      _log(msg);
      throw StateError(msg);
    }
  }

  @override
  Future<void> stopDiscovery() async {
    if (!kIsWeb) {
      try {
        await _method.invokeMethod('stopDiscovery');
      } catch (_) {}
    }
    if (_state == TransportConnectionState.discovering) {
      _setState(TransportConnectionState.idle);
    }
  }

  @override
  Future<void> connect(DiscoveredPeer peer) async {
    _ensureEventListener();
    await _ensureReady(forHosting: false);

    _setState(TransportConnectionState.connecting);
    try {
      await _method.invokeMethod<bool>('connect', <String, dynamic>{
        'deviceId': peer.address ?? peer.id,
      });
      _log('Solicitando conexão Bluetooth com ${peer.name}...');
    } on PlatformException catch (e) {
      _setState(TransportConnectionState.disconnected);
      final msg = e.message ?? 'Falha ao iniciar conexão Bluetooth.';
      _log('Erro ao conectar: $msg');
      throw StateError(msg);
    }
  }

  @override
  Future<void> send(String message) async {
    if (_state != TransportConnectionState.connected) {
      throw StateError('Bluetooth não está conectado.');
    }
    try {
      await _method.invokeMethod<bool>('send', <String, dynamic>{
        'data': message,
      });
    } on PlatformException catch (e) {
      throw StateError(e.message ?? 'Erro ao enviar dados via Bluetooth.');
    }
  }

  @override
  Future<void> sendToPeer(String peerId, String encodedMessage) async {
    if (_state != TransportConnectionState.connected) return;
    try {
      await _method.invokeMethod<bool>('send', <String, dynamic>{
        'data': encodedMessage,
        'peerId': peerId,
      });
    } on PlatformException catch (e) {
      _log('Erro ao enviar Bluetooth para $peerId: ${e.message}');
    } on MissingPluginException {
      await send(encodedMessage);
    }
  }

  @override
  Future<void> sendExceptPeer(
      String excludedPeerId, String encodedMessage) async {
    if (_state != TransportConnectionState.connected) return;
    try {
      await _method.invokeMethod<bool>('send', <String, dynamic>{
        'data': encodedMessage,
        'excludePeerId': excludedPeerId,
      });
    } on PlatformException catch (e) {
      _log('Erro ao encaminhar Bluetooth: ${e.message}');
    } on MissingPluginException {
      await send(encodedMessage);
    }
  }

  @override
  Future<void> setAcceptingNewPeers(bool accepting) async {
    if (kIsWeb) return;
    try {
      await _method.invokeMethod<bool>('setAcceptingNewPeers', <String, dynamic>{
        'accepting': accepting,
      });
    } catch (_) {}
  }

  @override
  Future<void> disconnect() async {
    if (!kIsWeb) {
      try {
        await _method.invokeMethod('disconnect');
      } catch (_) {}
    }
    _connectedPeerIds.clear();
    _setState(TransportConnectionState.disconnected);
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    final shouldDisconnect = _state != TransportConnectionState.idle &&
        _state != TransportConnectionState.disconnected;
    if (shouldDisconnect) {
      await disconnect();
    }
    _disposed = true;
    await _eventSub?.cancel();
    _eventSub = null;
    await _stateController.close();
    await _peersController.close();
    await _messagesController.close();
    await _incomingPeerController.close();
    await _peerEventController.close();
    await _logController.close();
    await _errorController.close();
  }
}
