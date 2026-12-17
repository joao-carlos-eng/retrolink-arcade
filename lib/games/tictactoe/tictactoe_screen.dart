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
        title: 'DEU VELHA!',
        subtitle: 'Empate perfeito. Quem leva a próxima?',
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
          : (isWin ? 'VITÓRIA NEON!' : 'DERROTA!'),
      subtitle:
          'Placar da série: ${_engine.p1Wins} × ${_engine.p2Wins} (${_engine.draws} empates)',
      accentColor: w == PlayerSide.p1 ? ArcadeColors.cyan : ArcadeColors.magenta,
      isWin: isWin,
    );
  }

  @override
  Widget build(BuildContext context) {
    final turnColor = _engine.currentTurn == PlayerSide.p1
        ? ArcadeColors.cyan
        : ArcadeColors.magenta;

    return GameScaffold(
      session: widget.session,
      config: widget.config,
      turnLabel: _engine.currentTurn == PlayerSide.p1 ? 'VEZ DO X' : 'VEZ DO O',
      turnColor: turnColor,
      statusSubtext:
          'EMPATES NA SÉRIE: ${_engine.draws} • INICIA: ${_engine.startingSide.shortLabel}',
      p1Score: _engine.p1Wins,
      p2Score: _engine.p2Wins,
      result: _buildResult(),
      waitingRematch: _localRematch && !_remoteRematch,
      onRematch: _handleRematch,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = math.min(
            constraints.maxWidth - 36,
            constraints.maxHeight - 80,
          ).clamp(200.0, 380.0);

          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: const [
                    StatusBadge(text: 'P1 = X', color: ArcadeColors.cyan),
                    SizedBox(width: 12),
                    StatusBadge(text: 'P2 = O', color: ArcadeColors.magenta),
                  ],
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: size,
                  height: size,
                  child: Stack(
                    children: [
                      CustomPaint(
                        painter: _TicTacToeBoardPainter(
                          winningLine: _engine.winningLine,
                          winner: _engine.winner,
                        ),
                        child: const SizedBox.expand(),
                      ),
                      Column(
                        children: List<Widget>.generate(3, (r) {
                          return Expanded(
                            child: Row(
                              children: List<Widget>.generate(3, (c) {
                                final idx = r * 3 + c;
                                final mark = _engine.board[idx];
                                final isWinCell =
                                    _engine.winningLine?.contains(idx) ?? false;
                                return Expanded(
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: _isLocalTurn
                                        ? () => _playAt(idx)
                                        : null,
                                    child: Center(
                                      child: mark == null
                                          ? const SizedBox.shrink()
                                          : _NeonMark(
                                              side: mark,
                                              size: size * 0.2,
                                              highlighted: isWinCell,
                                            ),
                                    ),
                                  ),
                                );
                              }),
                            ),
                          );
                        }),
                      ),
                    ],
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

class _TicTacToeBoardPainter extends CustomPainter {
  final List<int>? winningLine;
  final PlayerSide? winner;

  _TicTacToeBoardPainter({this.winningLine, this.winner});

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = ArcadeColors.cyan.withValues(alpha: 0.45)
      ..strokeWidth = 3.0
      ..strokeCap = StrokeCap.round;

    final thirdW = size.width / 3;
    final thirdH = size.height / 3;

    canvas.drawLine(Offset(thirdW, 8), Offset(thirdW, size.height - 8), gridPaint);
    canvas.drawLine(
        Offset(thirdW * 2, 8), Offset(thirdW * 2, size.height - 8), gridPaint);
    canvas.drawLine(Offset(8, thirdH), Offset(size.width - 8, thirdH), gridPaint);
    canvas.drawLine(
        Offset(8, thirdH * 2), Offset(size.width - 8, thirdH * 2), gridPaint);

    if (winningLine != null && winningLine!.length == 3) {
      Offset centerOf(int idx) {
        final r = idx ~/ 3;
        final c = idx % 3;
        return Offset((c + 0.5) * thirdW, (r + 0.5) * thirdH);
      }

      final start = centerOf(winningLine!.first);
      final end = centerOf(winningLine!.last);
      final winColor =
          winner == PlayerSide.p1 ? ArcadeColors.cyan : ArcadeColors.magenta;

      final glowPaint = Paint()
        ..color = winColor.withValues(alpha: 0.45)
        ..strokeWidth = 12
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);
      final corePaint = Paint()
        ..color = ArcadeColors.textPrimary
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round;

      canvas.drawLine(start, end, glowPaint);
      canvas.drawLine(start, end, corePaint);
    }
  }

  @override
  bool shouldRepaint(covariant _TicTacToeBoardPainter oldDelegate) {
    return oldDelegate.winningLine != winningLine || oldDelegate.winner != winner;
  }
}

class _NeonMark extends StatelessWidget {
  final PlayerSide side;
  final double size;
  final bool highlighted;

  const _NeonMark({
    required this.side,
    required this.size,
    this.highlighted = false,
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _MarkPainter(side: side, highlighted: highlighted),
    );
  }
}

class _MarkPainter extends CustomPainter {
  final PlayerSide side;
  final bool highlighted;

  _MarkPainter({required this.side, required this.highlighted});

  @override
  void paint(Canvas canvas, Size size) {
    final color =
        side == PlayerSide.p1 ? ArcadeColors.cyan : ArcadeColors.magenta;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = highlighted ? 6.5 : 5.0
      ..strokeCap = StrokeCap.round;

    final glow = Paint()
      ..color = color.withValues(alpha: 0.45)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 11.0
      ..strokeCap = StrokeCap.round
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5);

    if (side == PlayerSide.p1) {
      final p1 = const Offset(4, 4);
      final p2 = Offset(size.width - 4, size.height - 4);
      final p3 = Offset(size.width - 4, 4);
      final p4 = Offset(4, size.height - 4);
      canvas.drawLine(p1, p2, glow);
      canvas.drawLine(p3, p4, glow);
      canvas.drawLine(p1, p2, paint);
      canvas.drawLine(p3, p4, paint);
    } else {
      final center = Offset(size.width / 2, size.height / 2);
      final r = size.width / 2 - 4;
      canvas.drawCircle(center, r, glow);
      canvas.drawCircle(center, r, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _MarkPainter oldDelegate) {
    return oldDelegate.side != side || oldDelegate.highlighted != highlighted;
  }
}
