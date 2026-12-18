import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'ranking_persistence.dart';

class FileRankingPersistence implements RankingPersistence {
  static const String _fileName = 'jogos_classicos_rankings_v1.json';
  String? _memoryFallback;

  Future<File?> _resolveFile() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      return File('${dir.path}/$_fileName');
    } catch (_) {
      return null;
    }
  }

  @override
  Future<String?> readJson() async {
    final file = await _resolveFile();
    if (file == null) return _memoryFallback;
    try {
      if (await file.exists()) {
        return await file.readAsString();
      }
      return null;
    } catch (_) {
      return _memoryFallback;
    }
  }

  @override
  Future<void> writeJson(String content) async {
    _memoryFallback = content;
    final file = await _resolveFile();
    if (file == null) return;
    try {
      await file.parent.create(recursive: true);
      await file.writeAsString(content, flush: true);
    } catch (_) {}
  }
}

RankingPersistence createDefaultRankingPersistence() => FileRankingPersistence();
