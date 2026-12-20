import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:github_news/core/ai_hot/ai_hot_resource_cache.dart';
import 'package:github_news/core/config/ai_news_sources_config.dart';
import 'package:github_news/core/storage/cache_meta_dao.dart';
import 'package:github_news/core/storage/json_snapshot_cache_dao.dart';
import 'package:github_news/core/storage/local_database.dart';
import 'package:github_news/features/ai_news/data/ai_news_rss_client.dart';
import 'package:github_news/features/ai_news/data/dto/ai_news_category_codec.dart';
import 'package:github_news/features/ai_news/domain/ai_news_item.dart';
import 'package:mocktail/mocktail.dart';

class _MockDio extends Mock implements Dio {}

const _source = AiNewsSourceConfig(id: 'test', name: 'Test', feedUrl: 'https://example.com/feed.xml', categoryCode: 'industry');

/*
*RSS 新鲜窗口是 [now - 30 天, now + 1 天]:存档与明显来自未来的条目都丢弃,
*后者若留下会永远置顶并反复触发「新资讯」提醒。
*/
void main() {
  setUpAll(() => registerFallbackValue(Options()));

  test('archived and future-dated entries are dropped from the window', () async {
    final db = await LocalDatabase.openInMemory();
    addTearDown(db.close);
    final now = DateTime.utc(2026, 7, 19, 12);
    final dio = _MockDio();
    final resources = AiHotResourceCache(dio: dio, cache: JsonSnapshotCacheDao(db.executor, CacheMetaDao(db.executor)), now: () => now);
    when(
      () => dio.get<Object?>(
        any(),
        queryParameters: any(named: 'queryParameters'),
        options: any(named: 'options'),
      ),
    ).thenAnswer(
      (_) async => Response<Object?>(
        requestOptions: RequestOptions(path: _source.feedUrl),
        statusCode: 200,
        data: '''
<rss><channel>
  <item><title>Archived</title><link>https://example.com/archived</link><pubDate>Mon, 01 Jun 2026 12:00:00 GMT</pubDate></item>
  <item><title>Clock skew</title><link>https://example.com/skew</link><pubDate>Wed, 22 Jul 2026 12:00:00 GMT</pubDate></item>
  <item><title>Fresh</title><link>https://example.com/fresh</link><pubDate>Sat, 18 Jul 2026 12:00:00 GMT</pubDate></item>
</channel></rss>
''',
      ),
    );

    final result = await AiNewsRssClient(resources).fetchSource(_source, now: now);

    expect(result.data.map((item) => item.title), ['Fresh']);
  });

  test('unknown category codes fall back to industry instead of failing the page', () {
    expect(AiNewsCategoryCodec.decode('made-up-code', op: 'test'), AiNewsCategory.industry);
    expect(AiNewsCategoryCodec.decode(null, op: 'test'), AiNewsCategory.industry);
    expect(AiNewsCategoryCodec.decode('paper', op: 'test'), AiNewsCategory.paper);
  });
}
