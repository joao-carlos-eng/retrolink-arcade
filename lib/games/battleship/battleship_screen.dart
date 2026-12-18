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
    _statusNotice = 'Posicione seus 5 navios no tabuleiro.';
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
              ? 'Tudo pronto! Sua vez de atacar.'
              : 'Tudo pronto! Aguardando jogada de P1.';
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
          _statusNotice = 'Seu navio foi atingido em ${_coordLabel(r, c)}!';
        } else {
          RetroSfx.play(RetroSound.splash);
          _match.currentTurn = widget.config.localSide;
          _statusNotice = 'Tiro na água em ${_coordLabel(r, c)}. Sua vez!';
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
          _statusNotice = 'Afundou $sunkName! Continue atacando!';
        } else if (isHit) {
          RetroSfx.play(RetroSound.hit);
          _statusNotice = 'Acertou em ${_coordLabel(r, c)}! Jogue novamente!';
        } else {
          RetroSfx.play(RetroSound.splash);
          _match.currentTurn = widget.config.localSide.opponent;
          _statusNotice = 'Água em ${_coordLabel(r, c)}. Vez do outro jogador.';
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
      for (var i = 0; i < kBattleshipFleet.length; i++) {
        final idx = (_selectedShipIdx + 1 + i) % kBattleshipFleet.length;
        if (board.shipById(kBattleshipFleet[idx].id) == null) {
          _selectedShipIdx = idx;
          break;
        }
      }
      setState(() => _statusNotice = '${spec.name} colocado em ${_coordLabel(r, c)}.');
    } else {
      setState(() => _statusNotice = 'Não cabe aqui para ${spec.name} (${spec.length} casas).');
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
        _statusNotice = 'Partida iniciada! Toque no radar para atacar.';
      });
    } else if (widget.config.playMode == PlayMode.local2P) {
      if (_phase == _BsPhase.placingP1) {
        setState(() {
          _phase = _BsPhase.placingP2;
          _selectedShipIdx = 0;
          _passCurtain = true;
          _passMessage = 'Passe o celular para o Jogador 2 posicionar a frota';
        });
      } else {
        setState(() {
          _phase = _BsPhase.playing;
          _match.currentTurn = PlayerSide.p1;
          _passCurtain = true;
          _passMessage = 'Passe o celular para o Jogador 1 começar';
          _statusNotice = 'Vez do Jogador 1! Escolha um alvo.';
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
              ? 'Ambos prontos! Sua vez de atacar.'
              : 'Ambos prontos! P1 começa atacando.';
        } else {
          _phase = _BsPhase.waitingRemoteReady;
          _statusNotice = 'Frota pronta! Aguardando o outro jogador...';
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
          _statusNotice = 'Afundou ${outcome.sunkShip!.spec.name}! Ataque de novo!';
        } else if (outcome.isHit) {
          _statusNotice = 'Acertou em ${_coordLabel(r, c)}! Ataque de novo!';
        } else {
          _statusNotice = 'Água em ${_coordLabel(r, c)}. Vez do robô...';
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
              ? 'Afundou ${outcome.sunkShip!.spec.name}! Jogue novamente!'
              : 'Acertou! Jogue novamente!';
        } else {
          final next = _match.currentTurn;
          _passCurtain = true;
          _passMessage =
              'Água em ${_coordLabel(r, c)}! Passe o celular para ${next == PlayerSide.p1 ? "Jogador 1" : "Jogador 2"}';
          _statusNotice = 'Vez de ${next.shortLabel}!';
        }
      });
    } else {
      if (_match.currentTurn != widget.config.localSide || _awaitingShotResult) {
        return;
      }
      setState(() {
        _awaitingShotResult = true;
        _statusNotice = 'Disparando em ${_coordLabel(r, c)}...';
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
          _statusNotice = 'O robô afundou toda a sua frota!';
        } else if (outcome.sunkShip != null) {
          _statusNotice =
              'Robô afundou seu ${outcome.sunkShip!.spec.name}!';
        } else if (outcome.isHit) {
          _statusNotice = 'Robô acertou em ${_coordLabel(target.r, target.c)}!';
        } else {
          _statusNotice = 'Robô errou em ${_coordLabel(target.r, target.c)}. Sua vez!';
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
          ? '$name venceu!'
          : (isLocalWin ? 'Vitória naval!' : 'Frota afundada!'),
      subtitle: 'Todos os 5 navios adversários foram encontrados.',
      accentColor: winner == PlayerSide.p1
          ? ArcadeColors.primaryBlue
          : ArcadeColors.coral,
      isWin: isLocalWin,
      winnerSide: winner,
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppTheme.paletteOf(context);
    final isPlacing = _phase == _BsPhase.placingP1 ||
        _phase == _BsPhase.placingP2 ||
        _phase == _BsPhase.waitingRemoteReady;

    final turnColor = _match.currentTurn == PlayerSide.p1
        ? ArcadeColors.primaryBlue
        : ArcadeColors.coral;
    final turnLabel = isPlacing
        ? 'Preparar frota'
        : 'Vez de ${_match.currentTurn.shortLabel}';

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
          isPlacing ? _buildPlacementView(palette) : _buildBattleView(palette),
          if (_passCurtain)
            Positioned.fill(
              child: GestureDetector(
                onTap: () {
                  RetroSfx.play(RetroSound.tap);
                  setState(() => _passCurtain = false);
                },
                child: Container(
                  color: palette.bgCanvas.withValues(alpha: 0.98),
                  padding: const EdgeInsets.all(24),
                  child: Center(
                    child: ArcadePanel(
                      borderColor: ArcadeColors.primaryBlue,
                      glow: true,
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: ArcadeColors.primaryBlue
                                  .withValues(alpha: 0.12),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.phonelink_lock_rounded,
                                size: 40, color: ArcadeColors.primaryBlue),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            _passMessage,
                            textAlign: TextAlign.center,
                            style: AppTheme.heading(
                                fontSize: 18, color: palette.textPrimary),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'Toque na tela quando estiver pronto',
                            style: AppTheme.label(
                                fontSize: 13, color: ArcadeColors.primaryBlue),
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

  Widget _buildPlacementView(AppPalette palette) {
    final board = _activePlacementBoard;
    final waiting = _phase == _BsPhase.waitingRemoteReady;

    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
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
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: selected
                                ? ArcadeColors.primaryBlue.withValues(
                                    alpha: palette.isDark ? 0.28 : 0.12)
                                : palette.bgSurface,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: selected
                                  ? ArcadeColors.primaryBlue
                                  : (placed
                                      ? ArcadeColors.emerald
                                      : palette.border),
                              width: selected ? 1.8 : 1.0,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                placed
                                    ? Icons.check_circle_rounded
                                    : Icons.directions_boat_rounded,
                                size: 15,
                                color: placed
                                    ? ArcadeColors.emerald
                                    : (selected
                                        ? ArcadeColors.primaryBlue
                                        : palette.textSecondary),
                              ),
                              const SizedBox(width: 5),
                              Text(
                                '${spec.name} (${spec.length})',
                                style: AppTheme.caption(
                                  fontSize: 11,
                                  color: selected
                                      ? ArcadeColors.primaryBlue
                                      : palette.textPrimary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                  ),
                  const SizedBox(height: 12),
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
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    children: [
                      ArcadeButton(
                        label: _horizontal ? 'Girar: Horiz.' : 'Girar: Vert.',
                        icon: Icons.rotate_right_rounded,
                        color: ArcadeColors.amber,
                        compact: true,
                        onPressed: waiting
                            ? null
                            : () => setState(() => _horizontal = !_horizontal),
                      ),
                      ArcadeButton(
                        label: 'Auto',
                        icon: Icons.shuffle_rounded,
                        color: ArcadeColors.primaryBlue,
                        compact: true,
                        onPressed: waiting ? null : _autoPlace,
                      ),
                      ArcadeButton(
                        label: 'Limpar',
                        icon: Icons.delete_outline_rounded,
                        color: ArcadeColors.coral,
                        compact: true,
                        onPressed: waiting ? null : _clearPlacement,
                      ),
                      ArcadeButton(
                        label: waiting ? 'Aguardando...' : 'Pronto!',
                        icon: Icons.check_rounded,
                        color: ArcadeColors.emerald,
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

  Widget _buildBattleView(AppPalette palette) {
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
                  'Radar Inimigo',
                  style: AppTheme.title(
                      fontSize: 14, color: palette.textPrimary),
                ),
                StatusBadge(
                  text: 'Navios: ${myRadar.remainingEnemyShips}/5',
                  color: ArcadeColors.coral,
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
                  'Minha Frota',
                  style: AppTheme.title(
                      fontSize: 14, color: palette.textPrimary),
                ),
                StatusBadge(
                  text: 'Intactos: ${myBoard.remainingShipsCount}/5',
                  color: ArcadeColors.emerald,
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
                      label: 'Radar (${myRadar.remainingEnemyShips})',
                      color: ArcadeColors.primaryBlue,
                      filled: !_showMyFleetOnMobile,
                      compact: true,
                      onPressed: () => setState(() => _showMyFleetOnMobile = false),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ArcadeButton(
                      label: 'Minha Frota (${myBoard.remainingShipsCount})',
                      color: ArcadeColors.emerald,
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
    final palette = AppTheme.paletteOf(context);
    final baseWater =
        palette.isDark ? const Color(0xFF152A4A) : ArcadeColors.waterLight;
    final waterLine =
        palette.isDark ? const Color(0xFF284B7E) : ArcadeColors.waterBorder;

    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: palette.bgSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.border, width: 1.5),
        boxShadow: [
          BoxShadow(
            color: palette.shadow,
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          // A-J Header row
          SizedBox(
            height: 16,
            child: Row(
              children: [
                const SizedBox(width: 18),
                ...List<Widget>.generate(BattleshipBoard.size, (c) {
                  return Expanded(
                    child: Center(
                      child: Text(
                        String.fromCharCode(65 + c),
                        style: AppTheme.caption(
                          fontSize: 9,
                          color: palette.textSecondary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  );
                }),
              ],
            ),
          ),
          Expanded(
            child: Column(
              children: List<Widget>.generate(BattleshipBoard.size, (r) {
                return Expanded(
                  child: Row(
                    children: [
                      SizedBox(
                        width: 18,
                        child: Center(
                          child: Text(
                            '${r + 1}',
                            style: AppTheme.caption(
                              fontSize: 9,
                              color: palette.textSecondary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                      ...List<Widget>.generate(BattleshipBoard.size, (c) {
                        final coord = GridCoord(r, c);
                        Color bg = baseWater;
                        Color border = waterLine;
                        Widget? icon;

                        if (radar != null) {
                          switch (radar!.stateAt(r, c)) {
                            case RadarCellState.unknown:
                              break;
                            case RadarCellState.miss:
                              bg = palette.isDark
                                  ? const Color(0xFF1D3558)
                                  : const Color(0xFFBFDBFE);
                              icon = Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  color: palette.isDark
                                      ? Colors.white70
                                      : const Color(0xFF1D4ED8),
                                  shape: BoxShape.circle,
                                ),
                              );
                            case RadarCellState.hit:
                              bg = ArcadeColors.amber.withValues(alpha: 0.25);
                              border = ArcadeColors.amber;
                              icon = const Icon(Icons.close_rounded,
                                  size: 16, color: ArcadeColors.amber);
                            case RadarCellState.sunk:
                              bg = ArcadeColors.red.withValues(alpha: 0.22);
                              border = ArcadeColors.red;
                              icon = const Icon(
                                  Icons.local_fire_department_rounded,
                                  size: 16,
                                  color: ArcadeColors.red);
                          }
                        } else if (board != null) {
                          final ship = board!.shipAt(r, c);
                          final shot = board!.shotsReceived.contains(coord);
                          if (showShips && ship != null) {
                            bg = ship.isSunk
                                ? ArcadeColors.red.withValues(alpha: 0.25)
                                : ArcadeColors.primaryBlue;
                            border = ship.isSunk
                                ? ArcadeColors.red
                                : const Color(0xFF1D4ED8);
                          }
                          if (shot) {
                            if (ship != null) {
                              icon = Icon(
                                ship.isSunk
                                    ? Icons.local_fire_department_rounded
                                    : Icons.close_rounded,
                                size: 15,
                                color: ship.isSunk
                                    ? ArcadeColors.red
                                    : ArcadeColors.sunnyYellow,
                              );
                            } else {
                              icon = Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  color: palette.isDark
                                      ? Colors.white70
                                      : const Color(0xFF1D4ED8),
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
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(color: border, width: 0.9),
                              ),
                              child: Center(child: icon),
                            ),
                          ),
                        );
                      }),
                    ],
                  ),
                );
              }),
            ),
          ),
        ],
      ),
    );
  }
}
