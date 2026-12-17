import 'dart:math' as math;

import 'dots_and_boxes_engine.dart';

class DotsAndBoxesAi {
  final math.Random _rng;

  DotsAndBoxesAi([math.Random? rng]) : _rng = rng ?? math.Random();

  DotsEdgeMove? chooseEdge(DotsAndBoxesEngine engine, {bool hard = true}) {
    final edges = engine.availableEdges();
    if (edges.isEmpty) return null;

    if (!hard) {
      // Slightly prefer completing a box if immediately obvious, otherwise random.
      for (final e in edges) {
        if (_completedIfPlaced(engine, e) > 0 && _rng.nextBool()) {
          return e;
        }
      }
      return edges[_rng.nextInt(edges.length)];
    }

    // 1. Always take an edge completing one or two boxes.
    DotsEdgeMove? bestClosing;
    var bestClosed = 0;
    for (final e in edges) {
      final closed = _completedIfPlaced(engine, e);
      if (closed > bestClosed) {
        bestClosed = closed;
        bestClosing = e;
      }
    }
    if (bestClosing != null) return bestClosing;

    // 2. Otherwise pick a safe edge (won't turn any adjacent box into 3 sides).
    final safeEdges = edges.where((e) => !_createsThirdSide(engine, e)).toList();
    if (safeEdges.isNotEmpty) {
      return safeEdges[_rng.nextInt(safeEdges.length)];
    }

    // 3. No safe edges remain: minimize number of 3-sided boxes opened.
    edges.sort(
      (a, b) => _thirdSidesCreated(engine, a)
          .compareTo(_thirdSidesCreated(engine, b)),
    );
    return edges.first;
  }

  List<({int r, int c})> _adjacentBoxes(DotsEdgeMove e) {
    final list = <({int r, int c})>[];
    if (e.isHorizontal) {
      if (e.row > 0) list.add((r: e.row - 1, c: e.col));
      if (e.row < DotsAndBoxesEngine.boxGridSize) {
        list.add((r: e.row, c: e.col));
      }
    } else {
      if (e.col > 0) list.add((r: e.row, c: e.col - 1));
      if (e.col < DotsAndBoxesEngine.boxGridSize) {
        list.add((r: e.row, c: e.col));
      }
    }
    return list;
  }

  int _completedIfPlaced(DotsAndBoxesEngine engine, DotsEdgeMove e) {
    var count = 0;
    for (final b in _adjacentBoxes(e)) {
      if (engine.boxEdgeCount(b.r, b.c) == 3) count++;
    }
    return count;
  }

  bool _createsThirdSide(DotsAndBoxesEngine engine, DotsEdgeMove e) {
    for (final b in _adjacentBoxes(e)) {
      if (engine.boxEdgeCount(b.r, b.c) == 2) return true;
    }
    return false;
  }

  int _thirdSidesCreated(DotsAndBoxesEngine engine, DotsEdgeMove e) {
    var count = 0;
    for (final b in _adjacentBoxes(e)) {
      if (engine.boxEdgeCount(b.r, b.c) == 2) count++;
    }
    return count;
  }
}
