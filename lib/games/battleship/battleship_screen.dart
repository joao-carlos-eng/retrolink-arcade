import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/audio/chiptune_synth.dart';
import '../../core/audio/retro_sfx.dart';
import '../../core/session/session_controller.dart';
import '../../core/theme/arcade_theme.dart';
import '../../core/transport/protocol.dart';
import '../../core/widgets/arcade_widgets.dart';
import 'battleship_ai.dart';
import 'battleship_engine.dart';

enum _BsPhase {
  placingP1,
  placingP2,
  waitingRemoteReady,
  playing,
  gameOver,
}

class BattleshipScreen extends StatefulWidget {
  final SessionController session;
  final MatchConfig config;

  const BattleshipScreen({
    super.key,
    required this.session,
    required this.config,
  });

  @override
  State<BattleshipScreen> createState() => _BattleshipScreenState();
}

class _BattleshipScreenState extends State<BattleshipScreen> {
  late final math.Random _rng;
  late final BattleshipAi _ai;
  final BattleshipMatchState _match = BattleshipMatchState();

  _BsPhase _phase = _BsPhase.placingP1;
  bool _horizontal = true;
  int _selectedShipIdx = 0;
  bool _showMyFleetOnMobile = false;
  bool _passCurtain = false;
  String _passMessage = '';
  bool _remoteFleetReady = false;
  bool _awaitingShotResult = false;
  String? _statusNotice;
  bool _localRematch = false;
  bool _remoteRematch = false;
  int _p1SeriesScore = 0;
  int _p2SeriesScore = 0;

  StreamSubscription<ProtocolMessage>? _msgSub;
  StreamSubscription<bool>? _rematchSub;
  Timer? _aiTimer;

  BattleshipBoard get _activePlacementBoard {
    if (widget.config.playMode == PlayMode.local2P &&
        _phase == _BsPhase.placingP2) {
      return _match.p2Board;
    }
    if (widget.config.localSide == PlayerSide.p2 &&
        widget.config.playMode.isMultiplayer) {
      return _match.p2Board;
    }
    return _match.p1Board;
  }

  BattleshipBoard get _localOwnBoard {
    if (widget.config.playMode == PlayMode.local2P) {
      return _match.currentTurn == PlayerSide.p1
          ? _match.p1Board
          : _match.p2Board;
    }
    if (widget.config.playMode.isMultiplayer &&
        widget.config.localSide == PlayerSide.p2) {
      return _match.p2Board;
    }
    return _match.p1Board;
  }

  BattleshipRadar get _localOwnRadar {
    if (widget.config.playMode == PlayMode.local2P) {
      return _match.currentTurn == PlayerSide.p1
          ? _match.p1Radar
          : _match.p2Radar;
    }
    if (widget.config.playMode.isMultiplayer &&
        widget.config.localSide == PlayerSide.p2) {
      return _match.p2Radar;
    }
    return _match.p1Radar;
  }

  @override
  void initState() {
    super.initState();
    _rng = math.Random(widget.config.seed);
    _ai = BattleshipAi(_rng);
    _initRound();
    if (widget.config.playMode.isMultiplayer) {
      _msgSub = widget.session.messageStream.listen(_handleNetworkMessage);
      _rematchSub = widget.session.rematchStream.listen((_) {
        if (!mounted) return;
        setState(() => _remoteRematch = true);
        if (_localRematch) {
          _initRound();
        }
      });
    }
  }

  @override
  void dispose() {
    _msgSub?.cancel();
    _rematchSub?.cancel();
    _aiTimer?.cancel();
    super.dispose();
  }

  void _initRound() {
    _aiTimer?.cancel();
    _match.reset(
      autoPlaceP2: widget.config.playMode == PlayMode.vsCpu,
      rng: _rng,
    );
    _phase = _BsPhase.placingP1;
    _selectedShipIdx = 0;
    _horizontal = true;
    _showMyFleetOnMobile = false;
    _passCurtain = false;
    _remoteFleetReady = false;
    _awaitingShotResult = false;
    _localRematch = false;
    _remoteRematch = false;
    _statusNotice = 'Posicione seus 5 navios no radar.';
    if (mounted) setState(() {});
  }

  void _handleNetworkMessage(ProtocolMessage msg) {
    if (!mounted || msg.type != MessageType.move) return;
    final action = msg.payload['action'] as String?;

    if (action == 'fleet_ready') {
      setState(() {
        _remoteFleetReady = true;
        if (_phase == _BsPhase.waitingRemoteReady) {
          _phase = _BsPhase.playing;
          _match.currentTurn = PlayerSide.p1;
          _statusNotice = widget.config.localSide == PlayerSide.p1
              ? 'Batalha iniciada! Sua vez de atirar.'
              : 'Batalha iniciada! Aguardando disparo de P1.';
          RetroSfx.play(RetroSound.connect);
        }
      });
    } else if (action == 'fire') {
      final r = (msg.payload['r'] as num).toInt();
      final c = (msg.payload['c'] as num).toInt();
      final outcome = _localOwnBoard.receiveShot(r, c);
      final sunkCells = outcome.sunkShip?.cells.map((e) => e.toJson()).toList();

      widget.session.sendMessage(
        MessageType.move,
        payload: <String, dynamic>{
          'action': 'fire_result',
          'r': r,
          'c': c,
          'hit': outcome.isHit,
          'sunkCells': sunkCells,
          'sunkName': outcome.sunkShip?.spec.name,
          'remaining': _localOwnBoard.remainingShipsCount,
          'allSunk': outcome.allSunk,
        },
      );

      setState(() {
        if (outcome.sunkShip != null) {
          RetroSfx.play(RetroSound.sunk);
          _statusNotice = 'Seu ${outcome.sunkShip!.spec.name} foi afundado!';
        } else if (outcome.isHit) {
          RetroSfx.play(RetroSound.hit);
          _statusNotice = 'Inimigo acertou seu navio em ${_coordLabel(r, c)}!';
        } else {
          RetroSfx.play(RetroSound.splash);
          _match.currentTurn = widget.config.localSide;
          _statusNotice = 'Inimigo errou em ${_coordLabel(r, c)}. Sua vez!';
        }

        if (outcome.allSunk) {
          _match.winner = widget.config.localSide.opponent;
          _phase = _BsPhase.gameOver;
          _recordSeriesWin(_match.winner!);
          RetroSfx.play(RetroSound.lose);
        }
      });
    } else if (action == 'fire_result') {
      final r = (msg.payload['r'] as num).toInt();
      final c = (msg.payload['c'] as num).toInt();
      final isHit = msg.payload['hit'] as bool? ?? false;
      final rawSunk = msg.payload['sunkCells'] as List<dynamic>?;
      final sunkCells = rawSunk
          ?.whereType<Map>()
          .map((m) => GridCoord.fromJson(Map<String, dynamic>.from(m)))
          .toList();
      final sunkName = msg.payload['sunkName'] as String?;
      final remaining = (msg.payload['remaining'] as num?)?.toInt();
      final allSunk = msg.payload['allSunk'] as bool? ?? false;

      _localOwnRadar.recordResult(
        r: r,
        c: c,
        isHit: isHit,
        sunkCells: sunkCells,
        sunkShipName: sunkName,
        remainingShips: remaining,
      );

      setState(() {
        _awaitingShotResult = false;
        if (sunkName != null) {
          RetroSfx.play(RetroSound.sunk);
          _statusNotice = 'AFUNDOU $sunkName! Continue atirando!';
        } else if (isHit) {
          RetroSfx.play(RetroSound.hit);
          _statusNotice = 'ACERTO em ${_coordLabel(r, c)}! Atire novamente!';
        } else {
          RetroSfx.play(RetroSound.splash);
          _match.currentTurn = widget.config.localSide.opponent;
          _statusNotice = 'ÁGUA em ${_coordLabel(r, c)}. Vez do rival.';
        }

        if (allSunk) {
          _match.winner = widget.config.localSide;
          _phase = _BsPhase.gameOver;
          _recordSeriesWin(_match.winner!);
          RetroSfx.play(RetroSound.win);
        }
      });
    }
  }

  void _recordSeriesWin(PlayerSide w) {
    if (w == PlayerSide.p1) {
      _p1SeriesScore++;
    } else {
      _p2SeriesScore++;
    }
  }

  String _coordLabel(int r, int c) {
    final letter = String.fromCharCode(65 + c);
    return '$letter${r + 1}';
  }

  void _onPlacementCellTap(int r, int c) {
    if (_phase != _BsPhase.placingP1 && _phase != _BsPhase.placingP2) return;
    final board = _activePlacementBoard;
    final spec = kBattleshipFleet[_selectedShipIdx];
    if (board.placeShip(spec, r, c, _horizontal)) {
      RetroSfx.play(RetroSound.move);
      // Advance to next unplaced ship automatically
      for (var i = 0; i < kBattleshipFleet.length; i++) {
        final idx = (_selectedShipIdx + 1 + i) % kBattleshipFleet.length;
        if (board.shipById(kBattleshipFleet[idx].id) == null) {
          _selectedShipIdx = idx;
          break;
        }
      }
      setState(() => _statusNotice = '${spec.name} posicionado em ${_coordLabel(r, c)}.');
    } else {
      setState(() => _statusNotice = 'Posição inválida para ${spec.name} (${spec.length} casas).');
    }
  }

  void _autoPlace() {
    RetroSfx.play(RetroSound.tap);
    setState(() {
      _activePlacementBoard.autoPlaceFleet(_rng);
      _statusNotice = 'Frota distribuída automaticamente!';
    });
  }

  void _clearPlacement() {
    RetroSfx.play(RetroSound.tap);
    setState(() {
      _activePlacementBoard.clear();
      _selectedShipIdx = 0;
      _statusNotice = 'Tabuleiro limpo. Posicione seus navios.';
    });
  }

  void _confirmFleet() {
    if (!_activePlacementBoard.allShipsPlaced) return;
    RetroSfx.play(RetroSound.connect);

    if (widget.config.playMode == PlayMode.vsCpu) {
      setState(() {
        _phase = _BsPhase.playing;
        _match.currentTurn = PlayerSide.p1;
        _statusNotice = 'Batalha iniciada! Ataque o radar inimigo.';
      });
    } else if (widget.config.playMode == PlayMode.local2P) {
      if (_phase == _BsPhase.placingP1) {
        setState(() {
          _phase = _BsPhase.placingP2;
          _selectedShipIdx = 0;
          _passCurtain = true;
          _passMessage = 'PASSE O APARELHO PARA JOGADOR 2\nPOSICIONAR A FROTA';
        });
      } else {
        setState(() {
          _phase = _BsPhase.playing;
          _match.currentTurn = PlayerSide.p1;
          _passCurtain = true;
          _passMessage = 'PASSE O APARELHO PARA JOGADOR 1\nINICIAR O ATAQUE';
          _statusNotice = 'Turno de P1! Selecione uma coordenada.';
        });
      }
    } else {
      widget.session.sendMessage(
        MessageType.move,
        payload: const <String, dynamic>{'action': 'fleet_ready'},
      );
      setState(() {
        if (_remoteFleetReady) {
          _phase = _BsPhase.playing;
          _match.currentTurn = PlayerSide.p1;
          _statusNotice = widget.config.localSide == PlayerSide.p1
              ? 'Ambos prontos! Sua vez de atirar.'
              : 'Ambos prontos! P1 atira primeiro.';
        } else {
          _phase = _BsPhase.waitingRemoteReady;
          _statusNotice = 'Frota pronta! Aguardando oponente posicionar...';
        }
      });
    }
  }

  void _onRadarTap(int r, int c) {
    if (_phase != _BsPhase.playing || _passCurtain) return;
    final radar = _localOwnRadar;
    if (radar.stateAt(r, c) != RadarCellState.unknown) return;

    if (widget.config.playMode == PlayMode.vsCpu) {
      if (_match.currentTurn != PlayerSide.p1) return;
      final outcome = _match.fire(shooter: PlayerSide.p1, row: r, col: c);
      _playShotSfx(outcome);
      setState(() {
        if (outcome.sunkShip != null) {
          _statusNotice = 'AFUNDOU ${outcome.sunkShip!.spec.name}! Atire de novo!';
        } else if (outcome.isHit) {
          _statusNotice = 'ACERTOU em ${_coordLabel(r, c)}! Atire de novo!';
        } else {
          _statusNotice = 'ÁGUA em ${_coordLabel(r, c)}. CPU mirando...';
        }
        if (_match.winner != null) {
          _phase = _BsPhase.gameOver;
          _recordSeriesWin(_match.winner!);
          RetroSfx.play(RetroSound.win);
        }
      });
      if (_match.winner == null && _match.currentTurn == PlayerSide.p2) {
        _scheduleCpuTurn();
      }
    } else if (widget.config.playMode == PlayMode.local2P) {
      final shooter = _match.currentTurn;
      final outcome = _match.fire(shooter: shooter, row: r, col: c);
      _playShotSfx(outcome);
      setState(() {
        if (_match.winner != null) {
          _phase = _BsPhase.gameOver;
          _recordSeriesWin(_match.winner!);
          RetroSfx.play(RetroSound.win);
        } else if (outcome.isHit) {
          _statusNotice = outcome.sunkShip != null
              ? 'AFUNDOU ${outcome.sunkShip!.spec.name}! Jogue novamente!'
              : 'ACERTOU! Jogue novamente!';
        } else {
          final next = _match.currentTurn;
          _passCurtain = true;
          _passMessage =
              'ÁGUA EM ${_coordLabel(r, c)}!\nPASSE PARA ${next == PlayerSide.p1 ? "JOGADOR 1" : "JOGADOR 2"}';
          _statusNotice = 'Vez de ${next.shortLabel}!';
        }
      });
    } else {
      if (_match.currentTurn != widget.config.localSide || _awaitingShotResult) {
        return;
      }
      setState(() {
        _awaitingShotResult = true;
        _statusNotice = 'Disparo enviado para ${_coordLabel(r, c)}...';
      });
      widget.session.sendMessage(
        MessageType.move,
        payload: <String, dynamic>{'action': 'fire', 'r': r, 'c': c},
      );
    }
  }

  void _playShotSfx(ShotOutcome outcome) {
    if (outcome.sunkShip != null) {
      RetroSfx.play(RetroSound.sunk);
    } else if (outcome.isHit) {
      RetroSfx.play(RetroSound.hit);
    } else {
      RetroSfx.play(RetroSound.splash);
    }
  }

  void _scheduleCpuTurn() {
    _aiTimer?.cancel();
    _aiTimer = Timer(const Duration(milliseconds: 520), () {
      if (!mounted || _phase != _BsPhase.playing) return;
      if (_match.currentTurn != PlayerSide.p2) return;

      final target = _ai.chooseTarget(
        _match.p2Radar,
        hard: widget.config.difficulty == CpuDifficulty.hard,
      );
      final outcome = _match.fire(
        shooter: PlayerSide.p2,
        row: target.r,
        col: target.c,
      );
      _playShotSfx(outcome);

      setState(() {
        if (_match.winner != null) {
          _phase = _BsPhase.gameOver;
          _recordSeriesWin(_match.winner!);
          RetroSfx.play(RetroSound.lose);
          _statusNotice = 'Sua frota foi destruída pela CPU!';
        } else if (outcome.sunkShip != null) {
          _statusNotice =
              'CPU afundou seu ${outcome.sunkShip!.spec.name}!';
        } else if (outcome.isHit) {
          _statusNotice = 'CPU acertou em ${_coordLabel(target.r, target.c)}!';
        } else {
          _statusNotice = 'CPU errou em ${_coordLabel(target.r, target.c)}. Sua vez!';
        }
      });

      if (_match.winner == null && _match.currentTurn == PlayerSide.p2) {
        _scheduleCpuTurn();
      }
    });
  }

  void _handleRematch() {
    if (widget.config.playMode.isMultiplayer) {
      setState(() => _localRematch = true);
      widget.session.requestRematch();
      if (_remoteRematch) {
        _initRound();
      }
    } else {
      _initRound();
    }
  }

  GameResultSummary? _buildResult() {
    if (_phase != _BsPhase.gameOver || _match.winner == null) return null;
    final winner = _match.winner!;
    final isLocalWin = widget.config.playMode == PlayMode.local2P
        ? true
        : winner == widget.config.localSide;
    final name = widget.config.nameFor(winner);
    return GameResultSummary(
      title: widget.config.playMode == PlayMode.local2P
          ? '$name VENCEU!'
          : (isLocalWin ? 'VITÓRIA NAVAL!' : 'FROTA AFUNDADA'),
      subtitle: 'Todos os 5 navios adversários foram destruídos.',
      accentColor: winner == PlayerSide.p1 ? ArcadeColors.cyan : ArcadeColors.magenta,
      isWin: isLocalWin,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isPlacing = _phase == _BsPhase.placingP1 ||
        _phase == _BsPhase.placingP2 ||
        _phase == _BsPhase.waitingRemoteReady;

    final turnColor = _match.currentTurn == PlayerSide.p1
        ? ArcadeColors.cyan
        : ArcadeColors.magenta;
    final turnLabel = isPlacing
        ? 'FROTA'
        : 'VEZ DE ${_match.currentTurn.shortLabel}';

    return GameScaffold(
      session: widget.session,
      config: widget.config,
      turnLabel: turnLabel,
      turnColor: turnColor,
      statusSubtext: _statusNotice,
      p1Score: _p1SeriesScore,
      p2Score: _p2SeriesScore,
      result: _buildResult(),
      waitingRematch: _localRematch && !_remoteRematch,
      onRematch: _handleRematch,
      child: Stack(
        children: [
          isPlacing ? _buildPlacementView() : _buildBattleView(),
          if (_passCurtain)
            Positioned.fill(
              child: GestureDetector(
                onTap: () {
                  RetroSfx.play(RetroSound.tap);
                  setState(() => _passCurtain = false);
                },
                child: Container(
                  color: ArcadeColors.bgVoid.withValues(alpha: 0.96),
                  padding: const EdgeInsets.all(24),
                  child: Center(
                    child: ArcadePanel(
                      borderColor: ArcadeColors.amber,
                      glow: true,
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.phonelink_lock,
                              size: 52, color: ArcadeColors.amber),
                          const SizedBox(height: 16),
                          NeonText(
                            _passMessage,
                            glowColor: ArcadeColors.amber,
                            textAlign: TextAlign.center,
                            style: ArcadeTheme.pixelTitle(
                                fontSize: 13, color: ArcadeColors.amber),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            'TOQUE PARA CONTINUAR',
                            style: ArcadeTheme.pixelLabel(
                                fontSize: 12, color: ArcadeColors.cyan),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildPlacementView() {
    final board = _activePlacementBoard;
    final waiting = _phase == _BsPhase.waitingRemoteReady;

    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          padding: const EdgeInsets.all(10),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Ship selector chips
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    alignment: WrapAlignment.center,
                    children: List<Widget>.generate(kBattleshipFleet.length, (i) {
                      final spec = kBattleshipFleet[i];
                      final placed = board.shipById(spec.id) != null;
                      final selected = _selectedShipIdx == i;
                      return InkWell(
                        onTap: waiting
                            ? null
                            : () {
                                RetroSfx.play(RetroSound.tap);
                                setState(() => _selectedShipIdx = i);
                              },
                        borderRadius: BorderRadius.circular(6),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 6),
                          decoration: BoxDecoration(
                            color: selected
                                ? ArcadeColors.cyan.withValues(alpha: 0.2)
                                : ArcadeColors.bgCard,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: selected
                                  ? ArcadeColors.cyan
                                  : (placed
                                      ? ArcadeColors.green
                                      : ArcadeColors.borderSubtle),
                              width: selected ? 1.8 : 1.1,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                placed
                                    ? Icons.check_circle
                                    : Icons.directions_boat,
                                size: 13,
                                color: placed
                                    ? ArcadeColors.green
                                    : ArcadeColors.textMuted,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                '${spec.name} (${spec.length})',
                                style: ArcadeTheme.pixelLabel(
                                  fontSize: 10,
                                  color: selected
                                      ? ArcadeColors.cyan
                                      : ArcadeColors.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: math.min(constraints.maxWidth - 20, 360),
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: _BattleshipGrid(
                        board: board,
                        showShips: true,
                        onTapCell: waiting ? null : _onPlacementCellTap,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    children: [
                      ArcadeButton(
                        label: _horizontal ? 'EIXO: HORIZ' : 'EIXO: VERT',
                        icon: Icons.rotate_right,
                        color: ArcadeColors.amber,
                        compact: true,
                        onPressed: waiting
                            ? null
                            : () => setState(() => _horizontal = !_horizontal),
                      ),
                      ArcadeButton(
                        label: 'AUTO',
                        icon: Icons.shuffle,
                        color: ArcadeColors.cyan,
                        compact: true,
                        onPressed: waiting ? null : _autoPlace,
                      ),
                      ArcadeButton(
                        label: 'LIMPAR',
                        icon: Icons.delete_outline,
                        color: ArcadeColors.magenta,
                        compact: true,
                        onPressed: waiting ? null : _clearPlacement,
                      ),
                      ArcadeButton(
                        label: waiting ? 'AGUARDANDO...' : 'PRONTO!',
                        icon: Icons.rocket_launch,
                        color: ArcadeColors.green,
                        filled: board.allShipsPlaced && !waiting,
                        compact: true,
                        onPressed:
                            (board.allShipsPlaced && !waiting) ? _confirmFleet : null,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildBattleView() {
    final myBoard = _localOwnBoard;
    final myRadar = _localOwnRadar;

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 680;

        final enemyPanel = Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'RADAR INIMIGO',
                  style: ArcadeTheme.pixelLabel(
                      fontSize: 11, color: ArcadeColors.cyan),
                ),
                StatusBadge(
                  text: 'NAVIOS: ${myRadar.remainingEnemyShips}/5',
                  color: ArcadeColors.magenta,
                ),
              ],
            ),
            const SizedBox(height: 6),
            AspectRatio(
              aspectRatio: 1,
              child: _BattleshipGrid(
                radar: myRadar,
                showShips: false,
                onTapCell: _onRadarTap,
              ),
            ),
          ],
        );

        final ownPanel = Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'MINHA FROTA',
                  style: ArcadeTheme.pixelLabel(
                      fontSize: 11, color: ArcadeColors.green),
                ),
                StatusBadge(
                  text: 'INTACTOS: ${myBoard.remainingShipsCount}/5',
                  color: ArcadeColors.green,
                ),
              ],
            ),
            const SizedBox(height: 6),
            AspectRatio(
              aspectRatio: 1,
              child: _BattleshipGrid(
                board: myBoard,
                showShips: true,
              ),
            ),
          ],
        );

        if (wide) {
          return Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(child: Center(child: SizedBox(width: 340, child: enemyPanel))),
                const SizedBox(width: 14),
                Expanded(child: Center(child: SizedBox(width: 340, child: ownPanel))),
              ],
            ),
          );
        }

        final gridSide = math.min(
          constraints.maxWidth - 24,
          math.max(220.0, constraints.maxHeight - 108),
        );

        return SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: ArcadeButton(
                      label: 'RADAR (${myRadar.remainingEnemyShips})',
                      color: ArcadeColors.cyan,
                      filled: !_showMyFleetOnMobile,
                      compact: true,
                      onPressed: () => setState(() => _showMyFleetOnMobile = false),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ArcadeButton(
                      label: 'MINHA FROTA (${myBoard.remainingShipsCount})',
                      color: ArcadeColors.green,
                      filled: _showMyFleetOnMobile,
                      compact: true,
                      onPressed: () => setState(() => _showMyFleetOnMobile = true),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Center(
                child: SizedBox(
                  width: gridSide,
                  child: _showMyFleetOnMobile ? ownPanel : enemyPanel,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _BattleshipGrid extends StatelessWidget {
  final BattleshipBoard? board;
  final BattleshipRadar? radar;
  final bool showShips;
  final void Function(int r, int c)? onTapCell;

  const _BattleshipGrid({
    this.board,
    this.radar,
    required this.showShips,
    this.onTapCell,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: ArcadeColors.bgPanel,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: ArcadeColors.cyan.withValues(alpha: 0.7), width: 1.5),
      ),
      child: Column(
        children: List<Widget>.generate(BattleshipBoard.size, (r) {
          return Expanded(
            child: Row(
              children: List<Widget>.generate(BattleshipBoard.size, (c) {
                final coord = GridCoord(r, c);
                Color bg = const Color(0xFF0A1429);
                Color border = const Color(0xFF1A2D54);
                Widget? icon;

                if (radar != null) {
                  switch (radar!.stateAt(r, c)) {
                    case RadarCellState.unknown:
                      break;
                    case RadarCellState.miss:
                      bg = const Color(0xFF10203C);
                      icon = Container(
                        width: 6,
                        height: 6,
                        decoration: const BoxDecoration(
                          color: ArcadeColors.textMuted,
                          shape: BoxShape.circle,
                        ),
                      );
                    case RadarCellState.hit:
                      bg = ArcadeColors.amber.withValues(alpha: 0.25);
                      border = ArcadeColors.amber;
                      icon = const Icon(Icons.close,
                          size: 16, color: ArcadeColors.amber);
                    case RadarCellState.sunk:
                      bg = ArcadeColors.red.withValues(alpha: 0.35);
                      border = ArcadeColors.red;
                      icon = const Icon(Icons.local_fire_department,
                          size: 16, color: ArcadeColors.red);
                  }
                } else if (board != null) {
                  final ship = board!.shipAt(r, c);
                  final shot = board!.shotsReceived.contains(coord);
                  if (showShips && ship != null) {
                    bg = ship.isSunk
                        ? ArcadeColors.red.withValues(alpha: 0.35)
                        : ArcadeColors.cyan.withValues(alpha: 0.26);
                    border = ship.isSunk ? ArcadeColors.red : ArcadeColors.cyan;
                  }
                  if (shot) {
                    if (ship != null) {
                      icon = Icon(
                        ship.isSunk ? Icons.local_fire_department : Icons.close,
                        size: 15,
                        color: ship.isSunk ? ArcadeColors.red : ArcadeColors.amber,
                      );
                    } else {
                      icon = Container(
                        width: 6,
                        height: 6,
                        decoration: const BoxDecoration(
                          color: ArcadeColors.textMuted,
                          shape: BoxShape.circle,
                        ),
                      );
                    }
                  }
                }

                return Expanded(
                  child: GestureDetector(
                    onTap: onTapCell != null ? () => onTapCell!(r, c) : null,
                    child: Container(
                      margin: const EdgeInsets.all(1),
                      decoration: BoxDecoration(
                        color: bg,
                        borderRadius: BorderRadius.circular(2),
                        border: Border.all(color: border, width: 0.9),
                      ),
                      child: Center(child: icon),
                    ),
                  ),
                );
              }),
            ),
          );
        }),
      ),
    );
  }
}
