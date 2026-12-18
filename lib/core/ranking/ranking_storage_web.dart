import 'package:web/web.dart' as web;

import 'ranking_persistence.dart';

class WebRankingPersistence implements RankingPersistence {
  static const String _storageKey = 'jogos_classicos_rankings_v1';
  String? _memoryFallback;

  @override
  Future<String?> readJson() async {
    try {
      return web.window.localStorage.getItem(_storageKey) ?? _memoryFallback;
    } catch (_) {
      return _memoryFallback;
    }
  }

  @override
  Future<void> writeJson(String content) async {
    _memoryFallback = content;
    try {
      web.window.localStorage.setItem(_storageKey, content);
    } catch (_) {}
  }
}

RankingPersistence createDefaultRankingPersistence() => WebRankingPersistence();
