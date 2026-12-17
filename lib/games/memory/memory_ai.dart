import 'dart:math' as math;

import 'memory_engine.dart';

class MemoryAi {
  final math.Random _rng;
  final Map<int, int> _seenPairByIndex = <int, int>{};

  MemoryAi([math.Random? rng]) : _rng = rng ?? math.Random();

  void reset() => _seenPairByIndex.clear();

  void observeCard(int index, int pairId, {required bool hard}) {
    final chance = hard ? 0.85 : 0.45;
    if (_rng.nextDouble() <= chance) {
      _seenPairByIndex[index] = pairId;
    }
  }

  int chooseCard(MemoryEngine engine, {bool hard = true}) {
    // Sync memory of any matched cards
    _seenPairByIndex.removeWhere((idx, _) => engine.cards[idx].isMatched);

    final hidden = <int>[];
    for (var i = 0; i < engine.cards.length; i++) {
      final c = engine.cards[i];
      if (!c.isMatched && !engine.flippedIndices.contains(i)) {
        hidden.add(i);
      }
    }
    if (hidden.isEmpty) return -1;

    // Case 2: Second card of a pair -> look for known match of first card
    if (engine.flippedIndices.length == 1) {
      final firstIdx = engine.flippedIndices.first;
      final targetPairId = engine.cards[firstIdx].pairId;
      for (final idx in hidden) {
        if (_seenPairByIndex[idx] == targetPairId) {
          return idx;
        }
      }
      final unseen =
          hidden.where((idx) => !_seenPairByIndex.containsKey(idx)).toList();
      final pool = unseen.isNotEmpty ? unseen : hidden;
      return pool[_rng.nextInt(pool.length)];
    }

    // Case 1: First card -> check if AI already remembers a complete pair
    final byPair = <int, List<int>>{};
    for (final idx in hidden) {
      final knownPair = _seenPairByIndex[idx];
      if (knownPair != null) {
        byPair.putIfAbsent(knownPair, () => []).add(idx);
        if (byPair[knownPair]!.length >= 2) {
          return byPair[knownPair]!.first;
        }
      }
    }

    final unseen =
        hidden.where((idx) => !_seenPairByIndex.containsKey(idx)).toList();
    final pool = unseen.isNotEmpty ? unseen : hidden;
    return pool[_rng.nextInt(pool.length)];
  }
}
