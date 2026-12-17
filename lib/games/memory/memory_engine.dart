import 'dart:math' as math;

import '../../core/transport/protocol.dart';

class MemoryCard {
  final int index;
  final int pairId;
  int? matchedBy;

  MemoryCard({
    required this.index,
    required this.pairId,
    this.matchedBy,
  });

  bool get isMatched => matchedBy != null;
}

class MemoryFlipResult {
  final bool valid;
  final bool awaitingSecond;
  final bool matched;
  final bool mismatchPending;
  final int cardIndex;
  final int pairId;
  final PlayerSide? winner;
  final bool isDraw;

  const MemoryFlipResult({
    required this.valid,
    this.awaitingSecond = false,
    this.matched = false,
    this.mismatchPending = false,
    this.cardIndex = -1,
    this.pairId = -1,
    this.winner,
    this.isDraw = false,
  });

  static const MemoryFlipResult invalid = MemoryFlipResult(valid: false);
}

class MemoryEngine {
  static const int totalPairs = 12;
  static const int totalCards = totalPairs * 2;

  final int playerCount;
  final int baseSeed;
  final List<int> scores;
  final List<int> matchWins;

  late List<MemoryCard> cards;
  final List<int> flippedIndices = <int>[];
  bool pendingMismatch = false;
  int currentPlayerIndex = 0;
  PlayerSide? winner;
  bool isDraw = false;
  int _roundOffset = 0;

  MemoryEngine({int playerCount = 4, int seed = 1})
      : playerCount = playerCount.clamp(2, 4),
        baseSeed = seed,
        scores = List<int>.filled(4, 0),
        matchWins = List<int>.filled(4, 0) {
    resetRound(seed: seed);
  }

  PlayerSide get currentTurn => PlayerSide.fromIndex(currentPlayerIndex);

  bool get isGameOver => winner != null || isDraw;

  void resetRound({int? seed, bool incrementRound = false}) {
    if (incrementRound) _roundOffset += 6551;
    final rng = math.Random((seed ?? baseSeed) ^ _roundOffset);
    final ids = <int>[];
    for (var p = 0; p < totalPairs; p++) {
      ids.add(p);
      ids.add(p);
    }
    ids.shuffle(rng);

    cards = List<MemoryCard>.generate(
      totalCards,
      (i) => MemoryCard(index: i, pairId: ids[i]),
    );
    flippedIndices.clear();
    pendingMismatch = false;
    currentPlayerIndex = 0;
    for (var i = 0; i < 4; i++) {
      scores[i] = 0;
    }
    winner = null;
    isDraw = false;
  }

  bool isCardVisible(int index) {
    if (index < 0 || index >= cards.length) return false;
    return cards[index].isMatched || flippedIndices.contains(index);
  }

  MemoryFlipResult flipCard(int index) {
    if (isGameOver) return MemoryFlipResult.invalid;
    if (index < 0 || index >= cards.length) return MemoryFlipResult.invalid;

    // Auto-resolve any pending mismatch before accepting a new flip so rapid turns/network messages stay deterministic.
    if (pendingMismatch) {
      resolvePendingMismatch();
    }

    final card = cards[index];
    if (card.isMatched || flippedIndices.contains(index)) {
      return MemoryFlipResult.invalid;
    }

    flippedIndices.add(index);
    if (flippedIndices.length == 1) {
      return MemoryFlipResult(
        valid: true,
        awaitingSecond: true,
        cardIndex: index,
        pairId: card.pairId,
      );
    }

    final first = cards[flippedIndices[0]];
    final second = cards[flippedIndices[1]];
    if (first.pairId == second.pairId) {
      first.matchedBy = currentPlayerIndex;
      second.matchedBy = currentPlayerIndex;
      scores[currentPlayerIndex] += 1;
      flippedIndices.clear();
      pendingMismatch = false;

      final matchedTotal =
          scores.take(playerCount).fold<int>(0, (a, b) => a + b);
      if (matchedTotal == totalPairs) {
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
      }

      return MemoryFlipResult(
        valid: true,
        matched: true,
        cardIndex: index,
        pairId: card.pairId,
        winner: winner,
        isDraw: isDraw,
      );
    }

    pendingMismatch = true;
    return MemoryFlipResult(
      valid: true,
      mismatchPending: true,
      cardIndex: index,
      pairId: card.pairId,
    );
  }

  void resolvePendingMismatch() {
    if (!pendingMismatch) return;
    flippedIndices.clear();
    pendingMismatch = false;
    currentPlayerIndex = (currentPlayerIndex + 1) % playerCount;
  }
}
