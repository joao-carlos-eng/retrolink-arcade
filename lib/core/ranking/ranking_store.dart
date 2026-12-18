import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../transport/protocol.dart';
import 'ranking_models.dart';
import 'ranking_persistence.dart';
import 'ranking_storage.dart';

class RankingStore extends ChangeNotifier {
  static const int _schemaVersion = 1;
  static const int _maxHistory = 50;

  final RankingPersistence _persistence;

  String _activePlayerId = 'jogador_1';
  final Map<String, PlayerProfile> _players = <String, PlayerProfile>{};
  final Map<String, HeadToHeadRecord> _headToHead =
      <String, HeadToHeadRecord>{};
  final List<MatchHistoryEntry> _recentMatches = <MatchHistoryEntry>[];
  final List<String> _localSeatPlayerIds = <String>['', '', ''];

  bool isLoaded = false;
  bool _modifiedBeforeLoad = false;
  bool _disposed = false;

  RankingStore({RankingPersistence? persistence})
      : _persistence = persistence ?? createDefaultRankingPersistence() {
    final now = DateTime.now();
    _players[_activePlayerId] = PlayerProfile(
      id: _activePlayerId,
      name: 'Jogador 1',
      colorValue: kPlayerAvatarColors[0],
      createdAt: now,
      lastPlayedAt: now,
    );
  }

  String get activePlayerId => _activePlayerId;

  PlayerProfile get activePlayer =>
      _players[_activePlayerId] ??
      _players.values.first;

  List<PlayerProfile> get players {
    final list = _players.values.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  }

  Map<String, PlayerProfile> get playersById =>
      Map<String, PlayerProfile>.unmodifiable(_players);

  List<MatchHistoryEntry> get recentMatches =>
      List<MatchHistoryEntry>.unmodifiable(_recentMatches);

  PlayerProfile? playerById(String id) => _players[id];

  PlayerProfile? localSeatPlayer(int seatIndex) {
    if (seatIndex == 0) return activePlayer;
    final idx = seatIndex - 1;
    if (idx < 0 || idx >= _localSeatPlayerIds.length) return null;
    final id = _localSeatPlayerIds[idx];
    if (id.isEmpty) return null;
    return _players[id];
  }

  Future<void> load() async {
    final raw = await _persistence.readJson();
    if (_disposed) return;
    if (raw == null || raw.trim().isEmpty) {
      isLoaded = true;
      notifyListeners();
      return;
    }

    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        isLoaded = true;
        return;
      }

      if (!_modifiedBeforeLoad) {
        final rawPlayers = decoded['players'];
        if (rawPlayers is Map && rawPlayers.isNotEmpty) {
          _players.clear();
          for (final entry in rawPlayers.entries) {
            if (entry.value is Map) {
              final prof = PlayerProfile.fromJson(
                Map<String, dynamic>.from(entry.value as Map),
              );
              _players[prof.id] = prof;
            }
          }
        }

        final savedActive = decoded['activePlayerId'] as String?;
        if (savedActive != null && _players.containsKey(savedActive)) {
          _activePlayerId = savedActive;
        } else if (_players.isNotEmpty) {
          _activePlayerId = _players.keys.first;
        }
      }

      final rawH2H = decoded['headToHead'];
      if (rawH2H is Map && !_modifiedBeforeLoad) {
        _headToHead.clear();
        for (final entry in rawH2H.entries) {
          if (entry.value is Map) {
            final rec = HeadToHeadRecord.fromJson(
              Map<String, dynamic>.from(entry.value as Map),
            );
            if (rec.playerAId.isNotEmpty && rec.playerBId.isNotEmpty) {
              _headToHead[HeadToHeadRecord.canonicalKey(
                rec.playerAId,
                rec.playerBId,
              )] = rec;
            }
          }
        }
      }

      final rawMatches = decoded['recentMatches'];
      if (rawMatches is List && !_modifiedBeforeLoad) {
        _recentMatches
          ..clear()
          ..addAll(
            rawMatches
                .whereType<Map>()
                .map((m) => MatchHistoryEntry.fromJson(
                      Map<String, dynamic>.from(m),
                    ))
                .take(_maxHistory),
          );
      }

      final rawSeats = decoded['localSeatPlayerIds'];
      if (rawSeats is List && !_modifiedBeforeLoad) {
        for (var i = 0; i < _localSeatPlayerIds.length && i < rawSeats.length; i++) {
          final seatId = rawSeats[i]?.toString() ?? '';
          _localSeatPlayerIds[i] =
              _players.containsKey(seatId) ? seatId : '';
        }
      }
    } catch (_) {
      // Ignore corrupted persistence JSON cleanly.
    }

    if (_disposed) return;
    isLoaded = true;
    notifyListeners();
  }

  Future<void> save() async {
    final payload = jsonEncode(<String, dynamic>{
      'v': _schemaVersion,
      'activePlayerId': _activePlayerId,
      'localSeatPlayerIds': _localSeatPlayerIds,
      'players': <String, dynamic>{
        for (final entry in _players.entries) entry.key: entry.value.toJson(),
      },
      'headToHead': <String, dynamic>{
        for (final entry in _headToHead.entries) entry.key: entry.value.toJson(),
      },
      'recentMatches': _recentMatches.map((m) => m.toJson()).toList(),
    });
    await _persistence.writeJson(payload);
  }

  int _pickColorFor(String id) {
    final idx = _players.length % kPlayerAvatarColors.length;
    return kPlayerAvatarColors[idx];
  }

  PlayerProfile ensurePlayer(
    String name, {
    int? colorValue,
    bool saveNow = true,
  }) {
    _modifiedBeforeLoad = true;
    final trimmed = name.trim();
    final safeName = trimmed.isEmpty ? 'Jogador' : trimmed;
    final id = normalizePlayerId(safeName);
    final now = DateTime.now();

    final existing = _players[id];
    if (existing != null) {
      final updated = existing.copyWith(
        name: safeName,
        colorValue: colorValue ?? existing.colorValue,
      );
      _players[id] = updated;
      if (saveNow) {
        save();
        notifyListeners();
      }
      return updated;
    }

    final created = PlayerProfile(
      id: id,
      name: safeName,
      colorValue: colorValue ?? _pickColorFor(id),
      createdAt: now,
      lastPlayedAt: now,
    );
    _players[id] = created;
    if (saveNow) {
      save();
      notifyListeners();
    }
    return created;
  }

  PlayerProfile setActivePlayerByName(String name) {
    _modifiedBeforeLoad = true;
    final trimmed = name.trim();
    final safeName = trimmed.isEmpty ? 'Jogador 1' : trimmed;
    final newId = normalizePlayerId(safeName);

    final oldId = _activePlayerId;
    final oldProfile = _players[oldId];
    if (newId != oldId &&
        oldId == 'jogador_1' &&
        oldProfile != null &&
        oldProfile.overallStats.played == 0) {
      _players.remove('jogador_1');
    }

    final profile = ensurePlayer(safeName, saveNow: false);
    _activePlayerId = profile.id;
    save();
    notifyListeners();
    return profile;
  }

  void setActivePlayerById(String id) {
    if (!_players.containsKey(id)) return;
    _modifiedBeforeLoad = true;
    _activePlayerId = id;
    save();
    notifyListeners();
  }

  PlayerProfile createOrUpdatePlayer({
    required String name,
    required int colorValue,
    String? existingId,
  }) {
    _modifiedBeforeLoad = true;
    final trimmed = name.trim();
    final safeName = trimmed.isEmpty ? 'Jogador' : trimmed;
    final now = DateTime.now();

    if (existingId != null && _players.containsKey(existingId)) {
      final prev = _players[existingId]!;
      final updated = prev.copyWith(name: safeName, colorValue: colorValue);
      _players[existingId] = updated;
      save();
      notifyListeners();
      return updated;
    }

    var id = normalizePlayerId(safeName);
    if (_players.containsKey(id)) {
      // If different display name normalized to the same base id, suffix cleanly.
      if (_players[id]!.name.toLowerCase() != safeName.toLowerCase()) {
        var suffix = 2;
        while (_players.containsKey('${id}_$suffix')) {
          suffix++;
        }
        id = '${id}_$suffix';
      } else {
        final updated =
            _players[id]!.copyWith(name: safeName, colorValue: colorValue);
        _players[id] = updated;
        save();
        notifyListeners();
        return updated;
      }
    }

    final created = PlayerProfile(
      id: id,
      name: safeName,
      colorValue: colorValue,
      createdAt: now,
      lastPlayedAt: now,
    );
    _players[id] = created;
    save();
    notifyListeners();
    return created;
  }

  bool deletePlayer(String id) {
    if (id == _activePlayerId || !_players.containsKey(id)) {
      return false;
    }
    _modifiedBeforeLoad = true;
    _players.remove(id);
    for (var i = 0; i < _localSeatPlayerIds.length; i++) {
      if (_localSeatPlayerIds[i] == id) {
        _localSeatPlayerIds[i] = '';
      }
    }
    save();
    notifyListeners();
    return true;
  }

  void setLocalSeatPlayer(int seatIndex, String playerId) {
    if (seatIndex < 1 || seatIndex > 3) return;
    _modifiedBeforeLoad = true;
    _localSeatPlayerIds[seatIndex - 1] =
        _players.containsKey(playerId) ? playerId : '';
    save();
    notifyListeners();
  }

  Future<void> recordMatch({
    required GameId gameId,
    required List<MatchParticipantInput> participants,
    String? winnerId,
    required bool isDraw,
    required String modeLabel,
  }) async {
    _modifiedBeforeLoad = true;
    final humans = participants.where((p) => p.isHuman).toList();
    if (humans.isEmpty) return;

    final now = DateTime.now();

    // Ensure every human participant has a persisted profile and update game stats
    final resolvedHumans = <MatchParticipantInput>[];
    for (final p in humans) {
      final profile = _players[p.id] ?? ensurePlayer(p.name, saveNow: false);
      final canonicalId = profile.id;
      resolvedHumans.add(
        MatchParticipantInput(
          id: canonicalId,
          name: profile.name,
          isHuman: true,
          score: p.score,
        ),
      );

      final updatedStats = Map<GameId, GameStat>.from(profile.gameStats);
      final prevStat = updatedStats[gameId] ?? const GameStat();
      final isWinner = !isDraw &&
          winnerId != null &&
          (winnerId == p.id || winnerId == canonicalId);
      updatedStats[gameId] = prevStat.addOutcome(
        won: isWinner,
        draw: isDraw,
        score: p.score,
      );

      _players[canonicalId] = profile.copyWith(
        lastPlayedAt: now,
        gameStats: updatedStats,
      );
    }

    String? canonicalWinnerId;
    if (!isDraw && winnerId != null) {
      for (var i = 0; i < humans.length; i++) {
        if (humans[i].id == winnerId || resolvedHumans[i].id == winnerId) {
          canonicalWinnerId = resolvedHumans[i].id;
          break;
        }
      }
      canonicalWinnerId ??= winnerId;
    }

    // Update Head-to-Head records for every pair of human players
    for (var i = 0; i < resolvedHumans.length; i++) {
      for (var j = i + 1; j < resolvedHumans.length; j++) {
        final h1 = resolvedHumans[i];
        final h2 = resolvedHumans[j];
        if (h1.id == h2.id) continue;

        final orderedFirstIsH1 = h1.id.compareTo(h2.id) <= 0;
        final a = orderedFirstIsH1 ? h1 : h2;
        final b = orderedFirstIsH1 ? h2 : h1;
        final key = HeadToHeadRecord.canonicalKey(a.id, b.id);

        final prev = _headToHead[key] ??
            HeadToHeadRecord(
              playerAId: a.id,
              playerBId: b.id,
              playerAName: a.name,
              playerBName: b.name,
            );

        // In 3-4P, if neither of (a,b) was the single winner and not draw, do not credit false draw between them unless it's a 2-human match or one of them won.
        final shouldRecordH2H =
            resolvedHumans.length == 2 || isDraw || canonicalWinnerId == a.id || canonicalWinnerId == b.id;
        if (!shouldRecordH2H) continue;

        _headToHead[key] = prev.addOutcome(
          gameId: gameId,
          aName: a.name,
          bName: b.name,
          winnerId: canonicalWinnerId,
          isDraw: isDraw,
          scoreA: a.score,
          scoreB: b.score,
        );
      }
    }

    final entry = MatchHistoryEntry(
      id: '${now.millisecondsSinceEpoch}_${gameId.name}',
      gameId: gameId,
      playedAt: now,
      participantIds: resolvedHumans.map((e) => e.id).toList(),
      participantNames: resolvedHumans.map((e) => e.name).toList(),
      winnerId: canonicalWinnerId,
      isDraw: isDraw,
      modeLabel: modeLabel,
      scoresByPlayerId: <String, int>{
        for (final h in resolvedHumans) h.id: h.score,
      },
    );
    _recentMatches.insert(0, entry);
    if (_recentMatches.length > _maxHistory) {
      _recentMatches.removeRange(_maxHistory, _recentMatches.length);
    }

    await save();
    if (!_disposed) {
      notifyListeners();
    }
  }

  List<RankedPlayerEntry> leaderboard({
    GameId? gameId,
    Iterable<String>? onlyPlayerIds,
  }) {
    final filterSet = onlyPlayerIds?.toSet();
    final rows = <({PlayerProfile profile, GameStat stats})>[];
    for (final p in _players.values) {
      if (filterSet != null && !filterSet.contains(p.id)) continue;
      final stat = gameId == null ? p.overallStats : p.statsFor(gameId);
      rows.add((profile: p, stats: stat));
    }

    rows.sort((a, b) {
      final ptsCmp = b.stats.rankingPoints.compareTo(a.stats.rankingPoints);
      if (ptsCmp != 0) return ptsCmp;
      final wCmp = b.stats.wins.compareTo(a.stats.wins);
      if (wCmp != 0) return wCmp;
      final wrCmp = b.stats.winRate.compareTo(a.stats.winRate);
      if (wrCmp != 0) return wrCmp;
      final pCmp = b.stats.played.compareTo(a.stats.played);
      if (pCmp != 0) return pCmp;
      return a.profile.name
          .toLowerCase()
          .compareTo(b.profile.name.toLowerCase());
    });

    return List<RankedPlayerEntry>.generate(
      rows.length,
      (i) => RankedPlayerEntry(
        rank: i + 1,
        profile: rows[i].profile,
        stats: rows[i].stats,
      ),
    );
  }

  int? rankOf(String playerId, {GameId? gameId}) {
    final board = leaderboard(gameId: gameId);
    for (final entry in board) {
      if (entry.profile.id == playerId) {
        return entry.rank;
      }
    }
    return null;
  }

  HeadToHeadRecord? headToHeadBetween(String idA, String idB) {
    if (idA == idB) return null;
    return _headToHead[HeadToHeadRecord.canonicalKey(idA, idB)];
  }

  List<({PlayerProfile opponent, HeadToHeadRecord record})> rivalsOf(
    String playerId, {
    GameId? gameId,
  }) {
    final results = <({PlayerProfile opponent, HeadToHeadRecord record})>[];
    for (final rec in _headToHead.values) {
      if (rec.playerAId != playerId && rec.playerBId != playerId) continue;
      if (rec.matchesPlayed(game: gameId) <= 0) continue;
      final oppId = rec.playerAId == playerId ? rec.playerBId : rec.playerAId;
      final oppName =
          rec.playerAId == playerId ? rec.playerBName : rec.playerAName;
      final opponent = _players[oppId] ??
          PlayerProfile(
            id: oppId,
            name: oppName,
            colorValue: kPlayerAvatarColors[1],
            createdAt: DateTime.now(),
            lastPlayedAt: DateTime.now(),
          );
      results.add((opponent: opponent, record: rec));
    }

    results.sort(
      (a, b) => b.record
          .matchesPlayed(game: gameId)
          .compareTo(a.record.matchesPlayed(game: gameId)),
    );
    return results;
  }

  Map<String, dynamic> exportProfileSummary(String playerId) {
    final p = _players[playerId];
    if (p == null) return const <String, dynamic>{};
    return <String, dynamic>{
      'id': p.id,
      'name': p.name,
      'colorValue': p.colorValue,
      'games': <String, dynamic>{
        for (final e in p.gameStats.entries) e.key.name: e.value.toJson(),
      },
    };
  }

  void mergeRemoteProfileSummary(Map<String, dynamic> raw) {
    final rawName = (raw['name'] as String?)?.trim();
    if (rawName == null || rawName.isEmpty) return;
    _modifiedBeforeLoad = true;
    final rawId = (raw['id'] as String?)?.trim();
    final id = (rawId == null || rawId.isEmpty)
        ? normalizePlayerId(rawName)
        : rawId;
    final color = (raw['colorValue'] as num?)?.toInt();

    final remoteGames = <GameId, GameStat>{};
    final rawGames = raw['games'];
    if (rawGames is Map) {
      for (final entry in rawGames.entries) {
        final gid = GameId.fromWire(entry.key.toString());
        if (gid != null && entry.value is Map) {
          remoteGames[gid] = GameStat.fromJson(
            Map<String, dynamic>.from(entry.value as Map),
          );
        }
      }
    }

    final now = DateTime.now();
    final existing = _players[id];
    if (existing == null) {
      _players[id] = PlayerProfile(
        id: id,
        name: rawName,
        colorValue: color ?? _pickColorFor(id),
        createdAt: now,
        lastPlayedAt: now,
        gameStats: remoteGames,
      );
    } else {
      final merged = Map<GameId, GameStat>.from(existing.gameStats);
      for (final entry in remoteGames.entries) {
        final prev = merged[entry.key];
        merged[entry.key] =
            prev == null ? entry.value : prev.mergeMax(entry.value);
      }
      _players[id] = existing.copyWith(
        name: rawName,
        colorValue: color ?? existing.colorValue,
        gameStats: merged,
      );
    }

    if (!_disposed) {
      save();
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
