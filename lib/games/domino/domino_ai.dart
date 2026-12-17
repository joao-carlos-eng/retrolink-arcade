import 'dart:math' as math;

import 'domino_engine.dart';

class DominoAiAction {
  final String type; // 'play', 'draw', 'pass'
  final String? tileId;
  final bool onLeft;

  const DominoAiAction.play(this.tileId, {required this.onLeft})
      : type = 'play';
  const DominoAiAction.draw()
      : type = 'draw',
        tileId = null,
        onLeft = true;
  const DominoAiAction.pass()
      : type = 'pass',
        tileId = null,
        onLeft = true;
}

class DominoAi {
  final math.Random _rng;

  DominoAi([math.Random? rng]) : _rng = rng ?? math.Random();

  DominoAiAction chooseAction(DominoEngine engine, {bool hard = true}) {
    final moves = engine.legalMoves();
    if (moves.isEmpty) {
      if (engine.boneyard.isNotEmpty) {
        return const DominoAiAction.draw();
      }
      return const DominoAiAction.pass();
    }

    if (!hard) {
      final pick = moves[_rng.nextInt(moves.length)];
      final onLeft = pick.canLeft && (!pick.canRight || _rng.nextBool());
      return DominoAiAction.play(pick.tile.id, onLeft: onLeft);
    }

    final hand = engine.hands[engine.currentPlayerIndex];
    final pipFreq = List<int>.filled(7, 0);
    for (final t in hand) {
      pipFreq[t.a] += 1;
      if (t.b != t.a) pipFreq[t.b] += 1;
    }

    DominoAiAction best = DominoAiAction.play(
      moves.first.tile.id,
      onLeft: moves.first.canLeft,
    );
    var bestScore = -10000;

    for (final m in moves) {
      final sides = <bool>[
        if (m.canLeft) true,
        if (m.canRight) false,
      ];
      for (final onLeft in sides) {
        var score = m.tile.pipSum * 10;
        if (m.tile.isDouble) score += 25;
        if (engine.chain.isNotEmpty) {
          final target = onLeft ? engine.leftEnd! : engine.rightEnd!;
          final newEnd = m.tile.a == target ? m.tile.b : m.tile.a;
          score += pipFreq[newEnd] * 6;
        }
        if (score > bestScore) {
          bestScore = score;
          best = DominoAiAction.play(m.tile.id, onLeft: onLeft);
        }
      }
    }

    return best;
  }
}
