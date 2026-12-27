import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/cache_ttl_config.dart';
import '../../../core/di/providers.dart';
import '../../../core/domain/data_freshness.dart';
import '../../../core/i18n/app_localizations.dart';
import '../../../core/platform/desktop_integration_service.dart';
import '../../../core/preferences/ai_news_reminder_preferences.dart';
import '../../../core/preferences/locale_controller.dart';
import '../../../core/utils/app_logger.dart';
import '../domain/ai_news_item.dart';
import 'ai_news_library_providers.dart';
import 'ai_news_providers.dart';
import 'ai_news_reminder_providers.dart';

const String _seenPreferenceKey = 'ai_news_background_seen_v1';
const String _fingerprintPreferenceKey = 'ai_hot_selected_fingerprint_v1';

/*
*系统通知出口；测试只替换平台副作用，保留真实缓存与提醒持久化。
*/
typedef AiNewsBackgroundNotification = Future<void> Function({required String title, required String body});

final aiNewsBackgroundNotificationProvider = Provider<AiNewsBackgroundNotification>((ref) => DesktopIntegrationService.instance.showNotification);
final aiNewsBackgroundRefresherProvider = Provider<AiNewsBackgroundRefresher>(AiNewsBackgroundRefresher.new);

/*
*后台刷新事务顺序：验证指纹、保存资讯、幂等写提醒，最后确认处理位置。
*SQLite 写入和偏好检查点之间崩溃时允许重放；系统通知属于尽力投递。
*/
class AiNewsBackgroundRefresher {
  AiNewsBackgroundRefresher(this._ref);

  // 依赖容器；异步工作开始前捕获持久化与网络出口。
  final Ref _ref;

  // 合并计时器和恢复前台同时触发的刷新。
  bool _refreshing = false;

  /* 成功持久化后才推进指纹；失败留待下一轮或恢复前台重试。 */
  Future<void> refresh() async {
    if (_refreshing || !_ref.read(aiNewsReminderPreferencesProvider)) {
      return;
    }
    _refreshing = true;
    try {
      final preferences = _ref.read(sharedPreferencesProvider);
      final hotRepository = _ref.read(aiHotRepositoryProvider);
      final newsRepository = _ref.read(aiNewsRepositoryProvider);
      final primaryRepository = _ref.read(aiNewsPrimaryRepositoryProvider);
      final cache = _ref.read(aiNewsCacheDaoProvider);
      final reminders = _ref.read(aiNewsReminderDaoProvider);
      final notify = _ref.read(aiNewsBackgroundNotificationProvider);
      final clock = _ref.read(clockProvider);
      final fingerprint = await hotRepository.fetchFingerprint(force: true);
      if (!_successfullyChecked(fingerprint)) {
        return;
      }
      final selected = fingerprint.data.selected;
      if (!shouldFetchAiHotItems(previousFingerprint: preferences.getString(_fingerprintPreferenceKey), currentFingerprint: selected)) {
        return;
      }
      // 指纹变化时必须穿过 items 的 TTL，不能用旧 head 确认新指纹。
      final result = await newsRepository.fetchItems(force: true);
      final now = clock().toUtc();
      final items = result.data.items;
      if (result.freshness == DataFreshness.seed) return;
      final validatedAt = result.validatedAt ?? (result.freshness == DataFreshness.live ? now : null);
      await cache.upsertPage(
        category: null,
        cursor: null,
        digest: result.data,
        now: validatedAt ?? await cache.lastValidatedAt() ?? aiNewsEpochSentinel,
        validated: validatedAt != null && _successfullyChecked(result),
      );
      // 聚合结果按「保守取严」会被单个 RSS 源的失败整体否决,但指纹对应的是主源
      // 精选流:优先直接读取聚合结果附带的 primaryValidated,避免主源刚失败又
      // 发一次重复远端请求;直连仓库/测试未附带该标记时再回退读取主源缓存。
      final primaryConfirmed = switch (result.data.primaryValidated) {
        final bool confirmed => confirmed,
        null => _successfullyChecked(result) || await _validatedRecently(primaryRepository.fetchItems(), now: now),
      };
      if (!primaryConfirmed) {
        return;
      }
      final previous = preferences.getStringList(_seenPreferenceKey) ?? const <String>[];
      final freshItems = detectNewAiNewsItems(items, seenIds: previous.toSet(), now: now, hasBaseline: preferences.containsKey(_seenPreferenceKey));
      // 通知语言跟随应用语言设置,与界面用语一致。
      final language = _ref.read(localeControllerProvider).languageCode;
      if (freshItems.isNotEmpty) {
        await reminders.addItems(freshItems, now: now, languageCode: language);
      }
      // seen 和指纹都在幂等提醒写入之后更新。任何失败都不跳过未落库提醒。
      if (!await preferences.setStringList(_seenPreferenceKey, <String>{...items.map((item) => item.id), ...previous}.take(300).toList())) {
        return;
      }
      if (!await preferences.setString(_fingerprintPreferenceKey, selected)) {
        return;
      }
      if (!_ref.mounted) {
        return;
      }
      _ref
        ..invalidate(aiNewsRemindersProvider)
        ..invalidate(aiNewsItemsNotifierProvider)
        ..invalidate(aiNewsLibrarySourcesProvider);
      if (freshItems.isNotEmpty) {
        await notify(
          title: AppLocalizations.trFor(language, 'ai_news.notification.title'),
          body: _notificationBody(freshItems, languageCode: language),
        );
      }
    } catch (error) {
      // 失败不推进尚未完成的检查点；下一轮仍可重放，前台继续读取原缓存。
      // 长期失败必须留痕,否则新资讯提醒会静默失效;只记类型,不记可能含请求内容的消息。
      AppLogger.warn('aiNews.backgroundRefreshFailed', meta: {'op': 'refresh', 'error': error.runtimeType.toString()});
    } finally {
      _refreshing = false;
    }
  }
}

/* 成功远端响应或经过本次条件验证的缓存才可确认处理位置。 */
bool _successfullyChecked(DataResult<Object> result) => result.freshness == DataFreshness.live || (result.freshness == DataFreshness.freshCache && result.revalidated);

/* 主源验证时间落在资讯 TTL 内,即视为本轮刚回源确认过。 */
Future<bool> _validatedRecently(Future<DataResult<AiNewsDigest>> pending, {required DateTime now}) async {
  final validatedAt = (await pending).validatedAt;
  return validatedAt != null && now.difference(validatedAt).abs() <= CacheTtlConfig.aiNews;
}

/* 判断本次指纹探测是否需要继续拉取 items。 */
bool shouldFetchAiHotItems({required String? previousFingerprint, required String currentFingerprint}) => currentFingerprint.isNotEmpty && previousFingerprint != currentFingerprint;

/* 首次建立基线不提醒；已验证的空列表也属于基线。 */
List<AiNewsItem> detectNewAiNewsItems(List<AiNewsItem> items, {required Set<String> seenIds, required DateTime now, bool? hasBaseline}) {
  if (!(hasBaseline ?? seenIds.isNotEmpty)) {
    return const [];
  }
  final oldest = now.subtract(CacheTtlConfig.newsRetention);
  // 明显来自未来的条目与过早的存档一样不提醒:时钟或时区写错的数据不该反复置顶。
  final latest = now.add(aiNewsMaxFutureDrift);
  return [
    for (final item in items)
      if (!seenIds.contains(item.id) && !item.publishedAt.isBefore(oldest) && !item.publishedAt.isAfter(latest)) item,
  ];
}

/* 按应用语言生成紧凑的系统通知摘要。 */
String _notificationBody(List<AiNewsItem> items, {required String languageCode}) {
  final first = items.first.titleForLanguage(languageCode);
  if (items.length == 1) {
    return first;
  }
  return AppLocalizations.trFor(languageCode, 'ai_news.notification.body.many').replaceAll('{first}', first).replaceAll('{total}', '${items.length}').replaceAll('{rest}', '${items.length - 1}');
}
