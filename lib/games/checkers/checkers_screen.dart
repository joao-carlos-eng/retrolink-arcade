import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/audio/chiptune_synth.dart';
import '../../core/audio/retro_sfx.dart';
import '../../core/session/session_controller.dart';
import '../../core/theme/arcade_theme.dart';
import '../../core/transport/protocol.dart';
import '../../core/widgets/arcade_widgets.dart';
import 'checkers_ai.dart';
import 'checkers_engine.dart';

class CheckersScreen extends StatefulWidget {
  final SessionController session;
  final MatchConfig config;

  const CheckersScreen({
    super.key,
    required this.session,
    required this.config,
  });

  @override
  State<CheckersScreen> createState() => _CheckersScreenState();
}

class _CheckersScreenState extends State<CheckersScreen> {
  final CheckersEngine _engine = CheckersEngine();
  late final CheckersAi _ai;
  BoardPos? _selected;
  List<CheckersMove> _selectedMoves = const <CheckersMove>[];

  int _p1SeriesScore = 0;
  int _p2SeriesScore = 0;
  bool _localRematch = false;
  bool _remoteRematch = false;

  StreamSubscription<ProtocolMessage>? _msgSub;
  StreamSubscription<bool>? _rematchSub;
  Timer? _aiTimer;

  @override
  void initState() {
    super.initState();
    _ai = CheckersAi(math.Random(widget.config.seed));
    if (widget.config.playMode.isMultiplayer) {
      _msgSub = widget.session.messageStream.listen(_onNetworkMessage);
      _rematchSub = widget.session.rematchStream.listen((_) {
        if (!mounted) return;
        setState(() => _remoteRematch = true);
        if (_localRematch) _resetBoard();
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

  void _resetBoard() {
    _aiTimer?.cancel();
    _engine.reset();
    _selected = null;
    _selectedMoves = const <CheckersMove>[];
    _localRematch = false;
    _remoteRematch = false;
    if (mounted) setState(() {});
  }

  bool get _isLocalTurn {
    if (_engine.isGameOver) return false;
    if (widget.config.playMode == PlayMode.local2P) return true;
    return _engine.currentTurn == widget.config.localSide;
  }

  void _onNetworkMessage(ProtocolMessage msg) {
    if (!mounted || msg.type != MessageType.move) return;
    if (msg.payload['action'] != 'move') return;
    final fromR = (msg.payload['fromR'] as num).toInt();
    final fromC = (msg.payload['fromC'] as num).toInt();
    final toR = (msg.payload['toR'] as num).toInt();
    final toC = (msg.payload['toC'] as num).toInt();
    _executeMove(fromR, fromC, toR, toC, fromNetwork: true);
  }

  void _onTapCell(int r, int c) {
    if (!_isLocalTurn) return;

    // Check if tapping a valid destination for the currently selected piece
    for (final move in _selectedMoves) {
      if (move.toR == r && move.toC == c) {
        _executeMove(move.fromR, move.fromC, move.toR, move.toC);
        return;
      }
    }

    // If locked in multi-jump chain, keep focus on locked piece
    if (_engine.lockedPiece != null) {
      final lp = _engine.lockedPiece!;
      if (r == lp.r && c == lp.c) {
        setState(() {
          _selected = lp;
          _selectedMoves = _engine.legalMovesForSquare(lp.r, lp.c);
        });
      }
      return;
    }

    final piece = _engine.board[r][c];
    if (piece != null && piece.side == _engine.currentTurn) {
      final moves = _engine.legalMovesForSquare(r, c);
      RetroSfx.play(RetroSound.tap);
      setState(() {
        _selected = BoardPos(r, c);
        _selectedMoves = moves;
      });
    } else {
      setState(() {
        _selected = null;
        _selectedMoves = const <CheckersMove>[];
      });
    }
  }

  void _executeMove(
    int fromR,
    int fromC,
    int toR,
    int toC, {
    bool fromNetwork = false,
  }) {
    final outcome = _engine.applyMove(fromR, fromC, toR, toC);
    if (!outcome.moved) return;

    if (!fromNetwork && widget.config.playMode.isMultiplayer) {
      widget.session.sendMessage(
        MessageType.move,
        payload: <String, dynamic>{
          'action': 'move',
          'fromR': fromR,
          'fromC': fromC,
          'toR': toR,
          'toC': toC,
        },
      );
    }

    if (outcome.promoted) {
      RetroSfx.play(RetroSound.king);
    } else if (outcome.captured) {
      RetroSfx.play(RetroSound.capture);
    } else {
      RetroSfx.play(RetroSound.move);
    }

    setState(() {
      if (outcome.chainContinues && _engine.lockedPiece != null) {
        final lp = _engine.lockedPiece!;
        _selected = lp;
        _selectedMoves = _engine.legalMovesForSquare(lp.r, lp.c);
      } else {
        _selected = null;
        _selectedMoves = const <CheckersMove>[];
      }

      if (outcome.winner != null) {
        if (outcome.winner == PlayerSide.p1) {
          _p1SeriesScore++;
        } else {
          _p2SeriesScore++;
        }
        final isWin = widget.config.playMode == PlayMode.local2P ||
            outcome.winner == widget.config.localSide;
        RetroSfx.play(isWin ? RetroSound.win : RetroSound.lose);
      }
    });

    if (widget.config.playMode == PlayMode.vsCpu &&
        !_engine.isGameOver &&
        _engine.currentTurn == PlayerSide.p2) {
      _scheduleCpuMove();
    }
  }

  void _scheduleCpuMove() {
    _aiTimer?.cancel();
    _aiTimer = Timer(const Duration(milliseconds: 420), () {
      if (!mounted ||
          _engine.isGameOver ||
          _engine.currentTurn != PlayerSide.p2) {
        return;
      }
      final move = _ai.chooseMove(
        _engine,
        hard: widget.config.difficulty == CpuDifficulty.hard,
      );
      if (move != null) {
        _executeMove(move.fromR, move.fromC, move.toR, move.toC);
      }
    });
  }

  void _handleRematch() {
    if (widget.config.playMode.isMultiplayer) {
      setState(() => _localRematch = true);
      widget.session.requestRematch();
      if (_remoteRematch) _resetBoard();
    } else {
      _resetBoard();
    }
  }

  GameResultSummary? _buildResult() {
    if (!_engine.isGameOver) return null;
    if (_engine.isDraw) {
      return const GameResultSummary(
        title: 'EMPATE TÉCNICO',
        subtitle: '40 jogadas sem captura ou promoção.',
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
          ? '${widget.config.nameFor(w)} VENCEU!'
          : (isWin ? 'VITÓRIA EM DAMAS!' : 'DERROTA EM DAMAS'),
      subtitle: 'Capturas: P1 ${_engine.p2Captured} • P2 ${_engine.p1Captured}',
      accentColor: w == PlayerSide.p1 ? ArcadeColors.cyan : ArcadeColors.magenta,
      isWin: isWin,
    );
  }

  @override
  Widget build(BuildContext context) {
    final turnColor = _engine.currentTurn == PlayerSide.p1
        ? ArcadeColors.cyan
        : ArcadeColors.magenta;
    final flipForP2 = widget.config.playMode.isMultiplayer &&
        widget.config.localSide == PlayerSide.p2;

    String? subtext;
    if (_engine.lockedPiece != null) {
      subtext = 'COMBO ATIVO — CONTINUE CAPTURANDO!';
    } else if (_engine.hasMandatoryCapture) {
      subtext = 'CAPTURA OBRIGATÓRIA DISPONÍVEL!';
    }

    return GameScaffold(
      session: widget.session,
      config: widget.config,
      turnLabel: 'VEZ ${_engine.currentTurn.shortLabel}',
      turnColor: turnColor,
      statusSubtext: subtext,
      p1Score: _p1SeriesScore,
      p2Score: _p2SeriesScore,
      result: _buildResult(),
      waitingRematch: _localRematch && !_remoteRematch,
      onRematch: _handleRematch,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final boardSize = math.min(
            constraints.maxWidth - 20,
            constraints.maxHeight - 66,
          ).clamp(200.0, 520.0);

          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      StatusBadge(
                        text: 'P1 CAP: ${_engine.p2Captured}',
                        color: ArcadeColors.cyan,
                      ),
                      const SizedBox(width: 10),
                      StatusBadge(
                        text: 'P2 CAP: ${_engine.p1Captured}',
                        color: ArcadeColors.magenta,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  width: boardSize,
                  height: boardSize,
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: ArcadeColors.bgPanel,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: turnColor.withValues(alpha: 0.75),
                      width: 2,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: turnColor.withValues(alpha: 0.16),
                        blurRadius: 16,
                      ),
                    ],
                  ),
                  child: Column(
                    children: List<Widget>.generate(CheckersEngine.size, (vr) {
                      final r = flipForP2 ? (CheckersEngine.size - 1 - vr) : vr;
                      return Expanded(
                        child: Row(
                          children: List<Widget>.generate(CheckersEngine.size, (vc) {
                            final c = flipForP2
                                ? (CheckersEngine.size - 1 - vc)
                                : vc;
                            final isDark = (r + c) % 2 == 1;
                            final piece = _engine.board[r][c];
                            final isSelected =
                                _selected != null && _selected!.r == r && _selected!.c == c;
                            final targetMove = _selectedMoves
                                .where((m) => m.toR == r && m.toC == c)
                                .firstOrNull;
                            final isMovableHint = _isLocalTurn &&
                                piece != null &&
                                piece.side == _engine.currentTurn &&
                                _engine.legalMovesForSquare(r, c).isNotEmpty;

                            return Expanded(
                              child: GestureDetector(
                                onTap: () => _onTapCell(r, c),
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: isDark
                                        ? const Color(0xFF0E142D)
                                        : const Color(0xFF1A2246),
                                    border: isSelected
                                        ? Border.all(color: ArcadeColors.amber, width: 2)
                                        : null,
                                  ),
                                  child: Stack(
                                    alignment: Alignment.center,
                                    children: [
                                      if (targetMove != null)
                                        Container(
                                          width: boardSize / 17,
                                          height: boardSize / 17,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: (targetMove.isCapture
                                                    ? ArcadeColors.amber
                                                    : ArcadeColors.green)
                                                .withValues(alpha: 0.78),
                                            boxShadow: [
                                              BoxShadow(
                                                color: (targetMove.isCapture
                                                        ? ArcadeColors.amber
                                                        : ArcadeColors.green)
                                                    .withValues(alpha: 0.55),
                                                blurRadius: 8,
                                              ),
                                            ],
                                          ),
                                        ),
                                      if (piece != null)
                                        _CheckersPieceDisc(
                                          piece: piece,
                                          size: boardSize / 10.5,
                                          highlight: isMovableHint && !isSelected,
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          }),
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

class _CheckersPieceDisc extends StatelessWidget {
  final CheckersPiece piece;
  final double size;
  final bool highlight;

  const _CheckersPieceDisc({
    required this.piece,
    required this.size,
    this.highlight = false,
  });

  @override
  Widget build(BuildContext context) {
    final color =
        piece.side == PlayerSide.p1 ? ArcadeColors.cyan : ArcadeColors.magenta;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color.withValues(alpha: 0.24),
        border: Border.all(
          color: highlight ? ArcadeColors.textPrimary : color,
          width: highlight ? 2.4 : 2.0,
        ),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: 0.45),
            blurRadius: 8,
          ),
        ],
      ),
      child: Center(
        child: piece.isKing
            ? Icon(Icons.workspace_premium,
                size: size * 0.62, color: ArcadeColors.amber)
            : Container(
                width: size * 0.46,
                height: size * 0.46,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: color.withValues(alpha: 0.8), width: 1.4),
                ),
              ),
      ),
    );
  }
}
