import '../../core/transport/protocol.dart';

class DotsEdgeMove {
  final bool isHorizontal;
  final int row;
  final int col;

  const DotsEdgeMove({
    required this.isHorizontal,
    required this.row,
    required this.col,
  });
}

class EdgeClaimResult {
  final bool valid;
  final int completedBoxes;
  final bool bonusTurn;
  final PlayerSide? winner;
  final bool isDraw;

  const EdgeClaimResult({
    required this.valid,
    this.completedBoxes = 0,
    this.bonusTurn = false,
    this.winner,
    this.isDraw = false,
  });

  static const EdgeClaimResult invalid = EdgeClaimResult(valid: false);
}

class DotsAndBoxesEngine {
  static const int boxGridSize = 5; // 5x5 boxes = 25 boxes, 6x6 dots
  static const int totalBoxes = boxGridSize * boxGridSize;

  final int playerCount;
  late List<List<int?>> horizontal; // [6][5]
  late List<List<int?>> vertical; // [5][6]
  late List<List<int?>> boxes; // [5][5]
  final List<int> scores;
  final List<int> matchWins;

  int currentPlayerIndex = 0;
  DotsEdgeMove? lastEdge;
  PlayerSide? winner;
  bool isDraw = false;

  DotsAndBoxesEngine({int playerCount = 4})
      : playerCount = playerCount.clamp(2, 4),
        scores = List<int>.filled(4, 0),
        matchWins = List<int>.filled(4, 0) {
    resetRound();
  }

  PlayerSide get currentTurn => PlayerSide.fromIndex(currentPlayerIndex);

  bool get isGameOver => winner != null || isDraw;

  void resetRound() {
    horizontal = List<List<int?>>.generate(
      boxGridSize + 1,
      (_) => List<int?>.filled(boxGridSize, null),
    );
    vertical = List<List<int?>>.generate(
      boxGridSize,
      (_) => List<int?>.filled(boxGridSize + 1, null),
    );
    boxes = List<List<int?>>.generate(
      boxGridSize,
      (_) => List<int?>.filled(boxGridSize, null),
    );
    for (var i = 0; i < 4; i++) {
      scores[i] = 0;
    }
    currentPlayerIndex = 0;
    lastEdge = null;
    winner = null;
    isDraw = false;
  }

  int boxEdgeCount(int br, int bc) {
    var count = 0;
    if (horizontal[br][bc] != null) count++;
    if (horizontal[br + 1][bc] != null) count++;
    if (vertical[br][bc] != null) count++;
    if (vertical[br][bc + 1] != null) count++;
    return count;
  }

  List<DotsEdgeMove> availableEdges() {
    final res = <DotsEdgeMove>[];
    for (var r = 0; r <= boxGridSize; r++) {
      for (var c = 0; c < boxGridSize; c++) {
        if (horizontal[r][c] == null) {
          res.add(DotsEdgeMove(isHorizontal: true, row: r, col: c));
        }
      }
    }
    for (var r = 0; r < boxGridSize; r++) {
      for (var c = 0; c <= boxGridSize; c++) {
        if (vertical[r][c] == null) {
          res.add(DotsEdgeMove(isHorizontal: false, row: r, col: c));
        }
      }
    }
    return res;
  }

  EdgeClaimResult claimEdge({
    required bool isHorizontal,
    required int row,
    required int col,
  }) {
    if (isGameOver) return EdgeClaimResult.invalid;
    if (isHorizontal) {
      if (row < 0 || row > boxGridSize || col < 0 || col >= boxGridSize) {
        return EdgeClaimResult.invalid;
      }
      if (horizontal[row][col] != null) return EdgeClaimResult.invalid;
      horizontal[row][col] = currentPlayerIndex;
    } else {
      if (row < 0 || row >= boxGridSize || col < 0 || col > boxGridSize) {
        return EdgeClaimResult.invalid;
      }
      if (vertical[row][col] != null) return EdgeClaimResult.invalid;
      vertical[row][col] = currentPlayerIndex;
    }

    lastEdge = DotsEdgeMove(isHorizontal: isHorizontal, row: row, col: col);

    var completed = 0;
    void checkBox(int br, int bc) {
      if (br < 0 || br >= boxGridSize || bc < 0 || bc >= boxGridSize) return;
      if (boxes[br][bc] == null && boxEdgeCount(br, bc) == 4) {
        boxes[br][bc] = currentPlayerIndex;
        scores[currentPlayerIndex] += 1;
        completed++;
      }
    }

    if (isHorizontal) {
      checkBox(row - 1, col);
      checkBox(row, col);
    } else {
      checkBox(row, col - 1);
      checkBox(row, col);
    }

    final claimedTotal = scores.take(playerCount).fold<int>(0, (a, b) => a + b);
    if (claimedTotal == totalBoxes) {
      var bestIdx = 0;
      var bestScore = scores[0];
      var tie = false;
      for (var i = 1; i < playerCount; i++) {
        if (scores[i] > bestScore) {
          bestScore = scores[i];
          bestIdx = i;
          tie = false;
        } else if (scores[i] == bestScore) {
          tie = true;
        }
      }
      if (tie) {
        isDraw = true;
      } else {
        winner = PlayerSide.fromIndex(bestIdx);
        matchWins[bestIdx] += 1;
      }
      return EdgeClaimResult(
        valid: true,
        completedBoxes: completed,
        bonusTurn: false,
        winner: winner,
        isDraw: isDraw,
      );
    }

    final bonus = completed > 0;
    if (!bonus) {
      currentPlayerIndex = (currentPlayerIndex + 1) % playerCount;
    }
    return EdgeClaimResult(
      valid: true,
      completedBoxes: completed,
      bonusTurn: bonus,
    );
  }
}
