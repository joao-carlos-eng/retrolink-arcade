import 'dart:math' as math;

import '../../core/transport/protocol.dart';

class GridCoord {
  final int r;
  final int c;

  const GridCoord(this.r, this.c);

  Map<String, dynamic> toJson() => <String, dynamic>{'r': r, 'c': c};

  factory GridCoord.fromJson(Map<String, dynamic> json) => GridCoord(
        (json['r'] as num).toInt(),
        (json['c'] as num).toInt(),
      );

  @override
  bool operator ==(Object other) =>
      other is GridCoord && other.r == r && other.c == c;

  @override
  int get hashCode => Object.hash(r, c);
}

class ShipSpec {
  final String id;
  final String name;
  final int length;

  const ShipSpec(this.id, this.name, this.length);
}

const List<ShipSpec> kBattleshipFleet = <ShipSpec>[
  ShipSpec('carrier', 'Porta-Aviões', 5),
  ShipSpec('battleship', 'Encouraçado', 4),
  ShipSpec('cruiser', 'Cruzador', 3),
  ShipSpec('submarine', 'Submarino', 3),
  ShipSpec('destroyer', 'Contratorpedeiro', 2),
];

class PlacedShip {
  final ShipSpec spec;
  final int row;
  final int col;
  final bool horizontal;
  final Set<GridCoord> hits;

  PlacedShip({
    required this.spec,
    required this.row,
    required this.col,
    required this.horizontal,
    Set<GridCoord>? hits,
  }) : hits = hits ?? <GridCoord>{};

  List<GridCoord> get cells => List<GridCoord>.generate(
        spec.length,
        (i) => GridCoord(
          horizontal ? row : row + i,
          horizontal ? col + i : col,
        ),
      );

  bool occupies(int r, int c) {
    if (horizontal) {
      return r == row && c >= col && c < col + spec.length;
    }
    return c == col && r >= row && r < row + spec.length;
  }

  bool get isSunk => hits.length >= spec.length;
}

class ShotOutcome {
  final int row;
  final int col;
  final bool isHit;
  final bool alreadyShot;
  final PlacedShip? sunkShip;
  final bool allSunk;

  const ShotOutcome({
    required this.row,
    required this.col,
    required this.isHit,
    this.alreadyShot = false,
    this.sunkShip,
    this.allSunk = false,
  });
}

enum RadarCellState {
  unknown,
  miss,
  hit,
  sunk,
}

class BattleshipBoard {
  static const int size = 10;

  final List<PlacedShip> ships = <PlacedShip>[];
  final Set<GridCoord> shotsReceived = <GridCoord>{};

  bool get allShipsPlaced => ships.length == kBattleshipFleet.length;

  int get remainingShipsCount => ships.where((s) => !s.isSunk).length;

  bool get allShipsSunk => ships.isNotEmpty && ships.every((s) => s.isSunk);

  PlacedShip? shipById(String id) {
    for (final s in ships) {
      if (s.spec.id == id) return s;
    }
    return null;
  }

  PlacedShip? shipAt(int r, int c) {
    for (final s in ships) {
      if (s.occupies(r, c)) return s;
    }
    return null;
  }

  bool canPlace(ShipSpec spec, int row, int col, bool horizontal) {
    if (row < 0 || col < 0) return false;
    final endR = horizontal ? row : row + spec.length - 1;
    final endC = horizontal ? col + spec.length - 1 : col;
    if (endR >= size || endC >= size) return false;

    for (var i = 0; i < spec.length; i++) {
      final r = horizontal ? row : row + i;
      final c = horizontal ? col + i : col;
      for (final existing in ships) {
        if (existing.spec.id == spec.id) continue;
        if (existing.occupies(r, c)) return false;
      }
    }
    return true;
  }

  bool placeShip(ShipSpec spec, int row, int col, bool horizontal) {
    if (!canPlace(spec, row, col, horizontal)) return false;
    ships.removeWhere((s) => s.spec.id == spec.id);
    ships.add(PlacedShip(
      spec: spec,
      row: row,
      col: col,
      horizontal: horizontal,
    ));
    return true;
  }

  void removeShip(String id) {
    ships.removeWhere((s) => s.spec.id == id);
  }

  void clear() {
    ships.clear();
    shotsReceived.clear();
  }

  void autoPlaceFleet(math.Random rng) {
    ships.clear();
    shotsReceived.clear();
    for (final spec in kBattleshipFleet) {
      var placed = false;
      for (var attempt = 0; attempt < 400 && !placed; attempt++) {
        final horizontal = rng.nextBool();
        final maxR = horizontal ? size : size - spec.length + 1;
        final maxC = horizontal ? size - spec.length + 1 : size;
        final r = rng.nextInt(maxR);
        final c = rng.nextInt(maxC);
        placed = placeShip(spec, r, c, horizontal);
      }
    }
  }

  ShotOutcome receiveShot(int r, int c) {
    final coord = GridCoord(r, c);
    if (shotsReceived.contains(coord)) {
      return ShotOutcome(
        row: r,
        col: c,
        isHit: shipAt(r, c) != null,
        alreadyShot: true,
        allSunk: allShipsSunk,
      );
    }
    shotsReceived.add(coord);
    final ship = shipAt(r, c);
    if (ship == null) {
      return ShotOutcome(
        row: r,
        col: c,
        isHit: false,
        allSunk: allShipsSunk,
      );
    }
    ship.hits.add(coord);
    final sunk = ship.isSunk ? ship : null;
    return ShotOutcome(
      row: r,
      col: c,
      isHit: true,
      sunkShip: sunk,
      allSunk: allShipsSunk,
    );
  }
}

class BattleshipRadar {
  final Map<GridCoord, RadarCellState> cells = <GridCoord, RadarCellState>{};
  int remainingEnemyShips = kBattleshipFleet.length;
  final List<String> sunkShipNames = <String>[];

  RadarCellState stateAt(int r, int c) =>
      cells[GridCoord(r, c)] ?? RadarCellState.unknown;

  void reset() {
    cells.clear();
    remainingEnemyShips = kBattleshipFleet.length;
    sunkShipNames.clear();
  }

  void recordResult({
    required int r,
    required int c,
    required bool isHit,
    List<GridCoord>? sunkCells,
    String? sunkShipName,
    int? remainingShips,
  }) {
    final coord = GridCoord(r, c);
    if (!isHit) {
      cells[coord] = RadarCellState.miss;
    } else if (sunkCells != null && sunkCells.isNotEmpty) {
      for (final cell in sunkCells) {
        cells[cell] = RadarCellState.sunk;
      }
      if (sunkShipName != null) {
        sunkShipNames.add(sunkShipName);
      }
    } else {
      cells[coord] = RadarCellState.hit;
    }
    if (remainingShips != null) {
      remainingEnemyShips = remainingShips;
    } else if (sunkCells != null && sunkCells.isNotEmpty) {
      remainingEnemyShips = math.max(0, remainingEnemyShips - 1);
    }
  }
}

class BattleshipMatchState {
  final BattleshipBoard p1Board = BattleshipBoard();
  final BattleshipBoard p2Board = BattleshipBoard();
  final BattleshipRadar p1Radar = BattleshipRadar();
  final BattleshipRadar p2Radar = BattleshipRadar();

  PlayerSide currentTurn = PlayerSide.p1;
  PlayerSide? winner;

  void reset({bool autoPlaceP2 = false, math.Random? rng}) {
    p1Board.clear();
    p2Board.clear();
    p1Radar.reset();
    p2Radar.reset();
    currentTurn = PlayerSide.p1;
    winner = null;
    if (autoPlaceP2) {
      p2Board.autoPlaceFleet(rng ?? math.Random());
    }
  }

  ShotOutcome fire({
    required PlayerSide shooter,
    required int row,
    required int col,
  }) {
    final targetBoard = shooter == PlayerSide.p1 ? p2Board : p1Board;
    final shooterRadar = shooter == PlayerSide.p1 ? p1Radar : p2Radar;
    final outcome = targetBoard.receiveShot(row, col);
    if (outcome.alreadyShot) return outcome;

    shooterRadar.recordResult(
      r: row,
      c: col,
      isHit: outcome.isHit,
      sunkCells: outcome.sunkShip?.cells,
      sunkShipName: outcome.sunkShip?.spec.name,
      remainingShips: targetBoard.remainingShipsCount,
    );

    if (outcome.allSunk) {
      winner = shooter;
    } else if (!outcome.isHit) {
      currentTurn = shooter.opponent;
    }
    return outcome;
  }
}
