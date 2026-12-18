import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/audio/chiptune_synth.dart';
import '../../core/audio/retro_sfx.dart';
import '../../core/session/session_controller.dart';
import '../../core/theme/arcade_theme.dart';
import '../../core/transport/protocol.dart';
import '../../core/widgets/arcade_widgets.dart';
import 'tictactoe_ai.dart';
import 'tictactoe_engine.dart';

class TicTacToeScreen extends StatefulWidget {
  final SessionController session;
  final MatchConfig config;

  const TicTacToeScreen({
    super.key,
    required this.session,
    required this.config,
  });

  @override
  State<TicTacToeScreen> createState() => _TicTacToeScreenState();
}

class _TicTacToeScreenState extends State<TicTacToeScreen> {
  final TicTacToeEngine _engine = TicTacToeEngine();
  late final TicTacToeAi _ai;
  bool _localRematch = false;
  bool _remoteRematch = false;
  StreamSubscription<ProtocolMessage>? _msgSub;
  StreamSubscription<bool>? _rematchSub;
  Timer? _aiTimer;

  @override
  void initState() {
    super.initState();
    _ai = TicTacToeAi(math.Random(widget.config.seed));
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
    final idx = (msg.payload['index'] as num).toInt();
    _playAt(idx, fromNetwork: true);
  }

  void _playAt(int idx, {bool fromNetwork = false}) {
    if (!_engine.play(idx)) return;

    if (!fromNetwork && widget.config.playMode.isMultiplayer) {
      widget.session.sendMessage(
        MessageType.move,
        payload: <String, dynamic>{'action': 'move', 'index': idx},
      );
    }

    if (_engine.winner != null) {
      final isWin = widget.config.playMode == PlayMode.local2P ||
          _engine.winner == widget.config.localSide;
      RetroSfx.play(isWin ? RetroSound.win : RetroSound.lose);
    } else if (_engine.isDraw) {
      RetroSfx.play(RetroSound.splash);
    } else {
      RetroSfx.play(RetroSound.move);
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
    _aiTimer = Timer(const Duration(milliseconds: 350), () {
      if (!mounted ||
          _engine.isGameOver ||
          _engine.currentTurn != PlayerSide.p2) {
        return;
      }
      final move = _ai.chooseMove(
        _engine,
        hard: widget.config.difficulty == CpuDifficulty.hard,
      );
      if (move >= 0) {
        _playAt(move);
      }
    });
  }

  void _startNextRound() {
    _aiTimer?.cancel();
    _engine.resetRound(alternateStarter: true);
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
        title: 'Deu velha!',
        subtitle: 'Empate equilibrado. Vamos para a próxima?',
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
          ? '${widget.config.nameFor(w)} venceu!'
          : (isWin ? 'Você venceu!' : 'Não foi desta vez!'),
      subtitle:
          'Placar: ${_engine.p1Wins} × ${_engine.p2Wins} (${_engine.draws} empates)',
      accentColor:
          w == PlayerSide.p1 ? ArcadeColors.primaryBlue : ArcadeColors.coral,
      isWin: isWin,
      winnerSide: w,
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppTheme.paletteOf(context);
    final turnColor = _engine.currentTurn == PlayerSide.p1
        ? ArcadeColors.primaryBlue
        : ArcadeColors.coral;

    return GameScaffold(
      session: widget.session,
      config: widget.config,
      turnLabel: _engine.currentTurn == PlayerSide.p1 ? 'Vez do X' : 'Vez do O',
      turnColor: turnColor,
      statusSubtext:
          'Empates: ${_engine.draws} • Começa: ${_engine.startingSide.shortLabel}',
      p1Score: _engine.p1Wins,
      p2Score: _engine.p2Wins,
      result: _buildResult(),
      waitingRematch: _localRematch && !_remoteRematch,
      onRematch: _handleRematch,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = math.min(
            constraints.maxWidth - 36,
            constraints.maxHeight - 86,
          ).clamp(200.0, 380.0);

          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Wrap(
                  spacing: 10,
                  runSpacing: 6,
                  alignment: WrapAlignment.center,
                  children: const [
                    StatusBadge(
                        text: 'Jogador 1 = X', color: ArcadeColors.primaryBlue),
                    StatusBadge(
                        text: 'Jogador 2 = O', color: ArcadeColors.coral),
                  ],
                ),
                const SizedBox(height: 16),
                ArcadePanel(
                  padding: const EdgeInsets.all(14),
                  borderRadius: 22,
                  child: SizedBox(
                    width: size,
                    height: size,
                    child: Stack(
                      children: [
                        Column(
                          children: List<Widget>.generate(3, (r) {
                            return Expanded(
                              child: Row(
                                children: List<Widget>.generate(3, (c) {
                                  final idx = r * 3 + c;
                                  final mark = _engine.board[idx];
                                  final isWinCell =
                                      _engine.winningLine?.contains(idx) ??
                                          false;
                                  return Expanded(
                                    child: GestureDetector(
                                      key: ValueKey<String>('ttt_cell_$idx'),
                                      behavior: HitTestBehavior.opaque,
                                      onTap: _isLocalTurn
                                          ? () => _playAt(idx)
                                          : null,
                                      child: Container(
                                        margin: const EdgeInsets.all(5),
                                        decoration: BoxDecoration(
                                          color: isWinCell
                                              ? ArcadeColors.emerald
                                                  .withValues(alpha: 0.16)
                                              : palette.bgSubtle,
                                          borderRadius:
                                              BorderRadius.circular(14),
                                          border: Border.all(
                                            color: isWinCell
                                                ? ArcadeColors.emerald
                                                : palette.border,
                                            width: isWinCell ? 2 : 1,
                                          ),
                                        ),
                                        child: Center(
                                          child: mark == null
                                              ? const SizedBox.shrink()
                                              : _MarkShape(
                                                  side: mark,
                                                  size: size * 0.17,
                                                ),
                                        ),
                                      ),
                                    ),
                                  );
                                }),
                              ),
                            );
                          }),
                        ),
                        if (_engine.winningLine != null &&
                            _engine.winningLine!.length == 3)
                          IgnorePointer(
                            child: CustomPaint(
                              painter: _WinLinePainter(
                                winningLine: _engine.winningLine!,
                                color: ArcadeColors.emerald,
                              ),
                              child: const SizedBox.expand(),
                            ),
                          ),
                      ],
                    ),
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

class _WinLinePainter extends CustomPainter {
  final List<int> winningLine;
  final Color color;

  _WinLinePainter({required this.winningLine, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final thirdW = size.width / 3;
    final thirdH = size.height / 3;
    Offset centerOf(int idx) {
      final r = idx ~/ 3;
      final c = idx % 3;
      return Offset((c + 0.5) * thirdW, (r + 0.5) * thirdH);
    }

    final start = centerOf(winningLine.first);
    final end = centerOf(winningLine.last);
    final paint = Paint()
      ..color = color
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(start, end, paint);
  }

  @override
  bool shouldRepaint(covariant _WinLinePainter oldDelegate) {
    return oldDelegate.winningLine != winningLine || oldDelegate.color != color;
  }
}

class _MarkShape extends StatelessWidget {
  final PlayerSide side;
  final double size;

  const _MarkShape({
    required this.side,
    required this.size,
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _MarkPainter(side: side),
    );
  }
}

class _MarkPainter extends CustomPainter {
  final PlayerSide side;

  _MarkPainter({required this.side});

  @override
  void paint(Canvas canvas, Size size) {
    final color =
        side == PlayerSide.p1 ? ArcadeColors.primaryBlue : ArcadeColors.coral;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6.5
      ..strokeCap = StrokeCap.round;

    if (side == PlayerSide.p1) {
      canvas.drawLine(
          const Offset(4, 4), Offset(size.width - 4, size.height - 4), paint);
      canvas.drawLine(
          Offset(size.width - 4, 4), Offset(4, size.height - 4), paint);
    } else {
      final center = Offset(size.width / 2, size.height / 2);
      canvas.drawCircle(center, size.width / 2 - 4, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _MarkPainter oldDelegate) =>
      oldDelegate.side != side;
}
