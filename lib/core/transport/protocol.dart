import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../theme/arcade_theme.dart';

enum GameId {
  battleship,
  checkers,
  tictactoe,
  connect4,
  pong,
  ludo,
  domino,
  dotsAndBoxes,
  memory;

  String get title {
    switch (this) {
      case GameId.battleship:
        return 'Batalha Naval';
      case GameId.checkers:
        return 'Damas';
      case GameId.tictactoe:
        return 'Jogo da Velha';
      case GameId.connect4:
        return 'Ligue 4';
      case GameId.pong:
        return 'Pong';
      case GameId.ludo:
        return 'Ludo';
      case GameId.domino:
        return 'Dominó';
      case GameId.dotsAndBoxes:
        return 'Pontos e Caixas';
      case GameId.memory:
        return 'Memória';
    }
  }

  String get subtitle {
    switch (this) {
      case GameId.battleship:
        return 'Encontre e afunde a frota escondida';
      case GameId.checkers:
        return 'Tabuleiro clássico com dama voadora';
      case GameId.tictactoe:
        return 'Partidas rápidas de 3 em linha';
      case GameId.connect4:
        return 'Solte as fichas e conecte 4 primeiro';
      case GameId.pong:
        return 'Rebata a bola em tempo real';
      case GameId.ludo:
        return 'Corra com seus 4 peões até o centro';
      case GameId.domino:
        return 'Combine as pontas e bata primeiro';
      case GameId.dotsAndBoxes:
        return 'Feche mais quadrados que os amigos';
      case GameId.memory:
        return 'Encontre os pares e marque mais pontos';
    }
  }

  String get modeBadge {
    switch (this) {
      case GameId.pong:
        return 'Tempo real';
      case GameId.battleship:
      case GameId.checkers:
      case GameId.tictactoe:
      case GameId.connect4:
      case GameId.ludo:
      case GameId.domino:
      case GameId.dotsAndBoxes:
      case GameId.memory:
        return 'Turnos';
    }
  }

  int get maxPlayers {
    switch (this) {
      case GameId.ludo:
      case GameId.domino:
      case GameId.dotsAndBoxes:
      case GameId.memory:
        return 4;
      case GameId.battleship:
      case GameId.checkers:
      case GameId.tictactoe:
      case GameId.connect4:
      case GameId.pong:
        return 2;
    }
  }

  bool get supportsUpTo4 => maxPlayers >= 4;

  String get playersBadge => maxPlayers > 2 ? '2–4P' : '2P';

  IconData get icon {
    switch (this) {
      case GameId.battleship:
        return Icons.directions_boat_rounded;
      case GameId.checkers:
        return Icons.grid_on_rounded;
      case GameId.tictactoe:
        return Icons.tag_rounded;
      case GameId.connect4:
        return Icons.blur_circular_rounded;
      case GameId.pong:
        return Icons.sports_tennis_rounded;
      case GameId.ludo:
        return Icons.casino_rounded;
      case GameId.domino:
        return Icons.view_module_rounded;
      case GameId.dotsAndBoxes:
        return Icons.border_all_rounded;
      case GameId.memory:
        return Icons.style_rounded;
    }
  }

  Color get accentColor {
    switch (this) {
      case GameId.battleship:
        return ArcadeColors.primaryBlue;
      case GameId.checkers:
        return const Color(0xFFB45309);
      case GameId.tictactoe:
        return ArcadeColors.emerald;
      case GameId.connect4:
        return ArcadeColors.red;
      case GameId.pong:
        return ArcadeColors.indigo;
      case GameId.ludo:
        return const Color(0xFF0EA5E9);
      case GameId.domino:
        return const Color(0xFF7C3AED);
      case GameId.dotsAndBoxes:
        return const Color(0xFFEA580C);
      case GameId.memory:
        return const Color(0xFFDB2777);
    }
  }

  static GameId? fromWire(String? raw) {
    for (final g in GameId.values) {
      if (g.name == raw) return g;
    }
    return null;
  }
}

enum PlayerSide {
  p1,
  p2,
  p3,
  p4;

  PlayerSide get opponent => this == PlayerSide.p1 ? PlayerSide.p2 : PlayerSide.p1;

  String get shortLabel => 'P${index + 1}';

  Color get color {
    switch (this) {
      case PlayerSide.p1:
        return ArcadeColors.primaryBlue;
      case PlayerSide.p2:
        return ArcadeColors.coral;
      case PlayerSide.p3:
        return ArcadeColors.emerald;
      case PlayerSide.p4:
        return ArcadeColors.amber;
    }
  }

  String get colorName {
    switch (this) {
      case PlayerSide.p1:
        return 'Azul';
      case PlayerSide.p2:
        return 'Vermelho';
      case PlayerSide.p3:
        return 'Verde';
      case PlayerSide.p4:
        return 'Amarelo';
    }
  }

  PlayerSide next(int playerCount) =>
      PlayerSide.values[(index + 1) % playerCount];

  static PlayerSide fromIndex(int idx) =>
      PlayerSide.values[idx.clamp(0, PlayerSide.values.length - 1)];

  static PlayerSide? fromWire(String? raw) {
    for (final side in PlayerSide.values) {
      if (side.name == raw) return side;
    }
    return null;
  }
}

enum MessageType {
  hello,
  helloAck,
  roomState,
  gameSelect,
  ready,
  startMatch,
  move,
  stateSync,
  pongInput,
  pongFrame,
  rematch,
  chatEmote,
  ping,
  pongRtt,
  leave;

  static MessageType? fromWire(String? raw) {
    for (final type in MessageType.values) {
      if (type.name == raw) return type;
    }
    return null;
  }
}

class ProtocolMessage {
  static const int currentVersion = 1;

  final int v;
  final MessageType type;
  final int seq;
  final int ts;
  final Map<String, dynamic> payload;

  const ProtocolMessage({
    this.v = currentVersion,
    required this.type,
    required this.seq,
    required this.ts,
    this.payload = const <String, dynamic>{},
  });

  factory ProtocolMessage.create({
    required MessageType type,
    required int seq,
    Map<String, dynamic> payload = const <String, dynamic>{},
  }) {
    return ProtocolMessage(
      v: currentVersion,
      type: type,
      seq: seq,
      ts: DateTime.now().millisecondsSinceEpoch,
      payload: payload,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'v': v,
        'type': type.name,
        'seq': seq,
        'ts': ts,
        'payload': payload,
      };

  String encode() => jsonEncode(toJson());

  static ProtocolMessage? tryDecode(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is! Map<String, dynamic>) return null;
      final type = MessageType.fromWire(decoded['type'] as String?);
      if (type == null) return null;
      final v = (decoded['v'] as num?)?.toInt() ?? 1;
      final seq = (decoded['seq'] as num?)?.toInt() ?? 0;
      final ts = (decoded['ts'] as num?)?.toInt() ?? 0;
      final rawPayload = decoded['payload'];
      final payload = rawPayload is Map<String, dynamic>
          ? rawPayload
          : (rawPayload is Map
              ? Map<String, dynamic>.from(rawPayload)
              : <String, dynamic>{});
      return ProtocolMessage(
        v: v,
        type: type,
        seq: seq,
        ts: ts,
        payload: payload,
      );
    } catch (_) {
      return null;
    }
  }
}
