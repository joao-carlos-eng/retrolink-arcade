import 'dart:async';

enum TransportKind {
  bluetooth,
  lan,
  loopback;

  String get label {
    switch (this) {
      case TransportKind.bluetooth:
        return 'BLUETOOTH';
      case TransportKind.lan:
        return 'WI-FI / HOTSPOT';
      case TransportKind.loopback:
        return 'SIMULADOR P2P';
    }
  }

  String get shortTag {
    switch (this) {
      case TransportKind.bluetooth:
        return 'BT';
      case TransportKind.lan:
        return 'LAN';
      case TransportKind.loopback:
        return 'SIM';
    }
  }
}

enum TransportConnectionState {
  idle,
  hosting,
  discovering,
  connecting,
  connected,
  disconnected,
  error,
}

class DiscoveredPeer {
  final String id;
  final String name;
  final TransportKind kind;
  final String? address;
  final int? port;
  final String? gameTitle;
  final bool bonded;
  final DateTime lastSeen;

  const DiscoveredPeer({
    required this.id,
    required this.name,
    required this.kind,
    this.address,
    this.port,
    this.gameTitle,
    this.bonded = false,
    required this.lastSeen,
  });

  DiscoveredPeer copyWith({
    String? name,
    String? address,
    int? port,
    String? gameTitle,
    bool? bonded,
    DateTime? lastSeen,
  }) {
    return DiscoveredPeer(
      id: id,
      name: name ?? this.name,
      kind: kind,
      address: address ?? this.address,
      port: port ?? this.port,
      gameTitle: gameTitle ?? this.gameTitle,
      bonded: bonded ?? this.bonded,
      lastSeen: lastSeen ?? this.lastSeen,
    );
  }
}

abstract class GameTransport {
  TransportKind get kind;

  TransportConnectionState get currentState;

  Stream<TransportConnectionState> get connectionStateStream;

  Stream<List<DiscoveredPeer>> get discoveredPeersStream;

  Stream<String> get incomingMessages;

  Stream<String> get logStream;

  Future<bool> isAvailable();

  Future<void> startHosting({
    required String playerName,
    required String gameTitle,
  });

  Future<void> startDiscovery();

  Future<void> stopDiscovery();

  Future<void> connect(DiscoveredPeer peer);

  Future<void> send(String encodedMessage);

  Future<void> disconnect();

  Future<void> dispose();
}
