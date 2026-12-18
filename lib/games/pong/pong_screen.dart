import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/audio/chiptune_synth.dart';
import '../../core/audio/retro_sfx.dart';
import '../../core/session/session_controller.dart';
import '../../core/theme/arcade_theme.dart';
import '../../core/transport/protocol.dart';
import '../../core/widgets/arcade_widgets.dart';
import 'pong_ai.dart';
import 'pong_engine.dart';

class PongScreen extends StatefulWidget {
  final SessionController session;
  final MatchConfig config;

  const PongScreen({
    super.key,
    required this.session,
    required this.config,
  });

  @override
  State<PongScreen> createState() => _PongScreenState();
}

class _PongScreenState extends State<PongScreen>
    with SingleTickerProviderStateMixin {
  late final PongEngine _engine;
  late final PongAi _ai;
  Ticker? _ticker;
  Duration? _lastElapsed;

  double _localTargetX = 0.5;
  double _localTopTargetX = 0.5;
  double _remoteClientTargetX = 0.5;
  double _lastSentX = 0.5;
  double _frameTxAccum = 0.0;
  double _inputTxAccum = 0.0;

  final List<Offset> _trail = <Offset>[];
  final Map<int, Offset> _activePointers = <int, Offset>{};

  bool _localRematch = false;
  bool _remoteRematch = false;
  bool _sentWinSound = false;

  StreamSubscription<ProtocolMessage>? _msgSub;
  StreamSubscription<bool>? _rematchSub;

  bool get _isAuthoritative =>
      !widget.config.playMode.isMultiplayer ||
      widget.config.localSide == PlayerSide.p1;

  bool get _isClient =>
      widget.config.playMode.isMultiplayer &&
      widget.config.localSide == PlayerSide.p2;

  @override
  void initState() {
    super.initState();
    final rng = math.Random(widget.config.seed);
    _engine = PongEngine(rng);
    _ai = PongAi(rng);

    if (widget.config.playMode.isMultiplayer) {
      _msgSub = widget.session.messageStream.listen(_onNetworkMessage);
      _rematchSub = widget.session.rematchStream.listen((_) {
        if (!mounted) return;
        setState(() => _remoteRematch = true);
        if (_localRematch) _resetMatch();
      });
    }

    _ticker = createTicker(_onTick)..start();
  }

  @override
  void dispose() {
    _ticker?.dispose();
    _msgSub?.cancel();
    _rematchSub?.cancel();
    super.dispose();
  }

  void _onNetworkMessage(ProtocolMessage msg) {
    if (!mounted) return;
    if (msg.type == MessageType.pongInput && _isAuthoritative) {
      final x = (msg.payload['x'] as num?)?.toDouble();
      if (x != null) {
        _remoteClientTargetX = PongEngine.clampPaddleX(x);
      }
    } else if (msg.type == MessageType.pongFrame && _isClient) {
      final prevP1 = _engine.p1Score;
      final prevP2 = _engine.p2Score;
      final frame = PongFrame.fromJson(msg.payload);
      _engine.applyFrame(frame);
      _engine.p2X = _localTargetX;
      _recordTrail();

      if (frame.p1Score != prevP1 || frame.p2Score != prevP2) {
        RetroSfx.play(RetroSound.score);
      }
      if (frame.winner != null && !_sentWinSound) {
        _sentWinSound = true;
        RetroSfx.play(frame.winner == PlayerSide.p2
            ? RetroSound.win
            : RetroSound.lose);
      }
      setState(() {});
    }
  }

  void _onTick(Duration elapsed) {
    if (!mounted) return;
    final prev = _lastElapsed;
    _lastElapsed = elapsed;
    if (prev == null) return;

    final dt = ((elapsed - prev).inMicroseconds / 1000000.0).clamp(0.0, 0.05);
    if (dt <= 0) return;

    if (_isAuthoritative) {
      double? p2Target;
      if (widget.config.playMode == PlayMode.vsCpu) {
        p2Target = _ai.nextPaddleX(
          _engine,
          dt,
          hard: widget.config.difficulty == CpuDifficulty.hard,
        );
      } else if (widget.config.playMode == PlayMode.local2P) {
        p2Target = _localTopTargetX;
      } else {
        p2Target = _remoteClientTargetX;
      }

      final events = _engine.step(
        dt,
        p1TargetX: _localTargetX,
        p2TargetX: p2Target,
      );
      _recordTrail();

      for (final e in events) {
        switch (e) {
          case PongEvent.paddleHit:
            RetroSfx.play(RetroSound.paddle);
          case PongEvent.wallBounce:
            RetroSfx.play(RetroSound.wall);
          case PongEvent.p1Scored:
          case PongEvent.p2Scored:
            RetroSfx.play(RetroSound.score);
        }
      }

      if (_engine.winner != null && !_sentWinSound) {
        _sentWinSound = true;
        final isWin = widget.config.playMode == PlayMode.local2P ||
            _engine.winner == widget.config.localSide;
        RetroSfx.play(isWin ? RetroSound.win : RetroSound.lose);
      }

      if (widget.config.playMode.isMultiplayer) {
        _frameTxAccum += dt;
        if (_frameTxAccum >= 0.033) {
          _frameTxAccum = 0.0;
          widget.session.sendMessage(
            MessageType.pongFrame,
            payload: _engine.toFrame().toJson(),
          );
        }
      }
      setState(() {});
    } else {
      if (_engine.winner == null && _engine.servePause <= 0) {
        _engine.ballX =
            (_engine.ballX + _engine.ballVx * dt * 0.55).clamp(0.02, 0.98);
        _engine.ballY =
            (_engine.ballY + _engine.ballVy * dt * 0.55).clamp(0.02, 0.98);
      }
      _engine.p2X = _localTargetX;
      _recordTrail();

      _inputTxAccum += dt;
      if (_inputTxAccum >= 0.033 && (_localTargetX - _lastSentX).abs() > 0.004) {
        _inputTxAccum = 0.0;
        _lastSentX = _localTargetX;
        widget.session.sendMessage(
          MessageType.pongInput,
          payload: <String, dynamic>{'x': _localTargetX},
        );
      }
      setState(() {});
    }
  }

  void _recordTrail() {
    _trail.add(Offset(_engine.ballX, _engine.ballY));
    if (_trail.length > 8) {
      _trail.removeAt(0);
    }
  }

  void _resetMatch() {
    _engine.resetMatch();
    _trail.clear();
    _localRematch = false;
    _remoteRematch = false;
    _sentWinSound = false;
    if (widget.config.playMode.isMultiplayer && _isAuthoritative) {
      widget.session.sendMessage(
        MessageType.pongFrame,
        payload: _engine.toFrame().toJson(),
      );
    }
    setState(() {});
  }

  void _handleRematch() {
    if (widget.config.playMode.isMultiplayer) {
      setState(() => _localRematch = true);
      widget.session.requestRematch();
      if (_remoteRematch) _resetMatch();
    } else {
      _resetMatch();
    }
  }

  void _handlePointer(Offset localPos, Size courtSize, {int? pointerId}) {
    final normX = PongEngine.clampPaddleX(localPos.dx / courtSize.width);
    final normY = localPos.dy / courtSize.height;

    if (widget.config.playMode == PlayMode.local2P) {
      if (normY < 0.5) {
        _localTopTargetX = normX;
      } else {
        _localTargetX = normX;
      }
    } else {
      _localTargetX = normX;
    }

    if (pointerId != null) {
      _activePointers[pointerId] = localPos;
    }
  }

  GameResultSummary? _buildResult() {
    final w = _engine.winner;
    if (w == null) return null;
    final isWin = widget.config.playMode == PlayMode.local2P ||
        w == widget.config.localSide;
    return GameResultSummary(
      title: widget.config.playMode == PlayMode.local2P
          ? '${widget.config.nameFor(w)} venceu!'
          : (isWin ? 'Vitória no Pong!' : 'Fim de jogo!'),
      subtitle: 'Placar final: ${_engine.p1Score} × ${_engine.p2Score}',
      accentColor:
          w == PlayerSide.p1 ? ArcadeColors.primaryBlue : ArcadeColors.coral,
      isWin: isWin,
      winnerSide: w,
      scoresBySide: <PlayerSide, int>{
        PlayerSide.p1: _engine.p1Score,
        PlayerSide.p2: _engine.p2Score,
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final hint = widget.config.playMode == PlayMode.local2P
        ? 'Arraste nas duas metades da quadra (2 dedos)'
        : 'Deslize o dedo para mover sua barra';

    return GameScaffold(
      session: widget.session,
      config: widget.config,
      turnLabel: 'Até ${PongEngine.targetScore} pts',
      turnColor: ArcadeColors.indigo,
      statusSubtext: hint,
      p1Score: _engine.p1Score,
      p2Score: _engine.p2Score,
      result: _buildResult(),
      waitingRematch: _localRematch && !_remoteRematch,
      onRematch: _handleRematch,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final courtW = math.min(constraints.maxWidth - 24, 440.0);
          final courtH = math.max(240.0, constraints.maxHeight - 20);

          return Center(
            child: Container(
              width: courtW,
              height: courtH,
              decoration: BoxDecoration(
                color: const Color(0xFF131C31),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: const Color(0xFF334155),
                  width: 3,
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x280F172A),
                    blurRadius: 16,
                    offset: Offset(0, 6),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(15),
                child: Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: (e) => _handlePointer(
                      e.localPosition, Size(courtW, courtH),
                      pointerId: e.pointer),
                  onPointerMove: (e) => _handlePointer(
                      e.localPosition, Size(courtW, courtH),
                      pointerId: e.pointer),
                  onPointerUp: (e) => _activePointers.remove(e.pointer),
                  onPointerCancel: (e) => _activePointers.remove(e.pointer),
                  child: CustomPaint(
                    painter: _PongCourtPainter(
                      engine: _engine,
                      trail: _trail,
                      mirrored: _isClient,
                    ),
                    child: const SizedBox.expand(),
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

class _PongCourtPainter extends CustomPainter {
  final PongEngine engine;
  final List<Offset> trail;
  final bool mirrored;

  _PongCourtPainter({
    required this.engine,
    required this.trail,
    required this.mirrored,
  });

  double _mapY(double y) => mirrored ? (1.0 - y) : y;

  @override
  void paint(Canvas canvas, Size size) {
    final linePaint = Paint()
      ..color = const Color(0xFF334155)
      ..strokeWidth = 2;

    // Center circle
    canvas.drawCircle(
      Offset(size.width / 2, size.height / 2),
      size.width * 0.14,
      Paint()
        ..color = const Color(0xFF28354E)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );

    // Dashed center line
    const dashW = 10.0;
    const gap = 8.0;
    for (double x = 12; x < size.width - 12; x += dashW + gap) {
      canvas.drawLine(
        Offset(x, size.height / 2),
        Offset(math.min(x + dashW, size.width - 12), size.height / 2),
        linePaint,
      );
    }

    // Center court score watermarks
    void drawScore(int score, double yFrac, Color color) {
      final tp = TextPainter(
        text: TextSpan(
          text: '$score',
          style: AppTheme.heading(
            fontSize: 38,
            color: color.withValues(alpha: 0.25),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        Offset(size.width / 2 - tp.width / 2, size.height * yFrac - tp.height / 2),
      );
    }

    final bottomScore = mirrored ? engine.p2Score : engine.p1Score;
    final topScore = mirrored ? engine.p1Score : engine.p2Score;
    final bottomColor =
        mirrored ? ArcadeColors.coral : ArcadeColors.primaryBlue;
    final topColor =
        mirrored ? ArcadeColors.primaryBlue : ArcadeColors.coral;

    drawScore(topScore, 0.34, topColor);
    drawScore(bottomScore, 0.66, bottomColor);

    // Paddles
    void drawPaddle(double normX, double normY, Color color) {
      final pw = PongEngine.paddleWidth * size.width;
      final ph = PongEngine.paddleHalfHeight * 2 * size.height;
      final cx = normX * size.width;
      final cy = _mapY(normY) * size.height;
      final rect = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(cx, cy), width: pw, height: ph),
        const Radius.circular(8),
      );
      canvas.drawRRect(rect, Paint()..color = color);
      canvas.drawRRect(
        rect,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.35)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }

    drawPaddle(engine.p1X, PongEngine.p1Y, ArcadeColors.primaryBlue);
    drawPaddle(engine.p2X, PongEngine.p2Y, ArcadeColors.coral);

    // Ball trail
    final r = PongEngine.ballRadius * size.width;
    for (var i = 0; i < trail.length; i++) {
      final pt = trail[i];
      final alpha = ((i + 1) / (trail.length + 1)) * 0.22;
      canvas.drawCircle(
        Offset(pt.dx * size.width, _mapY(pt.dy) * size.height),
        r * (0.55 + 0.35 * (i / math.max(1, trail.length))),
        Paint()..color = Colors.white.withValues(alpha: alpha),
      );
    }

    // Ball
    final bx = engine.ballX * size.width;
    final by = _mapY(engine.ballY) * size.height;
    canvas.drawCircle(
      Offset(bx, by),
      r,
      Paint()..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(covariant _PongCourtPainter oldDelegate) => true;
}
