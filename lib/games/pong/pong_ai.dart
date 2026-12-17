import 'dart:math' as math;

import 'pong_engine.dart';

class PongAi {
  final math.Random _rng;
  double _reactionOffset = 0.0;
  double _jitterTimer = 0.0;

  PongAi([math.Random? rng]) : _rng = rng ?? math.Random();

  double nextPaddleX(PongEngine engine, double dt, {bool hard = true}) {
    _jitterTimer += dt;
    if (_jitterTimer >= 0.45) {
      _jitterTimer = 0.0;
      final spread = hard ? 0.04 : 0.09;
      _reactionOffset = (_rng.nextDouble() * 2 - 1) * spread;
    }

    final target = engine.ballVy < 0
        ? (engine.ballX + _reactionOffset)
        : 0.5;
    final maxSpeed = hard ? 0.98 : 0.68;
    final maxStep = maxSpeed * dt.clamp(0.0, 0.05);
    final diff = target - engine.p2X;
    if (diff.abs() <= maxStep) {
      return PongEngine.clampPaddleX(target);
    }
    return PongEngine.clampPaddleX(engine.p2X + diff.sign * maxStep);
  }
}
