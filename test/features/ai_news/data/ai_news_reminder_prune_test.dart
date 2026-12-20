import 'package:flutter_test/flutter_test.dart';
import 'package:github_news/core/config/cache_ttl_config.dart';
import 'package:github_news/core/storage/local_database.dart';
import 'package:github_news/features/ai_news/data/ai_news_reminder_dao.dart';
import 'package:github_news/features/ai_news/domain/ai_news_item.dart';

/*
*提醒表只增不减:已读提醒在后续写入时按保留窗口清理,未读提醒不自动清理。
*/
void main() {
  final t0 = DateTime.utc(2026, 10, 1, 8);
  late LocalDatabase db;
  late AiNewsReminderDao dao;

  setUp(() async {
    db = await LocalDatabase.openInMemory();
    dao = AiNewsReminderDao(db.executor);
  });
  tearDown(() async => db.close());

  test('read reminders expire, unread ones stay until the user handles them', () async {
    await dao.addItems([_item('read-old'), _item('unread-old'), _item('read-recent')], now: t0);
    await dao.markRead('read-old', now: t0);
    await dao.markRead('read-recent', now: t0.add(const Duration(days: 29)));

    final t1 = t0.add(CacheTtlConfig.readReminderRetention).add(const Duration(hours: 1));
    await dao.addItems([_item('fresh')], now: t1);

    final remaining = (await dao.readAll()).map((reminder) => reminder.itemId).toSet();
    expect(remaining, {'unread-old', 'read-recent', 'fresh'});
  });

  test('deleteReadBefore reports how many rows it removed', () async {
    await dao.addItems([_item('a'), _item('b')], now: t0);
    await dao.markAllRead(now: t0);
    expect(await dao.deleteReadBefore(t0.add(const Duration(days: 1))), 2);
    expect(await dao.deleteReadBefore(t0.add(const Duration(days: 1))), 0);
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
