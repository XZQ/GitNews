import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:github_news/core/storage/database_schema.dart';
import 'package:github_news/core/storage/local_database.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/*
*真正的「旧版本 DB → 当前版本」迁移往返测试。
*
*策略:在内存库里手动构造 v1 schema(只有 cache_meta + ai_news_item),
*插入真实数据,然后调用 `onUpgradeSchema(db, 1, 8)` 跑完整迁移链,
*验证:
*- 所有 v8 表已创建;
*- v1 已存在的数据未丢;
*- ai_news_state 等「用户状态」表在新库中可用。
*
*另外覆盖 v2→v8、v3→v8、v4→v8、v5→v8、v6→v7、v7→v8 部分链路。
*/
void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  Future<Database> openRawV1Db() async {
    final db = await databaseFactoryFfi.openDatabase(':memory:', options: OpenDatabaseOptions(version: 1));
    // v1 原始 schema:cache_meta + ai_news_item + 索引。
    await db.execute('''
      CREATE TABLE cache_meta (
        cache_key        TEXT PRIMARY KEY,
        last_fetched_at  INTEGER NOT NULL,
        payload_hash     TEXT,
        ext1             TEXT,
        ext2             INTEGER,
        ext3             REAL
      )
    ''');
    await db.execute('''
      CREATE TABLE ai_news_item (
        id            TEXT PRIMARY KEY,
        category      TEXT NOT NULL,
        title         TEXT NOT NULL,
        title_en      TEXT NOT NULL,
        summary       TEXT NOT NULL,
        source        TEXT NOT NULL,
        url           TEXT NOT NULL,
        permalink     TEXT NOT NULL,
        published_at  INTEGER NOT NULL,
        score         INTEGER NOT NULL,
        selected      INTEGER NOT NULL,
        cached_at     INTEGER NOT NULL
      )
    ''');
    return db;
  }

  Future<void> seedV1Data(DatabaseExecutor db) async {
    await db.insert('cache_meta', {'cache_key': 'legacy-key', 'last_fetched_at': 100});
    await db.insert('ai_news_item', {
      'id': 'legacy-news',
      'category': 'aiModels',
      'title': 'legacy',
      'title_en': 'legacy',
      'summary': 's',
      'source': 'src',
      'url': 'u',
      'permalink': 'p',
      'published_at': 0,
      'score': 1,
      'selected': 0,
      'cached_at': 0,
    });
  }

  Future<Set<String>> tableNames(DatabaseExecutor db) async {
    final rows = await db.rawQuery("SELECT name FROM sqlite_master WHERE type='table' ORDER BY name");
    return rows.map((r) => r['name'] as String).toSet();
  }

  group('onUpgradeSchema full chain v1→v8', () {
    test('v1 → v8 creates all current-version tables', () async {
      final db = await openRawV1Db();
      addTearDown(db.close);
      await seedV1Data(db);

      await onUpgradeSchema(db, 1, 8);

      final names = await tableNames(db);
      const expected = [
        'cache_meta',
        'ai_news_item',
        'trending_snapshot_cache',
        'json_snapshot_cache',
        'monitor_alert_event',
        'ai_news_state',
        'ai_news_fts',
        'ai_news_enrichment',
        'ai_news_feedback',
        'ai_news_reminder',
      ];
      for (final table in expected) {
        expect(names, contains(table), reason: '$table 必须在 v1→v8 升级后存在');
      }
    });

    test('v1 → v8 preserves legacy data, builds FTS and adds RSS fields', () async {
      final db = await openRawV1Db();
      addTearDown(db.close);
      await seedV1Data(db);

      await onUpgradeSchema(db, 1, 8);

      final cacheRows = await db.query('cache_meta');
      expect(cacheRows, hasLength(1));
      expect(cacheRows.first['cache_key'], 'legacy-key');

      final newsRows = await db.query('ai_news_item');
      expect(newsRows, hasLength(1));
      expect(newsRows.first['id'], 'legacy-news');
      expect(newsRows.first['author'], '');
      expect(newsRows.first['content'], '');
      expect(newsRows.first['attribution_source'], '');
      final searchRows = await db.rawQuery("SELECT item_id FROM ai_news_fts WHERE ai_news_fts MATCH 'legacy'");
      expect(searchRows.single['item_id'], 'legacy-news');
    });

    test('v1 → v8 makes ai_news_state writable for user read-later state', () async {
      final db = await openRawV1Db();
      addTearDown(db.close);
      await onUpgradeSchema(db, 1, 8);

      await db.insert('ai_news_state', {
        'item_id': 'state-1',
        'read_at': 1,
        'read_later_at': 2,
        'category': 'aiModels',
        'title': 't',
        'title_en': 'te',
        'summary': 's',
        'source': 'src',
        'url': 'u',
        'permalink': 'p',
        'published_at': 0,
        'score': 1,
        'selected': 0,
        'updated_at': 0,
      });
      final rows = await db.query('ai_news_state');
      expect(rows, hasLength(1), reason: '升级后 ai_news_state 必须可读写');
    });
  });

  group('onUpgradeSchema partial chains', () {
    test('v2 → v8 adds all later tables', () async {
      final db = await openRawV1Db();
      addTearDown(db.close);
      // 先把 v1→v2 跑掉,模拟一个停留在 v2 的库。
      await onUpgradeSchema(db, 1, 2);
      final tablesAfterV2 = await tableNames(db);
      expect(tablesAfterV2, contains('trending_snapshot_cache'));
      expect(tablesAfterV2, isNot(contains('ai_news_state')));

      await onUpgradeSchema(db, 2, 8);
      final tablesAfterV7 = await tableNames(db);
      expect(tablesAfterV7, containsAll(['json_snapshot_cache', 'monitor_alert_event', 'ai_news_state', 'ai_news_fts', 'ai_news_enrichment', 'ai_news_feedback', 'ai_news_reminder']));
    });

    test('v3 → v8 adds monitor and AI news state tables', () async {
      final db = await openRawV1Db();
      addTearDown(db.close);
      await onUpgradeSchema(db, 1, 3);

      await onUpgradeSchema(db, 3, 8);
      final tables = await tableNames(db);
      expect(tables, containsAll(['monitor_alert_event', 'ai_news_state', 'ai_news_fts']));
    });

    test('v4 → v8 adds user state and enrichment tables', () async {
      final db = await openRawV1Db();
      addTearDown(db.close);
      await onUpgradeSchema(db, 1, 4);
      final before = await tableNames(db);
      expect(before, isNot(contains('ai_news_state')));

      await onUpgradeSchema(db, 4, 8);
      final after = await tableNames(db);
      expect(after, contains('ai_news_state'));
      expect(after, containsAll(['ai_news_fts', 'ai_news_enrichment', 'ai_news_feedback', 'ai_news_reminder']));
    });

    test('v5 → v8 adds FTS, enrichment, feedback and RSS fields', () async {
      final db = await openRawV1Db();
      addTearDown(db.close);
      await onUpgradeSchema(db, 1, 5);

      await onUpgradeSchema(db, 5, 8);
      final tables = await tableNames(db);
      expect(tables, containsAll(['ai_news_fts', 'ai_news_enrichment', 'ai_news_feedback', 'ai_news_reminder']));
      final columns = await db.rawQuery('PRAGMA table_info(ai_news_item)');
      expect(columns.map((column) => column['name']), containsAll(['author', 'content', 'attribution_source']));
    });

    test('v6 → v7 adds RSS enrichment fields without deleting items', () async {
      final db = await openRawV1Db();
      addTearDown(db.close);
      await seedV1Data(db);
      await onUpgradeSchema(db, 1, 6);

      await onUpgradeSchema(db, 6, 7);

      final rows = await db.query('ai_news_item');
      expect(rows.single['id'], 'legacy-news');
      expect(rows.single['author'], '');
    });

    test('v7 → v8 adds the published_at index without touching rows', () async {
      final db = await openRawV1Db();
      addTearDown(db.close);
      await seedV1Data(db);
      await onUpgradeSchema(db, 1, 7);

      await onUpgradeSchema(db, 7, 8);

      // 列表与搜索都按发布时间倒序取前 200 条,没有索引时每次都是全表排序。
      final indexes = await db.rawQuery("SELECT name FROM sqlite_master WHERE type='index' AND tbl_name='ai_news_item'");
      expect(indexes.map((row) => row['name']), containsAll(['idx_ai_news_published_at', 'idx_ai_news_cached_at']));
      final rows = await db.query('ai_news_item');
      expect(rows.single['id'], 'legacy-news');
    });
  });

  group('onUpgradeSchema idempotence', () {
    test('running the same migration chain twice does not error', () async {
      final db = await openRawV1Db();
      addTearDown(db.close);
      await onUpgradeSchema(db, 1, 8);
      // 再跑一次 onUpgrade(1,7) 也不应报错。
      await onUpgradeSchema(db, 1, 8);
      final tables = await tableNames(db);
      expect(tables, contains('ai_news_state'));
    });
  });

  group('database downgrade', () {
    test('旧版本应用打开更高版本的库时保留原文件并抛错', () async {
      // sqflite 未提供 onDowngrade 时默认 onDatabaseDowngradeDelete,会直接删库。
      final dir = await Directory.systemTemp.createTemp('gn-downgrade-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final path = p.join(dir.path, 'newer.db');
      final futureVersion = LocalDatabase.openOptions().version! + 1;
      final newer = await databaseFactoryFfi.openDatabase(path, options: OpenDatabaseOptions(version: futureVersion));
      await newer.execute('CREATE TABLE future_data (id TEXT PRIMARY KEY)');
      await newer.insert('future_data', {'id': 'keep-me'});
      await newer.close();

      await expectLater(databaseFactoryFfi.openDatabase(path, options: LocalDatabase.openOptions()), throwsA(isA<StateError>()));

      final reopened = await databaseFactoryFfi.openDatabase(path, options: OpenDatabaseOptions(version: futureVersion));
      addTearDown(reopened.close);
      expect(await reopened.query('future_data'), hasLength(1), reason: '降级被拒绝时不得删除用户数据');
    });
  });
}
