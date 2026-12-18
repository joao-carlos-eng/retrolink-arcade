abstract class RankingPersistence {
  Future<String?> readJson();

  Future<void> writeJson(String content);
}

class InMemoryRankingPersistence implements RankingPersistence {
  String? _raw;

  InMemoryRankingPersistence([this._raw]);

  @override
  Future<String?> readJson() async => _raw;

  @override
  Future<void> writeJson(String content) async {
    _raw = content;
  }
}
