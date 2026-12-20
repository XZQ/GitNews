import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:github_news/core/domain/data_freshness.dart';
import 'package:github_news/core/storage/local_database.dart';
import 'package:github_news/core/storage/storage_providers.dart';
import 'package:github_news/features/ai_news/application/ai_news_providers.dart';
import 'package:github_news/features/ai_news/domain/ai_news_item.dart';
import 'package:github_news/features/ai_news/domain/ai_news_repository.dart';

/*
*翻页时回源失败、退回陈旧缓存:内容照常并入,但不算一次成功,
*触底循环不得顺着过期游标继续请求。
*/
class _StalePageRepository implements AiNewsRepository {
  int pageRequests = 0;

  @override
  Future<DataResult<AiNewsDigest>> fetchItems({AiNewsCategory? category, String? cursor, bool force = false}) async {
    final items = [for (var index = 0; index < 10; index++) _item(index)];
    if (cursor == null) {
      return DataResult(
        data: AiNewsDigest(items: items, hasNext: true, nextCursor: 'c2'),
        freshness: DataFreshness.live,
        validatedAt: _now,
      );
    }
    pageRequests++;
    // 陈旧的一页与首屏完全重复:没有新增条目,却带着「还有下一页」的旧游标。
    return DataResult(
      data: AiNewsDigest(items: items, hasNext: true, nextCursor: 'c$pageRequests'),
      freshness: DataFreshness.staleCache,
      validatedAt: _now.subtract(const Duration(days: 3)),
    );
  }
}

final _now = DateTime.utc(2026, 10, 12, 12);

void main() {
  late LocalDatabase db;
  late ProviderContainer container;
  late _StalePageRepository repository;

  setUp(() async {
    db = await LocalDatabase.openInMemory();
    repository = _StalePageRepository();
    container = ProviderContainer.test(overrides: [appDatabaseProvider.overrideWithValue(db), aiNewsRepositoryProvider.overrideWithValue(repository), clockProvider.overrideWithValue(() => _now)]);
    container.listen(aiNewsItemsNotifierProvider, (_, _) {});
    await container.read(aiNewsItemsNotifierProvider.future);
  });
  tearDown(() async {
    container.dispose();
    await db.close();
  });

  test('a stale later page stops the load-more chain and flags the feed as stale', () async {
    final notifier = container.read(aiNewsItemsNotifierProvider.notifier);
    // 首屏十条已全部展示,触底必然请求远端。
    await notifier.loadMore();
    expect(repository.pageRequests, 1);
    expect(container.read(aiNewsFreshnessProvider), DataFreshness.staleCache);
    // 没有新增条目可展示,但也没有宣告分页结束:恢复联网后仍可重试。
    expect(notifier.hasMore, isTrue);
    expect(notifier.loadMoreError, isNull);
  });
}

AiNewsItem _item(int index) => AiNewsItem(
  id: 'item-$index',
  category: AiNewsCategory.industry,
  title: 'Item $index',
  titleEn: '',
  summary: '',
  source: 'Source',
  url: '',
  permalink: '',
  publishedAt: _now.subtract(Duration(minutes: index)),
  score: 0,
  selected: true,
);
