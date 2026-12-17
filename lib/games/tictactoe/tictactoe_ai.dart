import 'dart:math' as math;

import '../../core/transport/protocol.dart';
import 'tictactoe_engine.dart';

class TicTacToeAi {
  final math.Random _rng;

  TicTacToeAi([math.Random? rng]) : _rng = rng ?? math.Random();

  int chooseMove(TicTacToeEngine engine, {bool hard = true}) {
    final open = engine.availableMoves;
    if (open.isEmpty) return -1;

    if (!hard && _rng.nextDouble() < 0.35) {
      return open[_rng.nextInt(open.length)];
    }

    final aiSide = engine.currentTurn;
    final boardCopy = List<PlayerSide?>.from(engine.board);

    var bestScore = -1000;
    final bestMoves = <int>[];

    for (final idx in open) {
      boardCopy[idx] = aiSide;
      final score = _minimax(boardCopy, 0, false, aiSide);
      boardCopy[idx] = null;
      if (score > bestScore) {
        bestScore = score;
        bestMoves
          ..clear()
          ..add(idx);
      } else if (score == bestScore) {
        bestMoves.add(idx);
      }
    }
    return bestMoves[_rng.nextInt(bestMoves.length)];
  }

  int _minimax(
    List<PlayerSide?> board,
    int depth,
    bool isMaximizing,
    PlayerSide aiSide,
  ) {
    final w = _winnerOf(board);
    if (w == aiSide) return 20 - depth;
    if (w == aiSide.opponent) return depth - 20;
    if (!board.contains(null)) return 0;

    final current = isMaximizing ? aiSide : aiSide.opponent;
    var best = isMaximizing ? -1000 : 1000;

    for (var i = 0; i < 9; i++) {
      if (board[i] != null) continue;
      board[i] = current;
      final score = _minimax(board, depth + 1, !isMaximizing, aiSide);
      board[i] = null;
      if (isMaximizing) {
        if (score > best) best = score;
      } else {
        if (score < best) best = score;
      }
    }
    return best;
  }

  PlayerSide? _winnerOf(List<PlayerSide?> b) {
    for (final p in TicTacToeEngine.winPatterns) {
      final a = b[p[0]];
      if (a != null && a == b[p[1]] && a == b[p[2]]) {
        return a;
      }
    }
    return null;
  }
}
