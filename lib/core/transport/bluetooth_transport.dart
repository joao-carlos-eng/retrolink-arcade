import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'game_transport.dart';

class BluetoothTransport implements GameTransport {
  static const MethodChannel _method = MethodChannel('com.retrolink.arcade/bluetooth');
  static const EventChannel _events = EventChannel('com.retrolink.arcade/bluetooth_events');

  final _stateController = StreamController<TransportConnectionState>.broadcast();
  final _peersController = StreamController<List<DiscoveredPeer>>.broadcast();
  final _incomingController = StreamController<String>.broadcast();
  final _logController = StreamController<String>.broadcast();

  final Map<String, DiscoveredPeer> _peers = <String, DiscoveredPeer>{};
  StreamSubscription<dynamic>? _eventSub;
  TransportConnectionState _state = TransportConnectionState.idle;
  bool _listening = false;
  bool _disposed = false;

  @override
  TransportKind get kind => TransportKind.bluetooth;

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

  void _ensureEventListening() {
    if (_listening || kIsWeb) return;
    _listening = true;
    try {
      _eventSub = _events.receiveBroadcastStream().listen(
        (dynamic raw) {
          if (raw is! Map) return;
          final event = raw['event'] as String?;
          switch (event) {
            case 'state':
              final st = raw['state'] as String?;
              switch (st) {
                case 'hosting':
                  _setState(TransportConnectionState.hosting);
                case 'discovering':
                  _setState(TransportConnectionState.discovering);
                case 'connecting':
                  _setState(TransportConnectionState.connecting);
                case 'connected':
                  final name = raw['peerName'] as String? ?? 'Bluetooth Peer';
                  _log('Bluetooth conectado a $name.');
                  _setState(TransportConnectionState.connected);
                case 'disconnected':
                  _log('Bluetooth desconectado.');
                  _setState(TransportConnectionState.disconnected);
                default:
                  _setState(TransportConnectionState.idle);
              }
            case 'peer_found':
              final id = raw['id'] as String?;
              final name = raw['name'] as String?;
              final bonded = raw['bonded'] as bool? ?? false;
              if (id != null && id.isNotEmpty) {
                _peers[id] = DiscoveredPeer(
                  id: id,
                  name: (name != null && name.isNotEmpty) ? name : id,
                  kind: TransportKind.bluetooth,
                  bonded: bonded,
                  lastSeen: DateTime.now(),
                );
                _emitPeers();
              }
            case 'discovery_finished':
              _log('Varredura Bluetooth concluída (${_peers.length} dispositivos).');
              if (_state == TransportConnectionState.discovering) {
                _setState(TransportConnectionState.idle);
              }
            case 'message':
              final data = raw['data'] as String?;
              if (data != null && data.isNotEmpty && !_disposed) {
                _incomingController.add(data);
              }
            case 'error':
              final msg = raw['message'] as String? ?? 'Erro Bluetooth';
              _log('Bluetooth: $msg');
          }
        },
        onError: (Object err) {
          _log('Canal Bluetooth indisponível: $err');
        },
      );
    } catch (_) {
      _listening = false;
    }
  }

  void _emitPeers() {
    if (_disposed) return;
    final list = _peers.values.toList()
      ..sort((a, b) {
        if (a.bonded != b.bonded) return a.bonded ? -1 : 1;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    _peersController.add(list);
  }

  @override
  Future<bool> isAvailable() async {
    if (kIsWeb) return false;
    try {
      final result = await _method.invokeMethod<bool>('isAvailable');
      return result ?? false;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> isEnabled() async {
    if (kIsWeb) return false;
    try {
      return await _method.invokeMethod<bool>('isEnabled') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> requestPermissions() async {
    if (kIsWeb) return false;
    try {
      return await _method.invokeMethod<bool>('requestPermissions') ?? false;
    } catch (e) {
      _log('Falha ao solicitar permissões Bluetooth: $e');
      return false;
    }
  }

  Future<bool> requestDiscoverable() async {
    if (kIsWeb) return false;
    try {
      return await _method.invokeMethod<bool>('requestDiscoverable') ?? false;
    } catch (e) {
      _log('Não foi possível ativar visibilidade Bluetooth: $e');
      return false;
    }
  }

  Future<List<DiscoveredPeer>> getBondedDevices() async {
    if (kIsWeb) return const <DiscoveredPeer>[];
    try {
      final rawList = await _method.invokeMethod<List<dynamic>>('getBondedDevices');
      if (rawList == null) return const <DiscoveredPeer>[];
      final now = DateTime.now();
      return rawList.whereType<Map>().map((item) {
        final id = item['id']?.toString() ?? '';
        final name = item['name']?.toString() ?? id;
        return DiscoveredPeer(
          id: id,
          name: name,
          kind: TransportKind.bluetooth,
          bonded: true,
          lastSeen: now,
        );
      }).toList();
    } catch (e) {
      _log('Erro ao listar dispositivos pareados: $e');
      return const <DiscoveredPeer>[];
    }
  }

  @override
  Future<void> startHosting({
    required String playerName,
    required String gameTitle,
  }) async {
    _ensureEventListening();
    if (kIsWeb) {
      _log('Bluetooth nativo não está disponível no navegador.');
      return;
    }
    try {
      final granted = await requestPermissions();
      if (!granted) {
        _log('Permissões Bluetooth negadas pelo usuário.');
        _setState(TransportConnectionState.error);
        return;
      }
      _log('Abrindo servidor Bluetooth RFCOMM...');
      await _method.invokeMethod<bool>('startHosting');
    } catch (e) {
      _log('Falha ao hospedar via Bluetooth: $e');
      _setState(TransportConnectionState.error);
      rethrow;
    }
  }

  @override
  Future<void> startDiscovery() async {
    _ensureEventListening();
    if (kIsWeb) {
      _log('Bluetooth nativo não está disponível no navegador.');
      return;
    }
    try {
      final granted = await requestPermissions();
      if (!granted) {
        _log('Permissões Bluetooth negadas.');
        _setState(TransportConnectionState.error);
        return;
      }
      _peers.clear();
      _peersController.add(const <DiscoveredPeer>[]);
      _setState(TransportConnectionState.discovering);
      _log('Procurando aparelhos Bluetooth próximos...');
      await _method.invokeMethod<bool>('startDiscovery');
    } catch (e) {
      _log('Erro ao iniciar busca Bluetooth: $e');
      _setState(TransportConnectionState.error);
      rethrow;
    }
  }

  @override
  Future<void> stopDiscovery() async {
    if (kIsWeb) return;
    try {
      await _method.invokeMethod<bool>('stopDiscovery');
    } catch (_) {}
    if (_state == TransportConnectionState.discovering) {
      _setState(TransportConnectionState.idle);
    }
  }

  @override
  Future<void> connect(DiscoveredPeer peer) async {
    _ensureEventListening();
    if (kIsWeb) return;
    try {
      _log('Conectando via Bluetooth a ${peer.name}...');
      await _method.invokeMethod<bool>('connect', <String, dynamic>{
        'deviceId': peer.id,
      });
    } catch (e) {
      _log('Falha na conexão Bluetooth: $e');
      _setState(TransportConnectionState.disconnected);
      rethrow;
    }
  }

  @override
  Future<void> send(String encodedMessage) async {
    if (kIsWeb) return;
    try {
      await _method.invokeMethod<bool>('send', <String, dynamic>{
        'data': encodedMessage,
      });
    } catch (e) {
      _log('Erro ao enviar via Bluetooth: $e');
    }
  }

  @override
  Future<void> disconnect() async {
    if (kIsWeb) {
      _setState(TransportConnectionState.disconnected);
      return;
    }
    try {
      await _method.invokeMethod<bool>('disconnect');
    } catch (_) {}
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    await disconnect();
    await _eventSub?.cancel();
    await _stateController.close();
    await _peersController.close();
    await _incomingController.close();
    await _logController.close();
  }
}
