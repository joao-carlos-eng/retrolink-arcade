import 'dart:math' as math;

import 'battleship_engine.dart';

class BattleshipAi {
  final math.Random _rng;

  BattleshipAi([math.Random? rng]) : _rng = rng ?? math.Random();

  GridCoord chooseTarget(BattleshipRadar radar, {bool hard = true}) {
    final activeHits = <GridCoord>[];
    for (final entry in radar.cells.entries) {
      if (entry.value == RadarCellState.hit) {
        activeHits.add(entry.key);
      }
    }

    if (hard && activeHits.isNotEmpty) {
      final targeted = _targetAroundHits(radar, activeHits);
      if (targeted != null) return targeted;
    } else if (!hard && activeHits.isNotEmpty && _rng.nextDouble() < 0.65) {
      final targeted = _targetAroundHits(radar, activeHits);
      if (targeted != null) return targeted;
    }

    final parityCandidates = <GridCoord>[];
    final fallbackCandidates = <GridCoord>[];

    for (var r = 0; r < BattleshipBoard.size; r++) {
      for (var c = 0; c < BattleshipBoard.size; c++) {
        if (radar.stateAt(r, c) != RadarCellState.unknown) continue;
        final coord = GridCoord(r, c);
        fallbackCandidates.add(coord);
        if ((r + c) % 2 == 0) {
          parityCandidates.add(coord);
        }
      }
    }

    if (hard && parityCandidates.isNotEmpty) {
      return parityCandidates[_rng.nextInt(parityCandidates.length)];
    }
    if (fallbackCandidates.isNotEmpty) {
      return fallbackCandidates[_rng.nextInt(fallbackCandidates.length)];
    }
    return const GridCoord(0, 0);
  }

  GridCoord? _targetAroundHits(
    BattleshipRadar radar,
    List<GridCoord> activeHits,
  ) {
    bool isValidUnknown(int r, int c) {
      return r >= 0 &&
          r < BattleshipBoard.size &&
          c >= 0 &&
          c < BattleshipBoard.size &&
          radar.stateAt(r, c) == RadarCellState.unknown;
    }

    final hitSet = activeHits.toSet();
    final axisPriority = <GridCoord>[];

    // Prefer continuing along horizontal or vertical lines of hits.
    for (final h in activeHits) {
      final hasHorizontalNeighbor =
          hitSet.contains(GridCoord(h.r, h.c - 1)) ||
              hitSet.contains(GridCoord(h.r, h.c + 1));
      final hasVerticalNeighbor =
          hitSet.contains(GridCoord(h.r - 1, h.c)) ||
              hitSet.contains(GridCoord(h.r + 1, h.c));

      if (hasHorizontalNeighbor) {
        if (isValidUnknown(h.r, h.c - 1)) axisPriority.add(GridCoord(h.r, h.c - 1));
        if (isValidUnknown(h.r, h.c + 1)) axisPriority.add(GridCoord(h.r, h.c + 1));
      }
      if (hasVerticalNeighbor) {
        if (isValidUnknown(h.r - 1, h.c)) axisPriority.add(GridCoord(h.r - 1, h.c));
        if (isValidUnknown(h.r + 1, h.c)) axisPriority.add(GridCoord(h.r + 1, h.c));
      }
    }
    if (axisPriority.isNotEmpty) {
      return axisPriority[_rng.nextInt(axisPriority.length)];
    }

    final orthogonal = <GridCoord>[];
    for (final h in activeHits) {
      const dirs = <(int, int)>[(-1, 0), (1, 0), (0, -1), (0, 1)];
      for (final d in dirs) {
        final nr = h.r + d.$1;
        final nc = h.c + d.$2;
        if (isValidUnknown(nr, nc)) {
          orthogonal.add(GridCoord(nr, nc));
        }
      }
    }
    if (orthogonal.isNotEmpty) {
      return orthogonal[_rng.nextInt(orthogonal.length)];
    }
    return null;
  }
}
