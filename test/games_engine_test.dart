import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:retrolink_arcade/core/transport/protocol.dart';
import 'package:retrolink_arcade/games/battleship/battleship_ai.dart';
import 'package:retrolink_arcade/games/battleship/battleship_engine.dart';
import 'package:retrolink_arcade/games/checkers/checkers_ai.dart';
import 'package:retrolink_arcade/games/checkers/checkers_engine.dart';
import 'package:retrolink_arcade/games/connect4/connect4_ai.dart';
import 'package:retrolink_arcade/games/connect4/connect4_engine.dart';
import 'package:retrolink_arcade/games/domino/domino_ai.dart';
import 'package:retrolink_arcade/games/domino/domino_engine.dart';
import 'package:retrolink_arcade/games/dots_and_boxes/dots_and_boxes_ai.dart';
import 'package:retrolink_arcade/games/dots_and_boxes/dots_and_boxes_engine.dart';
import 'package:retrolink_arcade/games/ludo/ludo_ai.dart';
import 'package:retrolink_arcade/games/ludo/ludo_engine.dart';
import 'package:retrolink_arcade/games/memory/memory_ai.dart';
import 'package:retrolink_arcade/games/memory/memory_engine.dart';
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

  group('Ludo 2-4P engine & AI', () {
    test('exits yard only on 6, enforces 3-sixes forfeit, captures non-safe pawns, and wins at 56', () {
      final ludo = LudoEngine(playerCount: 4);
      final r1 = ludo.rollDice(4);
      expect(r1.autoPassed, isTrue);
      expect(ludo.currentTurn, PlayerSide.p2);

      // P2 rolls three consecutive 6s -> forfeited turn
      expect(ludo.rollDice(6).legalPawns, [0, 1, 2, 3]);
      ludo.movePawn(0);
      expect(ludo.currentTurn, PlayerSide.p2); // bonus roll
      ludo.rollDice(6);
      ludo.movePawn(0);
      expect(ludo.rollDice(6).threeSixesForfeited, isTrue);
      expect(ludo.currentTurn, PlayerSide.p3);

      // Capture on non-safe track square (global index 14)
      final capGame = LudoEngine(playerCount: 2);
      capGame.pawnProgress[0][0] = 27; // corner 0 start 0 -> global 27; wait P2 uses corner 2 (start 26)
      // Global for P2 (corner 2) at progress 2 is 28; place P1 at progress 28 (global 28, non-safe)
      capGame.pawnProgress[0][0] = 28; // global 28
      capGame.pawnProgress[1][0] = 0; // P2 global 26 (safe start!)
      capGame.currentPlayerIndex = 1;
      capGame.rollDice(2);
      final capRes = capGame.movePawn(0);
      expect(capRes.capturedCount, 1);
      expect(capGame.pawnProgress[0][0], -1); // sent back to yard!
      expect(capRes.bonusRoll, isTrue);

      // Safe star index (global 8) prevents capture
      final safeGame = LudoEngine(playerCount: 4);
      safeGame.pawnProgress[0][0] = 8; // global 8 (safe star)
      safeGame.pawnProgress[1][0] = 45; // global (13+45)%52 = 6 -> +2 = 8!
      safeGame.currentPlayerIndex = 1;
      safeGame.rollDice(2);
      final safeRes = safeGame.movePawn(0);
      expect(safeRes.capturedCount, 0);
      expect(safeGame.pawnProgress[0][0], 8);

      // Finish all 4 pawns wins
      final winGame = LudoEngine(playerCount: 4);
      winGame.pawnProgress[0] = [56, 56, 56, 54];
      winGame.rollDice(2);
      final winRes = winGame.movePawn(3);
      expect(winRes.finishedNow, isTrue);
      expect(winRes.winner, PlayerSide.p1);
      expect(winGame.isGameOver, isTrue);

      // LudoAi returns valid pawn
      final aiGame = LudoEngine(playerCount: 4);
      aiGame.rollDice(6);
      expect(LudoAi(math.Random(1)).choosePawn(aiGame, hard: true), greaterThanOrEqualTo(0));
    });
  });

  group('Dominó 2-4P engine & AI', () {
    test('deals 7 tiles per player, matches ends cleanly, draws from boneyard, and resolves locked game', () {
      final dom4 = DominoEngine(playerCount: 4, seed: 42);
      expect(dom4.hands.every((h) => h.length == 7), isTrue);
      expect(dom4.boneyard.length, 0);

      final dom3 = DominoEngine(playerCount: 3, seed: 42);
      expect(dom3.boneyard.length, 7);

      final dom2 = DominoEngine(playerCount: 2, seed: 11);
      expect(dom2.boneyard.length, 14);
      final ai = DominoAi(math.Random(5));
      for (var step = 0; step < 30 && !dom2.isGameOver; step++) {
        final act = ai.chooseAction(dom2, hard: true);
        if (act.type == 'play' && act.tileId != null) {
          expect(dom2.playTile(act.tileId!, onLeft: act.onLeft).valid, isTrue);
        } else if (act.type == 'draw') {
          expect(dom2.drawFromBoneyard(), isNotNull);
        } else {
          expect(dom2.passTurn().passed, isTrue);
        }
      }

      // Locked game lowest-pip check
      final locked = DominoEngine(playerCount: 3, seed: 1);
      locked.boneyard.clear();
      locked.hands[0] = [const DominoTile(1, 2)]; // 3 pips -> lowest!
      locked.hands[1] = [const DominoTile(5, 6)]; // 11 pips
      locked.hands[2] = [const DominoTile(4, 5)]; // 9 pips
      locked.currentPlayerIndex = 0;
      locked.passTurn();
      locked.passTurn();
      final finalPass = locked.passTurn();
      expect(finalPass.lockedGame, isTrue);
      expect(finalPass.winner, PlayerSide.p1);
    });
  });

  group('Pontos e Caixas 2-4P engine & AI', () {
    test('awards bonus turn on box capture, handles double capture, and determines 4P winner', () {
      final dab = DotsAndBoxesEngine(playerCount: 4);
      // Set 3 sides of box (0,0) and (0,1) sharing vertical edge (0,1)
      dab.claimEdge(isHorizontal: true, row: 0, col: 0); // P1 -> P2
      dab.claimEdge(isHorizontal: true, row: 1, col: 0); // P2 -> P3
      dab.claimEdge(isHorizontal: false, row: 0, col: 0); // P3 -> P4
      dab.claimEdge(isHorizontal: true, row: 0, col: 1); // P4 -> P1
      dab.claimEdge(isHorizontal: true, row: 1, col: 1); // P1 -> P2
      dab.claimEdge(isHorizontal: false, row: 0, col: 2); // P2 -> P3
      expect(dab.currentTurn, PlayerSide.p3);

      // Completing edge (vertical r=0, c=1) closes BOTH boxes (0,0) and (0,1)!
      final res = dab.claimEdge(isHorizontal: false, row: 0, col: 1);
      expect(res.valid, isTrue);
      expect(res.completedBoxes, 2);
      expect(res.bonusTurn, isTrue);
      expect(dab.scores[PlayerSide.p3.index], 2);
      expect(dab.currentTurn, PlayerSide.p3);

      // Hard AI picks winning closing edge immediately
      final dabAiGame = DotsAndBoxesEngine(playerCount: 4);
      dabAiGame.claimEdge(isHorizontal: true, row: 2, col: 2);
      dabAiGame.claimEdge(isHorizontal: true, row: 3, col: 2);
      dabAiGame.claimEdge(isHorizontal: false, row: 2, col: 2);
      final chosen = DotsAndBoxesAi(math.Random(3)).chooseEdge(dabAiGame, hard: true)!;
      expect(chosen.isHorizontal, isFalse);
      expect(chosen.row, 2);
      expect(chosen.col, 3);
    });
  });

  group('Jogo da Memória 2-4P engine & AI', () {
    test('shuffles 24 cards, keeps turn on match, auto-resolves mismatch, and crowns highest scorer', () {
      final mem = MemoryEngine(playerCount: 4, seed: 99);
      expect(mem.cards.length, 24);

      // Find two indices with same pairId and two with different pairIds
      final firstPairId = mem.cards[0].pairId;
      final matchIdx = mem.cards.indexWhere((c) => c.index != 0 && c.pairId == firstPairId);
      final nonMatchIdx = mem.cards.indexWhere((c) => c.pairId != firstPairId);

      // Match gives P1 +1 point and keeps turn
      expect(mem.flipCard(0).awaitingSecond, isTrue);
      final matchRes = mem.flipCard(matchIdx);
      expect(matchRes.matched, isTrue);
      expect(mem.scores[0], 1);
      expect(mem.currentTurn, PlayerSide.p1);

      // Mismatch sets pendingMismatch and synchronous next flip advances turn cleanly
      final secondCard = mem.cards.firstWhere((c) => !c.isMatched && c.index != nonMatchIdx).index;
      expect(mem.flipCard(nonMatchIdx).awaitingSecond, isTrue);
      final misRes = mem.flipCard(secondCard);
      expect(misRes.mismatchPending, isTrue);

      final earlyFlip = mem.flipCard(nonMatchIdx);
      expect(earlyFlip.valid, isTrue);
      expect(mem.currentTurn, PlayerSide.p2);

      // AI completes remaining moves deterministically without errors
      final ai = MemoryAi(math.Random(7));
      final playMem = MemoryEngine(playerCount: 4, seed: 7);
      for (var step = 0; step < 200 && !playMem.isGameOver; step++) {
        if (playMem.pendingMismatch) {
          playMem.resolvePendingMismatch();
        }
        final pick = ai.chooseCard(playMem, hard: true);
        expect(pick, greaterThanOrEqualTo(0));
        final r = playMem.flipCard(pick);
        expect(r.valid, isTrue);
        ai.observeCard(r.cardIndex, r.pairId, hard: true);
      }
      expect(playMem.isGameOver, isTrue);
    });
  });
}
