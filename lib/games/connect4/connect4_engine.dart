import '../../core/transport/protocol.dart';

class Connect4Cell {
  final int r;
  final int c;

  const Connect4Cell(this.r, this.c);

  @override
  bool operator ==(Object other) =>
      other is Connect4Cell && other.r == r && other.c == c;

  @override
  int get hashCode => Object.hash(r, c);
}

class Connect4Engine {
  static const int rows = 6;
  static const int cols = 7;

  late List<List<PlayerSide?>> grid;
  PlayerSide startingSide = PlayerSide.p1;
  PlayerSide currentTurn = PlayerSide.p1;
  PlayerSide? winner;
  List<Connect4Cell> winningCells = const <Connect4Cell>[];
  bool isDraw = false;

  int p1Wins = 0;
  int p2Wins = 0;

  Connect4Engine() {
    grid = List<List<PlayerSide?>>.generate(
      rows,
      (_) => List<PlayerSide?>.filled(cols, null),
    );
  }

  Connect4Engine.clone(Connect4Engine other) {
    grid = List<List<PlayerSide?>>.generate(
      rows,
      (r) => List<PlayerSide?>.from(other.grid[r]),
    );
    startingSide = other.startingSide;
    currentTurn = other.currentTurn;
    winner = other.winner;
    winningCells = List<Connect4Cell>.from(other.winningCells);
    isDraw = other.isDraw;
    p1Wins = other.p1Wins;
    p2Wins = other.p2Wins;
  }

  bool get isGameOver => winner != null || isDraw;

  bool canDrop(int col) =>
      !isGameOver && col >= 0 && col < cols && grid[0][col] == null;

  List<int> get validColumns {
    final res = <int>[];
    for (final col in const <int>[3, 2, 4, 1, 5, 0, 6]) {
      if (canDrop(col)) res.add(col);
    }
    return res;
  }

  int? landingRow(int col) {
    if (col < 0 || col >= cols) return null;
    for (var r = rows - 1; r >= 0; r--) {
      if (grid[r][col] == null) return r;
    }
    return null;
  }

  Connect4Cell? drop(int col) {
    if (!canDrop(col)) return null;
    final row = landingRow(col);
    if (row == null) return null;
    grid[row][col] = currentTurn;
    final placed = Connect4Cell(row, col);

    final winLine = _findWinAround(row, col, currentTurn);
    if (winLine.isNotEmpty) {
      winner = currentTurn;
      winningCells = winLine;
      if (currentTurn == PlayerSide.p1) {
        p1Wins++;
      } else {
        p2Wins++;
      }
      return placed;
    }

    var full = true;
    for (var c = 0; c < cols; c++) {
      if (grid[0][c] == null) {
        full = false;
        break;
      }
    }
    if (full) {
      isDraw = true;
    } else {
      currentTurn = currentTurn.opponent;
    }
    return placed;
  }

  List<Connect4Cell> _findWinAround(int r, int c, PlayerSide side) {
    const dirs = <(int, int)>[
      (0, 1),
      (1, 0),
      (1, 1),
      (1, -1),
    ];

    for (final d in dirs) {
      final line = <Connect4Cell>[Connect4Cell(r, c)];
      for (final sign in const <int>[-1, 1]) {
        var nr = r + d.$1 * sign;
        var nc = c + d.$2 * sign;
        while (nr >= 0 &&
            nr < rows &&
            nc >= 0 &&
            nc < cols &&
            grid[nr][nc] == side) {
          line.add(Connect4Cell(nr, nc));
          nr += d.$1 * sign;
          nc += d.$2 * sign;
        }
      }
      if (line.length >= 4) {
        return line;
      }
    }
    return const <Connect4Cell>[];
  }

  void resetRound({bool alternateStarter = true}) {
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < cols; c++) {
        grid[r][c] = null;
      }
    }
    if (alternateStarter) {
      startingSide = startingSide.opponent;
    }
    currentTurn = startingSide;
    winner = null;
    winningCells = const <Connect4Cell>[];
    isDraw = false;
  }
}
