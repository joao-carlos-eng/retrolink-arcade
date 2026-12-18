import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../audio/chiptune_synth.dart';
import '../audio/retro_sfx.dart';
import '../../games/battleship/battleship_ai.dart';
import '../../games/battleship/battleship_engine.dart';
import '../../games/checkers/checkers_ai.dart';
import '../../games/checkers/checkers_engine.dart';
import '../../games/connect4/connect4_ai.dart';
import '../../games/connect4/connect4_engine.dart';
import '../../games/domino/domino_ai.dart';
import '../../games/domino/domino_engine.dart';
import '../../games/dots_and_boxes/dots_and_boxes_ai.dart';
import '../../games/dots_and_boxes/dots_and_boxes_engine.dart';
import '../../games/ludo/ludo_ai.dart';
import '../../games/ludo/ludo_engine.dart';
import '../../games/memory/memory_ai.dart';
import '../../games/memory/memory_engine.dart';
import '../../games/pong/pong_ai.dart';
import '../../games/pong/pong_engine.dart';
import '../../games/tictactoe/tictactoe_ai.dart';
import '../../games/tictactoe/tictactoe_engine.dart';
import '../ranking/ranking_models.dart';
import '../ranking/ranking_persistence.dart';
import '../ranking/ranking_store.dart';
import '../transport/bluetooth_transport.dart';
import '../transport/game_transport.dart';
import '../transport/lan_transport.dart';
import '../transport/loopback_transport.dart';
import '../transport/protocol.dart';
import '../transport/room_code.dart';

enum PlayMode {
  vsCpu,
  local2P,
  multiplayerHost,
  multiplayerClient;

  bool get isMultiplayer =>
      this == PlayMode.multiplayerHost || this == PlayMode.multiplayerClient;

  bool get isHost => this == PlayMode.multiplayerHost;

  String get label {
    switch (this) {
      case PlayMode.vsCpu:
        return 'Contra o Robô';
      case PlayMode.local2P:
        return 'Mesmo Celular';
      case PlayMode.multiplayerHost:
        return 'Multiplayer (Anfitrião)';
      case PlayMode.multiplayerClient:
        return 'Multiplayer';
    }
  }
}

enum CpuDifficulty {
  normal,
  hard;

  String get label => this == CpuDifficulty.normal ? 'Normal' : 'Difícil';
}

class RoomPlayer {
  final PlayerSide side;
  final String peerId;
  final String name;
  final String? playerId;
  final bool ready;
  final bool isBot;

  const RoomPlayer({
    required this.side,
    required this.peerId,
    required this.name,
    this.playerId,
    this.ready = false,
    this.isBot = false,
  });

  String get resolvedPlayerId =>
      (playerId != null && playerId!.isNotEmpty)
          ? playerId!
          : normalizePlayerId(name);

  RoomPlayer copyWith({
    PlayerSide? side,
    String? peerId,
    String? name,
    String? playerId,
    bool? ready,
    bool? isBot,
  }) {
    return RoomPlayer(
      side: side ?? this.side,
      peerId: peerId ?? this.peerId,
      name: name ?? this.name,
      playerId: playerId ?? this.playerId,
      ready: ready ?? this.ready,
      isBot: isBot ?? this.isBot,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'side': side.name,
        'peerId': peerId,
        'name': name,
        'playerId': resolvedPlayerId,
        'ready': ready,
        'isBot': isBot,
      };

  factory RoomPlayer.fromJson(Map<String, dynamic> json) {
    final name = (json['name'] as String?) ?? 'Jogador';
    return RoomPlayer(
      side: PlayerSide.fromWire(json['side'] as String?) ?? PlayerSide.p1,
      peerId: (json['peerId'] as String?) ?? '',
      name: name,
      playerId: (json['playerId'] as String?) ?? normalizePlayerId(name),
      ready: (json['ready'] as bool?) ?? false,
      isBot: (json['isBot'] as bool?) ?? false,
    );
  }
}

class MatchConfig {
  final GameId gameId;
  final PlayMode playMode;
  final PlayerSide localSide;
  final int seed;
  final String hostName;
  final String guestName;
  final CpuDifficulty difficulty;
  final List<RoomPlayer> players;

  const MatchConfig({
    required this.gameId,
    required this.playMode,
    required this.localSide,
    required this.seed,
    required this.hostName,
    required this.guestName,
    this.difficulty = CpuDifficulty.hard,
    this.players = const <RoomPlayer>[],
  });

  List<RoomPlayer> get resolvedPlayers {
    if (players.isNotEmpty) return players;
    return <RoomPlayer>[
      RoomPlayer(
        side: PlayerSide.p1,
        peerId: 'p1',
        name: hostName,
        playerId: normalizePlayerId(hostName),
      ),
      RoomPlayer(
        side: PlayerSide.p2,
        peerId: 'p2',
        name: guestName,
        playerId: normalizePlayerId(guestName),
        isBot: playMode == PlayMode.vsCpu,
      ),
    ];
  }

  int get playerCount => resolvedPlayers.length;

  RoomPlayer? playerFor(PlayerSide side) {
    for (final p in resolvedPlayers) {
      if (p.side == side) return p;
    }
    return null;
  }

  String nameFor(PlayerSide side) {
    final found = playerFor(side);
    if (found != null) return found.name;
    if (side == PlayerSide.p1) return hostName;
    if (side == PlayerSide.p2) return guestName;
    return 'Jogador ${side.index + 1}';
  }

  bool isBot(PlayerSide side) =>
      !playMode.isMultiplayer && (playerFor(side)?.isBot ?? false);

  bool isHumanPlayer(PlayerSide side) => !(playerFor(side)?.isBot ?? false);

  String playerIdFor(PlayerSide side) =>
      playerFor(side)?.resolvedPlayerId ?? normalizePlayerId(nameFor(side));

  bool isLocalHuman(PlayerSide side) {
    if (playMode == PlayMode.local2P) return !isBot(side);
    if (playMode == PlayMode.vsCpu) return side == PlayerSide.p1 && !isBot(side);
    return side == localSide;
  }
}

class RemoteEmoteEvent {
  final String sender;
  final String emote;
  final DateTime timestamp;

  const RemoteEmoteEvent({
    required this.sender,
    required this.emote,
    required this.timestamp,
  });
}

class SessionController extends ChangeNotifier {
  static const List<String> quickEmotes = <String>[
    'Boa jogada!',
    'Vamos!',
    'Quase!',
    'Ops!',
    'Revanche?',
    'GG!',
  ];

  final RankingStore rankingStore;
  bool _disposed = false;

  SessionController({RankingPersistence? rankingPersistence})
      : rankingStore = RankingStore(persistence: rankingPersistence) {
    playerName = rankingStore.activePlayer.name;
    rankingStore.addListener(_onRankingChanged);
    rankingStore.load().then((_) {
      if (_disposed) return;
      playerName = rankingStore.activePlayer.name;
      notifyListeners();
    });
  }

  void _onRankingChanged() {
    if (_disposed) return;
    playerName = rankingStore.activePlayer.name;
    notifyListeners();
  }

  String playerName = 'Jogador 1';
  GameId selectedGame = GameId.battleship;
  CpuDifficulty difficulty = CpuDifficulty.hard;
  int localPlayerCount = 4;
  bool darkMode = false;
  bool sfxEnabled = true;

  GameTransport? _transport;
  final List<LoopbackTransport> _simulatedRemotes = <LoopbackTransport>[];
  final List<StreamSubscription<String>> _simRemoteSubs =
      <StreamSubscription<String>>[];
  final List<_SimPeerAgent> _simAgents = <_SimPeerAgent>[];

  TransportConnectionState connectionState = TransportConnectionState.idle;
  PlayMode _activeRole = PlayMode.vsCpu;
  PlayerSide _localSide = PlayerSide.p1;
  List<RoomPlayer> roomPlayers = const <RoomPlayer>[];
  final Map<String, PlayerSide> _peerIdToSide = <String, PlayerSide>{};
  final Map<PlayerSide, String> _sideToPeerId = <PlayerSide, String>{};

  List<DiscoveredPeer> discoveredPeers = const <DiscoveredPeer>[];
  List<String> localIpv4s = const <String>[];
  String? activeHostIp;
  int activeHostPort = RoomCodeCodec.defaultPort;

  bool bluetoothAvailable = false;
  bool bluetoothEnabled = false;
  String? bluetoothLocalName;
  String? lastTransportError;

  String? remotePlayerName;
  bool localReady = false;
  bool remoteReady = false;
  int? pingMs;
  MatchConfig? pendingMatch;
  RemoteEmoteEvent? lastEmote;

  final List<String> logs = <String>[];

  final _messageController = StreamController<ProtocolMessage>.broadcast();
  final _matchStartController = StreamController<MatchConfig>.broadcast();
  final _rematchController = StreamController<bool>.broadcast();
  final _rematchSideController = StreamController<PlayerSide>.broadcast();
  final _disconnectController = StreamController<void>.broadcast();

  StreamSubscription<TransportConnectionState>? _stateSub;
  StreamSubscription<List<DiscoveredPeer>>? _peersSub;
  StreamSubscription<IncomingPeerMessage>? _incomingPeerSub;
  StreamSubscription<PeerLinkEvent>? _peerEventSub;
  StreamSubscription<String>? _logSub;
  StreamSubscription<String>? _errorSub;

  Timer? _pingTimer;
  DateTime? _lastRxTime;
  int _seq = 0;

  Stream<ProtocolMessage> get messageStream => _messageController.stream;
  Stream<MatchConfig> get matchStartStream => _matchStartController.stream;
  Stream<bool> get rematchStream => _rematchController.stream;
  Stream<PlayerSide> get rematchSideStream => _rematchSideController.stream;
  Stream<void> get disconnectStream => _disconnectController.stream;

  TransportKind? get activeTransportKind => _transport?.kind;
  bool get isConnected => connectionState == TransportConnectionState.connected;
  bool get isSimulatedPeer => _simulatedRemotes.isNotEmpty;

  PlayerSide get localSide => _localSide;
  String get activePlayerId => rankingStore.activePlayerId;

  String? get roomCode {
    final ip = activeHostIp;
    if (ip == null || ip.isEmpty) return null;
    return RoomCodeCodec.encode(ip, port: activeHostPort);
  }

  void toggleDarkMode() {
    darkMode = !darkMode;
    notifyListeners();
  }

  void toggleSfx() {
    sfxEnabled = !sfxEnabled;
    RetroSfx.enabled = sfxEnabled;
    notifyListeners();
  }

  void setPlayerName(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    final clean = trimmed.length > 16 ? trimmed.substring(0, 16) : trimmed;
    final profile = rankingStore.setActivePlayerByName(clean);
    playerName = profile.name;
    if (_activeRole == PlayMode.multiplayerHost && roomPlayers.isNotEmpty) {
      roomPlayers = roomPlayers
          .map((p) => p.side == PlayerSide.p1
              ? p.copyWith(name: playerName, playerId: profile.id)
              : p)
          .toList();
      if (isConnected) {
        _broadcastRoomState();
      }
    }
    notifyListeners();
  }

  void selectActiveProfile(String playerId) {
    rankingStore.setActivePlayerById(playerId);
    playerName = rankingStore.activePlayer.name;
    if (_activeRole == PlayMode.multiplayerHost && roomPlayers.isNotEmpty) {
      roomPlayers = roomPlayers
          .map((p) => p.side == PlayerSide.p1
              ? p.copyWith(name: playerName, playerId: rankingStore.activePlayerId)
              : p)
          .toList();
      if (isConnected) {
        _broadcastRoomState();
      }
    }
    notifyListeners();
  }

  void setLocalPlayerCount(int count) {
    localPlayerCount = count.clamp(2, 4);
    notifyListeners();
  }

  void setSelectedGame(GameId game, {bool broadcast = true}) {
    if (broadcast &&
        roomPlayers.length > game.maxPlayers &&
        _activeRole == PlayMode.multiplayerHost) {
      return;
    }
    selectedGame = game;
    if (broadcast && isConnected && localSide == PlayerSide.p1) {
      localReady = false;
      remoteReady = false;
      roomPlayers = roomPlayers.map((p) => p.copyWith(ready: false)).toList();
      sendMessage(
        MessageType.gameSelect,
        payload: <String, dynamic>{'gameId': game.name},
      );
      _broadcastRoomState();
    }
    notifyListeners();
  }

  void setDifficulty(CpuDifficulty value) {
    difficulty = value;
    notifyListeners();
  }

  Future<void> refreshEnvironmentStatus() async {
    localIpv4s = await detectLocalIpv4Addresses();
    activeHostIp = localIpv4s.isNotEmpty ? localIpv4s.first : null;
    bluetoothAvailable = await BluetoothTransport.checkAvailable();
    bluetoothEnabled =
        bluetoothAvailable ? await BluetoothTransport.checkEnabled() : false;
    bluetoothLocalName =
        bluetoothAvailable ? await BluetoothTransport.getLocalName() : null;
    notifyListeners();
  }

  void clearError() {
    if (lastTransportError == null) return;
    lastTransportError = null;
    notifyListeners();
  }

  void _addLog(String entry) {
    final now = DateTime.now();
    final hh = now.hour.toString().padLeft(2, '0');
    final mm = now.minute.toString().padLeft(2, '0');
    final ss = now.second.toString().padLeft(2, '0');
    logs.add('[$hh:$mm:$ss] $entry');
    if (logs.length > 100) {
      logs.removeAt(0);
    }
    notifyListeners();
  }

  Future<void> attachTransport(
    GameTransport transport, {
    required PlayMode role,
  }) async {
    await closeTransport(notify: false);
    _transport = transport;
    _activeRole = role;
    _localSide =
        role == PlayMode.multiplayerClient ? PlayerSide.p2 : PlayerSide.p1;
    lastTransportError = null;
    connectionState = transport.currentState;
    discoveredPeers = const <DiscoveredPeer>[];
    remotePlayerName = null;
    localReady = false;
    remoteReady = false;
    pingMs = null;

    if (role == PlayMode.multiplayerHost) {
      roomPlayers = <RoomPlayer>[
        RoomPlayer(
          side: PlayerSide.p1,
          peerId: 'host',
          name: playerName,
          playerId: activePlayerId,
          ready: false,
        ),
      ];
    } else {
      roomPlayers = const <RoomPlayer>[];
    }

    _stateSub = transport.connectionStateStream.listen(_handleTransportState);
    _peersSub = transport.discoveredPeersStream.listen((peers) {
      discoveredPeers = peers;
      notifyListeners();
    });
    _incomingPeerSub =
        transport.incomingPeerMessages.listen(_handlePeerIncoming);
    _peerEventSub = transport.peerEvents.listen(_handlePeerLinkEvent);
    _logSub = transport.logStream.listen(_addLog);
    if (transport is BluetoothTransport) {
      _errorSub = transport.errorStream.listen((message) {
        lastTransportError = message;
        notifyListeners();
      });
    }
    notifyListeners();
  }

  Future<void> startLanHost({int tcpPort = 45455}) async {
    localIpv4s = await detectLocalIpv4Addresses();
    activeHostIp = localIpv4s.isNotEmpty ? localIpv4s.first : null;
    final lan = LanTransport(tcpPort: tcpPort);
    await attachTransport(lan, role: PlayMode.multiplayerHost);
    await lan.startHosting(
      playerName: playerName,
      gameTitle: selectedGame.title,
    );
    activeHostPort = lan.boundPort ?? tcpPort;
    notifyListeners();
  }

  Future<void> startLanDiscovery({int tcpPort = 45455}) async {
    final lan = LanTransport(tcpPort: tcpPort);
    await attachTransport(lan, role: PlayMode.multiplayerClient);
    await lan.startDiscovery();
  }

  Future<void> connectLanByInput(String rawInput) async {
    final parsed = RoomCodeCodec.parse(rawInput);
    if (parsed == null) {
      throw const FormatException(
          'IP ou código inválido. Ex: 192.168.43.1 ou RL-C0A8-2B01');
    }
    final lan = LanTransport(tcpPort: parsed.port);
    await attachTransport(lan, role: PlayMode.multiplayerClient);
    await lan.connectByAddress(parsed.host, port: parsed.port);
  }

  Future<void> connectPeer(DiscoveredPeer peer) async {
    final transport = _transport;
    if (transport == null) return;
    await transport.connect(peer);
  }

  Future<void> startBluetoothHost() async {
    lastTransportError = null;
    final bt = BluetoothTransport();
    await attachTransport(bt, role: PlayMode.multiplayerHost);
    try {
      await bt.startHosting(
        playerName: playerName,
        gameTitle: selectedGame.title,
      );
      bluetoothEnabled = true;
      bluetoothLocalName = await BluetoothTransport.getLocalName();
      await bt.requestDiscoverable();
      notifyListeners();
    } catch (_) {
      await closeTransport(notify: false);
      notifyListeners();
      rethrow;
    }
  }

  Future<void> startBluetoothDiscovery() async {
    lastTransportError = null;
    final bt = BluetoothTransport();
    await attachTransport(bt, role: PlayMode.multiplayerClient);
    try {
      await bt.startDiscovery();
      bluetoothEnabled = true;
      bluetoothLocalName = await BluetoothTransport.getLocalName();
      notifyListeners();
    } catch (_) {
      await closeTransport(notify: false);
      notifyListeners();
      rethrow;
    }
  }

  Future<void> stopDiscovery() async {
    await _transport?.stopDiscovery();
    notifyListeners();
  }

  Future<bool> requestBluetoothDiscoverable() async {
    final transport = _transport;
    if (transport is BluetoothTransport) {
      return transport.requestDiscoverable();
    }
    final bt = BluetoothTransport();
    try {
      return await bt.requestDiscoverable();
    } finally {
      await bt.dispose();
    }
  }

  Future<void> loadBluetoothBondedDevices() async {
    if (!bluetoothAvailable) {
      bluetoothAvailable = await BluetoothTransport.checkAvailable();
    }
    if (!bluetoothAvailable) return;
    if (_transport is! BluetoothTransport &&
        !isConnected &&
        connectionState != TransportConnectionState.hosting &&
        connectionState != TransportConnectionState.connecting) {
      await attachTransport(
        BluetoothTransport(),
        role: PlayMode.multiplayerClient,
      );
    }
    final peers = await BluetoothTransport.fetchBondedDevices();
    if (peers.isEmpty) return;
    final merged = <String, DiscoveredPeer>{
      for (final p in discoveredPeers) p.id: p,
    };
    for (final p in peers) {
      merged.putIfAbsent(p.id, () => p);
    }
    discoveredPeers = BluetoothTransport.sortPeers(merged.values);
    notifyListeners();
  }

  Future<void> openBluetoothSettings() async {
    await BluetoothTransport.openBluetoothSettings();
  }

  Future<void> startSimulatedSession({
    int totalPlayers = 2,
    Duration latency = const Duration(milliseconds: 24),
  }) async {
    final guestCount = (totalPlayers - 1).clamp(1, 3);
    if (totalPlayers > 2 && !selectedGame.supportsUpTo4) {
      selectedGame = GameId.ludo;
    }

    final hub = LoopbackTransport.createHub(
      guestCount: guestCount,
      latency: latency,
    );
    await attachTransport(hub.host, role: PlayMode.multiplayerHost);

    const botNames = <String>['Robô Bia', 'Robô Léo', 'Robô Mel'];
    _addLog(
      'Iniciando simulador para $totalPlayers jogadores (latência ${latency.inMilliseconds}ms)...',
    );

    await hub.host.startHosting(
      playerName: playerName,
      gameTitle: selectedGame.title,
    );

    for (var i = 0; i < hub.guests.length; i++) {
      final guestTransport = hub.guests[i];
      final agent = _SimPeerAgent(
        remote: guestTransport,
        botName: botNames[i],
        defaultSide: PlayerSide.fromIndex(i + 1),
        isPrimaryBot: i == 0,
        hard: difficulty == CpuDifficulty.hard,
        selectedGameGetter: () => selectedGame,
      );
      _simulatedRemotes.add(guestTransport);
      _simAgents.add(agent);
      _simRemoteSubs.add(
        guestTransport.incomingMessages.listen((raw) {
          final msg = ProtocolMessage.tryDecode(raw);
          if (msg != null) {
            agent.handleMessage(msg);
          }
        }),
      );
    }

    await Future<void>.delayed(const Duration(milliseconds: 100));
    for (final guest in hub.guests) {
      guest.connectImmediate();
    }
    for (final agent in _simAgents) {
      agent.sendHello();
    }
  }

  PlayerSide? _allocateSeatForPeer(String peerId, {String? peerName}) {
    final existing = _peerIdToSide[peerId];
    if (existing != null) return existing;

    for (final candidate in const <PlayerSide>[
      PlayerSide.p2,
      PlayerSide.p3,
      PlayerSide.p4,
    ]) {
      if (!_sideToPeerId.containsKey(candidate)) {
        _peerIdToSide[peerId] = candidate;
        _sideToPeerId[candidate] = peerId;
        final updated = List<RoomPlayer>.from(roomPlayers)
          ..add(
            RoomPlayer(
              side: candidate,
              peerId: peerId,
              name: peerName ?? 'Jogador ${candidate.index + 1}',
              ready: false,
            ),
          )
          ..sort((a, b) => a.side.index.compareTo(b.side.index));
        roomPlayers = updated;
        if (candidate == PlayerSide.p2) {
          remotePlayerName ??= peerName ?? 'Jogador 2';
        }
        return candidate;
      }
    }
    return null;
  }

  void _removePeerSeat(String peerId) {
    final side = _peerIdToSide.remove(peerId);
    if (side != null) {
      _sideToPeerId.remove(side);
      roomPlayers = roomPlayers.where((p) => p.side != side).toList();
    }
    final p2 = roomPlayers.where((p) => p.side == PlayerSide.p2).firstOrNull;
    remotePlayerName = p2?.name;
    remoteReady = p2?.ready ?? false;
  }

  void _handlePeerLinkEvent(PeerLinkEvent event) {
    if (_activeRole == PlayMode.multiplayerHost) {
      if (event.connected) {
        final seat = _allocateSeatForPeer(
          event.peerId,
          peerName: event.peerName,
        );
        if (seat != null) {
          if (roomPlayers.length > 2 && !selectedGame.supportsUpTo4) {
            selectedGame = GameId.ludo;
            _addLog(
                'Sala com ${roomPlayers.length} jogadores — jogo ajustado para Ludo.');
          }
          _broadcastRoomState();
          notifyListeners();
        }
      } else {
        _removePeerSeat(event.peerId);
        _broadcastRoomState();
        if (roomPlayers.length <= 1) {
          _disconnectController.add(null);
        }
        notifyListeners();
      }
    }
  }

  void _handleTransportState(TransportConnectionState next) {
    connectionState = next;
    if (next == TransportConnectionState.connected) {
      _lastRxTime = DateTime.now();
      RetroSfx.play(RetroSound.connect);
      if (_activeRole == PlayMode.multiplayerClient) {
        _sendHello();
      }
      _startPingLoop();
    } else if (next == TransportConnectionState.disconnected ||
        next == TransportConnectionState.error) {
      _stopPingLoop();
      pingMs = null;
      remoteReady = false;
      localReady = false;
      _disconnectController.add(null);
    } else if (next == TransportConnectionState.hosting &&
        _activeRole == PlayMode.multiplayerHost) {
      _stopPingLoop();
      pingMs = null;
      remoteReady = false;
    }
    notifyListeners();
  }

  void _sendHello() {
    sendMessage(
      MessageType.hello,
      payload: <String, dynamic>{
        'name': playerName,
        'playerId': activePlayerId,
        'gameId': selectedGame.name,
        'side': localSide.name,
        'isBot': false,
        'profileSummary': rankingStore.exportProfileSummary(activePlayerId),
      },
    );
  }

  void _startPingLoop() {
    if (_pingTimer != null) return;
    _pingTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (!isConnected) return;
      final lastRx = _lastRxTime;
      if (lastRx != null &&
          DateTime.now().difference(lastRx) > const Duration(seconds: 12)) {
        _addLog('Tempo limite de resposta atingido (12s). Desconectando...');
        closeTransport();
        return;
      }
      sendMessage(
        MessageType.ping,
        payload: <String, dynamic>{
          'sentAt': DateTime.now().millisecondsSinceEpoch,
        },
      );
    });
  }

  void _stopPingLoop() {
    _pingTimer?.cancel();
    _pingTimer = null;
  }

  Future<void> _sendToPeer(
    String peerId,
    MessageType type, {
    Map<String, dynamic> payload = const <String, dynamic>{},
  }) async {
    final transport = _transport;
    if (transport == null) return;
    _seq += 1;
    final msg = ProtocolMessage.create(type: type, seq: _seq, payload: payload);
    await transport.sendToPeer(peerId, msg.encode());
  }

  void _broadcastRoomState() {
    if (_activeRole != PlayMode.multiplayerHost || !isConnected) return;
    final summaries = <Map<String, dynamic>>[];
    for (final p in roomPlayers) {
      if (p.isBot) continue;
      final summary = rankingStore.exportProfileSummary(p.resolvedPlayerId);
      if (summary.isNotEmpty) {
        summaries.add(summary);
      }
    }
    sendMessage(
      MessageType.roomState,
      payload: <String, dynamic>{
        'gameId': selectedGame.name,
        'players': roomPlayers.map((p) => p.toJson()).toList(),
        if (summaries.isNotEmpty) 'profileSummaries': summaries,
      },
    );
  }

  void _handlePeerIncoming(IncomingPeerMessage incoming) {
    final msg = ProtocolMessage.tryDecode(incoming.data);
    if (msg == null) return;
    _lastRxTime = DateTime.now();

    if (_activeRole == PlayMode.multiplayerHost) {
      final senderSide =
          _peerIdToSide[incoming.peerId] ?? _allocateSeatForPeer(incoming.peerId);
      if (senderSide == null) return;

      switch (msg.type) {
        case MessageType.hello:
          final guestName =
              (msg.payload['name'] as String?) ?? 'Jogador ${senderSide.index + 1}';
          final rawGuestId = (msg.payload['playerId'] as String?)?.trim();
          final guestId = (rawGuestId == null || rawGuestId.isEmpty)
              ? normalizePlayerId(guestName)
              : rawGuestId;
          final guestIsBot = (msg.payload['isBot'] as bool?) ?? false;
          if (!guestIsBot && guestId != activePlayerId) {
            final rawSummary = msg.payload['profileSummary'];
            if (rawSummary is Map) {
              rankingStore.mergeRemoteProfileSummary(
                Map<String, dynamic>.from(rawSummary),
              );
            } else {
              rankingStore.ensurePlayer(guestName);
            }
          }
          roomPlayers = roomPlayers
              .map((p) => p.side == senderSide
                  ? p.copyWith(
                      name: guestName,
                      playerId: guestId,
                      isBot: guestIsBot,
                    )
                  : p)
              .toList();
          if (senderSide == PlayerSide.p2) {
            remotePlayerName = guestName;
          }
          _addLog(
              'Handshake recebido de $guestName (${senderSide.shortLabel}).');
          _sendToPeer(
            incoming.peerId,
            MessageType.helloAck,
            payload: <String, dynamic>{
              'name': playerName,
              'playerId': activePlayerId,
              'gameId': selectedGame.name,
              'assignedSide': senderSide.name,
              'isBot': false,
              'profileSummary':
                  rankingStore.exportProfileSummary(activePlayerId),
            },
          );
          _broadcastRoomState();
          notifyListeners();

        case MessageType.ready:
          final isReady = (msg.payload['ready'] as bool?) ?? false;
          roomPlayers = roomPlayers
              .map((p) => p.side == senderSide ? p.copyWith(ready: isReady) : p)
              .toList();
          if (senderSide == PlayerSide.p2) {
            remoteReady = isReady;
          }
          _broadcastRoomState();
          notifyListeners();

        case MessageType.gameSelect:
          final g = GameId.fromWire(msg.payload['gameId'] as String?);
          if (g != null && roomPlayers.length <= g.maxPlayers) {
            selectedGame = g;
            localReady = false;
            remoteReady = false;
            roomPlayers =
                roomPlayers.map((p) => p.copyWith(ready: false)).toList();
            _addLog('Jogo selecionado: ${g.title}');
            _broadcastRoomState();
            notifyListeners();
          }

        case MessageType.ping:
          _sendToPeer(
            incoming.peerId,
            MessageType.pongRtt,
            payload: msg.payload,
          );

        case MessageType.pongRtt:
          final sentAt = (msg.payload['sentAt'] as num?)?.toInt();
          if (sentAt != null) {
            pingMs = math.max(1, DateTime.now().millisecondsSinceEpoch - sentAt);
            notifyListeners();
          }

        case MessageType.chatEmote:
          _transport?.sendExceptPeer(incoming.peerId, incoming.data);
          final emote = (msg.payload['emote'] as String?) ?? '';
          final sender =
              (msg.payload['sender'] as String?) ?? senderSide.shortLabel;
          if (emote.isNotEmpty) {
            lastEmote = RemoteEmoteEvent(
              sender: sender,
              emote: emote,
              timestamp: DateTime.now(),
            );
            RetroSfx.play(RetroSound.tap);
            notifyListeners();
          }

        case MessageType.rematch:
          _transport?.sendExceptPeer(incoming.peerId, incoming.data);
          _rematchController.add(true);
          final explicit =
              PlayerSide.fromWire(msg.payload['requestedBy'] as String?) ??
                  senderSide;
          _rematchSideController.add(explicit);

        case MessageType.leave:
          final leftName = roomPlayers
                  .where((p) => p.side == senderSide)
                  .firstOrNull
                  ?.name ??
              senderSide.shortLabel;
          _addLog('$leftName saiu da sala.');
          _removePeerSeat(incoming.peerId);
          _broadcastRoomState();
          if (roomPlayers.length <= 1) {
            _disconnectController.add(null);
            closeTransport();
          } else {
            notifyListeners();
          }

        case MessageType.move:
        case MessageType.stateSync:
        case MessageType.pongInput:
        case MessageType.pongFrame:
          _transport?.sendExceptPeer(incoming.peerId, incoming.data);
          _messageController.add(msg);

        case MessageType.helloAck:
        case MessageType.roomState:
        case MessageType.startMatch:
          break;
      }
      return;
    }

    // Client mode
    switch (msg.type) {
      case MessageType.helloAck:
        remotePlayerName = (msg.payload['name'] as String?) ?? 'Anfitrião';
        final hostIsBot = (msg.payload['isBot'] as bool?) ?? false;
        if (!hostIsBot) {
          final rawSummary = msg.payload['profileSummary'];
          if (rawSummary is Map) {
            final summaryMap = Map<String, dynamic>.from(rawSummary);
            final remoteId = (summaryMap['id'] as String?)?.trim();
            if (remoteId != activePlayerId) {
              rankingStore.mergeRemoteProfileSummary(summaryMap);
            }
          } else if (remotePlayerName != null &&
              normalizePlayerId(remotePlayerName!) != activePlayerId) {
            rankingStore.ensurePlayer(remotePlayerName!);
          }
        }
        final assigned =
            PlayerSide.fromWire(msg.payload['assignedSide'] as String?);
        if (assigned != null) {
          _localSide = assigned;
        }
        final remoteGame = GameId.fromWire(msg.payload['gameId'] as String?);
        if (remoteGame != null) {
          selectedGame = remoteGame;
        }
        _addLog('Conectado com $remotePlayerName (${_localSide.shortLabel}).');
        notifyListeners();

      case MessageType.roomState:
        final g = GameId.fromWire(msg.payload['gameId'] as String?);
        if (g != null) {
          selectedGame = g;
        }
        final rawPlayers = msg.payload['players'] as List<dynamic>?;
        if (rawPlayers != null) {
          roomPlayers = rawPlayers
              .whereType<Map>()
              .map((m) => RoomPlayer.fromJson(Map<String, dynamic>.from(m)))
              .toList()
            ..sort((a, b) => a.side.index.compareTo(b.side.index));
          final me = roomPlayers.where((p) => p.side == _localSide).firstOrNull;
          if (me != null) {
            localReady = me.ready;
          }
          final host =
              roomPlayers.where((p) => p.side == PlayerSide.p1).firstOrNull;
          if (host != null) {
            remotePlayerName = host.name;
            remoteReady = host.ready;
          }
        }
        final rawSummaries = msg.payload['profileSummaries'] as List<dynamic>?;
        if (rawSummaries != null) {
          for (final item in rawSummaries.whereType<Map>()) {
            final summaryMap = Map<String, dynamic>.from(item);
            final id = (summaryMap['id'] as String?)?.trim();
            if (id != null && id.isNotEmpty && id != activePlayerId) {
              rankingStore.mergeRemoteProfileSummary(summaryMap);
            }
          }
        }
        for (final rp in roomPlayers) {
          if (!rp.isBot &&
              rp.resolvedPlayerId != activePlayerId &&
              rankingStore.playerById(rp.resolvedPlayerId) == null) {
            rankingStore.ensurePlayer(rp.name);
          }
        }
        notifyListeners();

      case MessageType.gameSelect:
        final g = GameId.fromWire(msg.payload['gameId'] as String?);
        if (g != null) {
          selectedGame = g;
          localReady = false;
          remoteReady = false;
          _addLog('Jogo selecionado: ${g.title}');
          notifyListeners();
        }

      case MessageType.ready:
        remoteReady = (msg.payload['ready'] as bool?) ?? false;
        notifyListeners();

      case MessageType.startMatch:
        final game =
            GameId.fromWire(msg.payload['gameId'] as String?) ?? selectedGame;
        final seed = (msg.payload['seed'] as num?)?.toInt() ?? 1;
        final hostName =
            (msg.payload['hostName'] as String?) ?? (remotePlayerName ?? 'P1');
        final guestName = (msg.payload['guestName'] as String?) ?? playerName;
        final rawPlayers = msg.payload['players'] as List<dynamic>?;
        final parsedPlayers = rawPlayers == null
            ? const <RoomPlayer>[]
            : rawPlayers
                .whereType<Map>()
                .map((m) => RoomPlayer.fromJson(Map<String, dynamic>.from(m)))
                .toList();
        selectedGame = game;
        final config = MatchConfig(
          gameId: game,
          playMode: _activeRole,
          localSide: localSide,
          seed: seed,
          hostName: hostName,
          guestName: guestName,
          difficulty: difficulty,
          players: parsedPlayers,
        );
        pendingMatch = config;
        _matchStartController.add(config);
        notifyListeners();

      case MessageType.ping:
        sendMessage(MessageType.pongRtt, payload: msg.payload);

      case MessageType.pongRtt:
        final sentAt = (msg.payload['sentAt'] as num?)?.toInt();
        if (sentAt != null) {
          pingMs = math.max(1, DateTime.now().millisecondsSinceEpoch - sentAt);
          notifyListeners();
        }

      case MessageType.chatEmote:
        final emote = (msg.payload['emote'] as String?) ?? '';
        final sender =
            (msg.payload['sender'] as String?) ?? (remotePlayerName ?? 'Rival');
        if (emote.isNotEmpty) {
          lastEmote = RemoteEmoteEvent(
            sender: sender,
            emote: emote,
            timestamp: DateTime.now(),
          );
          RetroSfx.play(RetroSound.tap);
          notifyListeners();
        }

      case MessageType.rematch:
        _rematchController.add(true);
        final side = PlayerSide.fromWire(msg.payload['requestedBy'] as String?);
        if (side != null) {
          _rematchSideController.add(side);
        }

      case MessageType.leave:
        _addLog('${remotePlayerName ?? "Anfitrião"} encerrou a sala.');
        closeTransport();

      case MessageType.move:
      case MessageType.stateSync:
      case MessageType.pongInput:
      case MessageType.pongFrame:
        _messageController.add(msg);

      case MessageType.hello:
        break;
    }
  }

  Future<void> sendMessage(
    MessageType type, {
    Map<String, dynamic> payload = const <String, dynamic>{},
  }) async {
    final transport = _transport;
    if (transport == null) return;
    _seq += 1;
    final msg = ProtocolMessage.create(type: type, seq: _seq, payload: payload);
    await transport.send(msg.encode());
  }

  void toggleReady() {
    localReady = !localReady;
    RetroSfx.play(RetroSound.tap);
    if (roomPlayers.isNotEmpty) {
      roomPlayers = roomPlayers
          .map((p) =>
              p.side == localSide ? p.copyWith(ready: localReady) : p)
          .toList();
    }
    sendMessage(
      MessageType.ready,
      payload: <String, dynamic>{'ready': localReady},
    );
    if (_activeRole == PlayMode.multiplayerHost) {
      _broadcastRoomState();
    }
    notifyListeners();
  }

  void sendEmote(String emote) {
    RetroSfx.play(RetroSound.tap);
    sendMessage(
      MessageType.chatEmote,
      payload: <String, dynamic>{'emote': emote, 'sender': playerName},
    );
  }

  void requestRematch() {
    sendMessage(
      MessageType.rematch,
      payload: <String, dynamic>{'requestedBy': localSide.name},
    );
  }

  MatchConfig buildLocalMatchConfig(
    GameId game,
    PlayMode mode, {
    int? playerCount,
  }) {
    final count = (playerCount ?? (game.supportsUpTo4 ? localPlayerCount : 2))
        .clamp(2, game.maxPlayers);
    final seed = DateTime.now().millisecondsSinceEpoch & 0x7fffffff;
    final players = <RoomPlayer>[
      RoomPlayer(
        side: PlayerSide.p1,
        peerId: 'local-1',
        name: playerName,
        playerId: activePlayerId,
      ),
    ];
    for (var i = 1; i < count; i++) {
      final side = PlayerSide.fromIndex(i);
      final botName = count == 2
          ? 'Robô (${difficulty.label})'
          : 'Robô $i';
      final savedSeat =
          mode == PlayMode.local2P ? rankingStore.localSeatPlayer(i) : null;
      final seatName = mode == PlayMode.vsCpu
          ? botName
          : (savedSeat?.name ?? 'Jogador ${i + 1}');
      final seatId = mode == PlayMode.vsCpu
          ? normalizePlayerId(botName)
          : (savedSeat?.id ?? normalizePlayerId(seatName));
      players.add(
        RoomPlayer(
          side: side,
          peerId: 'local-${i + 1}',
          name: seatName,
          playerId: seatId,
          isBot: mode == PlayMode.vsCpu,
        ),
      );
    }

    return MatchConfig(
      gameId: game,
      playMode: mode,
      localSide: PlayerSide.p1,
      seed: seed,
      hostName: playerName,
      guestName: players[1].name,
      difficulty: difficulty,
      players: players,
    );
  }

  Future<MatchConfig> startMultiplayerMatch() async {
    final seed = DateTime.now().millisecondsSinceEpoch & 0x7fffffff;
    final hostDisplayName =
        localSide == PlayerSide.p1 ? playerName : (remotePlayerName ?? 'P1');
    final guestDisplayName =
        localSide == PlayerSide.p2 ? playerName : (remotePlayerName ?? 'P2');
    final activePlayers = roomPlayers.length >= 2
        ? List<RoomPlayer>.from(roomPlayers)
        : <RoomPlayer>[
            RoomPlayer(
              side: PlayerSide.p1,
              peerId: 'host',
              name: hostDisplayName,
              playerId: localSide == PlayerSide.p1
                  ? activePlayerId
                  : normalizePlayerId(hostDisplayName),
            ),
            RoomPlayer(
              side: PlayerSide.p2,
              peerId: 'p2',
              name: guestDisplayName,
              playerId: localSide == PlayerSide.p2
                  ? activePlayerId
                  : normalizePlayerId(guestDisplayName),
            ),
          ];

    final effectiveGame = activePlayers.length > selectedGame.maxPlayers
        ? GameId.ludo
        : selectedGame;
    selectedGame = effectiveGame;

    if (_activeRole == PlayMode.multiplayerHost) {
      await _transport?.setAcceptingNewPeers(false);
    }

    final hostName = activePlayers.first.name;
    final guestName = activePlayers.length > 1 ? activePlayers[1].name : 'P2';
    final config = MatchConfig(
      gameId: effectiveGame,
      playMode: _activeRole,
      localSide: localSide,
      seed: seed,
      hostName: hostName,
      guestName: guestName,
      difficulty: difficulty,
      players: activePlayers,
    );
    await sendMessage(
      MessageType.startMatch,
      payload: <String, dynamic>{
        'gameId': effectiveGame.name,
        'seed': seed,
        'hostName': hostName,
        'guestName': guestName,
        'players': activePlayers.map((p) => p.toJson()).toList(),
      },
    );
    pendingMatch = config;
    _matchStartController.add(config);
    notifyListeners();
    return config;
  }

  Future<void> recordCompletedMatch({
    required MatchConfig config,
    required PlayerSide? winnerSide,
    required bool isDraw,
    Map<PlayerSide, int>? scoresBySide,
  }) async {
    final participants = <MatchParticipantInput>[
      for (final rp in config.resolvedPlayers)
        MatchParticipantInput(
          id: rp.resolvedPlayerId,
          name: rp.name,
          isHuman: !rp.isBot,
          score: scoresBySide?[rp.side] ?? 0,
        ),
    ];
    final String? winnerId = (!isDraw && winnerSide != null)
        ? config.playerIdFor(winnerSide)
        : null;

    await rankingStore.recordMatch(
      gameId: config.gameId,
      participants: participants,
      winnerId: winnerId,
      isDraw: isDraw,
      modeLabel: config.playMode.label,
    );
  }

  Future<void> onReturnToLobby() async {
    if (_activeRole == PlayMode.multiplayerHost && _transport != null) {
      await _transport?.setAcceptingNewPeers(true);
    }
  }

  Future<void> closeTransport({bool notify = true}) async {
    _stopPingLoop();
    if (isConnected) {
      try {
        await sendMessage(MessageType.leave);
      } catch (_) {}
    }
    await _stateSub?.cancel();
    await _peersSub?.cancel();
    await _incomingPeerSub?.cancel();
    await _peerEventSub?.cancel();
    await _logSub?.cancel();
    await _errorSub?.cancel();
    for (final sub in _simRemoteSubs) {
      await sub.cancel();
    }
    _simRemoteSubs.clear();

    _stateSub = null;
    _peersSub = null;
    _incomingPeerSub = null;
    _peerEventSub = null;
    _logSub = null;
    _errorSub = null;

    for (final agent in _simAgents) {
      agent.dispose();
    }
    _simAgents.clear();

    for (final remote in _simulatedRemotes) {
      await remote.dispose();
    }
    _simulatedRemotes.clear();

    await _transport?.dispose();
    _transport = null;

    _peerIdToSide.clear();
    _sideToPeerId.clear();
    roomPlayers = const <RoomPlayer>[];
    _localSide = PlayerSide.p1;
    connectionState = TransportConnectionState.idle;
    discoveredPeers = const <DiscoveredPeer>[];
    remotePlayerName = null;
    localReady = false;
    remoteReady = false;
    pingMs = null;
    if (notify && !_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    rankingStore.removeListener(_onRankingChanged);
    rankingStore.dispose();
    closeTransport(notify: false);
    _messageController.close();
    _matchStartController.close();
    _rematchController.close();
    _rematchSideController.close();
    _disconnectController.close();
    super.dispose();
  }
}

class _SimPeerAgent {
  final LoopbackTransport remote;
  final String botName;
  final PlayerSide defaultSide;
  final bool isPrimaryBot;
  final bool hard;
  final GameId Function() selectedGameGetter;

  PlayerSide assignedSide;
  _SimMatchBot? _simBot;
  bool _disposed = false;

  _SimPeerAgent({
    required this.remote,
    required this.botName,
    required this.defaultSide,
    required this.isPrimaryBot,
    required this.hard,
    required this.selectedGameGetter,
  }) : assignedSide = defaultSide;

  void _send(MessageType type, Map<String, dynamic> payload) {
    if (_disposed) return;
    remote.send(ProtocolMessage.create(
      type: type,
      seq: 1,
      payload: payload,
    ).encode());
  }

  void sendHello() {
    _send(MessageType.hello, <String, dynamic>{
      'name': botName,
      'gameId': selectedGameGetter().name,
      'side': assignedSide.name,
      'isBot': true,
    });
  }

  void handleMessage(ProtocolMessage msg) {
    if (_disposed) return;
    switch (msg.type) {
      case MessageType.hello:
        sendHello();
        Future<void>.delayed(const Duration(milliseconds: 160), () {
          if (!_disposed) {
            _send(MessageType.ready, const <String, dynamic>{'ready': true});
          }
        });

      case MessageType.helloAck:
        final side = PlayerSide.fromWire(msg.payload['assignedSide'] as String?);
        if (side != null) {
          assignedSide = side;
        }
        Future<void>.delayed(const Duration(milliseconds: 120), () {
          if (!_disposed) {
            _send(MessageType.ready, const <String, dynamic>{'ready': true});
          }
        });

      case MessageType.gameSelect:
        Future<void>.delayed(const Duration(milliseconds: 150), () {
          if (!_disposed) {
            _send(MessageType.ready, const <String, dynamic>{'ready': true});
          }
        });

      case MessageType.roomState:
        break;

      case MessageType.ping:
        _send(MessageType.pongRtt, msg.payload);

      case MessageType.startMatch:
        final game = GameId.fromWire(msg.payload['gameId'] as String?) ??
            selectedGameGetter();
        final seed = (msg.payload['seed'] as num?)?.toInt() ?? 1;
        final rawPlayers = msg.payload['players'] as List<dynamic>?;
        final playerCount = rawPlayers?.length ?? 2;
        _simBot?.dispose();
        _simBot = _SimMatchBot(
          remote: remote,
          gameId: game,
          seed: seed,
          mySide: assignedSide,
          playerCount: playerCount,
          hard: hard,
        )..start();

      case MessageType.move:
      case MessageType.pongFrame:
        _simBot?.handleMessage(msg);

      case MessageType.chatEmote:
        if (isPrimaryBot) {
          Future<void>.delayed(const Duration(milliseconds: 250), () {
            if (!_disposed) {
              _send(MessageType.chatEmote, <String, dynamic>{
                'emote': 'Boa jogada!',
                'sender': botName,
              });
            }
          });
        }

      case MessageType.rematch:
        Future<void>.delayed(const Duration(milliseconds: 200), () {
          if (!_disposed) {
            _simBot?.reset();
            _send(MessageType.rematch, <String, dynamic>{
              'accepted': true,
              'requestedBy': assignedSide.name,
            });
          }
        });

      default:
        break;
    }
  }

  void dispose() {
    _disposed = true;
    _simBot?.dispose();
    _simBot = null;
  }
}

class _SimMatchBot {
  final LoopbackTransport remote;
  final GameId gameId;
  final int seed;
  final PlayerSide mySide;
  final int playerCount;
  final bool hard;
  final math.Random _rng;

  late BattleshipBoard _bsBoard;
  late BattleshipRadar _bsRadar;
  late BattleshipAi _bsAi;
  late CheckersEngine _checkers;
  late CheckersAi _checkersAi;
  late TicTacToeEngine _ttt;
  late TicTacToeAi _tttAi;
  late Connect4Engine _c4;
  late Connect4Ai _c4Ai;
  late PongEngine _pongMirror;
  late PongAi _pongAi;
  late LudoEngine _ludo;
  late LudoAi _ludoAi;
  late DominoEngine _domino;
  late DominoAi _dominoAi;
  late DotsAndBoxesEngine _dab;
  late DotsAndBoxesAi _dabAi;
  late MemoryEngine _memory;
  late MemoryAi _memoryAi;

  Timer? _actionTimer;
  Timer? _memoryMismatchTimer;
  int _seq = 1000;
  bool _disposed = false;

  _SimMatchBot({
    required this.remote,
    required this.gameId,
    required this.seed,
    required this.mySide,
    required this.playerCount,
    required this.hard,
  }) : _rng = math.Random(seed ^ (0x5A5A + mySide.index * 997)) {
    _initEngines();
  }

  void _initEngines() {
    _bsBoard = BattleshipBoard()..autoPlaceFleet(_rng);
    _bsRadar = BattleshipRadar();
    _bsAi = BattleshipAi(_rng);
    _checkers = CheckersEngine();
    _checkersAi = CheckersAi(_rng);
    _ttt = TicTacToeEngine();
    _tttAi = TicTacToeAi(_rng);
    _c4 = Connect4Engine();
    _c4Ai = Connect4Ai(_rng);
    _pongMirror = PongEngine(_rng);
    _pongAi = PongAi(_rng);
    _ludo = LudoEngine(playerCount: playerCount);
    _ludoAi = LudoAi(_rng);
    _domino = DominoEngine(playerCount: playerCount, seed: seed);
    _dominoAi = DominoAi(_rng);
    _dab = DotsAndBoxesEngine(playerCount: playerCount);
    _dabAi = DotsAndBoxesAi(_rng);
    _memory = MemoryEngine(playerCount: playerCount, seed: seed);
    _memoryAi = MemoryAi(_rng);
  }

  void _send(MessageType type, Map<String, dynamic> payload) {
    if (_disposed) return;
    _seq++;
    remote.send(ProtocolMessage.create(
      type: type,
      seq: _seq,
      payload: payload,
    ).encode());
  }

  void start() {
    if (gameId == GameId.battleship) {
      _actionTimer?.cancel();
      _actionTimer = Timer(const Duration(milliseconds: 350), () {
        _send(MessageType.move, const <String, dynamic>{'action': 'fleet_ready'});
      });
    } else if (gameId == GameId.domino && _domino.currentTurn == mySide) {
      _scheduleDominoAction();
    }
  }

  void reset() {
    _actionTimer?.cancel();
    _memoryMismatchTimer?.cancel();
    if (gameId == GameId.battleship) {
      _bsBoard = BattleshipBoard()..autoPlaceFleet(_rng);
      _bsRadar.reset();
      start();
    } else if (gameId == GameId.checkers) {
      _checkers.reset();
    } else if (gameId == GameId.tictactoe) {
      _ttt.resetRound(alternateStarter: true);
      if (_ttt.currentTurn == mySide) {
        _scheduleTicTacToeMove();
      }
    } else if (gameId == GameId.connect4) {
      _c4.resetRound(alternateStarter: true);
      if (_c4.currentTurn == mySide) {
        _scheduleConnect4Move();
      }
    } else if (gameId == GameId.pong) {
      _pongMirror.resetMatch();
    } else if (gameId == GameId.ludo) {
      _ludo.resetRound();
      if (_ludo.currentTurn == mySide) {
        _scheduleLudoStep();
      }
    } else if (gameId == GameId.domino) {
      _domino.resetRound(incrementRound: true);
      if (_domino.currentTurn == mySide) {
        _scheduleDominoAction();
      }
    } else if (gameId == GameId.dotsAndBoxes) {
      _dab.resetRound();
      if (_dab.currentTurn == mySide) {
        _scheduleDotsAndBoxesMove();
      }
    } else if (gameId == GameId.memory) {
      _memory.resetRound(incrementRound: true);
      _memoryAi.reset();
      if (_memory.currentTurn == mySide) {
        _scheduleMemoryFlip();
      }
    }
  }

  void handleMessage(ProtocolMessage msg) {
    if (_disposed) return;
    switch (gameId) {
      case GameId.battleship:
        _handleBattleship(msg);
      case GameId.checkers:
        _handleCheckers(msg);
      case GameId.tictactoe:
        _handleTicTacToe(msg);
      case GameId.connect4:
        _handleConnect4(msg);
      case GameId.pong:
        if (msg.type == MessageType.pongFrame) {
          _pongMirror.applyFrame(PongFrame.fromJson(msg.payload));
          final target = _pongAi.nextPaddleX(_pongMirror, 0.033, hard: hard);
          _send(MessageType.pongInput, <String, dynamic>{'x': target});
        }
      case GameId.ludo:
        _handleLudo(msg);
      case GameId.domino:
        _handleDomino(msg);
      case GameId.dotsAndBoxes:
        _handleDotsAndBoxes(msg);
      case GameId.memory:
        _handleMemory(msg);
    }
  }

  void _handleBattleship(ProtocolMessage msg) {
    if (msg.type != MessageType.move) return;
    final action = msg.payload['action'] as String?;
    if (action == 'fire') {
      final r = (msg.payload['r'] as num).toInt();
      final c = (msg.payload['c'] as num).toInt();
      final outcome = _bsBoard.receiveShot(r, c);
      _send(MessageType.move, <String, dynamic>{
        'action': 'fire_result',
        'r': r,
        'c': c,
        'hit': outcome.isHit,
        'sunkCells': outcome.sunkShip?.cells.map((e) => e.toJson()).toList(),
        'sunkName': outcome.sunkShip?.spec.name,
        'remaining': _bsBoard.remainingShipsCount,
        'allSunk': outcome.allSunk,
      });
      if (!outcome.isHit && !outcome.allSunk) {
        _scheduleBattleshipShot();
      }
    } else if (action == 'fire_result') {
      final r = (msg.payload['r'] as num).toInt();
      final c = (msg.payload['c'] as num).toInt();
      final hit = msg.payload['hit'] as bool? ?? false;
      final rawSunk = msg.payload['sunkCells'] as List<dynamic>?;
      final sunkCells = rawSunk
          ?.whereType<Map>()
          .map((m) => GridCoord.fromJson(Map<String, dynamic>.from(m)))
          .toList();
      final allSunk = msg.payload['allSunk'] as bool? ?? false;
      _bsRadar.recordResult(r: r, c: c, isHit: hit, sunkCells: sunkCells);
      if (hit && !allSunk) {
        _scheduleBattleshipShot();
      }
    }
  }

  void _scheduleBattleshipShot() {
    _actionTimer?.cancel();
    _actionTimer = Timer(const Duration(milliseconds: 450), () {
      if (_disposed) return;
      final target = _bsAi.chooseTarget(_bsRadar, hard: hard);
      _send(MessageType.move, <String, dynamic>{
        'action': 'fire',
        'r': target.r,
        'c': target.c,
      });
    });
  }

  void _handleCheckers(ProtocolMessage msg) {
    if (msg.type != MessageType.move) return;
    final fromR = (msg.payload['fromR'] as num).toInt();
    final fromC = (msg.payload['fromC'] as num).toInt();
    final toR = (msg.payload['toR'] as num).toInt();
    final toC = (msg.payload['toC'] as num).toInt();
    _checkers.applyMove(fromR, fromC, toR, toC);
    if (!_checkers.isGameOver && _checkers.currentTurn == mySide) {
      _scheduleCheckersMove();
    }
  }

  void _scheduleCheckersMove() {
    _actionTimer?.cancel();
    _actionTimer = Timer(const Duration(milliseconds: 420), () {
      if (_disposed ||
          _checkers.isGameOver ||
          _checkers.currentTurn != mySide) {
        return;
      }
      final move = _checkersAi.chooseMove(_checkers, hard: hard);
      if (move == null) return;
      final outcome =
          _checkers.applyMove(move.fromR, move.fromC, move.toR, move.toC);
      _send(MessageType.move, <String, dynamic>{
        'action': 'move',
        'fromR': move.fromR,
        'fromC': move.fromC,
        'toR': move.toR,
        'toC': move.toC,
      });
      if (outcome.chainContinues) {
        _scheduleCheckersMove();
      }
    });
  }

  void _handleTicTacToe(ProtocolMessage msg) {
    if (msg.type != MessageType.move) return;
    final idx = (msg.payload['index'] as num).toInt();
    _ttt.play(idx);
    if (!_ttt.isGameOver && _ttt.currentTurn == mySide) {
      _scheduleTicTacToeMove();
    }
  }

  void _scheduleTicTacToeMove() {
    _actionTimer?.cancel();
    _actionTimer = Timer(const Duration(milliseconds: 360), () {
      if (_disposed || _ttt.isGameOver || _ttt.currentTurn != mySide) return;
      final idx = _tttAi.chooseMove(_ttt, hard: hard);
      if (idx >= 0 && _ttt.play(idx)) {
        _send(MessageType.move, <String, dynamic>{
          'action': 'move',
          'index': idx,
        });
      }
    });
  }

  void _handleConnect4(ProtocolMessage msg) {
    if (msg.type != MessageType.move) return;
    final col = (msg.payload['col'] as num).toInt();
    _c4.drop(col);
    if (!_c4.isGameOver && _c4.currentTurn == mySide) {
      _scheduleConnect4Move();
    }
  }

  void _scheduleConnect4Move() {
    _actionTimer?.cancel();
    _actionTimer = Timer(const Duration(milliseconds: 380), () {
      if (_disposed || _c4.isGameOver || _c4.currentTurn != mySide) return;
      final col = _c4Ai.chooseColumn(_c4, hard: hard);
      if (col >= 0 && _c4.drop(col) != null) {
        _send(MessageType.move, <String, dynamic>{
          'action': 'move',
          'col': col,
        });
      }
    });
  }

  void _handleLudo(ProtocolMessage msg) {
    if (msg.type != MessageType.move) return;
    final action = msg.payload['action'] as String?;
    final playerIdx = (msg.payload['player'] as num?)?.toInt();
    if (playerIdx != null && playerIdx != _ludo.currentPlayerIndex) return;

    if (action == 'roll') {
      final val = (msg.payload['value'] as num?)?.toInt();
      if (val != null) _ludo.rollDice(val);
    } else if (action == 'move') {
      final pawn = (msg.payload['pawn'] as num?)?.toInt();
      if (pawn != null) _ludo.movePawn(pawn);
    }
    if (!_ludo.isGameOver && _ludo.currentTurn == mySide) {
      _scheduleLudoStep();
    }
  }

  void _scheduleLudoStep() {
    _actionTimer?.cancel();
    _actionTimer = Timer(const Duration(milliseconds: 420), () {
      if (_disposed || _ludo.isGameOver || _ludo.currentTurn != mySide) return;
      final actor = _ludo.currentPlayerIndex;
      if (_ludo.needsRoll) {
        final val = _ludoAi.rollValue();
        _ludo.rollDice(val);
        _send(MessageType.move, <String, dynamic>{
          'action': 'roll',
          'value': val,
          'player': actor,
        });
      } else {
        final pawn = _ludoAi.choosePawn(_ludo, hard: hard);
        if (pawn >= 0) {
          _ludo.movePawn(pawn);
          _send(MessageType.move, <String, dynamic>{
            'action': 'move',
            'pawn': pawn,
            'player': actor,
          });
        }
      }
      if (!_ludo.isGameOver && _ludo.currentTurn == mySide) {
        _scheduleLudoStep();
      }
    });
  }

  void _handleDomino(ProtocolMessage msg) {
    if (msg.type != MessageType.move) return;
    final action = msg.payload['action'] as String?;
    final playerIdx = (msg.payload['player'] as num?)?.toInt();
    if (playerIdx != null && playerIdx != _domino.currentPlayerIndex) return;

    if (action == 'play') {
      final tileId = msg.payload['tileId'] as String?;
      final onLeft = msg.payload['onLeft'] as bool? ?? false;
      if (tileId != null) _domino.playTile(tileId, onLeft: onLeft);
    } else if (action == 'draw') {
      _domino.drawFromBoneyard();
    } else if (action == 'pass') {
      _domino.passTurn();
    }
    if (!_domino.isGameOver && _domino.currentTurn == mySide) {
      _scheduleDominoAction();
    }
  }

  void _scheduleDominoAction() {
    _actionTimer?.cancel();
    _actionTimer = Timer(const Duration(milliseconds: 460), () {
      if (_disposed || _domino.isGameOver || _domino.currentTurn != mySide) {
        return;
      }
      final actor = _domino.currentPlayerIndex;
      final act = _dominoAi.chooseAction(_domino, hard: hard);
      if (act.type == 'play' && act.tileId != null) {
        final res = _domino.playTile(act.tileId!, onLeft: act.onLeft);
        if (res.valid) {
          _send(MessageType.move, <String, dynamic>{
            'action': 'play',
            'tileId': act.tileId,
            'onLeft': act.onLeft,
            'player': actor,
          });
        }
      } else if (act.type == 'draw') {
        final drawn = _domino.drawFromBoneyard();
        if (drawn != null) {
          _send(MessageType.move, <String, dynamic>{
            'action': 'draw',
            'player': actor,
          });
        }
      } else {
        _domino.passTurn();
        _send(MessageType.move, <String, dynamic>{
          'action': 'pass',
          'player': actor,
        });
      }
      if (!_domino.isGameOver && _domino.currentTurn == mySide) {
        _scheduleDominoAction();
      }
    });
  }

  void _handleDotsAndBoxes(ProtocolMessage msg) {
    if (msg.type != MessageType.move) return;
    if (msg.payload['action'] != 'edge') return;
    final playerIdx = (msg.payload['player'] as num?)?.toInt();
    if (playerIdx != null && playerIdx != _dab.currentPlayerIndex) return;

    final h = msg.payload['h'] as bool? ?? true;
    final r = (msg.payload['r'] as num?)?.toInt();
    final c = (msg.payload['c'] as num?)?.toInt();
    if (r != null && c != null) {
      _dab.claimEdge(isHorizontal: h, row: r, col: c);
    }
    if (!_dab.isGameOver && _dab.currentTurn == mySide) {
      _scheduleDotsAndBoxesMove();
    }
  }

  void _scheduleDotsAndBoxesMove() {
    _actionTimer?.cancel();
    _actionTimer = Timer(const Duration(milliseconds: 360), () {
      if (_disposed || _dab.isGameOver || _dab.currentTurn != mySide) return;
      final actor = _dab.currentPlayerIndex;
      final edge = _dabAi.chooseEdge(_dab, hard: hard);
      if (edge != null) {
        _dab.claimEdge(isHorizontal: edge.isHorizontal, row: edge.row, col: edge.col);
        _send(MessageType.move, <String, dynamic>{
          'action': 'edge',
          'h': edge.isHorizontal,
          'r': edge.row,
          'c': edge.col,
          'player': actor,
        });
        if (!_dab.isGameOver && _dab.currentTurn == mySide) {
          _scheduleDotsAndBoxesMove();
        }
      }
    });
  }

  void _handleMemory(ProtocolMessage msg) {
    if (msg.type != MessageType.move) return;
    if (msg.payload['action'] != 'flip') return;
    final idx = (msg.payload['index'] as num?)?.toInt();
    if (idx == null) return;

    _memoryMismatchTimer?.cancel();
    final res = _memory.flipCard(idx);
    if (!res.valid) return;
    _memoryAi.observeCard(res.cardIndex, res.pairId, hard: hard);

    if (res.mismatchPending) {
      _memoryMismatchTimer = Timer(const Duration(milliseconds: 700), () {
        if (_disposed) return;
        _memory.resolvePendingMismatch();
        if (!_memory.isGameOver && _memory.currentTurn == mySide) {
          _scheduleMemoryFlip();
        }
      });
    } else if (!_memory.isGameOver && _memory.currentTurn == mySide) {
      _scheduleMemoryFlip();
    }
  }

  void _scheduleMemoryFlip() {
    _actionTimer?.cancel();
    _actionTimer = Timer(const Duration(milliseconds: 420), () {
      if (_disposed || _memory.isGameOver) return;
      if (_memory.pendingMismatch) {
        _memory.resolvePendingMismatch();
      }
      if (_memory.currentTurn != mySide) return;

      final actor = _memory.currentPlayerIndex;
      final idx = _memoryAi.chooseCard(_memory, hard: hard);
      if (idx < 0) return;

      final res = _memory.flipCard(idx);
      if (!res.valid) return;
      _memoryAi.observeCard(res.cardIndex, res.pairId, hard: hard);
      _send(MessageType.move, <String, dynamic>{
        'action': 'flip',
        'index': idx,
        'player': actor,
      });

      if (res.mismatchPending) {
        _memoryMismatchTimer?.cancel();
        _memoryMismatchTimer = Timer(const Duration(milliseconds: 700), () {
          if (_disposed) return;
          _memory.resolvePendingMismatch();
        });
      } else if (!_memory.isGameOver && _memory.currentTurn == mySide) {
        _scheduleMemoryFlip();
      }
    });
  }

  void dispose() {
    _disposed = true;
    _actionTimer?.cancel();
    _memoryMismatchTimer?.cancel();
  }
}
