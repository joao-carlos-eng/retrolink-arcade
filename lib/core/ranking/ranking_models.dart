import '../transport/protocol.dart';

const List<int> kPlayerAvatarColors = <int>[
  0xFF2563EB, // Azul
  0xFFE11D48, // Coral
  0xFF059669, // Esmeralda
  0xFFD97706, // Âmbar
  0xFF4F46E5, // Índigo
  0xFF0EA5E9, // Azul Claro
  0xFF7C3AED, // Roxo
  0xFFDB2777, // Rosa
];

String normalizePlayerId(String rawName) {
  const accentMap = <String, String>{
    'á': 'a',
    'à': 'a',
    'â': 'a',
    'ã': 'a',
    'ä': 'a',
    'é': 'e',
    'è': 'e',
    'ê': 'e',
    'ë': 'e',
    'í': 'i',
    'ì': 'i',
    'î': 'i',
    'ï': 'i',
    'ó': 'o',
    'ò': 'o',
    'ô': 'o',
    'õ': 'o',
    'ö': 'o',
    'ú': 'u',
    'ù': 'u',
    'û': 'u',
    'ü': 'u',
    'ç': 'c',
    'ñ': 'n',
  };

  final lower = rawName.trim().toLowerCase();
  final buffer = StringBuffer();
  for (var i = 0; i < lower.length; i++) {
    final ch = lower[i];
    final mapped = accentMap[ch] ?? ch;
    if (mapped == ' ' || mapped == '-') {
      buffer.write('_');
    } else if (RegExp(r'[a-z0-9_]').hasMatch(mapped)) {
      buffer.write(mapped);
    }
  }
  final cleaned = buffer
      .toString()
      .replaceAll(RegExp(r'_+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  return cleaned.isEmpty ? 'jogador' : cleaned;
}

class GameStat {
  final int wins;
  final int losses;
  final int draws;
  final int totalScore;
  final int bestScore;

  const GameStat({
    this.wins = 0,
    this.losses = 0,
    this.draws = 0,
    this.totalScore = 0,
    this.bestScore = 0,
  });

  int get played => wins + losses + draws;

  int get rankingPoints => wins * 3 + draws;

  double get winRate => played == 0 ? 0.0 : wins / played;

  GameStat addOutcome({
    required bool won,
    required bool draw,
    int score = 0,
  }) {
    final nextBest = score > bestScore ? score : bestScore;
    return GameStat(
      wins: wins + (won ? 1 : 0),
      losses: losses + (!won && !draw ? 1 : 0),
      draws: draws + (draw ? 1 : 0),
      totalScore: totalScore + (score > 0 ? score : 0),
      bestScore: nextBest,
    );
  }

  GameStat mergeMax(GameStat other) {
    if (other.played > played) return other;
    if (other.played < played) return this;
    if (other.rankingPoints > rankingPoints) return other;
    if (other.rankingPoints < rankingPoints) return this;
    return other.bestScore > bestScore ? other : this;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'w': wins,
        'l': losses,
        'd': draws,
        'ts': totalScore,
        'bs': bestScore,
      };

  factory GameStat.fromJson(Map<String, dynamic> json) {
    return GameStat(
      wins: (json['w'] as num?)?.toInt() ?? 0,
      losses: (json['l'] as num?)?.toInt() ?? 0,
      draws: (json['d'] as num?)?.toInt() ?? 0,
      totalScore: (json['ts'] as num?)?.toInt() ?? 0,
      bestScore: (json['bs'] as num?)?.toInt() ?? 0,
    );
  }
}

class PlayerProfile {
  final String id;
  final String name;
  final int colorValue;
  final DateTime createdAt;
  final DateTime lastPlayedAt;
  final Map<GameId, GameStat> gameStats;

  const PlayerProfile({
    required this.id,
    required this.name,
    required this.colorValue,
    required this.createdAt,
    required this.lastPlayedAt,
    this.gameStats = const <GameId, GameStat>{},
  });

  GameStat statsFor(GameId gameId) => gameStats[gameId] ?? const GameStat();

  GameStat get overallStats {
    var w = 0;
    var l = 0;
    var d = 0;
    var ts = 0;
    var bs = 0;
    for (final s in gameStats.values) {
      w += s.wins;
      l += s.losses;
      d += s.draws;
      ts += s.totalScore;
      if (s.bestScore > bs) bs = s.bestScore;
    }
    return GameStat(
      wins: w,
      losses: l,
      draws: d,
      totalScore: ts,
      bestScore: bs,
    );
  }

  PlayerProfile copyWith({
    String? id,
    String? name,
    int? colorValue,
    DateTime? createdAt,
    DateTime? lastPlayedAt,
    Map<GameId, GameStat>? gameStats,
  }) {
    return PlayerProfile(
      id: id ?? this.id,
      name: name ?? this.name,
      colorValue: colorValue ?? this.colorValue,
      createdAt: createdAt ?? this.createdAt,
      lastPlayedAt: lastPlayedAt ?? this.lastPlayedAt,
      gameStats: gameStats ?? this.gameStats,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'colorValue': colorValue,
        'createdAt': createdAt.millisecondsSinceEpoch,
        'lastPlayedAt': lastPlayedAt.millisecondsSinceEpoch,
        'games': <String, dynamic>{
          for (final entry in gameStats.entries)
            entry.key.name: entry.value.toJson(),
        },
      };

  factory PlayerProfile.fromJson(Map<String, dynamic> json) {
    final name = (json['name'] as String?)?.trim();
    final safeName = (name == null || name.isEmpty) ? 'Jogador' : name;
    final id = (json['id'] as String?)?.trim();
    final safeId = (id == null || id.isEmpty) ? normalizePlayerId(safeName) : id;
    final rawGames = json['games'];
    final parsedGames = <GameId, GameStat>{};
    if (rawGames is Map) {
      for (final entry in rawGames.entries) {
        final gid = GameId.fromWire(entry.key.toString());
        if (gid != null && entry.value is Map) {
          parsedGames[gid] = GameStat.fromJson(
            Map<String, dynamic>.from(entry.value as Map),
          );
        }
      }
    }
    return PlayerProfile(
      id: safeId,
      name: safeName,
      colorValue: (json['colorValue'] as num?)?.toInt() ?? kPlayerAvatarColors[0],
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        (json['createdAt'] as num?)?.toInt() ?? 0,
      ),
      lastPlayedAt: DateTime.fromMillisecondsSinceEpoch(
        (json['lastPlayedAt'] as num?)?.toInt() ?? 0,
      ),
      gameStats: parsedGames,
    );
  }
}

class HeadToHeadGameStat {
  final int aWins;
  final int bWins;
  final int draws;
  final int aScore;
  final int bScore;

  const HeadToHeadGameStat({
    this.aWins = 0,
    this.bWins = 0,
    this.draws = 0,
    this.aScore = 0,
    this.bScore = 0,
  });

  int get played => aWins + bWins + draws;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'aw': aWins,
        'bw': bWins,
        'd': draws,
        'as': aScore,
        'bs': bScore,
      };

  factory HeadToHeadGameStat.fromJson(Map<String, dynamic> json) {
    return HeadToHeadGameStat(
      aWins: (json['aw'] as num?)?.toInt() ?? 0,
      bWins: (json['bw'] as num?)?.toInt() ?? 0,
      draws: (json['d'] as num?)?.toInt() ?? 0,
      aScore: (json['as'] as num?)?.toInt() ?? 0,
      bScore: (json['bs'] as num?)?.toInt() ?? 0,
    );
  }
}

class HeadToHeadRecord {
  final String playerAId;
  final String playerBId;
  final String playerAName;
  final String playerBName;
  final Map<GameId, HeadToHeadGameStat> byGame;

  const HeadToHeadRecord({
    required this.playerAId,
    required this.playerBId,
    required this.playerAName,
    required this.playerBName,
    this.byGame = const <GameId, HeadToHeadGameStat>{},
  });

  static String canonicalKey(String id1, String id2) =>
      id1.compareTo(id2) <= 0 ? '$id1::$id2' : '$id2::$id1';

  int winsFor(String playerId, {GameId? game}) {
    if (game != null) {
      final g = byGame[game];
      if (g == null) return 0;
      if (playerId == playerAId) return g.aWins;
      if (playerId == playerBId) return g.bWins;
      return 0;
    }
    var total = 0;
    for (final g in byGame.values) {
      if (playerId == playerAId) total += g.aWins;
      if (playerId == playerBId) total += g.bWins;
    }
    return total;
  }

  int lossesFor(String playerId, {GameId? game}) {
    if (playerId == playerAId) return winsFor(playerBId, game: game);
    if (playerId == playerBId) return winsFor(playerAId, game: game);
    return 0;
  }

  int drawsFor({GameId? game}) {
    if (game != null) return byGame[game]?.draws ?? 0;
    return byGame.values.fold<int>(0, (acc, g) => acc + g.draws);
  }

  int matchesPlayed({GameId? game}) {
    if (game != null) return byGame[game]?.played ?? 0;
    return byGame.values.fold<int>(0, (acc, g) => acc + g.played);
  }

  HeadToHeadRecord addOutcome({
    required GameId gameId,
    required String aName,
    required String bName,
    String? winnerId,
    required bool isDraw,
    int scoreA = 0,
    int scoreB = 0,
  }) {
    final nextGames = Map<GameId, HeadToHeadGameStat>.from(byGame);
    final prev = nextGames[gameId] ?? const HeadToHeadGameStat();
    nextGames[gameId] = HeadToHeadGameStat(
      aWins: prev.aWins + (!isDraw && winnerId == playerAId ? 1 : 0),
      bWins: prev.bWins + (!isDraw && winnerId == playerBId ? 1 : 0),
      draws: prev.draws + (isDraw ? 1 : 0),
      aScore: prev.aScore + scoreA,
      bScore: prev.bScore + scoreB,
    );
    return HeadToHeadRecord(
      playerAId: playerAId,
      playerBId: playerBId,
      playerAName: aName,
      playerBName: bName,
      byGame: nextGames,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'aId': playerAId,
        'bId': playerBId,
        'aName': playerAName,
        'bName': playerBName,
        'games': <String, dynamic>{
          for (final entry in byGame.entries) entry.key.name: entry.value.toJson(),
        },
      };

  factory HeadToHeadRecord.fromJson(Map<String, dynamic> json) {
    final rawGames = json['games'];
    final parsed = <GameId, HeadToHeadGameStat>{};
    if (rawGames is Map) {
      for (final entry in rawGames.entries) {
        final gid = GameId.fromWire(entry.key.toString());
        if (gid != null && entry.value is Map) {
          parsed[gid] = HeadToHeadGameStat.fromJson(
            Map<String, dynamic>.from(entry.value as Map),
          );
        }
      }
    }
    return HeadToHeadRecord(
      playerAId: (json['aId'] as String?) ?? '',
      playerBId: (json['bId'] as String?) ?? '',
      playerAName: (json['aName'] as String?) ?? 'Jogador A',
      playerBName: (json['bName'] as String?) ?? 'Jogador B',
      byGame: parsed,
    );
  }
}

class MatchHistoryEntry {
  final String id;
  final GameId gameId;
  final DateTime playedAt;
  final List<String> participantIds;
  final List<String> participantNames;
  final String? winnerId;
  final bool isDraw;
  final String modeLabel;
  final Map<String, int> scoresByPlayerId;

  const MatchHistoryEntry({
    required this.id,
    required this.gameId,
    required this.playedAt,
    required this.participantIds,
    required this.participantNames,
    this.winnerId,
    required this.isDraw,
    required this.modeLabel,
    this.scoresByPlayerId = const <String, int>{},
  });

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'gameId': gameId.name,
        'playedAt': playedAt.millisecondsSinceEpoch,
        'pIds': participantIds,
        'pNames': participantNames,
        'winnerId': winnerId,
        'isDraw': isDraw,
        'modeLabel': modeLabel,
        'scores': scoresByPlayerId,
      };

  factory MatchHistoryEntry.fromJson(Map<String, dynamic> json) {
    final rawScores = json['scores'];
    final scores = <String, int>{};
    if (rawScores is Map) {
      for (final entry in rawScores.entries) {
        scores[entry.key.toString()] = (entry.value as num?)?.toInt() ?? 0;
      }
    }
    return MatchHistoryEntry(
      id: (json['id'] as String?) ?? '',
      gameId: GameId.fromWire(json['gameId'] as String?) ?? GameId.tictactoe,
      playedAt: DateTime.fromMillisecondsSinceEpoch(
        (json['playedAt'] as num?)?.toInt() ?? 0,
      ),
      participantIds: (json['pIds'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const <String>[],
      participantNames: (json['pNames'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const <String>[],
      winnerId: json['winnerId'] as String?,
      isDraw: (json['isDraw'] as bool?) ?? false,
      modeLabel: (json['modeLabel'] as String?) ?? '',
      scoresByPlayerId: scores,
    );
  }
}

class MatchParticipantInput {
  final String id;
  final String name;
  final bool isHuman;
  final int score;

  const MatchParticipantInput({
    required this.id,
    required this.name,
    required this.isHuman,
    this.score = 0,
  });
}

class RankedPlayerEntry {
  final int rank;
  final PlayerProfile profile;
  final GameStat stats;

  const RankedPlayerEntry({
    required this.rank,
    required this.profile,
    required this.stats,
  });
}
