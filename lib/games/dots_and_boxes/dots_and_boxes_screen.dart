import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/audio/chiptune_synth.dart';
import '../../core/audio/retro_sfx.dart';
import '../../core/session/session_controller.dart';
import '../../core/theme/arcade_theme.dart';
import '../../core/transport/protocol.dart';
import '../../core/widgets/arcade_widgets.dart';
import 'dots_and_boxes_ai.dart';
import 'dots_and_boxes_engine.dart';

class DotsAndBoxesScreen extends StatefulWidget {
  final SessionController session;
  final MatchConfig config;

  const DotsAndBoxesScreen({
    super.key,
    required this.session,
    required this.config,
  });

  @override
  State<DotsAndBoxesScreen> createState() => _DotsAndBoxesScreenState();
}

class _DotsAndBoxesScreenState extends State<DotsAndBoxesScreen> {
  late DotsAndBoxesEngine _engine;
  late DotsAndBoxesAi _ai;
  final Set<PlayerSide> _rematchSides = <PlayerSide>{};
  String _subtext = 'Toque entre dois pontos para traçar uma linha.';
  StreamSubscription<ProtocolMessage>? _msgSub;
  StreamSubscription<PlayerSide>? _rematchSideSub;
  Timer? _botTimer;

  @override
  void initState() {
    super.initState();
    _engine = DotsAndBoxesEngine(playerCount: widget.config.playerCount);
    _ai = DotsAndBoxesAi(math.Random(widget.config.seed ^ 0x4442));

    if (widget.config.playMode.isMultiplayer) {
      _msgSub = widget.session.messageStream.listen(_onNetworkMessage);
      _rematchSideSub = widget.session.rematchSideStream.listen((side) {
        if (!mounted) return;
        setState(() => _rematchSides.add(side));
        _checkMultiplayerRematchReady();
      });
    } else {
      _maybeScheduleBot();
    }
  }

  @override
  void dispose() {
    _msgSub?.cancel();
    _rematchSideSub?.cancel();
    _botTimer?.cancel();
    super.dispose();
  }

  bool get _isLocalHumanTurn =>
      !_engine.isGameOver && widget.config.isLocalHuman(_engine.currentTurn);

  void _onNetworkMessage(ProtocolMessage msg) {
    if (!mounted || msg.type != MessageType.move) return;
    if (msg.payload['action'] != 'edge') return;
    final playerIdx = (msg.payload['player'] as num?)?.toInt();
    if (playerIdx != null && playerIdx != _engine.currentPlayerIndex) return;

    final h = msg.payload['h'] as bool? ?? true;
    final r = (msg.payload['r'] as num?)?.toInt();
    final c = (msg.payload['c'] as num?)?.toInt();
    if (r == null || c == null) return;
    _applyEdge(isHorizontal: h, row: r, col: c, fromNetwork: true);
  }

  void _onBoardTap(Offset pos, double boardSize) {
    if (!_isLocalHumanTurn) return;
    const pad = 18.0;
    final step = (boardSize - pad * 2) / DotsAndBoxesEngine.boxGridSize;

    DotsEdgeMove? closest;
    var bestDist = double.infinity;
    final threshold = step * 0.42;

    // Candidate horizontal edges
    for (var r = 0; r <= DotsAndBoxesEngine.boxGridSize; r++) {
      for (var c = 0; c < DotsAndBoxesEngine.boxGridSize; c++) {
        if (_engine.horizontal[r][c] != null) continue;
        final cx = pad + (c + 0.5) * step;
        final cy = pad + r * step;
        final dx = (pos.dx - cx).abs();
        final dy = (pos.dy - cy).abs();
        if (dx <= step * 0.48 && dy <= threshold) {
          final dist = math.sqrt(dx * dx * 0.2 + dy * dy);
          if (dist < bestDist) {
            bestDist = dist;
            closest = DotsEdgeMove(isHorizontal: true, row: r, col: c);
          }
        }
      }
    }

    // Candidate vertical edges
    for (var r = 0; r < DotsAndBoxesEngine.boxGridSize; r++) {
      for (var c = 0; c <= DotsAndBoxesEngine.boxGridSize; c++) {
        if (_engine.vertical[r][c] != null) continue;
        final cx = pad + c * step;
        final cy = pad + (r + 0.5) * step;
        final dx = (pos.dx - cx).abs();
        final dy = (pos.dy - cy).abs();
        if (dy <= step * 0.48 && dx <= threshold) {
          final dist = math.sqrt(dx * dx + dy * dy * 0.2);
          if (dist < bestDist) {
            bestDist = dist;
            closest = DotsEdgeMove(isHorizontal: false, row: r, col: c);
          }
        }
      }
    }

    if (closest != null) {
      _applyEdge(
        isHorizontal: closest.isHorizontal,
        row: closest.row,
        col: closest.col,
        fromNetwork: false,
      );
    }
  }

  void _applyEdge({
    required bool isHorizontal,
    required int row,
    required int col,
    required bool fromNetwork,
  }) {
    final actor = _engine.currentPlayerIndex;
    final actorName = widget.config.nameFor(PlayerSide.fromIndex(actor));
    final res = _engine.claimEdge(
      isHorizontal: isHorizontal,
      row: row,
      col: col,
    );
    if (!res.valid) return;

    if (!fromNetwork && widget.config.playMode.isMultiplayer) {
      widget.session.sendMessage(
        MessageType.move,
        payload: <String, dynamic>{
          'action': 'edge',
          'h': isHorizontal,
          'r': row,
          'c': col,
          'player': actor,
        },
      );
    }

    if (res.winner != null) {
      final isWin = widget.config.playMode == PlayMode.local2P ||
          res.winner == widget.config.localSide;
      RetroSfx.play(isWin ? RetroSound.win : RetroSound.lose);
    } else if (res.isDraw) {
      RetroSfx.play(RetroSound.splash);
    } else if (res.completedBoxes > 0) {
      RetroSfx.play(RetroSound.hit);
    } else {
      RetroSfx.play(RetroSound.move);
    }

    setState(() {
      if (res.completedBoxes > 0 && !_engine.isGameOver) {
        _subtext = res.completedBoxes > 1
            ? '$actorName fechou ${res.completedBoxes} caixas e joga de novo!'
            : '$actorName fechou 1 caixa e joga de novo!';
      } else {
        final claimed = _engine.scores
            .take(_engine.playerCount)
            .fold<int>(0, (a, b) => a + b);
        _subtext =
            'Caixas fechadas: $claimed / ${DotsAndBoxesEngine.totalBoxes}';
      }
    });

    _maybeScheduleBot();
  }

  void _maybeScheduleBot() {
    _botTimer?.cancel();
    if (_engine.isGameOver) return;
    final side = _engine.currentTurn;
    if (!widget.config.isBot(side)) return;

    _botTimer = Timer(const Duration(milliseconds: 390), () {
      if (!mounted || _engine.isGameOver || _engine.currentTurn != side) return;
      final edge = _ai.chooseEdge(
        _engine,
        hard: widget.config.difficulty == CpuDifficulty.hard,
      );
      if (edge != null) {
        _applyEdge(
          isHorizontal: edge.isHorizontal,
          row: edge.row,
          col: edge.col,
          fromNetwork: false,
        );
      }
    });
  }

  void _startNextRound() {
    _botTimer?.cancel();
    _engine.resetRound();
    _rematchSides.clear();
    _subtext = 'Toque entre dois pontos para traçar uma linha.';
    setState(() {});
    _maybeScheduleBot();
  }

  void _checkMultiplayerRematchReady() {
    if (_rematchSides.length >= widget.config.playerCount) {
      _startNextRound();
    }
  }

  void _handleRematch() {
    if (widget.config.playMode.isMultiplayer) {
      setState(() => _rematchSides.add(widget.config.localSide));
      widget.session.requestRematch();
      _checkMultiplayerRematchReady();
    } else {
      _startNextRound();
    }
  }

  GameResultSummary? _buildResult() {
    if (!_engine.isGameOver) return null;
    final ranking = List<String>.generate(_engine.playerCount, (i) {
      final s = PlayerSide.fromIndex(i);
      return '${widget.config.nameFor(s)}: ${_engine.scores[i]}';
    }).join(' • ');
    final scoreMap = <PlayerSide, int>{
      for (var i = 0; i < _engine.playerCount; i++)
        PlayerSide.fromIndex(i): _engine.scores[i],
    };

    if (_engine.isDraw) {
      return GameResultSummary(
        title: 'Empate em Pontos e Caixas!',
        subtitle: ranking,
        accentColor: ArcadeColors.amber,
        isWin: false,
        isDraw: true,
        scoresBySide: scoreMap,
      );
    }
    final winner = _engine.winner!;
    final isWin = widget.config.playMode == PlayMode.local2P ||
        winner == widget.config.localSide;
    final winnerName = widget.config.nameFor(winner);
    return GameResultSummary(
      title: widget.config.playMode == PlayMode.local2P
          ? '$winnerName venceu!'
          : (isWin ? 'Você venceu!' : '$winnerName venceu!'),
      subtitle: ranking,
      accentColor: winner.color,
      isWin: isWin,
      winnerSide: winner,
      scoresBySide: scoreMap,
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppTheme.paletteOf(context);
    final turnSide = _engine.currentTurn;
    final turnName = widget.config.nameFor(turnSide);

    final scores = List<PlayerScoreEntry>.generate(_engine.playerCount, (i) {
      final side = PlayerSide.fromIndex(i);
      return PlayerScoreEntry(
        name: widget.config.nameFor(side),
        score: _engine.scores[i],
        color: side.color,
        isActiveTurn: !_engine.isGameOver && i == _engine.currentPlayerIndex,
        isLocal: widget.config.playMode.isMultiplayer &&
            side == widget.config.localSide,
      );
    });

    return GameScaffold(
      session: widget.session,
      config: widget.config,
      playerScores: scores,
      turnLabel: 'Vez: $turnName',
      turnColor: turnSide.color,
      statusSubtext: _subtext,
      result: _buildResult(),
      waitingRematch: _rematchSides.contains(widget.config.localSide) &&
          _rematchSides.length < widget.config.playerCount,
      onRematch: _handleRematch,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = math.min(
            constraints.maxWidth - 28,
            constraints.maxHeight - 28,
          ).clamp(210.0, 400.0);

          return Center(
            child: ArcadePanel(
              padding: const EdgeInsets.all(10),
              borderRadius: 20,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (details) => _onBoardTap(details.localPosition, size),
                child: SizedBox(
                  width: size,
                  height: size,
                  child: CustomPaint(
                    painter: _DotsBoardPainter(
                      engine: _engine,
                      isDark: palette.isDark,
                      guideColor: palette.border,
                      dotColor: palette.textPrimary,
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _DotsBoardPainter extends CustomPainter {
  final DotsAndBoxesEngine engine;
  final bool isDark;
  final Color guideColor;
  final Color dotColor;

  _DotsBoardPainter({
    required this.engine,
    required this.isDark,
    required this.guideColor,
    required this.dotColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const pad = 18.0;
    const n = DotsAndBoxesEngine.boxGridSize;
    final step = (size.width - pad * 2) / n;

    // 1. Filled claimed boxes
    for (var r = 0; r < n; r++) {
      for (var c = 0; c < n; c++) {
        final owner = engine.boxes[r][c];
        if (owner != null) {
          final col = PlayerSide.fromIndex(owner).color;
          final rect = Rect.fromLTWH(
            pad + c * step + 4,
            pad + r * step + 4,
            step - 8,
            step - 8,
          );
          canvas.drawRRect(
            RRect.fromRectAndRadius(rect, const Radius.circular(8)),
            Paint()..color = col.withValues(alpha: isDark ? 0.34 : 0.20),
          );
          final tp = TextPainter(
            text: TextSpan(
              text: PlayerSide.fromIndex(owner).shortLabel,
              style: TextStyle(
                fontFamily: 'Poppins',
                fontSize: (step * 0.28).clamp(10.0, 16.0),
                fontWeight: FontWeight.w800,
                color: col,
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          tp.paint(
            canvas,
            rect.center - Offset(tp.width / 2, tp.height / 2),
          );
        }
      }
    }

    // 2. Edges (subtle dashed guide vs thick colored line)
    final guidePaint = Paint()
      ..color = guideColor.withValues(alpha: isDark ? 0.65 : 0.9)
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;

    for (var r = 0; r <= n; r++) {
      for (var c = 0; c < n; c++) {
        final p1 = Offset(pad + c * step, pad + r * step);
        final p2 = Offset(pad + (c + 1) * step, pad + r * step);
        final owner = engine.horizontal[r][c];
        if (owner == null) {
          _drawDashed(canvas, p1, p2, guidePaint);
        } else {
          final isLast = engine.lastEdge != null &&
              engine.lastEdge!.isHorizontal &&
              engine.lastEdge!.row == r &&
              engine.lastEdge!.col == c;
          final col = PlayerSide.fromIndex(owner).color;
          canvas.drawLine(
            p1,
            p2,
            Paint()
              ..color = col
              ..strokeWidth = isLast ? 6.5 : 4.8
              ..strokeCap = StrokeCap.round,
          );
        }
      }
    }

    for (var r = 0; r < n; r++) {
      for (var c = 0; c <= n; c++) {
        final p1 = Offset(pad + c * step, pad + r * step);
        final p2 = Offset(pad + c * step, pad + (r + 1) * step);
        final owner = engine.vertical[r][c];
        if (owner == null) {
          _drawDashed(canvas, p1, p2, guidePaint);
        } else {
          final isLast = engine.lastEdge != null &&
              !engine.lastEdge!.isHorizontal &&
              engine.lastEdge!.row == r &&
              engine.lastEdge!.col == c;
          final col = PlayerSide.fromIndex(owner).color;
          canvas.drawLine(
            p1,
            p2,
            Paint()
              ..color = col
              ..strokeWidth = isLast ? 6.5 : 4.8
              ..strokeCap = StrokeCap.round,
          );
        }
      }
    }

    // 3. Dots
    final dotPaint = Paint()..color = dotColor;
    for (var r = 0; r <= n; r++) {
      for (var c = 0; c <= n; c++) {
        canvas.drawCircle(
          Offset(pad + c * step, pad + r * step),
          5.2,
          dotPaint,
        );
      }
    }
  }

  void _drawDashed(Canvas canvas, Offset a, Offset b, Paint paint) {
    const dashes = 4;
    for (var i = 0; i < dashes; i++) {
      final t1 = (i + 0.22) / dashes;
      final t2 = (i + 0.78) / dashes;
      canvas.drawLine(
        Offset.lerp(a, b, t1)!,
        Offset.lerp(a, b, t2)!,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _DotsBoardPainter oldDelegate) => true;
}
