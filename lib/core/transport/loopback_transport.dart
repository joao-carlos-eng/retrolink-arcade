import 'dart:async';

import 'game_transport.dart';

class _LoopbackLink {
  final LoopbackTransport peer;
  final String myPeerIdOnPeer;

  const _LoopbackLink({
    required this.peer,
    required this.myPeerIdOnPeer,
  });
}

class LoopbackTransport implements GameTransport {
  final Duration latency;

  LoopbackTransport({this.latency = const Duration(milliseconds: 12)});

  final Map<String, _LoopbackLink> _links = <String, _LoopbackLink>{};
  final Set<String> _connectedPeers = <String>{};
  bool _acceptingNewPeers = true;

  final _stateController =
      StreamController<TransportConnectionState>.broadcast();
  final _peersController = StreamController<List<DiscoveredPeer>>.broadcast();
  final _incomingController = StreamController<String>.broadcast();
  final _incomingPeerController =
      StreamController<IncomingPeerMessage>.broadcast();
  final _peerEventController = StreamController<PeerLinkEvent>.broadcast();
  final _logController = StreamController<String>.broadcast();

  TransportConnectionState _state = TransportConnectionState.idle;
  bool _disposed = false;

  static ({LoopbackTransport host, LoopbackTransport client}) createPair({
    Duration latency = const Duration(milliseconds: 12),
  }) {
    final hub = createHub(guestCount: 1, latency: latency);
    return (host: hub.host, client: hub.guests.first);
  }

  static ({LoopbackTransport host, List<LoopbackTransport> guests}) createHub({
    required int guestCount,
    Duration latency = const Duration(milliseconds: 12),
  }) {
    final count = guestCount.clamp(1, 3);
    final host = LoopbackTransport(latency: latency);
    final guests = <LoopbackTransport>[];

    for (var i = 0; i < count; i++) {
      final guestPeerId = 'sim-p${i + 2}';
      final guest = LoopbackTransport(latency: latency);
      host._links[guestPeerId] = _LoopbackLink(
        peer: guest,
        myPeerIdOnPeer: 'host',
      );
      guest._links['host'] = _LoopbackLink(
        peer: host,
        myPeerIdOnPeer: guestPeerId,
      );
      guests.add(guest);
    }

    return (host: host, guests: guests);
  }

  void _setState(TransportConnectionState next) {
    if (_disposed || _state == next) return;
    _state = next;
    if (!_stateController.isClosed) {
      _stateController.add(next);
    }
  }

  @override
  TransportKind get kind => TransportKind.loopback;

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
  int get connectedPeerCount => _connectedPeers.length;

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<void> startHosting({
    required String playerName,
    required String gameTitle,
  }) async {
    _setState(TransportConnectionState.hosting);
    _logController.add('Simulador P2P aguardando jogadores...');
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
    connectImmediate();
    _logController.add('Conectado ao par simulado ${peer.name}.');
  }

  void connectImmediate() {
    for (final entry in _links.entries) {
      final peerId = entry.key;
      final link = entry.value;
      final remote = link.peer;
      if (remote._disposed || !remote._acceptingNewPeers) continue;

      _connectedPeers.add(peerId);
      remote._connectedPeers.add(link.myPeerIdOnPeer);

      if (!_peerEventController.isClosed) {
        _peerEventController.add(PeerLinkEvent(peerId: peerId, connected: true));
      }
      if (!remote._peerEventController.isClosed) {
        remote._peerEventController
            .add(PeerLinkEvent(peerId: link.myPeerIdOnPeer, connected: true));
      }
      remote._setState(TransportConnectionState.connected);
    }
    _setState(TransportConnectionState.connected);
  }

  void _deliverToLink(
      String targetKey, _LoopbackLink link, String encodedMessage) {
    final target = link.peer;
    if (target._disposed) return;

    void emit() {
      if (target._disposed) return;
      if (!target._incomingController.isClosed) {
        target._incomingController.add(encodedMessage);
      }
      if (!target._incomingPeerController.isClosed) {
        target._incomingPeerController.add(
          IncomingPeerMessage(
            peerId: link.myPeerIdOnPeer,
            data: encodedMessage,
          ),
        );
      }
    }

    if (latency <= Duration.zero) {
      scheduleMicrotask(emit);
    } else {
      Timer(latency, emit);
    }
  }

  @override
  Future<void> send(String encodedMessage) async {
    for (final entry in _links.entries) {
      if (_connectedPeers.isNotEmpty && !_connectedPeers.contains(entry.key)) {
        continue;
      }
      _deliverToLink(entry.key, entry.value, encodedMessage);
    }
  }

  @override
  Future<void> sendToPeer(String peerId, String encodedMessage) async {
    final link = _links[peerId];
    if (link == null) return;
    _deliverToLink(peerId, link, encodedMessage);
  }

  @override
  Future<void> sendExceptPeer(
      String excludedPeerId, String encodedMessage) async {
    for (final entry in _links.entries) {
      if (entry.key == excludedPeerId) continue;
      if (_connectedPeers.isNotEmpty && !_connectedPeers.contains(entry.key)) {
        continue;
      }
      _deliverToLink(entry.key, entry.value, encodedMessage);
    }
  }

  @override
  Future<void> setAcceptingNewPeers(bool accepting) async {
    _acceptingNewPeers = accepting;
  }

  @override
  Future<void> disconnect() async {
    if (_disposed) return;
    for (final entry in _links.entries) {
      final link = entry.value;
      final remote = link.peer;
      remote._connectedPeers.remove(link.myPeerIdOnPeer);
      if (!remote._disposed && !remote._peerEventController.isClosed) {
        remote._peerEventController
            .add(PeerLinkEvent(peerId: link.myPeerIdOnPeer, connected: false));
      }
      if (remote._connectedPeers.isEmpty) {
        remote._setState(TransportConnectionState.disconnected);
      }
    }
    _connectedPeers.clear();
    _setState(TransportConnectionState.disconnected);
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    _connectedPeers.clear();
    _links.clear();
    await _stateController.close();
    await _peersController.close();
    await _incomingController.close();
    await _incomingPeerController.close();
    await _peerEventController.close();
    await _logController.close();
  }
}
