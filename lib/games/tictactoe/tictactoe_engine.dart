import '../../core/transport/protocol.dart';

class TicTacToeEngine {
  static const List<List<int>> winPatterns = <List<int>>[
    <int>[0, 1, 2],
    <int>[3, 4, 5],
    <int>[6, 7, 8],
    <int>[0, 3, 6],
    <int>[1, 4, 7],
    <int>[2, 5, 8],
    <int>[0, 4, 8],
    <int>[2, 4, 6],
  ];

  final List<PlayerSide?> board = List<PlayerSide?>.filled(9, null);
  PlayerSide startingSide = PlayerSide.p1;
  PlayerSide currentTurn = PlayerSide.p1;
  PlayerSide? winner;
  List<int>? winningLine;
  bool isDraw = false;

  int p1Wins = 0;
  int p2Wins = 0;
  int draws = 0;

  bool get isGameOver => winner != null || isDraw;

  List<int> get availableMoves {
    final moves = <int>[];
    for (var i = 0; i < 9; i++) {
      if (board[i] == null) moves.add(i);
    }
    return moves;
  }

  bool play(int index) {
    if (isGameOver || index < 0 || index >= 9 || board[index] != null) {
      return false;
    }
    board[index] = currentTurn;
    _checkOutcome();
    if (!isGameOver) {
      currentTurn = currentTurn.opponent;
    }
    return true;
  }

  void _checkOutcome() {
    for (final line in winPatterns) {
      final a = board[line[0]];
      final b = board[line[1]];
      final c = board[line[2]];
      if (a != null && a == b && a == c) {
        winner = a;
        winningLine = line;
        if (a == PlayerSide.p1) {
          p1Wins++;
        } else {
          p2Wins++;
        }
        return;
      }
    }
    if (!board.contains(null)) {
      isDraw = true;
      draws++;
    }
  }

  void resetRound({bool alternateStarter = true}) {
    for (var i = 0; i < 9; i++) {
      board[i] = null;
    }
    if (alternateStarter) {
      startingSide = startingSide.opponent;
    }
    currentTurn = startingSide;
    winner = null;
    winningLine = null;
    isDraw = false;
  }
}
