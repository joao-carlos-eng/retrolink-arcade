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
import '../../games/pong/pong_ai.dart';
import '../../games/pong/pong_engine.dart';
import '../../games/tictactoe/tictactoe_ai.dart';
import '../../games/tictactoe/tictactoe_engine.dart';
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
}

enum CpuDifficulty {
  normal,
  hard;

  String get label => this == CpuDifficulty.normal ? 'Normal' : 'Difícil';
}

class MatchConfig {
  final GameId gameId;
  final PlayMode playMode;
  final PlayerSide localSide;
  final int seed;
  final String hostName;
  final String guestName;
  final CpuDifficulty difficulty;

  const MatchConfig({
    required this.gameId,
    required this.playMode,
    required this.localSide,
    required this.seed,
    required this.hostName,
    required this.guestName,
    this.difficulty = CpuDifficulty.hard,
  });

  String nameFor(PlayerSide side) =>
      side == PlayerSide.p1 ? hostName : guestName;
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

  String playerName = 'Jogador 1';
  GameId selectedGame = GameId.battleship;
  CpuDifficulty difficulty = CpuDifficulty.hard;
  bool darkMode = false;
  bool sfxEnabled = true;

  GameTransport? _transport;
  LoopbackTransport? _simulatedRemote;
  StreamSubscription<String>? _simRemoteSub;
  _SimMatchBot? _simBot;

  TransportConnectionState connectionState = TransportConnectionState.idle;
  PlayMode _activeRole = PlayMode.vsCpu;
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
  final _disconnectController = StreamController<void>.broadcast();

  StreamSubscription<TransportConnectionState>? _stateSub;
  StreamSubscription<List<DiscoveredPeer>>? _peersSub;
  StreamSubscription<String>? _incomingSub;
  StreamSubscription<String>? _logSub;
  StreamSubscription<String>? _errorSub;

  Timer? _pingTimer;
  DateTime? _lastRxTime;
  int _seq = 0;

  Stream<ProtocolMessage> get messageStream => _messageController.stream;
  Stream<MatchConfig> get matchStartStream => _matchStartController.stream;
  Stream<bool> get rematchStream => _rematchController.stream;
  Stream<void> get disconnectStream => _disconnectController.stream;

  TransportKind? get activeTransportKind => _transport?.kind;
  bool get isConnected => connectionState == TransportConnectionState.connected;
  bool get isSimulatedPeer => _simulatedRemote != null;

  PlayerSide get localSide =>
      _activeRole == PlayMode.multiplayerClient ? PlayerSide.p2 : PlayerSide.p1;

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
    playerName = trimmed.length > 16 ? trimmed.substring(0, 16) : trimmed;
    notifyListeners();
  }

  void setSelectedGame(GameId game, {bool broadcast = true}) {
    selectedGame = game;
    if (broadcast && isConnected && localSide == PlayerSide.p1) {
      sendMessage(
        MessageType.gameSelect,
        payload: <String, dynamic>{'gameId': game.name},
      );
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
    lastTransportError = null;
    connectionState = transport.currentState;
    discoveredPeers = const <DiscoveredPeer>[];
    remotePlayerName = null;
    localReady = false;
    remoteReady = false;
    pingMs = null;

    _stateSub = transport.connectionStateStream.listen(_handleTransportState);
    _peersSub = transport.discoveredPeersStream.listen((peers) {
      discoveredPeers = peers;
      notifyListeners();
    });
    _incomingSub = transport.incomingMessages.listen(_handleRawIncoming);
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
      throw FormatException('IP ou código inválido. Ex: 192.168.43.1 ou RL-C0A8-2B01');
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
    Duration latency = const Duration(milliseconds: 24),
  }) async {
    final pair = LoopbackTransport.createPair(latency: latency);
    await attachTransport(pair.host, role: PlayMode.multiplayerHost);
    _simulatedRemote = pair.client;
    _addLog('Iniciando par P2P simulado (latência ${latency.inMilliseconds}ms)...');

    _simRemoteSub = pair.client.incomingMessages.listen((raw) {
      final msg = ProtocolMessage.tryDecode(raw);
      if (msg == null) return;
      _handleSimulatedRemoteMessage(pair.client, msg);
    });

    await pair.host.startHosting(
      playerName: playerName,
      gameTitle: selectedGame.title,
    );
    await Future<void>.delayed(const Duration(milliseconds: 120));
    pair.client.connectImmediate();
  }

  void _handleSimulatedRemoteMessage(
    LoopbackTransport remote,
    ProtocolMessage msg,
  ) {
    switch (msg.type) {
      case MessageType.hello:
        final ack = ProtocolMessage.create(
          type: MessageType.helloAck,
          seq: msg.seq,
          payload: <String, dynamic>{
            'name': 'Robô Amigo',
            'gameId': selectedGame.name,
          },
        );
        remote.send(ack.encode());
        Future<void>.delayed(const Duration(milliseconds: 180), () {
          if (_simulatedRemote == remote) {
            remote.send(ProtocolMessage.create(
              type: MessageType.ready,
              seq: 1,
              payload: <String, dynamic>{'ready': true},
            ).encode());
          }
        });
      case MessageType.ping:
        remote.send(ProtocolMessage.create(
          type: MessageType.pongRtt,
          seq: msg.seq,
          payload: msg.payload,
        ).encode());
      case MessageType.startMatch:
        final game = GameId.fromWire(msg.payload['gameId'] as String?) ?? selectedGame;
        final seed = (msg.payload['seed'] as num?)?.toInt() ?? 1;
        _simBot?.dispose();
        _simBot = _SimMatchBot(
          remote: remote,
          gameId: game,
          seed: seed,
          hard: difficulty == CpuDifficulty.hard,
        )..start();
      case MessageType.move:
      case MessageType.pongFrame:
        _simBot?.handleMessage(msg);
      case MessageType.chatEmote:
        Future<void>.delayed(const Duration(milliseconds: 250), () {
          if (_simulatedRemote == remote) {
            remote.send(ProtocolMessage.create(
              type: MessageType.chatEmote,
              seq: 99,
              payload: <String, dynamic>{'emote': 'Boa jogada!', 'sender': 'Robô Amigo'},
            ).encode());
          }
        });
      case MessageType.rematch:
        Future<void>.delayed(const Duration(milliseconds: 200), () {
          if (_simulatedRemote == remote) {
            _simBot?.reset();
            remote.send(ProtocolMessage.create(
              type: MessageType.rematch,
              seq: 100,
              payload: <String, dynamic>{'accepted': true},
            ).encode());
          }
        });
      default:
        break;
    }
  }

  void _handleTransportState(TransportConnectionState next) {
    connectionState = next;
    if (next == TransportConnectionState.connected) {
      _lastRxTime = DateTime.now();
      RetroSfx.play(RetroSound.connect);
      _sendHello();
      _startPingLoop();
    } else if (next == TransportConnectionState.disconnected ||
        next == TransportConnectionState.error) {
      _stopPingLoop();
      pingMs = null;
      remoteReady = false;
      localReady = false;
      _disconnectController.add(null);
    }
    notifyListeners();
  }

  void _sendHello() {
    sendMessage(
      MessageType.hello,
      payload: <String, dynamic>{
        'name': playerName,
        'gameId': selectedGame.name,
        'side': localSide.name,
      },
    );
  }

  void _startPingLoop() {
    _stopPingLoop();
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

  void _handleRawIncoming(String raw) {
    final msg = ProtocolMessage.tryDecode(raw);
    if (msg == null) return;
    _lastRxTime = DateTime.now();

    switch (msg.type) {
      case MessageType.hello:
        remotePlayerName = (msg.payload['name'] as String?) ?? 'Jogador 2';
        _addLog('Handshake recebido de $remotePlayerName.');
        sendMessage(
          MessageType.helloAck,
          payload: <String, dynamic>{
            'name': playerName,
            'gameId': selectedGame.name,
          },
        );
        notifyListeners();
      case MessageType.helloAck:
        remotePlayerName = (msg.payload['name'] as String?) ?? 'Jogador';
        final remoteGame = GameId.fromWire(msg.payload['gameId'] as String?);
        if (localSide == PlayerSide.p2 && remoteGame != null) {
          selectedGame = remoteGame;
        }
        _addLog('Conectado com $remotePlayerName.');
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
        final game = GameId.fromWire(msg.payload['gameId'] as String?) ?? selectedGame;
        final seed = (msg.payload['seed'] as num?)?.toInt() ?? 1;
        final hostName = (msg.payload['hostName'] as String?) ?? (remotePlayerName ?? 'P1');
        final guestName = (msg.payload['guestName'] as String?) ?? playerName;
        selectedGame = game;
        final config = MatchConfig(
          gameId: game,
          playMode: _activeRole,
          localSide: localSide,
          seed: seed,
          hostName: hostName,
          guestName: guestName,
          difficulty: difficulty,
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
        final sender = (msg.payload['sender'] as String?) ?? (remotePlayerName ?? 'Rival');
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
      case MessageType.leave:
        _addLog('${remotePlayerName ?? "Oponente"} saiu da sala.');
        closeTransport();
      case MessageType.move:
      case MessageType.stateSync:
      case MessageType.pongInput:
      case MessageType.pongFrame:
        _messageController.add(msg);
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
    sendMessage(
      MessageType.ready,
      payload: <String, dynamic>{'ready': localReady},
    );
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

  MatchConfig buildLocalMatchConfig(GameId game, PlayMode mode) {
    return MatchConfig(
      gameId: game,
      playMode: mode,
      localSide: PlayerSide.p1,
      seed: DateTime.now().millisecondsSinceEpoch & 0x7fffffff,
      hostName: playerName,
      guestName: mode == PlayMode.vsCpu ? 'Robô (${difficulty.label})' : 'Jogador 2',
      difficulty: difficulty,
    );
  }

  Future<MatchConfig> startMultiplayerMatch() async {
    final seed = DateTime.now().millisecondsSinceEpoch & 0x7fffffff;
    final hostName = localSide == PlayerSide.p1 ? playerName : (remotePlayerName ?? 'P1');
    final guestName = localSide == PlayerSide.p2 ? playerName : (remotePlayerName ?? 'P2');
    final config = MatchConfig(
      gameId: selectedGame,
      playMode: _activeRole,
      localSide: localSide,
      seed: seed,
      hostName: hostName,
      guestName: guestName,
      difficulty: difficulty,
    );
    await sendMessage(
      MessageType.startMatch,
      payload: <String, dynamic>{
        'gameId': selectedGame.name,
        'seed': seed,
        'hostName': hostName,
        'guestName': guestName,
      },
    );
    pendingMatch = config;
    _matchStartController.add(config);
    notifyListeners();
    return config;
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
    await _incomingSub?.cancel();
    await _logSub?.cancel();
    await _errorSub?.cancel();
    await _simRemoteSub?.cancel();
    _stateSub = null;
    _peersSub = null;
    _incomingSub = null;
    _logSub = null;
    _errorSub = null;
    _simRemoteSub = null;

    _simBot?.dispose();
    _simBot = null;

    await _simulatedRemote?.dispose();
    _simulatedRemote = null;

    await _transport?.dispose();
    _transport = null;

    connectionState = TransportConnectionState.idle;
    discoveredPeers = const <DiscoveredPeer>[];
    remotePlayerName = null;
    localReady = false;
    remoteReady = false;
    pingMs = null;
    if (notify) notifyListeners();
  }

  @override
  void dispose() {
    closeTransport(notify: false);
    _messageController.close();
    _matchStartController.close();
    _rematchController.close();
    _disconnectController.close();
    super.dispose();
  }
}

class _SimMatchBot {
  final LoopbackTransport remote;
  final GameId gameId;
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

  Timer? _actionTimer;
  int _seq = 1000;
  bool _disposed = false;

  _SimMatchBot({
    required this.remote,
    required this.gameId,
    required int seed,
    required this.hard,
  }) : _rng = math.Random(seed ^ 0x5A5A) {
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
    }
  }

  void reset() {
    _actionTimer?.cancel();
    if (gameId == GameId.battleship) {
      _bsBoard = BattleshipBoard()..autoPlaceFleet(_rng);
      _bsRadar.reset();
      start();
    } else if (gameId == GameId.checkers) {
      _checkers.reset();
    } else if (gameId == GameId.tictactoe) {
      _ttt.resetRound(alternateStarter: true);
      if (_ttt.currentTurn == PlayerSide.p2) {
        _scheduleTicTacToeMove();
      }
    } else if (gameId == GameId.connect4) {
      _c4.resetRound(alternateStarter: true);
      if (_c4.currentTurn == PlayerSide.p2) {
        _scheduleConnect4Move();
      }
    } else if (gameId == GameId.pong) {
      _pongMirror.resetMatch();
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
    if (!_checkers.isGameOver && _checkers.currentTurn == PlayerSide.p2) {
      _scheduleCheckersMove();
    }
  }

  void _scheduleCheckersMove() {
    _actionTimer?.cancel();
    _actionTimer = Timer(const Duration(milliseconds: 420), () {
      if (_disposed || _checkers.isGameOver || _checkers.currentTurn != PlayerSide.p2) {
        return;
      }
      final move = _checkersAi.chooseMove(_checkers, hard: hard);
      if (move == null) return;
      final outcome = _checkers.applyMove(move.fromR, move.fromC, move.toR, move.toC);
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
    if (!_ttt.isGameOver && _ttt.currentTurn == PlayerSide.p2) {
      _scheduleTicTacToeMove();
    }
  }

  void _scheduleTicTacToeMove() {
    _actionTimer?.cancel();
    _actionTimer = Timer(const Duration(milliseconds: 360), () {
      if (_disposed || _ttt.isGameOver || _ttt.currentTurn != PlayerSide.p2) return;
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
    if (!_c4.isGameOver && _c4.currentTurn == PlayerSide.p2) {
      _scheduleConnect4Move();
    }
  }

  void _scheduleConnect4Move() {
    _actionTimer?.cancel();
    _actionTimer = Timer(const Duration(milliseconds: 380), () {
      if (_disposed || _c4.isGameOver || _c4.currentTurn != PlayerSide.p2) return;
      final col = _c4Ai.chooseColumn(_c4, hard: hard);
      if (col >= 0 && _c4.drop(col) != null) {
        _send(MessageType.move, <String, dynamic>{
          'action': 'move',
          'col': col,
        });
      }
    });
  }

  void dispose() {
    _disposed = true;
    _actionTimer?.cancel();
  }
}
