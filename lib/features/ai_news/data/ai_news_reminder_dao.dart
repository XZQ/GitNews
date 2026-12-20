import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../../core/config/cache_ttl_config.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/utils/app_logger.dart';
import '../domain/ai_news_item.dart';
import '../domain/ai_news_reminder.dart';

class AiNewsReminderDao {
  const AiNewsReminderDao(this._db);

  final DatabaseExecutor _db;

  /* 写入新提醒;每次写入后顺手清理超过保留窗口的已读提醒。 */
  Future<void> addItems(List<AiNewsItem> items, {required DateTime now, String? languageCode}) async {
    try {
      final batch = _db.batch();
      for (final item in items) {
        batch.insert('ai_news_reminder', {
          'item_id': item.id,
          'title': item.titleForLanguage(languageCode),
          'source': item.source,
          'published_at': item.publishedAt.millisecondsSinceEpoch,
          'created_at': now.millisecondsSinceEpoch,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      await batch.commit(noResult: true);
    } catch (error, stack) {
      throw AppException(kind: AppExceptionKind.cache, cause: error, stack: stack, meta: {'op': 'addAiNewsReminders'});
    }
    // 清理失败不影响已写入的提醒,只留日志。
    try {
      await deleteReadBefore(now.subtract(CacheTtlConfig.readReminderRetention));
    } catch (error) {
      AppLogger.warn('aiNews.reminderPruneFailed', meta: {'op': 'addItems', 'error': error.runtimeType.toString()});
    }
  }

  Future<List<AiNewsReminder>> readAll({int limit = 100}) async {
    try {
      final rows = await _db.query('ai_news_reminder', orderBy: 'created_at DESC', limit: limit);
      return rows.map(_fromRow).toList(growable: false);
    } catch (error, stack) {
      throw AppException(kind: AppExceptionKind.cache, cause: error, stack: stack, meta: {'op': 'readAiNewsReminders'});
    }
  }

  Future<void> markRead(String itemId, {required DateTime now}) async {
    await _updateRead(where: 'item_id = ?', whereArgs: [itemId], now: now);
  }

  Future<void> markAllRead({required DateTime now}) async {
    await _updateRead(where: 'read_at IS NULL', now: now);
  }

  /* 删除在 [before] 之前已读的提醒;未读提醒留给用户处理,不自动清理。 */
  Future<int> deleteReadBefore(DateTime before) async {
    try {
      return await _db.delete('ai_news_reminder', where: 'read_at IS NOT NULL AND read_at < ?', whereArgs: [before.millisecondsSinceEpoch]);
    } catch (error, stack) {
      throw AppException(kind: AppExceptionKind.cache, cause: error, stack: stack, meta: {'op': 'deleteReadReminders'});
    }
  }

  Future<void> _updateRead({required String where, List<Object?>? whereArgs, required DateTime now}) async {
    try {
      await _db.update('ai_news_reminder', {'read_at': now.millisecondsSinceEpoch}, where: where, whereArgs: whereArgs);
    } catch (error, stack) {
      throw AppException(kind: AppExceptionKind.cache, cause: error, stack: stack, meta: {'op': 'markAiNewsReminder'});
    }
  }

  static AiNewsReminder _fromRow(Map<String, Object?> row) {
    DateTime time(String key) => DateTime.fromMillisecondsSinceEpoch(row[key] as int, isUtc: true);
    final readAt = row['read_at'];
    return AiNewsReminder(
      itemId: row['item_id'] as String,
      title: row['title'] as String,
      source: row['source'] as String,
      publishedAt: time('published_at'),
      createdAt: time('created_at'),
      readAt: readAt is int ? DateTime.fromMillisecondsSinceEpoch(readAt, isUtc: true) : null,
    );
  }
}
