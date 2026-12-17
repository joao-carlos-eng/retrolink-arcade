import 'dart:math' as math;

import 'ludo_engine.dart';

class LudoAi {
  final math.Random _rng;

  LudoAi([math.Random? rng]) : _rng = rng ?? math.Random();

  int rollValue() => _rng.nextInt(6) + 1;

  int choosePawn(LudoEngine engine, {bool hard = true}) {
    final pIdx = engine.currentPlayerIndex;
    final roll = engine.diceValue;
    if (roll == null) return -1;
    final legal = engine.legalPawnIndices(pIdx, roll);
    if (legal.isEmpty) return -1;
    if (legal.length == 1) return legal.first;
    if (!hard) {
      return legal[_rng.nextInt(legal.length)];
    }

    var bestPawn = legal.first;
    var bestScore = -10000;

    for (final pawnIdx in legal) {
      final prog = engine.pawnProgress[pIdx][pawnIdx];
      final target = prog == -1 ? 0 : prog + roll;
      var score = 0;

      if (target == LudoEngine.finishProgress) {
        score += 1000;
      }
      if (engine.isCaptureMove(pIdx, pawnIdx, roll)) {
        score += 800;
      }
      if (prog == -1) {
        score += 550;
      }
      if (prog <= 50 && target > 50) {
        score += 480;
      }
      final targetGlobal = engine.globalTrackIndex(pIdx, target);
      if (targetGlobal != null &&
          LudoEngine.safeTrackIndices.contains(targetGlobal)) {
        score += 220;
      }
      final curGlobal = prog >= 0 && prog <= 50
          ? engine.globalTrackIndex(pIdx, prog)
          : null;
      if (curGlobal != null &&
          !LudoEngine.safeTrackIndices.contains(curGlobal)) {
        score += 90;
      }
      score += target * 3;
      if (score > bestScore) {
        bestScore = score;
        bestPawn = pawnIdx;
      }
    }
    return bestPawn;
  }
}
