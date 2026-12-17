import 'dart:math' as math;

import '../../core/transport/protocol.dart';

enum PongEvent {
  paddleHit,
  wallBounce,
  p1Scored,
  p2Scored,
}

class PongFrame {
  final double ballX;
  final double ballY;
  final double ballVx;
  final double ballVy;
  final double p1X;
  final double p2X;
  final int p1Score;
  final int p2Score;
  final double servePause;
  final PlayerSide? winner;

  const PongFrame({
    required this.ballX,
    required this.ballY,
    required this.ballVx,
    required this.ballVy,
    required this.p1X,
    required this.p2X,
    required this.p1Score,
    required this.p2Score,
    required this.servePause,
    this.winner,
  });

  Map<String, dynamic> toJson() => <String, dynamic>{
        'bx': ballX,
        'by': ballY,
        'vx': ballVx,
        'vy': ballVy,
        'p1': p1X,
        'p2': p2X,
        's1': p1Score,
        's2': p2Score,
        'sp': servePause,
        'w': winner?.name,
      };

  factory PongFrame.fromJson(Map<String, dynamic> json) => PongFrame(
        ballX: (json['bx'] as num?)?.toDouble() ?? 0.5,
        ballY: (json['by'] as num?)?.toDouble() ?? 0.5,
        ballVx: (json['vx'] as num?)?.toDouble() ?? 0.0,
        ballVy: (json['vy'] as num?)?.toDouble() ?? 0.0,
        p1X: (json['p1'] as num?)?.toDouble() ?? 0.5,
        p2X: (json['p2'] as num?)?.toDouble() ?? 0.5,
        p1Score: (json['s1'] as num?)?.toInt() ?? 0,
        p2Score: (json['s2'] as num?)?.toInt() ?? 0,
        servePause: (json['sp'] as num?)?.toDouble() ?? 0.0,
        winner: _parseWinner(json['w'] as String?),
      );

  static PlayerSide? _parseWinner(String? raw) {
    if (raw == PlayerSide.p1.name) return PlayerSide.p1;
    if (raw == PlayerSide.p2.name) return PlayerSide.p2;
    return null;
  }
}

class PongEngine {
  static const double paddleWidth = 0.24;
  static const double paddleHalfHeight = 0.015;
  static const double p1Y = 0.91;
  static const double p2Y = 0.09;
  static const double ballRadius = 0.022;
  static const double baseSpeed = 0.68;
  static const double maxSpeed = 1.45;
  static const int targetScore = 7;

  final math.Random _rng;
  double ballX = 0.5;
  double ballY = 0.5;
  double ballVx = 0.0;
  double ballVy = baseSpeed;
  double p1X = 0.5;
  double p2X = 0.5;
  int p1Score = 0;
  int p2Score = 0;
  double servePause = 0.7;
  PlayerSide? winner;

  PongEngine([math.Random? rng]) : _rng = rng ?? math.Random() {
    resetMatch();
  }

  void resetMatch() {
    p1Score = 0;
    p2Score = 0;
    p1X = 0.5;
    p2X = 0.5;
    winner = null;
    _resetBall(towardSide: PlayerSide.p1);
  }

  void _resetBall({required PlayerSide towardSide}) {
    ballX = 0.5;
    ballY = 0.5;
    final dirY = towardSide == PlayerSide.p1 ? 1.0 : -1.0;
    final angle = (_rng.nextDouble() * 0.7 - 0.35);
    ballVx = math.sin(angle) * baseSpeed;
    ballVy = math.cos(angle) * baseSpeed * dirY;
    servePause = 0.65;
  }

  static double clampPaddleX(double x) {
    const minX = paddleWidth / 2;
    const maxX = 1.0 - paddleWidth / 2;
    return x.clamp(minX, maxX);
  }

  List<PongEvent> step(
    double rawDt, {
    double? p1TargetX,
    double? p2TargetX,
  }) {
    final events = <PongEvent>[];
    if (winner != null) return events;

    final dt = rawDt.clamp(0.0, 0.05);
    if (p1TargetX != null) p1X = clampPaddleX(p1TargetX);
    if (p2TargetX != null) p2X = clampPaddleX(p2TargetX);

    if (servePause > 0) {
      servePause = math.max(0.0, servePause - dt);
      return events;
    }

    ballX += ballVx * dt;
    ballY += ballVy * dt;

    // Left / right walls
    if (ballX - ballRadius <= 0) {
      ballX = ballRadius;
      ballVx = ballVx.abs();
      events.add(PongEvent.wallBounce);
    } else if (ballX + ballRadius >= 1.0) {
      ballX = 1.0 - ballRadius;
      ballVx = -ballVx.abs();
      events.add(PongEvent.wallBounce);
    }

    // Bottom paddle (P1)
    if (ballVy > 0 &&
        ballY + ballRadius >= p1Y - paddleHalfHeight &&
        ballY - ballRadius <= p1Y + paddleHalfHeight &&
        (ballX - p1X).abs() <= paddleWidth / 2 + ballRadius * 0.65) {
      ballY = p1Y - paddleHalfHeight - ballRadius;
      _bounceOffPaddle(paddleX: p1X, upward: true);
      events.add(PongEvent.paddleHit);
    }

    // Top paddle (P2)
    if (ballVy < 0 &&
        ballY - ballRadius <= p2Y + paddleHalfHeight &&
        ballY + ballRadius >= p2Y - paddleHalfHeight &&
        (ballX - p2X).abs() <= paddleWidth / 2 + ballRadius * 0.65) {
      ballY = p2Y + paddleHalfHeight + ballRadius;
      _bounceOffPaddle(paddleX: p2X, upward: false);
      events.add(PongEvent.paddleHit);
    }

    // Goals
    if (ballY + ballRadius < 0.0) {
      p1Score++;
      events.add(PongEvent.p1Scored);
      if (p1Score >= targetScore) {
        winner = PlayerSide.p1;
      } else {
        _resetBall(towardSide: PlayerSide.p2);
      }
    } else if (ballY - ballRadius > 1.0) {
      p2Score++;
      events.add(PongEvent.p2Scored);
      if (p2Score >= targetScore) {
        winner = PlayerSide.p2;
      } else {
        _resetBall(towardSide: PlayerSide.p1);
      }
    }

    return events;
  }

  void _bounceOffPaddle({required double paddleX, required bool upward}) {
    final hitOffset =
        ((ballX - paddleX) / (paddleWidth / 2)).clamp(-1.0, 1.0);
    final currentSpeed = math.sqrt(ballVx * ballVx + ballVy * ballVy);
    final nextSpeed = math.min(maxSpeed, currentSpeed * 1.055 + 0.015);
    final maxAngle = 1.05; // ~60 degrees
    final angle = hitOffset * maxAngle;
    ballVx = math.sin(angle) * nextSpeed;
    ballVy = math.cos(angle) * nextSpeed * (upward ? -1.0 : 1.0);
    if (ballVy.abs() < 0.35 * nextSpeed) {
      ballVy = 0.35 * nextSpeed * (upward ? -1.0 : 1.0);
    }
  }

  PongFrame toFrame() => PongFrame(
        ballX: ballX,
        ballY: ballY,
        ballVx: ballVx,
        ballVy: ballVy,
        p1X: p1X,
        p2X: p2X,
        p1Score: p1Score,
        p2Score: p2Score,
        servePause: servePause,
        winner: winner,
      );

  void applyFrame(PongFrame frame) {
    ballX = frame.ballX;
    ballY = frame.ballY;
    ballVx = frame.ballVx;
    ballVy = frame.ballVy;
    p1X = frame.p1X;
    p2X = frame.p2X;
    p1Score = frame.p1Score;
    p2Score = frame.p2Score;
    servePause = frame.servePause;
    winner = frame.winner;
  }
}
