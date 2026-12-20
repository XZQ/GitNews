import 'package:flutter_test/flutter_test.dart';
import 'package:github_news/core/config/cache_ttl_config.dart';
import 'package:github_news/core/storage/cache_meta_dao.dart';
import 'package:github_news/core/storage/local_database.dart';
import 'package:github_news/features/ai_news/data/ai_news_cache_dao.dart';
import 'package:github_news/features/ai_news/domain/ai_news_item.dart';

/*
*资讯条目的保留窗口(README 承诺的 2 天):此前 cached_at 只写不读,
*条目表只增不减;现在每次成功回源后收敛过期条目。
*/
void main() {
  final t0 = DateTime.utc(2026, 10, 1, 8);
  late LocalDatabase db;
  late AiNewsCacheDao dao;

  setUp(() async {
    db = await LocalDatabase.openInMemory();
    dao = AiNewsCacheDao(db.executor, CacheMetaDao(db.executor));
  });
  tearDown(() async => db.close());

  Future<void> write(Iterable<String> ids, DateTime at) => dao.upsertPage(
    category: null,
    cursor: null,
    digest: AiNewsDigest(items: [for (final id in ids) _item(id)], hasNext: false),
    now: at,
  );

  Future<Set<String>> stored() async => (await dao.readAll()).map((item) => item.id).toSet();

  test('a later validated refresh drops entries not re-served within the retention window', () async {
    await write(['old-1', 'old-2'], t0);
    await write(['new'], t0.add(CacheTtlConfig.newsRetention).add(const Duration(hours: 1)));
    expect(await stored(), {'new'});
  });

  test('entries re-served by the later page survive', () async {
    await write(['kept', 'gone'], t0);
    await write(['kept', 'added'], t0.add(const Duration(days: 3)));
    expect(await stored(), {'kept', 'added'});
  });

  test('stale cache is kept while the app has no fresh data to replace it', () async {
    await write(['offline'], t0);
    // 离线多日后重新打开:最新一条本身已过保留窗口,此时清掉等于把
    // 仅有的可读缓存清空;留到恢复联网、新数据落盘后再收敛。
    await dao.pruneStale(now: t0.add(const Duration(days: 10)), retainFor: CacheTtlConfig.newsRetention);
    expect(await stored(), {'offline'});
  });

  test('an empty table stays empty and prune is a no-op', () async {
    await dao.pruneStale(now: t0, retainFor: CacheTtlConfig.newsRetention);
    expect(await stored(), isEmpty);
  });

  test('unvalidated fallback writes do not extend retention', () async {
    await write(['stale-row'], t0);
    // 回源失败时复用旧行:内容可以更新,但保留时间戳不后移。
    await dao.upsertPage(
      category: null,
      cursor: null,
      digest: AiNewsDigest(items: [_item('stale-row')], hasNext: false),
      now: t0.add(const Duration(days: 2, hours: 12)),
      validated: false,
    );
    await write(['new'], t0.add(const Duration(days: 3)));
    expect(await stored(), {'new'});
  });

  test('pruning items keeps their full-text index in sync', () async {
    await write(['searchable'], t0);
    expect(await dao.searchAll('searchable'), hasLength(1));
    await write(['new'], t0.add(const Duration(days: 3)));
    expect(await dao.searchAll('searchable'), isEmpty);
    expect(await dao.searchAll('new'), hasLength(1));
  });
}

AiNewsItem _item(String id) => AiNewsItem(
  id: id,
  category: AiNewsCategory.industry,
  title: id,
  titleEn: '',
  summary: '',
  source: 'Source',
  url: '',
  permalink: '',
  publishedAt: DateTime.utc(2026, 10, 1),
  score: 0,
  selected: true,
);
