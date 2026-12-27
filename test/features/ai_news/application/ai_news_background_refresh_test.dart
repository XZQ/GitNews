import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:github_news/core/di/providers.dart';
import 'package:github_news/core/domain/data_freshness.dart';
import 'package:github_news/core/preferences/locale_controller.dart';
import 'package:github_news/core/storage/local_database.dart';
import 'package:github_news/core/storage/storage_providers.dart';
import 'package:github_news/features/ai_news/application/ai_news_background_refresh.dart';
import 'package:github_news/features/ai_news/application/ai_news_providers.dart';
import 'package:github_news/features/ai_news/application/ai_news_reminder_providers.dart';
import 'package:github_news/features/ai_news/data/ai_news_reminder_dao.dart';
import 'package:github_news/features/ai_news/domain/ai_hot_repository.dart';
import 'package:github_news/features/ai_news/domain/ai_hot_status.dart';
import 'package:github_news/features/ai_news/domain/ai_news_item.dart';
import 'package:github_news/features/ai_news/domain/ai_news_repository.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _HotRepository extends Mock implements AiHotRepository {}

class _NewsRepository extends Mock implements AiNewsRepository {}

/*
*只注入提醒写入失败，其余操作使用真实内存 SQLite。
*/
class _ReminderDao extends AiNewsReminderDao {
  _ReminderDao(super.db);

  // 模拟写入失败后恢复。
  bool fail = false;

  @override
  Future<void> addItems(List<AiNewsItem> items, {required DateTime now, String? languageCode}) async {
    if (fail) {
      throw StateError('simulated reminder write failure');
    }
    await super.addItems(items, now: now, languageCode: languageCode);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime.utc(2026, 9, 12, 12);
  late LocalDatabase db;
  late SharedPreferences prefs;
  late ProviderContainer container;
  late _HotRepository hot;
  late _NewsRepository news;
  late _NewsRepository primary;
  late _ReminderDao reminders;
  late AiNewsBackgroundRefresher refresher;
  late DataResult<AiHotFingerprint> fingerprint;
  late DataResult<AiNewsDigest> response;
  var notices = 0;
  late String lastTitle;
  late String lastBody;

  setUp(() async {
    db = await LocalDatabase.openInMemory();
    SharedPreferences.setMockInitialValues({
      'ai_hot_selected_fingerprint_v1': 'old',
      'ai_news_background_seen_v1': ['known'],
    });
    prefs = await SharedPreferences.getInstance();
    hot = _HotRepository();
    news = _NewsRepository();
    // 聚合结果被 RSS 源否决时,检查点改为单独询问主源;默认主源也没有新验证。
    primary = _NewsRepository();
    when(() => primary.fetchItems()).thenAnswer((_) async => DataResult(data: response.data, freshness: DataFreshness.staleCache));
    reminders = _ReminderDao(db.executor);
    notices = 0;
    lastTitle = '';
    lastBody = '';
    fingerprint = const DataResult(
      data: AiHotFingerprint(selected: 'new'),
      freshness: DataFreshness.live,
    );
    response = DataResult(
      data: AiNewsDigest(items: [_item('new-item', now)], hasNext: false),
      freshness: DataFreshness.live,
      validatedAt: now,
    );
    when(() => hot.fetchFingerprint(force: true)).thenAnswer((_) async => fingerprint);
    when(() => news.fetchItems(force: true)).thenAnswer((_) async => response);
    container = ProviderContainer.test(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => now),
        aiHotRepositoryProvider.overrideWithValue(hot),
        aiNewsRepositoryProvider.overrideWithValue(news),
        aiNewsPrimaryRepositoryProvider.overrideWithValue(primary),
        aiNewsReminderDaoProvider.overrideWithValue(reminders),
        aiNewsBackgroundNotificationProvider.overrideWithValue(({required title, required body}) async {
          notices++;
          lastTitle = title;
          lastBody = body;
        }),
      ],
    );
    refresher = container.read(aiNewsBackgroundRefresherProvider);
  });
  tearDown(() async {
    container.dispose();
    await db.close();
  });

  test('failed items download retries the same fingerprint and commits only after success', () async {
    when(() => news.fetchItems(force: true)).thenThrow(StateError('simulated offline'));
    await refresher.refresh();
    expect(prefs.getString('ai_hot_selected_fingerprint_v1'), 'old');
    expect(prefs.getStringList('ai_news_background_seen_v1'), ['known']);
    when(() => news.fetchItems(force: true)).thenAnswer((_) async => response);
    await refresher.refresh();
    expect(prefs.getString('ai_hot_selected_fingerprint_v1'), 'new');
    expect((await reminders.readAll()).single.itemId, 'new-item');
    expect(notices, 1);
    await refresher.refresh();
    verify(() => news.fetchItems(force: true)).called(2);
    expect(notices, 1);
  });

  test('failed reminder write preserves both checkpoints and retries without duplicate rows', () async {
    reminders.fail = true;
    await refresher.refresh();
    expect(prefs.getString('ai_hot_selected_fingerprint_v1'), 'old');
    expect(prefs.getStringList('ai_news_background_seen_v1'), ['known']);
    reminders.fail = false;
    await refresher.refresh();
    expect(await reminders.readAll(), hasLength(1));
    expect(prefs.getStringList('ai_news_background_seen_v1'), ['new-item', 'known']);
    await prefs.setString('ai_hot_selected_fingerprint_v1', 'old');
    await prefs.setStringList('ai_news_background_seen_v1', ['known']);
    await refresher.refresh();
    expect(await reminders.readAll(), hasLength(1));
  });

  test('first empty success establishes a baseline for later new items', () async {
    await prefs.remove('ai_news_background_seen_v1');
    response = const DataResult(
      data: AiNewsDigest(items: [], hasNext: false),
      freshness: DataFreshness.live,
    );
    await refresher.refresh();
    expect(prefs.getString('ai_hot_selected_fingerprint_v1'), 'new');
    expect(prefs.getStringList('ai_news_background_seen_v1'), isEmpty);
    expect(notices, 0);
    fingerprint = const DataResult(
      data: AiHotFingerprint(selected: 'next'),
      freshness: DataFreshness.live,
    );
    response = DataResult(
      data: AiNewsDigest(items: [_item('new-item', now)], hasNext: false),
      freshness: DataFreshness.live,
    );
    await refresher.refresh();
    expect(await reminders.readAll(), hasLength(1));
    expect(notices, 1);
  });

  test('stale fingerprint never confirms progress or triggers downloads', () async {
    fingerprint = DataResult(data: fingerprint.data, freshness: DataFreshness.staleCache);
    await refresher.refresh();
    expect(prefs.getString('ai_hot_selected_fingerprint_v1'), 'old');
    verifyNever(() => news.fetchItems(force: true));
  });

  test('stale items never advance the fingerprint or notification baseline', () async {
    response = DataResult(data: response.data, freshness: DataFreshness.staleCache);
    await refresher.refresh();
    expect(prefs.getString('ai_hot_selected_fingerprint_v1'), 'old');
    expect(prefs.getStringList('ai_news_background_seen_v1'), ['known']);
    expect(await reminders.readAll(), isEmpty);
  });

  test('overlapping lifecycle triggers share one download', () async {
    final pending = Completer<DataResult<AiNewsDigest>>();
    when(() => news.fetchItems(force: true)).thenAnswer((_) => pending.future);
    final first = refresher.refresh();
    await refresher.refresh();
    pending.complete(response);
    await first;
    verify(() => news.fetchItems(force: true)).called(1);
  });

  test('background cache uses source validation time instead of poll time', () async {
    final validatedAt = now.subtract(const Duration(minutes: 3));
    response = DataResult(data: response.data, freshness: DataFreshness.freshCache, validatedAt: validatedAt, revalidated: true);
    await refresher.refresh();
    final cache = container.read(aiNewsCacheDaoProvider);
    expect(await cache.lastValidatedAt(), validatedAt);
    final rows = await db.executor.query('ai_news_item');
    expect(rows.single['cached_at'], validatedAt.millisecondsSinceEpoch);
    expect(prefs.getString('ai_hot_selected_fingerprint_v1'), 'new');
  });

  test('stale background response retains timestamps and persists failed validation', () async {
    final cache = container.read(aiNewsCacheDaoProvider);
    final validatedAt = now.subtract(const Duration(minutes: 3));
    await cache.upsertPage(category: null, cursor: null, digest: response.data, now: validatedAt);
    response = DataResult(data: response.data, freshness: DataFreshness.staleCache, validatedAt: validatedAt);
    await refresher.refresh();
    expect(await cache.lastValidatedAt(), validatedAt);
    final rows = await db.executor.query('ai_news_item');
    expect(rows.single['cached_at'], validatedAt.millisecondsSinceEpoch);
    container.invalidate(aiNewsCacheDaoProvider);
    expect(await container.read(aiNewsCacheDaoProvider).isFresh(category: null, cursor: null, ttl: const Duration(hours: 1), now: now), isFalse);
  });

  test('undated stale response cannot invent a successful validation time', () async {
    response = DataResult(data: response.data, freshness: DataFreshness.staleCache);
    await refresher.refresh();
    expect(await container.read(aiNewsCacheDaoProvider).lastValidatedAt(), isNull);
    final rows = await db.executor.query('ai_news_item');
    expect(rows.single['cached_at'], 0);
  });

  test('background seed response does not enter remote cache or checkpoints', () async {
    response = DataResult(data: response.data, freshness: DataFreshness.seed);
    await refresher.refresh();
    expect(await container.read(aiNewsCacheDaoProvider).readAll(), isEmpty);
    expect(await container.read(aiNewsCacheDaoProvider).lastValidatedAt(), isNull);
    expect(prefs.getString('ai_hot_selected_fingerprint_v1'), 'old');
  });

  test('a vetoed aggregate still confirms the checkpoint when the primary source validated', () async {
    // 单个 RSS 源失败会让聚合结果整体降级为陈旧,但指纹对应的是主源精选流:
    // 主源本轮验证成功就必须推进检查点,否则新资讯提醒会被一个坏源一直卡住。
    response = DataResult(data: response.data, freshness: DataFreshness.staleCache);
    when(() => primary.fetchItems()).thenAnswer((_) async => DataResult(data: response.data, freshness: DataFreshness.freshCache, validatedAt: now));
    await refresher.refresh();
    expect(prefs.getString('ai_hot_selected_fingerprint_v1'), 'new');
    expect((await reminders.readAll()).single.itemId, 'new-item');
    expect(notices, 1);
    // 询问主源不带 force,不会绕过缓存再打一次远端。
    verify(() => primary.fetchItems()).called(1);
  });

  test('a primary validation older than the news TTL does not count for this poll', () async {
    response = DataResult(data: response.data, freshness: DataFreshness.staleCache);
    when(() => primary.fetchItems()).thenAnswer((_) async => DataResult(data: response.data, freshness: DataFreshness.staleCache, validatedAt: now.subtract(const Duration(minutes: 10))));
    await refresher.refresh();
    expect(prefs.getString('ai_hot_selected_fingerprint_v1'), 'old');
    expect(await reminders.readAll(), isEmpty);
  });

  test('aggregate primaryValidated avoids redundant primary fetches in both outcomes', () async {
    response = DataResult(
      data: AiNewsDigest(items: [_item('new-item', now)], hasNext: false, primaryValidated: false),
      freshness: DataFreshness.staleCache,
    );
    await refresher.refresh();
    expect(prefs.getString('ai_hot_selected_fingerprint_v1'), 'old');
    verifyNever(() => primary.fetchItems());

    response = DataResult(
      data: AiNewsDigest(items: [_item('new-item', now)], hasNext: false, primaryValidated: true),
      freshness: DataFreshness.staleCache,
    );
    await refresher.refresh();
    expect(prefs.getString('ai_hot_selected_fingerprint_v1'), 'new');
    verifyNever(() => primary.fetchItems());
  });

  test('notification copy comes from the i18n table for the configured app locale', () async {
    response = DataResult(
      data: AiNewsDigest(items: [_item('new-item', now), _item('other-item', now)], hasNext: false),
      freshness: DataFreshness.live,
      validatedAt: now,
    );
    await prefs.setString('app_locale', 'zh_CN');
    await refresher.refresh();
    expect(lastTitle, 'AI 资讯更新');
    expect(lastBody, 'new-item 等 2 条');

    lastTitle = '';
    await prefs.setString('app_locale', 'en_US');
    container.invalidate(localeControllerProvider);
    await prefs.setString('ai_hot_selected_fingerprint_v1', 'old');
    await prefs.setStringList('ai_news_background_seen_v1', ['known']);
    fingerprint = const DataResult(
      data: AiHotFingerprint(selected: 'next'),
      freshness: DataFreshness.live,
    );
    await refresher.refresh();
    expect(lastTitle, 'New AI updates');
    expect(lastBody, 'new-item and 1 more');
  });

  test('future-dated items are never treated as new', () {
    final fresh = detectNewAiNewsItems([_item('ok', now), _item('clock-skew', now.add(const Duration(days: 2)))], seenIds: const {}, now: now, hasBaseline: true);
    expect(fresh.map((item) => item.id), ['ok']);
  });
}

/* 最小公开资讯，不含网络或账户信息。 */
AiNewsItem _item(String id, DateTime at) =>
    AiNewsItem(id: id, category: AiNewsCategory.industry, title: id, titleEn: '', summary: '', source: 'Source', url: '', permalink: '', publishedAt: at, score: 0, selected: true);
