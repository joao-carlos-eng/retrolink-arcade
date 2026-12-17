import '../../core/transport/protocol.dart';

class BoardCoord {
  final int row;
  final int col;

  const BoardCoord(this.row, this.col);
}

class LudoRollResult {
  final int value;
  final List<int> legalPawns;
  final bool threeSixesForfeited;
  final bool autoPassed;

  const LudoRollResult({
    required this.value,
    required this.legalPawns,
    this.threeSixesForfeited = false,
    this.autoPassed = false,
  });
}

class LudoMoveResult {
  final bool moved;
  final int pawnIndex;
  final int fromProgress;
  final int toProgress;
  final int capturedCount;
  final bool finishedNow;
  final bool bonusRoll;
  final PlayerSide? winner;

  const LudoMoveResult({
    required this.moved,
    required this.pawnIndex,
    required this.fromProgress,
    required this.toProgress,
    this.capturedCount = 0,
    this.finishedNow = false,
    this.bonusRoll = false,
    this.winner,
  });

  static const LudoMoveResult invalid = LudoMoveResult(
    moved: false,
    pawnIndex: -1,
    fromProgress: -1,
    toProgress: -1,
  );
}

class LudoEngine {
  static const int pawnsPerPlayer = 4;
  static const int finishProgress = 56;

  static const Set<int> safeTrackIndices = <int>{0, 8, 13, 21, 26, 34, 39, 47};
  static const List<int> startTrackByCorner = <int>[0, 13, 26, 39];

  // Exact 52-cell clockwise outer loop on a 15x15 Ludo board.
  static const List<BoardCoord> mainTrackCoords = <BoardCoord>[
    BoardCoord(6, 1), // 0: P1 / Corner 0 start (safe)
    BoardCoord(6, 2),
    BoardCoord(6, 3),
    BoardCoord(6, 4),
    BoardCoord(6, 5),
    BoardCoord(5, 6),
    BoardCoord(4, 6),
    BoardCoord(3, 6),
    BoardCoord(2, 6), // 8: star (safe)
    BoardCoord(1, 6),
    BoardCoord(0, 6),
    BoardCoord(0, 7),
    BoardCoord(0, 8),
    BoardCoord(1, 8), // 13: Corner 1 start (safe)
    BoardCoord(2, 8),
    BoardCoord(3, 8),
    BoardCoord(4, 8),
    BoardCoord(5, 8),
    BoardCoord(6, 9),
    BoardCoord(6, 10),
    BoardCoord(6, 11),
    BoardCoord(6, 12), // 21: star (safe)
    BoardCoord(6, 13),
    BoardCoord(6, 14),
    BoardCoord(7, 14),
    BoardCoord(8, 14),
    BoardCoord(8, 13), // 26: Corner 2 start (safe)
    BoardCoord(8, 12),
    BoardCoord(8, 11),
    BoardCoord(8, 10),
    BoardCoord(8, 9),
    BoardCoord(9, 8),
    BoardCoord(10, 8),
    BoardCoord(11, 8),
    BoardCoord(12, 8), // 34: star (safe)
    BoardCoord(13, 8),
    BoardCoord(14, 8),
    BoardCoord(14, 7),
    BoardCoord(14, 6),
    BoardCoord(13, 6), // 39: Corner 3 start (safe)
    BoardCoord(12, 6),
    BoardCoord(11, 6),
    BoardCoord(10, 6),
    BoardCoord(9, 6),
    BoardCoord(8, 5),
    BoardCoord(8, 4),
    BoardCoord(8, 3),
    BoardCoord(8, 2), // 47: star (safe)
    BoardCoord(8, 1),
    BoardCoord(8, 0),
    BoardCoord(7, 0),
    BoardCoord(6, 0),
  ];

  // Home stretch (5 cells) indexed by corner 0..3.
  static const List<List<BoardCoord>> homeColumnCoordsByCorner =
      <List<BoardCoord>>[
    <BoardCoord>[
      BoardCoord(7, 1),
      BoardCoord(7, 2),
      BoardCoord(7, 3),
      BoardCoord(7, 4),
      BoardCoord(7, 5),
    ],
    <BoardCoord>[
      BoardCoord(1, 7),
      BoardCoord(2, 7),
      BoardCoord(3, 7),
      BoardCoord(4, 7),
      BoardCoord(5, 7),
    ],
    <BoardCoord>[
      BoardCoord(7, 13),
      BoardCoord(7, 12),
      BoardCoord(7, 11),
      BoardCoord(7, 10),
      BoardCoord(7, 9),
    ],
    <BoardCoord>[
      BoardCoord(13, 7),
      BoardCoord(12, 7),
      BoardCoord(11, 7),
      BoardCoord(10, 7),
      BoardCoord(9, 7),
    ],
  ];

  // Fractional center coordinates (row, col) for each corner yard's 4 pawn pads.
  static const List<List<({double row, double col})>> yardCentersByCorner =
      <List<({double row, double col})>>[
    <({double row, double col})>[
      (row: 1.85, col: 1.85),
      (row: 1.85, col: 3.15),
      (row: 3.15, col: 1.85),
      (row: 3.15, col: 3.15),
    ],
    <({double row, double col})>[
      (row: 1.85, col: 10.85),
      (row: 1.85, col: 12.15),
      (row: 3.15, col: 10.85),
      (row: 3.15, col: 12.15),
    ],
    <({double row, double col})>[
      (row: 10.85, col: 10.85),
      (row: 10.85, col: 12.15),
      (row: 12.15, col: 10.85),
      (row: 12.15, col: 12.15),
    ],
    <({double row, double col})>[
      (row: 10.85, col: 1.85),
      (row: 10.85, col: 3.15),
      (row: 12.15, col: 1.85),
      (row: 12.15, col: 3.15),
    ],
  ];

  // Fractional center of home finish triangle per corner.
  static const List<({double row, double col})> finishCentersByCorner =
      <({double row, double col})>[
    (row: 7.0, col: 6.15),
    (row: 6.15, col: 7.0),
    (row: 7.0, col: 7.85),
    (row: 7.85, col: 7.0),
  ];

  final int playerCount;
  late List<List<int>> pawnProgress;
  late List<int> cornerForPlayer;
  final List<int> matchWins;

  int currentPlayerIndex = 0;
  int? diceValue;
  int consecutiveSixes = 0;
  int? lastRollValue;
  PlayerSide? winner;
  String statusMessage = 'Rode o dado para começar!';

  LudoEngine({int playerCount = 4})
      : playerCount = playerCount.clamp(2, 4),
        matchWins = List<int>.filled(4, 0) {
    resetRound();
  }

  PlayerSide get currentTurn => PlayerSide.fromIndex(currentPlayerIndex);

  bool get isGameOver => winner != null;

  bool get needsRoll => diceValue == null && !isGameOver;

  int cornerOf(int playerIndex) => cornerForPlayer[playerIndex];

  static List<int> _cornersForCount(int count) {
    if (count == 2) return <int>[0, 2];
    if (count == 3) return <int>[0, 1, 2];
    return <int>[0, 1, 2, 3];
  }

  void resetRound() {
    cornerForPlayer = _cornersForCount(playerCount);
    pawnProgress = List<List<int>>.generate(
      playerCount,
      (_) => List<int>.filled(pawnsPerPlayer, -1),
    );
    currentPlayerIndex = 0;
    diceValue = null;
    consecutiveSixes = 0;
    lastRollValue = null;
    winner = null;
    statusMessage = 'Tire 6 para sair da base!';
  }

  int finishedCount(int playerIndex) =>
      pawnProgress[playerIndex].where((p) => p == finishProgress).length;

  int? globalTrackIndex(int playerIndex, int progress) {
    if (progress < 0 || progress > 50) return null;
    final start = startTrackByCorner[cornerForPlayer[playerIndex]];
    return (start + progress) % mainTrackCoords.length;
  }

  ({double row, double col}) pawnBoardCenter(int playerIndex, int pawnIndex) {
    final corner = cornerForPlayer[playerIndex];
    final prog = pawnProgress[playerIndex][pawnIndex];
    if (prog < 0) {
      return yardCentersByCorner[corner][pawnIndex];
    }
    if (prog <= 50) {
      final idx = globalTrackIndex(playerIndex, prog)!;
      final coord = mainTrackCoords[idx];
      return (row: coord.row.toDouble(), col: coord.col.toDouble());
    }
    if (prog <= 55) {
      final coord = homeColumnCoordsByCorner[corner][prog - 51];
      return (row: coord.row.toDouble(), col: coord.col.toDouble());
    }
    return finishCentersByCorner[corner];
  }

  List<int> legalPawnIndices([int? playerIdx, int? roll]) {
    final pIdx = playerIdx ?? currentPlayerIndex;
    final r = roll ?? diceValue;
    if (r == null || isGameOver) return const <int>[];
    final res = <int>[];
    for (var i = 0; i < pawnsPerPlayer; i++) {
      final prog = pawnProgress[pIdx][i];
      if (prog == -1) {
        if (r == 6) res.add(i);
      } else if (prog < finishProgress && prog + r <= finishProgress) {
        res.add(i);
      }
    }
    return res;
  }

  bool isCaptureMove(int playerIdx, int pawnIdx, int roll) {
    final prog = pawnProgress[playerIdx][pawnIdx];
    final target = prog == -1 ? 0 : prog + roll;
    if (target < 0 || target > 50) return false;
    final targetGlobal = globalTrackIndex(playerIdx, target);
    if (targetGlobal == null || safeTrackIndices.contains(targetGlobal)) {
      return false;
    }
    for (var opp = 0; opp < playerCount; opp++) {
      if (opp == playerIdx) continue;
      for (var j = 0; j < pawnsPerPlayer; j++) {
        if (globalTrackIndex(opp, pawnProgress[opp][j]) == targetGlobal) {
          return true;
        }
      }
    }
    return false;
  }

  LudoRollResult rollDice(int value) {
    if (value < 1 || value > 6 || !needsRoll) {
      return LudoRollResult(value: value, legalPawns: const <int>[]);
    }

    lastRollValue = value;
    if (value == 6) {
      consecutiveSixes += 1;
      if (consecutiveSixes >= 3) {
        diceValue = null;
        consecutiveSixes = 0;
        currentPlayerIndex = (currentPlayerIndex + 1) % playerCount;
        statusMessage = 'Três 6 seguidos! Passou a vez.';
        return LudoRollResult(
          value: value,
          legalPawns: const <int>[],
          threeSixesForfeited: true,
          autoPassed: true,
        );
      }
    } else {
      consecutiveSixes = 0;
    }

    diceValue = value;
    final legal = legalPawnIndices(currentPlayerIndex, value);
    if (legal.isEmpty) {
      diceValue = null;
      consecutiveSixes = 0;
      currentPlayerIndex = (currentPlayerIndex + 1) % playerCount;
      statusMessage = 'Tirou $value — sem jogada disponível.';
      return LudoRollResult(
        value: value,
        legalPawns: const <int>[],
        autoPassed: true,
      );
    }

    statusMessage = legal.length == 1
        ? 'Tirou $value — toque no peão destacado!'
        : 'Tirou $value — escolha qual peão mover!';
    return LudoRollResult(value: value, legalPawns: legal);
  }

  LudoMoveResult movePawn(int pawnIndex) {
    final roll = diceValue;
    if (roll == null || isGameOver) return LudoMoveResult.invalid;
    if (pawnIndex < 0 || pawnIndex >= pawnsPerPlayer) {
      return LudoMoveResult.invalid;
    }

    final prog = pawnProgress[currentPlayerIndex][pawnIndex];
    if (prog == -1 && roll != 6) return LudoMoveResult.invalid;
    if (prog >= finishProgress) return LudoMoveResult.invalid;

    final nextProg = prog == -1 ? 0 : prog + roll;
    if (nextProg > finishProgress) return LudoMoveResult.invalid;

    pawnProgress[currentPlayerIndex][pawnIndex] = nextProg;

    var capturedCount = 0;
    if (nextProg <= 50) {
      final targetGlobal = globalTrackIndex(currentPlayerIndex, nextProg);
      if (targetGlobal != null && !safeTrackIndices.contains(targetGlobal)) {
        for (var opp = 0; opp < playerCount; opp++) {
          if (opp == currentPlayerIndex) continue;
          for (var j = 0; j < pawnsPerPlayer; j++) {
            if (globalTrackIndex(opp, pawnProgress[opp][j]) == targetGlobal) {
              pawnProgress[opp][j] = -1;
              capturedCount++;
            }
          }
        }
      }
    }

    final finishedNow = nextProg == finishProgress;
    diceValue = null;

    if (pawnProgress[currentPlayerIndex].every((p) => p == finishProgress)) {
      winner = PlayerSide.fromIndex(currentPlayerIndex);
      matchWins[currentPlayerIndex] += 1;
      statusMessage = 'Todos os 4 peões chegaram ao centro!';
      return LudoMoveResult(
        moved: true,
        pawnIndex: pawnIndex,
        fromProgress: prog,
        toProgress: nextProg,
        capturedCount: capturedCount,
        finishedNow: finishedNow,
        winner: winner,
      );
    }

    final bonusRoll = roll == 6 || capturedCount > 0 || finishedNow;
    if (!bonusRoll) {
      consecutiveSixes = 0;
      currentPlayerIndex = (currentPlayerIndex + 1) % playerCount;
      statusMessage = 'Vez do próximo jogador!';
    } else if (capturedCount > 0) {
      statusMessage = 'Capturou! Ganhou uma jogada bônus!';
    } else if (finishedNow) {
      statusMessage = 'Peão chegou ao centro! Jogue de novo!';
    } else {
      statusMessage = 'Tirou 6! Jogue o dado novamente!';
    }

    return LudoMoveResult(
      moved: true,
      pawnIndex: pawnIndex,
      fromProgress: prog,
      toProgress: nextProg,
      capturedCount: capturedCount,
      finishedNow: finishedNow,
      bonusRoll: bonusRoll,
    );
  }
}
