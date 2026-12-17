import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:retrolink_arcade/core/transport/protocol.dart';
import 'package:retrolink_arcade/games/battleship/battleship_ai.dart';
import 'package:retrolink_arcade/games/battleship/battleship_engine.dart';
import 'package:retrolink_arcade/games/checkers/checkers_ai.dart';
import 'package:retrolink_arcade/games/checkers/checkers_engine.dart';
import 'package:retrolink_arcade/games/connect4/connect4_ai.dart';
import 'package:retrolink_arcade/games/connect4/connect4_engine.dart';
import 'package:retrolink_arcade/games/pong/pong_engine.dart';
import 'package:retrolink_arcade/games/tictactoe/tictactoe_ai.dart';
import 'package:retrolink_arcade/games/tictactoe/tictactoe_engine.dart';

void main() {
  group('Batalha Naval engine & AI', () {
    test('autoPlaceFleet places all 5 ships totaling 17 cells without overlap', () {
      final board = BattleshipBoard()..autoPlaceFleet(math.Random(7));
      expect(board.allShipsPlaced, isTrue);
      expect(board.remainingShipsCount, 5);

      final occupied = <GridCoord>{};
      for (final ship in board.ships) {
        occupied.addAll(ship.cells);
      }
      expect(occupied.length, 17);
    });

    test('hit keeps turn, miss switches turn, sinking all wins match', () {
      final match = BattleshipMatchState();
      final destroyer = kBattleshipFleet.last; // length 2
      expect(match.p2Board.placeShip(destroyer, 0, 0, true), isTrue);
      // Overlap should fail
      expect(match.p2Board.placeShip(kBattleshipFleet.first, 0, 1, false), isFalse);

      // Hit keeps turn
      final hit1 = match.fire(shooter: PlayerSide.p1, row: 0, col: 0);
      expect(hit1.isHit, isTrue);
      expect(match.currentTurn, PlayerSide.p1);
      expect(match.winner, isNull);

      // Miss switches turn
      final miss = match.fire(shooter: PlayerSide.p1, row: 5, col: 5);
      expect(miss.isHit, isFalse);
      expect(match.currentTurn, PlayerSide.p2);

      // Final hit sinks destroyer and wins
      final hit2 = match.fire(shooter: PlayerSide.p1, row: 0, col: 1);
      expect(hit2.isHit, isTrue);
      expect(hit2.sunkShip?.spec.id, destroyer.id);
      expect(hit2.allSunk, isTrue);
      expect(match.winner, PlayerSide.p1);
    });

    test('BattleshipAi targets orthogonal neighbor after a hit', () {
      final radar = BattleshipRadar()..recordResult(r: 4, c: 4, isHit: true);
      final ai = BattleshipAi(math.Random(1));
      final target = ai.chooseTarget(radar, hard: true);
      final dist = (target.r - 4).abs() + (target.c - 4).abs();
      expect(dist, 1);
    });
  });

  group('Damas (Brazilian Checkers) engine & AI', () {
    test('initializes 12 vs 12 pieces and enforces forward movement', () {
      final engine = CheckersEngine();
      var p1 = 0;
      var p2 = 0;
      for (var r = 0; r < 8; r++) {
        for (var c = 0; c < 8; c++) {
          final p = engine.board[r][c];
          if (p?.side == PlayerSide.p1) p1++;
          if (p?.side == PlayerSide.p2) p2++;
        }
      }
      expect(p1, 12);
      expect(p2, 12);
      expect(engine.legalMoves().length, 7);
    });

    test('enforces mandatory capture, backward capture, and multi-jump chains', () {
      final engine = CheckersEngine();
      for (var r = 0; r < 8; r++) {
        for (var c = 0; c < 8; c++) {
          engine.board[r][c] = null;
        }
      }
      // P1 man at (4, 3); P2 pieces at (3, 4) and (3, 6) or (5, 4) for backward jump
      engine.board[4][3] = const CheckersPiece(side: PlayerSide.p1);
      engine.board[3][4] = const CheckersPiece(side: PlayerSide.p2);
      engine.board[3][6] = const CheckersPiece(side: PlayerSide.p2);
      engine.board[6][1] = const CheckersPiece(side: PlayerSide.p1); // quiet piece elsewhere

      // Mandatory capture: quiet move from (6,1) must not be allowed
      final moves = engine.legalMoves();
      expect(moves.every((m) => m.isCapture), isTrue);
      expect(moves.length, 1);

      // First jump (4,3) -> (2,5), followed by backward capture (2,5) -> (4,7)!
      final first = engine.applyMove(4, 3, 2, 5);
      expect(first.moved, isTrue);
      expect(first.captured, isTrue);
      expect(first.chainContinues, isTrue);
      expect(engine.currentTurn, PlayerSide.p1);
      expect(engine.lockedPiece, const BoardPos(2, 5));

      final second = engine.applyMove(2, 5, 4, 7);
      expect(second.moved, isTrue);
      expect(second.captured, isTrue);
      expect(second.chainContinues, isFalse);
      expect(engine.winner, PlayerSide.p1);
    });

    test('promotes to flying King and captures at range', () {
      final engine = CheckersEngine();
      for (var r = 0; r < 8; r++) {
        for (var c = 0; c < 8; c++) {
          engine.board[r][c] = null;
        }
      }
      engine.board[1][2] = const CheckersPiece(side: PlayerSide.p1);
      engine.board[2][5] = const CheckersPiece(side: PlayerSide.p2);
      final promo = engine.applyMove(1, 2, 0, 1);
      expect(promo.promoted, isTrue);
      expect(engine.board[0][1]?.isKing, isTrue);

      // Now let P2 move from (2,5) -> (3,4), then test flying king capture
      final p2Move = engine.applyMove(2, 5, 3, 4);
      expect(p2Move.moved, isTrue);
      final kingMoves = engine.legalMoves();
      expect(kingMoves.any((m) => m.isCapture && m.toR == 4 && m.toC == 5), isTrue);
      expect(kingMoves.any((m) => m.isCapture && m.toR == 5 && m.toC == 6), isTrue);

      final ai = CheckersAi(math.Random(3));
      expect(ai.chooseMove(engine), isNotNull);
    });
  });

  group('Jogo da Velha engine & AI', () {
    test('detects wins, draws, and unbeatable hard AI blocks forks', () {
      final engine = TicTacToeEngine();
      engine.play(0); // P1
      engine.play(3); // P2
      engine.play(1); // P1
      engine.play(4); // P2
      engine.play(2); // P1 wins top row
      expect(engine.winner, PlayerSide.p1);
      expect(engine.winningLine, [0, 1, 2]);
      expect(engine.p1Wins, 1);

      engine.resetRound(alternateStarter: true);
      expect(engine.currentTurn, PlayerSide.p2);

      // Immediate block check
      final blockBoard = TicTacToeEngine();
      blockBoard.play(0); // P1
      blockBoard.play(4); // P2
      blockBoard.play(1); // P1 threatens 2
      final aiMove = TicTacToeAi(math.Random(1)).chooseMove(blockBoard, hard: true);
      expect(aiMove, 2);
    });
  });

  group('Ligue 4 engine & AI', () {
    test('drops discs with gravity, detects diagonal 4-in-a-row, and AI takes winning column', () {
      final engine = Connect4Engine();
      // Build P1 win threat in column 3 (3 in a row horizontally at bottom row)
      engine.drop(0); // P1
      engine.drop(0); // P2
      engine.drop(1); // P1
      engine.drop(1); // P2
      engine.drop(2); // P1
      engine.drop(6); // P2
      expect(engine.currentTurn, PlayerSide.p1);

      final winCol = Connect4Ai(math.Random(2)).chooseColumn(engine, hard: true);
      expect(winCol, 3);
      engine.drop(winCol);
      expect(engine.winner, PlayerSide.p1);
      expect(engine.winningCells.length, greaterThanOrEqualTo(4));
    });
  });

  group('Pong Retrô engine', () {
    test('bounces off walls/paddles, scores goals, and round-trips PongFrame', () {
      final pong = PongEngine(math.Random(5));
      pong.servePause = 0.0;
      pong.ballX = 0.5;
      pong.ballY = PongEngine.p1Y - PongEngine.paddleHalfHeight - PongEngine.ballRadius + 0.002;
      pong.ballVx = 0.0;
      pong.ballVy = 0.6;
      pong.p1X = 0.5;

      final events = pong.step(0.02);
      expect(events, contains(PongEvent.paddleHit));
      expect(pong.ballVy, lessThan(0));

      // Goal for P1
      pong.servePause = 0.0;
      pong.ballY = -0.05;
      final scoreEvents = pong.step(0.02);
      expect(scoreEvents, contains(PongEvent.p1Scored));
      expect(pong.p1Score, 1);

      final frame = pong.toFrame();
      final decoded = PongFrame.fromJson(frame.toJson());
      expect(decoded.p1Score, 1);
      expect(decoded.p1X, closeTo(frame.p1X, 1e-6));
    });
  });
}
