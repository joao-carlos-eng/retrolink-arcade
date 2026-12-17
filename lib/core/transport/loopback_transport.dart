import 'dart:async';

import 'game_transport.dart';

class LoopbackTransport implements GameTransport {
  final Duration latency;

  LoopbackTransport({this.latency = const Duration(milliseconds: 12)});

  LoopbackTransport? _remote;
  final _stateController = StreamController<TransportConnectionState>.broadcast();
  final _peersController = StreamController<List<DiscoveredPeer>>.broadcast();
  final _incomingController = StreamController<String>.broadcast();
  final _logController = StreamController<String>.broadcast();

  TransportConnectionState _state = TransportConnectionState.idle;
  bool _disposed = false;

  static ({LoopbackTransport host, LoopbackTransport client}) createPair({
    Duration latency = const Duration(milliseconds: 12),
  }) {
    final host = LoopbackTransport(latency: latency);
    final client = LoopbackTransport(latency: latency);
    host._remote = client;
    client._remote = host;
    return (host: host, client: client);
  }

  void _setState(TransportConnectionState next) {
    if (_disposed) return;
    _state = next;
    _stateController.add(next);
  }

  @override
  TransportKind get kind => TransportKind.loopback;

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

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<void> startHosting({
    required String playerName,
    required String gameTitle,
  }) async {
    _setState(TransportConnectionState.hosting);
    _logController.add('Simulador P2P aguardando par...');
  }

  @override
  Future<void> startDiscovery() async {
    _setState(TransportConnectionState.discovering);
    _peersController.add([
      DiscoveredPeer(
        id: 'sim-peer-1',
        name: 'Arcade Bot P2',
        kind: TransportKind.loopback,
        gameTitle: 'Simulador P2P',
        lastSeen: DateTime.now(),
      ),
    ]);
  }

  @override
  Future<void> stopDiscovery() async {
    if (_state == TransportConnectionState.discovering) {
      _setState(TransportConnectionState.idle);
    }
  }

  @override
  Future<void> connect(DiscoveredPeer peer) async {
    _setState(TransportConnectionState.connecting);
    if (latency > Duration.zero) {
      await Future<void>.delayed(latency);
    }
    _setState(TransportConnectionState.connected);
    _remote?._setState(TransportConnectionState.connected);
    _logController.add('Conectado ao par simulado ${peer.name}.');
  }

  void connectImmediate() {
    _setState(TransportConnectionState.connected);
    _remote?._setState(TransportConnectionState.connected);
  }

  @override
  Future<void> send(String encodedMessage) async {
    final target = _remote;
    if (target == null || target._disposed) return;
    if (latency <= Duration.zero) {
      scheduleMicrotask(() {
        if (!target._disposed) {
          target._incomingController.add(encodedMessage);
        }
      });
    } else {
      Timer(latency, () {
        if (!target._disposed) {
          target._incomingController.add(encodedMessage);
        }
      });
    }
  }

  @override
  Future<void> disconnect() async {
    if (_disposed) return;
    _setState(TransportConnectionState.disconnected);
    _remote?._setState(TransportConnectionState.disconnected);
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    _remote = null;
    await _stateController.close();
    await _peersController.close();
    await _incomingController.close();
    await _logController.close();
  }
}
