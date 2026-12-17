import '../../core/transport/protocol.dart';

class CheckersPiece {
  final PlayerSide side;
  final bool isKing;

  const CheckersPiece({
    required this.side,
    this.isKing = false,
  });

  CheckersPiece promoted() => CheckersPiece(side: side, isKing: true);
}

class BoardPos {
  final int r;
  final int c;

  const BoardPos(this.r, this.c);

  @override
  bool operator ==(Object other) =>
      other is BoardPos && other.r == r && other.c == c;

  @override
  int get hashCode => Object.hash(r, c);
}

class CheckersMove {
  final int fromR;
  final int fromC;
  final int toR;
  final int toC;
  final int? capturedR;
  final int? capturedC;

  const CheckersMove({
    required this.fromR,
    required this.fromC,
    required this.toR,
    required this.toC,
    this.capturedR,
    this.capturedC,
  });

  bool get isCapture => capturedR != null && capturedC != null;

  @override
  bool operator ==(Object other) =>
      other is CheckersMove &&
      other.fromR == fromR &&
      other.fromC == fromC &&
      other.toR == toR &&
      other.toC == toC &&
      other.capturedR == capturedR &&
      other.capturedC == capturedC;

  @override
  int get hashCode =>
      Object.hash(fromR, fromC, toR, toC, capturedR, capturedC);
}

class CheckersOutcome {
  final bool moved;
  final bool captured;
  final bool promoted;
  final bool chainContinues;
  final PlayerSide? winner;
  final bool isDraw;

  const CheckersOutcome({
    required this.moved,
    this.captured = false,
    this.promoted = false,
    this.chainContinues = false,
    this.winner,
    this.isDraw = false,
  });
}

class CheckersEngine {
  static const int size = 8;

  late List<List<CheckersPiece?>> board;
  PlayerSide currentTurn = PlayerSide.p1;
  BoardPos? lockedPiece;
  PlayerSide? winner;
  bool isDraw = false;
  int quietPlies = 0;
  int p1Captured = 0; // P1 pieces lost
  int p2Captured = 0; // P2 pieces lost

  CheckersEngine() {
    reset();
  }

  CheckersEngine.clone(CheckersEngine other) {
    board = List<List<CheckersPiece?>>.generate(
      size,
      (r) => List<CheckersPiece?>.from(other.board[r]),
    );
    currentTurn = other.currentTurn;
    lockedPiece = other.lockedPiece;
    winner = other.winner;
    isDraw = other.isDraw;
    quietPlies = other.quietPlies;
    p1Captured = other.p1Captured;
    p2Captured = other.p2Captured;
  }

  void reset() {
    board = List<List<CheckersPiece?>>.generate(
      size,
      (_) => List<CheckersPiece?>.filled(size, null),
    );
    for (var r = 0; r < size; r++) {
      for (var c = 0; c < size; c++) {
        if ((r + c) % 2 == 1) {
          if (r < 3) {
            board[r][c] = const CheckersPiece(side: PlayerSide.p2);
          } else if (r > 4) {
            board[r][c] = const CheckersPiece(side: PlayerSide.p1);
          }
        }
      }
    }
    currentTurn = PlayerSide.p1;
    lockedPiece = null;
    winner = null;
    isDraw = false;
    quietPlies = 0;
    p1Captured = 0;
    p2Captured = 0;
  }

  bool get isGameOver => winner != null || isDraw;

  static bool inBounds(int r, int c) => r >= 0 && r < size && c >= 0 && c < size;

  bool get hasMandatoryCapture {
    if (isGameOver) return false;
    return legalMoves().any((m) => m.isCapture);
  }

  List<CheckersMove> legalMoves([PlayerSide? side]) {
    final active = side ?? currentTurn;
    if (isGameOver) return const <CheckersMove>[];

    if (lockedPiece != null && active == currentTurn) {
      return _capturesForPiece(lockedPiece!.r, lockedPiece!.c, active);
    }

    final captures = <CheckersMove>[];
    final quiets = <CheckersMove>[];

    for (var r = 0; r < size; r++) {
      for (var c = 0; c < size; c++) {
        final piece = board[r][c];
        if (piece == null || piece.side != active) continue;
        captures.addAll(_capturesForPiece(r, c, active));
        if (captures.isEmpty) {
          quiets.addAll(_quietMovesForPiece(r, c, piece));
        }
      }
    }

    return captures.isNotEmpty ? captures : quiets;
  }

  List<CheckersMove> legalMovesForSquare(int r, int c) {
    return legalMoves()
        .where((m) => m.fromR == r && m.fromC == c)
        .toList();
  }

  List<CheckersMove> _quietMovesForPiece(int r, int c, CheckersPiece piece) {
    final moves = <CheckersMove>[];
    if (!piece.isKing) {
      final dr = piece.side == PlayerSide.p1 ? -1 : 1;
      for (final dc in const <int>[-1, 1]) {
        final nr = r + dr;
        final nc = c + dc;
        if (inBounds(nr, nc) && board[nr][nc] == null) {
          moves.add(CheckersMove(fromR: r, fromC: c, toR: nr, toC: nc));
        }
      }
    } else {
      const dirs = <(int, int)>[(-1, -1), (-1, 1), (1, -1), (1, 1)];
      for (final d in dirs) {
        var nr = r + d.$1;
        var nc = c + d.$2;
        while (inBounds(nr, nc) && board[nr][nc] == null) {
          moves.add(CheckersMove(fromR: r, fromC: c, toR: nr, toC: nc));
          nr += d.$1;
          nc += d.$2;
        }
      }
    }
    return moves;
  }

  List<CheckersMove> _capturesForPiece(int r, int c, PlayerSide active) {
    final piece = board[r][c];
    if (piece == null || piece.side != active) return const <CheckersMove>[];

    final moves = <CheckersMove>[];
    const dirs = <(int, int)>[(-1, -1), (-1, 1), (1, -1), (1, 1)];

    if (!piece.isKing) {
      // Brazilian Checkers: men capture both forward and backward!
      for (final d in dirs) {
        final midR = r + d.$1;
        final midC = c + d.$2;
        final landR = r + d.$1 * 2;
        final landC = c + d.$2 * 2;
        if (!inBounds(landR, landC)) continue;
        final enemy = board[midR][midC];
        if (enemy != null && enemy.side != active && board[landR][landC] == null) {
          moves.add(CheckersMove(
            fromR: r,
            fromC: c,
            toR: landR,
            toC: landC,
            capturedR: midR,
            capturedC: midC,
          ));
        }
      }
    } else {
      // Flying king capture along any diagonal.
      for (final d in dirs) {
        var sr = r + d.$1;
        var sc = c + d.$2;
        while (inBounds(sr, sc) && board[sr][sc] == null) {
          sr += d.$1;
          sc += d.$2;
        }
        if (!inBounds(sr, sc)) continue;
        final target = board[sr][sc];
        if (target == null || target.side == active) continue;

        var lr = sr + d.$1;
        var lc = sc + d.$2;
        while (inBounds(lr, lc) && board[lr][lc] == null) {
          moves.add(CheckersMove(
            fromR: r,
            fromC: c,
            toR: lr,
            toC: lc,
            capturedR: sr,
            capturedC: sc,
          ));
          lr += d.$1;
          lc += d.$2;
        }
      }
    }
    return moves;
  }

  CheckersOutcome applyMove(int fromR, int fromC, int toR, int toC) {
    if (isGameOver) return const CheckersOutcome(moved: false);

    CheckersMove? matched;
    for (final m in legalMoves()) {
      if (m.fromR == fromR &&
          m.fromC == fromC &&
          m.toR == toR &&
          m.toC == toC) {
        matched = m;
        break;
      }
    }
    if (matched == null) return const CheckersOutcome(moved: false);

    var piece = board[fromR][fromC]!;
    board[fromR][fromC] = null;

    if (matched.isCapture) {
      final cap = board[matched.capturedR!][matched.capturedC!];
      board[matched.capturedR!][matched.capturedC!] = null;
      if (cap?.side == PlayerSide.p1) {
        p1Captured++;
      } else if (cap?.side == PlayerSide.p2) {
        p2Captured++;
      }
      quietPlies = 0;
    } else {
      quietPlies++;
    }

    board[toR][toC] = piece;

    if (matched.isCapture) {
      final followUps = _capturesForPiece(toR, toC, currentTurn);
      if (followUps.isNotEmpty) {
        lockedPiece = BoardPos(toR, toC);
        return const CheckersOutcome(
          moved: true,
          captured: true,
          chainContinues: true,
        );
      }
    }

    lockedPiece = null;
    var promoted = false;
    if (!piece.isKing &&
        ((piece.side == PlayerSide.p1 && toR == 0) ||
            (piece.side == PlayerSide.p2 && toR == size - 1))) {
      board[toR][toC] = piece.promoted();
      promoted = true;
      quietPlies = 0;
    }

    currentTurn = currentTurn.opponent;
    _evaluateTerminalState();

    return CheckersOutcome(
      moved: true,
      captured: matched.isCapture,
      promoted: promoted,
      chainContinues: false,
      winner: winner,
      isDraw: isDraw,
    );
  }

  void _evaluateTerminalState() {
    var p1Count = 0;
    var p2Count = 0;
    for (var r = 0; r < size; r++) {
      for (var c = 0; c < size; c++) {
        final p = board[r][c];
        if (p == null) continue;
        if (p.side == PlayerSide.p1) {
          p1Count++;
        } else {
          p2Count++;
        }
      }
    }
    if (p1Count == 0) {
      winner = PlayerSide.p2;
      return;
    }
    if (p2Count == 0) {
      winner = PlayerSide.p1;
      return;
    }
    if (legalMoves(currentTurn).isEmpty) {
      winner = currentTurn.opponent;
      return;
    }
    if (quietPlies >= 40) {
      isDraw = true;
    }
  }
}
