import 'dart:math' as math;

import '../../core/transport/protocol.dart';

class DominoTile {
  final int a;
  final int b;

  const DominoTile(this.a, this.b);

  String get id => '${math.min(a, b)}_${math.max(a, b)}';

  bool get isDouble => a == b;

  int get pipSum => a + b;

  bool matches(int endValue) => a == endValue || b == endValue;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || (other is DominoTile && other.id == id);

  @override
  int get hashCode => id.hashCode;
}

class DominoPlacedTile {
  final DominoTile tile;
  final int leftPip;
  final int rightPip;
  final int ownerIndex;

  const DominoPlacedTile({
    required this.tile,
    required this.leftPip,
    required this.rightPip,
    required this.ownerIndex,
  });
}

class DominoPlayResult {
  final bool valid;
  final bool wonByEmptyHand;
  final PlayerSide? winner;

  const DominoPlayResult({
    required this.valid,
    this.wonByEmptyHand = false,
    this.winner,
  });

  static const DominoPlayResult invalid = DominoPlayResult(valid: false);
}

class DominoPassResult {
  final bool passed;
  final bool lockedGame;
  final PlayerSide? winner;
  final bool isDraw;

  const DominoPassResult({
    required this.passed,
    this.lockedGame = false,
    this.winner,
    this.isDraw = false,
  });
}

class DominoEngine {
  final int playerCount;
  final List<int> matchWins;

  late List<List<DominoTile>> hands;
  late List<DominoTile> boneyard;
  final List<DominoPlacedTile> chain = <DominoPlacedTile>[];

  int currentPlayerIndex = 0;
  int startingPlayerIndex = 0;
  int consecutivePasses = 0;
  PlayerSide? winner;
  bool isDraw = false;
  bool lockedGame = false;
  int _roundSeedOffset = 0;
  final int baseSeed;

  DominoEngine({int playerCount = 4, int seed = 1})
      : playerCount = playerCount.clamp(2, 4),
        baseSeed = seed,
        matchWins = List<int>.filled(4, 0) {
    resetRound(seed: seed);
  }

  PlayerSide get currentTurn => PlayerSide.fromIndex(currentPlayerIndex);

  bool get isGameOver => winner != null || isDraw;

  int? get leftEnd => chain.isEmpty ? null : chain.first.leftPip;

  int? get rightEnd => chain.isEmpty ? null : chain.last.rightPip;

  static List<DominoTile> generateFullSet() {
    final tiles = <DominoTile>[];
    for (var a = 0; a <= 6; a++) {
      for (var b = a; b <= 6; b++) {
        tiles.add(DominoTile(a, b));
      }
    }
    return tiles;
  }

  void resetRound({int? seed, bool incrementRound = false}) {
    if (incrementRound) _roundSeedOffset += 7919;
    final rng = math.Random((seed ?? baseSeed) ^ _roundSeedOffset);
    final deck = generateFullSet()..shuffle(rng);

    chain.clear();
    winner = null;
    isDraw = false;
    lockedGame = false;
    consecutivePasses = 0;

    const handSize = 7;
    hands = List<List<DominoTile>>.generate(playerCount, (pIdx) {
      final start = pIdx * handSize;
      return deck.sublist(start, start + handSize);
    });
    boneyard = deck.sublist(playerCount * handSize);

    startingPlayerIndex = _findStarter();
    currentPlayerIndex = startingPlayerIndex;
  }

  int _findStarter() {
    for (var doubleVal = 6; doubleVal >= 0; doubleVal--) {
      for (var p = 0; p < playerCount; p++) {
        if (hands[p].any((t) => t.a == doubleVal && t.b == doubleVal)) {
          return p;
        }
      }
    }
    var bestPlayer = 0;
    var bestSum = -1;
    for (var p = 0; p < playerCount; p++) {
      for (final t in hands[p]) {
        if (t.pipSum > bestSum) {
          bestSum = t.pipSum;
          bestPlayer = p;
        }
      }
    }
    return bestPlayer;
  }

  int pipSum(int playerIndex) =>
      hands[playerIndex].fold<int>(0, (acc, t) => acc + t.pipSum);

  List<({DominoTile tile, bool canLeft, bool canRight})> legalMoves(
      [int? playerIdx]) {
    if (isGameOver) return const [];
    final pIdx = playerIdx ?? currentPlayerIndex;
    if (chain.isEmpty) {
      return hands[pIdx]
          .map((t) => (tile: t, canLeft: true, canRight: false))
          .toList();
    }
    final l = leftEnd!;
    final r = rightEnd!;
    final moves = <({DominoTile tile, bool canLeft, bool canRight})>[];
    for (final t in hands[pIdx]) {
      final canL = t.matches(l);
      final canR = t.matches(r);
      if (canL || canR) {
        moves.add((tile: t, canLeft: canL, canRight: canR));
      }
    }
    return moves;
  }

  bool hasLegalMove([int? playerIdx]) => legalMoves(playerIdx).isNotEmpty;

  DominoPlayResult playTile(String tileId, {required bool onLeft}) {
    if (isGameOver) return DominoPlayResult.invalid;
    final hand = hands[currentPlayerIndex];
    final idx = hand.indexWhere((t) => t.id == tileId);
    if (idx < 0) return DominoPlayResult.invalid;
    final tile = hand[idx];

    if (chain.isEmpty) {
      hand.removeAt(idx);
      chain.add(DominoPlacedTile(
        tile: tile,
        leftPip: tile.a,
        rightPip: tile.b,
        ownerIndex: currentPlayerIndex,
      ));
    } else if (onLeft) {
      final target = leftEnd!;
      if (!tile.matches(target)) return DominoPlayResult.invalid;
      hand.removeAt(idx);
      final placed = tile.b == target
          ? DominoPlacedTile(
              tile: tile,
              leftPip: tile.a,
              rightPip: tile.b,
              ownerIndex: currentPlayerIndex,
            )
          : DominoPlacedTile(
              tile: tile,
              leftPip: tile.b,
              rightPip: tile.a,
              ownerIndex: currentPlayerIndex,
            );
      chain.insert(0, placed);
    } else {
      final target = rightEnd!;
      if (!tile.matches(target)) return DominoPlayResult.invalid;
      hand.removeAt(idx);
      final placed = tile.a == target
          ? DominoPlacedTile(
              tile: tile,
              leftPip: tile.a,
              rightPip: tile.b,
              ownerIndex: currentPlayerIndex,
            )
          : DominoPlacedTile(
              tile: tile,
              leftPip: tile.b,
              rightPip: tile.a,
              ownerIndex: currentPlayerIndex,
            );
      chain.add(placed);
    }

    consecutivePasses = 0;

    if (hand.isEmpty) {
      winner = PlayerSide.fromIndex(currentPlayerIndex);
      matchWins[currentPlayerIndex] += 1;
      return DominoPlayResult(
        valid: true,
        wonByEmptyHand: true,
        winner: winner,
      );
    }

    currentPlayerIndex = (currentPlayerIndex + 1) % playerCount;
    return const DominoPlayResult(valid: true);
  }

  DominoTile? drawFromBoneyard() {
    if (isGameOver || boneyard.isEmpty) return null;
    final drawn = boneyard.removeLast();
    hands[currentPlayerIndex].add(drawn);
    return drawn;
  }

  DominoPassResult passTurn() {
    if (isGameOver) {
      return const DominoPassResult(passed: false);
    }
    consecutivePasses += 1;
    if (consecutivePasses >= playerCount) {
      lockedGame = true;
      var bestIdx = 0;
      var minPips = pipSum(0);
      var tie = false;
      for (var i = 1; i < playerCount; i++) {
        final sum = pipSum(i);
        if (sum < minPips) {
          minPips = sum;
          bestIdx = i;
          tie = false;
        } else if (sum == minPips) {
          tie = true;
        }
      }
      if (tie) {
        isDraw = true;
        return const DominoPassResult(
          passed: true,
          lockedGame: true,
          isDraw: true,
        );
      } else {
        winner = PlayerSide.fromIndex(bestIdx);
        matchWins[bestIdx] += 1;
        return DominoPassResult(
          passed: true,
          lockedGame: true,
          winner: winner,
        );
      }
    }

    currentPlayerIndex = (currentPlayerIndex + 1) % playerCount;
    return const DominoPassResult(passed: true);
  }
}
