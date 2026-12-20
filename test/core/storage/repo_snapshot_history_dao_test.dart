import 'package:flutter_test/flutter_test.dart';
import 'package:github_news/core/domain/data_freshness.dart';
import 'package:github_news/core/storage/cache_meta_dao.dart';
import 'package:github_news/core/storage/json_snapshot_cache_dao.dart';
import 'package:github_news/core/storage/local_database.dart';
import 'package:github_news/core/storage/repo_snapshot_history_dao.dart';

void main() {
  late LocalDatabase db;
  late RepoSnapshotHistoryDao dao;

  setUp(() async {
    db = await LocalDatabase.openInMemory();
    final meta = CacheMetaDao(db.executor);
    dao = RepoSnapshotHistoryDao(JsonSnapshotCacheDao(db.executor, meta));
  });

  tearDown(() async {
    await db.close();
  });

  test('starTrend should require at least two observed days', () async {
    await dao.record(fullName: 'openai/codex', stars: 100, forks: 10, capturedAt: DateTime.utc(2026, 7, 1, 8));

    expect(await dao.starTrend('openai/codex'), isNull);
  });

  test('starTrend should return ordered observed values across days', () async {
    await dao.record(fullName: 'openai/codex', stars: 120, forks: 12, capturedAt: DateTime.utc(2026, 7, 2, 8));
    await dao.record(fullName: 'openai/codex', stars: 100, forks: 10, capturedAt: DateTime.utc(2026, 7, 1, 8));

    final trend = await dao.starTrend('openai/codex');

    expect(trend?.values, [100, 120]);
    expect(trend?.dates, [DateTime.utc(2026, 7, 1), DateTime.utc(2026, 7, 2)]);
    expect(trend?.basis, MetricBasis.observed);
  });

  test('record should overwrite same-day snapshot and cap history', () async {
    for (var i = 0; i < repoSnapshotHistoryMaxPoints + 2; i++) {
      await dao.record(
        fullName: 'openai/codex',
        stars: 100 + i,
        forks: 10 + i,
        capturedAt: DateTime.utc(2026, 7, 1).add(Duration(days: i)),
      );
    }
    await dao.record(fullName: 'openai/codex', stars: 999, forks: 99, capturedAt: DateTime.utc(2026, 8, 1, 23));

    final trend = await dao.starTrend('openai/codex');

    expect(trend?.values.length, repoSnapshotHistoryMaxPoints);
    expect(trend?.values.last, 999);
  });

  group('损坏的历史快照', () {
    late JsonSnapshotCacheDao cache;

    setUp(() {
      cache = JsonSnapshotCacheDao(db.executor, CacheMetaDao(db.executor));
    });

    test('单个坏点只被跳过,其余观测点仍可用', () async {
      await cache.upsert(
        key: 'repo_snapshot_history:v1:openai/codex',
        payload: {
          'fullName': 'openai/codex',
          'points': [
            {'day': '2026-07-01', 'stars': 100, 'forks': 10, 'capturedAt': '2026-07-01T08:00:00.000Z'},
            {'day': '2026-07-02', 'stars': 'bad', 'forks': 11, 'capturedAt': '2026-07-02T08:00:00.000Z'},
            {'day': '2026-07-03', 'stars': 130, 'forks': 13, 'capturedAt': 'not-a-date'},
          ],
        },
        now: DateTime.utc(2026, 7, 3),
      );

      expect((await dao.starTrend('openai/codex'))?.values, isNull, reason: '只剩一个有效点,不构成趋势');

      await dao.record(fullName: 'openai/codex', stars: 150, forks: 15, capturedAt: DateTime.utc(2026, 7, 4, 8));

      expect((await dao.starTrend('openai/codex'))?.values, [100, 150]);
    });

    test('payload 整体损坏时按空历史处理,由下一次记录覆盖自愈', () async {
      const key = 'repo_snapshot_history:v1:vllm-project/vllm';
      await cache.upsert(key: key, payload: {'points': 'not-a-list'}, now: DateTime.utc(2026, 7, 3));

      expect(await dao.starTrend('vllm-project/vllm'), isNull);

      await dao.record(fullName: 'vllm-project/vllm', stars: 10, forks: 1, capturedAt: DateTime.utc(2026, 7, 4, 8));

      expect((await cache.read(key))?['points'], hasLength(1));
    });
  });
}
