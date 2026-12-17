import 'dart:async';

import 'game_transport.dart';

Future<List<String>> detectLocalIpv4Addresses() async => <String>[];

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

  int? get boundPort => null;

  @override
  TransportKind get kind => TransportKind.lan;

  @override
  TransportConnectionState get currentState => TransportConnectionState.idle;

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
  int get connectedPeerCount => 0;

  @override
  Future<bool> isAvailable() async => false;

  @override
  Future<void> startHosting({
    required String playerName,
    required String gameTitle,
  }) async {
    _logController.add(
        'Sockets LAN indisponíveis nesta versão Web. Use o APK Android ou o Simulador.');
  }

  @override
  Future<void> startDiscovery() async {
    _logController.add('Descoberta LAN requer aplicativo nativo Android/iOS.');
  }

  @override
  Future<void> stopDiscovery() async {}

  @override
  Future<void> connect(DiscoveredPeer peer) async {
    throw UnsupportedError('LAN não suportada na Web.');
  }

  Future<void> connectByAddress(
    String host, {
    int? port,
    String? peerName,
  }) async {
    throw UnsupportedError('LAN não suportada na Web.');
  }

  @override
  Future<void> send(String encodedMessage) async {}

  @override
  Future<void> sendToPeer(String peerId, String encodedMessage) async {}

  @override
  Future<void> sendExceptPeer(
      String excludedPeerId, String encodedMessage) async {}

  @override
  Future<void> setAcceptingNewPeers(bool accepting) async {}

  @override
  Future<void> disconnect() async {}

  @override
  Future<void> dispose() async {
    await _stateController.close();
    await _peersController.close();
    await _incomingController.close();
    await _incomingPeerController.close();
    await _peerEventController.close();
    await _logController.close();
  }
}
