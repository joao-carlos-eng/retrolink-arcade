import 'dart:math' as math;

import '../../core/transport/protocol.dart';
import 'checkers_engine.dart';

class CheckersAi {
  final math.Random _rng;

  CheckersAi([math.Random? rng]) : _rng = rng ?? math.Random();

  CheckersMove? chooseMove(CheckersEngine engine, {bool hard = true}) {
    final moves = engine.legalMoves();
    if (moves.isEmpty) return null;
    if (moves.length == 1) return moves.first;

    final maxDepth = hard ? 4 : 2;
    final maximizingSide = engine.currentTurn;

    var bestScore = -1000000;
    final bestMoves = <CheckersMove>[];

    for (final move in moves) {
      final sim = CheckersEngine.clone(engine);
      sim.applyMove(move.fromR, move.fromC, move.toR, move.toC);
      final score = _minimax(
        sim,
        depth: maxDepth - 1,
        alpha: -1000000,
        beta: 1000000,
        maximizingSide: maximizingSide,
      );
      if (score > bestScore) {
        bestScore = score;
        bestMoves
          ..clear()
          ..add(move);
      } else if (score == bestScore) {
        bestMoves.add(move);
      }
    }

    if (!hard && _rng.nextDouble() < 0.25) {
      return moves[_rng.nextInt(moves.length)];
    }
    return bestMoves[_rng.nextInt(bestMoves.length)];
  }

  int _minimax(
    CheckersEngine state, {
    required int depth,
    required int alpha,
    required int beta,
    required PlayerSide maximizingSide,
  }) {
    if (state.isGameOver || depth <= 0) {
      return _evaluate(state, maximizingSide, depth);
    }

    final moves = state.legalMoves();
    if (moves.isEmpty) {
      return _evaluate(state, maximizingSide, depth);
    }

    final isMax = state.currentTurn == maximizingSide;
    var a = alpha;
    var b = beta;

    if (isMax) {
      var best = -1000000;
      for (final m in moves) {
        final next = CheckersEngine.clone(state);
        next.applyMove(m.fromR, m.fromC, m.toR, m.toC);
        final val = _minimax(
          next,
          depth: next.currentTurn == state.currentTurn ? depth : depth - 1,
          alpha: a,
          beta: b,
          maximizingSide: maximizingSide,
        );
        if (val > best) best = val;
        if (best > a) a = best;
        if (a >= b) break;
      }
      return best;
    } else {
      var best = 1000000;
      for (final m in moves) {
        final next = CheckersEngine.clone(state);
        next.applyMove(m.fromR, m.fromC, m.toR, m.toC);
        final val = _minimax(
          next,
          depth: next.currentTurn == state.currentTurn ? depth : depth - 1,
          alpha: a,
          beta: b,
          maximizingSide: maximizingSide,
        );
        if (val < best) best = val;
        if (best < b) b = best;
        if (a >= b) break;
      }
      return best;
    }
  }

  int _evaluate(CheckersEngine state, PlayerSide maximizingSide, int depth) {
    if (state.winner == maximizingSide) return 50000 + depth * 50;
    if (state.winner == maximizingSide.opponent) return -50000 - depth * 50;
    if (state.isDraw) return 0;

    var score = 0;
    for (var r = 0; r < CheckersEngine.size; r++) {
      for (var c = 0; c < CheckersEngine.size; c++) {
        final p = state.board[r][c];
        if (p == null) continue;
        final base = p.isKing ? 330 : 100;
        final centerBonus = (c >= 2 && c <= 5 && r >= 2 && r <= 5) ? 14 : 0;
        final adv = p.isKing
            ? 0
            : (p.side == PlayerSide.p1 ? (7 - r) * 6 : r * 6);
        final total = base + centerBonus + adv;
        if (p.side == maximizingSide) {
          score += total;
        } else {
          score -= total;
        }
      }
    }
    return score;
  }
}
