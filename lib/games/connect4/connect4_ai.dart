import 'dart:math' as math;

import '../../core/transport/protocol.dart';
import 'connect4_engine.dart';

class Connect4Ai {
  final math.Random _rng;

  Connect4Ai([math.Random? rng]) : _rng = rng ?? math.Random();

  int chooseColumn(Connect4Engine engine, {bool hard = true}) {
    final valid = engine.validColumns;
    if (valid.isEmpty) return -1;
    if (valid.length == 1) return valid.first;

    final aiSide = engine.currentTurn;
    final depth = hard ? 5 : 2;

    // Immediate winning move shortcut.
    for (final col in valid) {
      final sim = Connect4Engine.clone(engine);
      sim.drop(col);
      if (sim.winner == aiSide) return col;
    }

    var bestScore = -10000000;
    final bestCols = <int>[];

    for (final col in valid) {
      final sim = Connect4Engine.clone(engine);
      sim.drop(col);
      final score = _minimax(
        sim,
        depth: depth - 1,
        alpha: -10000000,
        beta: 10000000,
        maximizingSide: aiSide,
      );
      if (score > bestScore) {
        bestScore = score;
        bestCols
          ..clear()
          ..add(col);
      } else if (score == bestScore) {
        bestCols.add(col);
      }
    }

    if (!hard && _rng.nextDouble() < 0.25) {
      return valid[_rng.nextInt(valid.length)];
    }
    return bestCols[_rng.nextInt(bestCols.length)];
  }

  int _minimax(
    Connect4Engine state, {
    required int depth,
    required int alpha,
    required int beta,
    required PlayerSide maximizingSide,
  }) {
    if (state.isGameOver || depth <= 0) {
      return _evaluate(state, maximizingSide, depth);
    }

    final valid = state.validColumns;
    final isMax = state.currentTurn == maximizingSide;
    var a = alpha;
    var b = beta;

    if (isMax) {
      var best = -10000000;
      for (final col in valid) {
        final next = Connect4Engine.clone(state);
        next.drop(col);
        final val = _minimax(
          next,
          depth: depth - 1,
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
      var best = 10000000;
      for (final col in valid) {
        final next = Connect4Engine.clone(state);
        next.drop(col);
        final val = _minimax(
          next,
          depth: depth - 1,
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

  int _evaluate(Connect4Engine state, PlayerSide aiSide, int depth) {
    if (state.winner == aiSide) return 1000000 + depth * 100;
    if (state.winner == aiSide.opponent) return -1000000 - depth * 100;
    if (state.isDraw) return 0;

    var score = 0;
    // Center column preference
    for (var r = 0; r < Connect4Engine.rows; r++) {
      final cell = state.grid[r][3];
      if (cell == aiSide) {
        score += 4;
      } else if (cell == aiSide.opponent) {
        score -= 4;
      }
    }

    int scoreWindow(List<PlayerSide?> window) {
      var aiCount = 0;
      var oppCount = 0;
      var empty = 0;
      for (final cell in window) {
        if (cell == aiSide) {
          aiCount++;
        } else if (cell == aiSide.opponent) {
          oppCount++;
        } else {
          empty++;
        }
      }
      if (aiCount == 3 && empty == 1) return 18;
      if (aiCount == 2 && empty == 2) return 4;
      if (oppCount == 3 && empty == 1) return -22;
      if (oppCount == 2 && empty == 2) return -4;
      return 0;
    }

    // Horizontal
    for (var r = 0; r < Connect4Engine.rows; r++) {
      for (var c = 0; c <= Connect4Engine.cols - 4; c++) {
        score += scoreWindow([
          state.grid[r][c],
          state.grid[r][c + 1],
          state.grid[r][c + 2],
          state.grid[r][c + 3],
        ]);
      }
    }
    // Vertical
    for (var c = 0; c < Connect4Engine.cols; c++) {
      for (var r = 0; r <= Connect4Engine.rows - 4; r++) {
        score += scoreWindow([
          state.grid[r][c],
          state.grid[r + 1][c],
          state.grid[r + 2][c],
          state.grid[r + 3][c],
        ]);
      }
    }
    // Diagonal down-right
    for (var r = 0; r <= Connect4Engine.rows - 4; r++) {
      for (var c = 0; c <= Connect4Engine.cols - 4; c++) {
        score += scoreWindow([
          state.grid[r][c],
          state.grid[r + 1][c + 1],
          state.grid[r + 2][c + 2],
          state.grid[r + 3][c + 3],
        ]);
      }
    }
    // Diagonal up-right
    for (var r = 3; r < Connect4Engine.rows; r++) {
      for (var c = 0; c <= Connect4Engine.cols - 4; c++) {
        score += scoreWindow([
          state.grid[r][c],
          state.grid[r - 1][c + 1],
          state.grid[r - 2][c + 2],
          state.grid[r - 3][c + 3],
        ]);
      }
    }

    return score;
  }
}
