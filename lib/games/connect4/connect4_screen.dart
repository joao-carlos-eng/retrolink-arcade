import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/audio/chiptune_synth.dart';
import '../../core/audio/retro_sfx.dart';
import '../../core/session/session_controller.dart';
import '../../core/theme/arcade_theme.dart';
import '../../core/transport/protocol.dart';
import '../../core/widgets/arcade_widgets.dart';
import 'connect4_ai.dart';
import 'connect4_engine.dart';

class Connect4Screen extends StatefulWidget {
  final SessionController session;
  final MatchConfig config;

  const Connect4Screen({
    super.key,
    required this.session,
    required this.config,
  });

  @override
  State<Connect4Screen> createState() => _Connect4ScreenState();
}

class _Connect4ScreenState extends State<Connect4Screen> {
  final Connect4Engine _engine = Connect4Engine();
  late final Connect4Ai _ai;
  Connect4Cell? _lastPlaced;
  bool _localRematch = false;
  bool _remoteRematch = false;
  StreamSubscription<ProtocolMessage>? _msgSub;
  StreamSubscription<bool>? _rematchSub;
  Timer? _aiTimer;

  @override
  void initState() {
    super.initState();
    _ai = Connect4Ai(math.Random(widget.config.seed));
    if (widget.config.playMode.isMultiplayer) {
      _msgSub = widget.session.messageStream.listen(_onNetworkMessage);
      _rematchSub = widget.session.rematchStream.listen((_) {
        if (!mounted) return;
        setState(() => _remoteRematch = true);
        if (_localRematch) _startNextRound();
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

  bool get _isLocalTurn {
    if (_engine.isGameOver) return false;
    if (widget.config.playMode == PlayMode.local2P) return true;
    return _engine.currentTurn == widget.config.localSide;
  }

  void _onNetworkMessage(ProtocolMessage msg) {
    if (!mounted || msg.type != MessageType.move) return;
    if (msg.payload['action'] != 'move') return;
    final col = (msg.payload['col'] as num).toInt();
    _dropInCol(col, fromNetwork: true);
  }

  void _dropInCol(int col, {bool fromNetwork = false}) {
    final placed = _engine.drop(col);
    if (placed == null) return;
    _lastPlaced = placed;

    if (!fromNetwork && widget.config.playMode.isMultiplayer) {
      widget.session.sendMessage(
        MessageType.move,
        payload: <String, dynamic>{'action': 'move', 'col': col},
      );
    }

    if (_engine.winner != null) {
      final isWin = widget.config.playMode == PlayMode.local2P ||
          _engine.winner == widget.config.localSide;
      RetroSfx.play(isWin ? RetroSound.win : RetroSound.lose);
    } else if (_engine.isDraw) {
      RetroSfx.play(RetroSound.splash);
    } else {
      RetroSfx.play(RetroSound.drop);
    }

    setState(() {});

    if (widget.config.playMode == PlayMode.vsCpu &&
        !_engine.isGameOver &&
        _engine.currentTurn == PlayerSide.p2) {
      _scheduleCpu();
    }
  }

  void _scheduleCpu() {
    _aiTimer?.cancel();
    _aiTimer = Timer(const Duration(milliseconds: 380), () {
      if (!mounted ||
          _engine.isGameOver ||
          _engine.currentTurn != PlayerSide.p2) {
        return;
      }
      final col = _ai.chooseColumn(
        _engine,
        hard: widget.config.difficulty == CpuDifficulty.hard,
      );
      if (col >= 0) {
        _dropInCol(col);
      }
    });
  }

  void _startNextRound() {
    _aiTimer?.cancel();
    _engine.resetRound(alternateStarter: true);
    _lastPlaced = null;
    _localRematch = false;
    _remoteRematch = false;
    setState(() {});
    if (widget.config.playMode == PlayMode.vsCpu &&
        _engine.currentTurn == PlayerSide.p2) {
      _scheduleCpu();
    }
  }

  void _handleRematch() {
    if (widget.config.playMode.isMultiplayer) {
      setState(() => _localRematch = true);
      widget.session.requestRematch();
      if (_remoteRematch) _startNextRound();
    } else {
      _startNextRound();
    }
  }

  GameResultSummary? _buildResult() {
    if (!_engine.isGameOver) return null;
    if (_engine.isDraw) {
      return const GameResultSummary(
        title: 'Tabuleiro cheio!',
        subtitle: 'Empate sem 4 fichas seguidas.',
        accentColor: ArcadeColors.amber,
        isWin: false,
        isDraw: true,
      );
    }
    final w = _engine.winner!;
    final isWin = widget.config.playMode == PlayMode.local2P ||
        w == widget.config.localSide;
    return GameResultSummary(
      title: widget.config.playMode == PlayMode.local2P
          ? '${widget.config.nameFor(w)} conectou 4!'
          : (isWin ? 'Você conectou 4!' : 'Oponente conectou 4!'),
      subtitle: 'Placar: ${_engine.p1Wins} × ${_engine.p2Wins}',
      accentColor: w == PlayerSide.p1 ? ArcadeColors.amber : ArcadeColors.red,
      isWin: isWin,
      winnerSide: w,
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppTheme.paletteOf(context);
    final turnColor = _engine.currentTurn == PlayerSide.p1
        ? ArcadeColors.amber
        : ArcadeColors.red;

    return GameScaffold(
      session: widget.session,
      config: widget.config,
      turnLabel: 'Vez de ${_engine.currentTurn.shortLabel}',
      turnColor: turnColor,
      statusSubtext: 'Toque em qualquer coluna para soltar a ficha',
      p1Score: _engine.p1Wins,
      p2Score: _engine.p2Wins,
      p1Color: ArcadeColors.amber,
      p2Color: ArcadeColors.red,
      result: _buildResult(),
      waitingRematch: _localRematch && !_remoteRematch,
      onRematch: _handleRematch,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final maxW = constraints.maxWidth - 20;
          final maxH = constraints.maxHeight - 60;
          final boardW = math.min(maxW, maxH * (7 / 6)).clamp(210.0, 480.0);
          final boardH = boardW * (6 / 7);

          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(
                  width: boardW,
                  child: Row(
                    children: List<Widget>.generate(Connect4Engine.cols, (c) {
                      final active = _isLocalTurn && _engine.canDrop(c);
                      return Expanded(
                        child: GestureDetector(
                          onTap: active ? () => _dropInCol(c) : null,
                          child: Icon(
                            Icons.arrow_drop_down_rounded,
                            size: 28,
                            color: active ? turnColor : palette.border,
                          ),
                        ),
                      );
                    }),
                  ),
                ),
                const SizedBox(height: 2),
                Container(
                  width: boardW,
                  height: boardH,
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: ArcadeColors.primaryBlue,
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x301D4ED8),
                        blurRadius: 16,
                        offset: Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Row(
                    children: List<Widget>.generate(Connect4Engine.cols, (c) {
                      final canTap = _isLocalTurn && _engine.canDrop(c);
                      return Expanded(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: canTap ? () => _dropInCol(c) : null,
                          child: Column(
                            children:
                                List<Widget>.generate(Connect4Engine.rows, (r) {
                              final cell = _engine.grid[r][c];
                              final isWinCell = _engine.winningCells
                                  .contains(Connect4Cell(r, c));
                              final isLast = _lastPlaced == Connect4Cell(r, c);
                              final color = cell == PlayerSide.p1
                                  ? ArcadeColors.sunnyYellow
                                  : const Color(0xFFEF4444);

                              return Expanded(
                                child: Container(
                                  margin: const EdgeInsets.all(3),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: cell == null
                                        ? palette.bgCanvas
                                        : color,
                                    border: Border.all(
                                      color: isWinCell
                                          ? Colors.white
                                          : (cell == null
                                              ? const Color(0xFF1D4ED8)
                                              : (cell == PlayerSide.p1
                                                  ? const Color(0xFFCA8A04)
                                                  : const Color(0xFFB91C1C))),
                                      width: isWinCell
                                          ? 3.0
                                          : (isLast ? 2.2 : 1.4),
                                    ),
                                    boxShadow: cell == null
                                        ? null
                                        : const [
                                            BoxShadow(
                                              color: Color(0x28000000),
                                              blurRadius: 3,
                                              offset: Offset(0, 1.5),
                                            ),
                                          ],
                                  ),
                                ),
                              );
                            }),
                          ),
                        ),
                      );
                    }),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
