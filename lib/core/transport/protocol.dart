import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../theme/arcade_theme.dart';

enum GameId {
  battleship,
  checkers,
  tictactoe,
  connect4,
  pong;

  String get title {
    switch (this) {
      case GameId.battleship:
        return 'BATALHA NAVAL';
      case GameId.checkers:
        return 'DAMAS CLÁSSICO';
      case GameId.tictactoe:
        return 'JOGO DA VELHA';
      case GameId.connect4:
        return 'LIGUE 4';
      case GameId.pong:
        return 'PONG RETRÔ';
    }
  }

  String get subtitle {
    switch (this) {
      case GameId.battleship:
        return 'Radar 10×10, frota oculta e tiros táticos';
      case GameId.checkers:
        return 'Captura obrigatória, dama voadora e combos';
      case GameId.tictactoe:
        return 'Duelo rápido 3×3 com placar de série';
      case GameId.connect4:
        return 'Fichas neon com gravidade 7×6';
      case GameId.pong:
        return 'Arena 60 FPS em tempo real';
    }
  }

  String get modeBadge {
    switch (this) {
      case GameId.pong:
        return 'TEMPO REAL';
      case GameId.battleship:
      case GameId.checkers:
      case GameId.tictactoe:
      case GameId.connect4:
        return 'TURNOS';
    }
  }

  Color get accentColor {
    switch (this) {
      case GameId.battleship:
        return ArcadeColors.cyan;
      case GameId.checkers:
        return ArcadeColors.magenta;
      case GameId.tictactoe:
        return ArcadeColors.green;
      case GameId.connect4:
        return ArcadeColors.amber;
      case GameId.pong:
        return ArcadeColors.purple;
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
  p2;

  PlayerSide get opponent => this == PlayerSide.p1 ? PlayerSide.p2 : PlayerSide.p1;

  String get shortLabel => this == PlayerSide.p1 ? 'P1' : 'P2';
}

enum MessageType {
  hello,
  helloAck,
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
