import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../../../core/config/cache_ttl_config.dart';
import '../../../../core/errors/app_exception.dart';
import '../../../../core/storage/cache_meta_dao.dart';
import '../../../../core/utils/app_logger.dart';
import '../domain/ai_news_item.dart';
import '../domain/ai_news_library_filter.dart';
import 'ai_news_filter_query.dart';
import 'dto/ai_news_category_codec.dart';

/* 
*AI 资讯本地缓存 DAO。
*表结构由 [LocalDatabase._kBootstrap] 创建,DAO 只负责读写。
*`cache_meta` 表共享给所有 feature,通过 [CacheMetaDao] 注入。
*/
class AiNewsCacheDao {
  AiNewsCacheDao(this._db, this._meta);

  final DatabaseExecutor _db;
  final CacheMetaDao _meta;

  static const String _table = 'ai_news_item';
  static const int _readLimit = 200;

  /* 
  *cache_key 构造规则:模块名:查询维度:游标。
  *`cursor=null` 表示首屏(`head`),后续分页游标直接拼接。
  *这一 key 同时作为 [CacheMetaDao] 的 TTL 索引。
  */
  static String cacheKey({AiNewsCategory? category, String? cursor}) {
    final cat = category?.code ?? 'all';
    final cur = (cursor == null || cursor.isEmpty) ? 'head' : cursor;
    return 'ai_news:v4:mode=selected:category=$cat:cursor=$cur';
  }

  /* 
  *读出指定分类(或全部)的所有缓存条目,按发布时间倒序。
  *注意:本方法是「整库扫描」,不区分 cursor——因为本地缓存的核心
  *价值就是「打开瞬间能渲染」,而不是严格重现远端分页。UI 侧的
  *触底加载会用 buffer 切片复刻分页体验。
  */
  Future<List<AiNewsItem>> readAll({AiNewsCategory? category}) async {
    try {
      final rows = await _db.query(_table, where: category == null ? null : 'category = ?', whereArgs: category == null ? null : [category.code], orderBy: 'published_at DESC', limit: _readLimit);
      return rows.map(_rowToItem).toList(growable: false);
    } catch (e, st) {
      throw AppException(kind: AppExceptionKind.cache, cause: e, stack: st, meta: {'op': 'readAll'});
    }
  }

  /*
  *资讯库分页搜索：英文用 FTS5，含汉字或纯符号的查询按字面子串匹配，
  *避免 unicode61 把连续中文当一个 token。支持来源、日期、分类、已读过滤。
  *与 [readAll] 不同,这里不受 [_readLimit] 的「首屏渲染」定位约束,
  *英文按 BM25 排序，子串匹配按日期排序；id 保证分页顺序稳定。
  */
  Future<List<AiNewsItem>> searchAll(String query, {AiNewsCategory? category, AiNewsLibraryFilter filter = const AiNewsLibraryFilter(), int limit = 100, int offset = 0}) async {
    if (limit <= 0 || offset < 0) throw ArgumentError('Invalid search page');
    final keyword = query.trim();
    final substringSearch = _needsSubstringSearch(keyword);
    final useFts = keyword.isNotEmpty && !substringSearch;
    try {
      final where = <String>[];
      final args = <Object?>[];
      if (useFts) {
        where.add('ai_news_fts MATCH ?');
        args.add(_ftsQuery(keyword));
      } else if (keyword.isNotEmpty) {
        final keywordFragment = AiNewsFilterQuery.substringKeyword(keyword, itemPrefix: 'i.');
        where.addAll(keywordFragment.clauses);
        args.addAll(keywordFragment.args);
      }
      final filters = AiNewsFilterQuery.libraryFilters(filter, category: category, itemPrefix: 'i.', readPrefix: 's.');
      where.addAll(filters.clauses);
      args.addAll(filters.args);
      final rows = await _db.rawQuery(
        'SELECT i.* FROM ${useFts ? 'ai_news_fts JOIN ai_news_item i ON i.id = ai_news_fts.item_id' : 'ai_news_item i'} '
        'LEFT JOIN ai_news_state s ON s.item_id = i.id '
        '${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'} '
        'ORDER BY ${useFts ? 'bm25(ai_news_fts), ' : ''}i.published_at DESC, i.id ASC '
        'LIMIT ? OFFSET ?',
        [...args, limit, offset],
      );
      return rows.map(_rowToItem).toList(growable: false);
    } catch (e, st) {
      throw AppException(kind: AppExceptionKind.cache, cause: e, stack: st, meta: {'op': 'searchAll'});
    }
  }

  /* 返回资讯库中可用于过滤的来源列表。 */
  Future<List<String>> sources() async {
    try {
      final rows = await _db.rawQuery('SELECT DISTINCT source FROM $_table WHERE source != ? ORDER BY source', ['']);
      return rows.map((row) => row['source'] as String).toList(growable: false);
    } catch (e, st) {
      throw AppException(kind: AppExceptionKind.cache, cause: e, stack: st, meta: {'op': 'sources'});
    }
  }

  /*
  *按条目 id 读取缓存详情。
  */
  Future<AiNewsItem?> readById(String id) async {
    try {
      final rows = await _db.query(_table, where: 'id = ?', whereArgs: [id], limit: 1);
      if (rows.isEmpty) {
        return null;
      }
      return _rowToItem(rows.first);
    } catch (e, st) {
      throw AppException(kind: AppExceptionKind.cache, cause: e, stack: st, meta: {'op': 'readById'});
    }
  }

  /* 
  *写入条目；[now] 是来源验证时间，[validated] 为 false 时只保存内容。
  *失败回退不得重置查询成功时间，也不延长已有条目的保留时间。
  *成功的空响应仍记录验证时间，避免重复请求空列表。
  */
  Future<void> upsertPage({required AiNewsCategory? category, required String? cursor, required AiNewsDigest digest, required DateTime now, bool validated = true}) async {
    final cachedAt = now.millisecondsSinceEpoch;
    try {
      final batch = _db.batch();
      for (final item in digest.items) {
        final values = <String, Object?>{
          'id': item.id,
          'category': item.category.code,
          'title': item.title,
          'title_en': item.titleEn,
          'summary': item.summary,
          'source': item.source,
          'url': item.url,
          'permalink': item.permalink,
          'published_at': item.publishedAt.millisecondsSinceEpoch,
          'score': item.score,
          'selected': item.selected ? 1 : 0,
          'author': item.author,
          'content': item.content,
          'attribution_source': item.attributionSource,
          'cached_at': cachedAt,
        };
        batch.insert(_table, values, conflictAlgorithm: validated ? ConflictAlgorithm.replace : ConflictAlgorithm.ignore);
        if (!validated) {
          // Retain the original retention timestamp when reusing stale rows.
          batch.update(_table, {...values}..remove('cached_at'), where: 'id = ?', whereArgs: [item.id]);
        }
      }
      await batch.commit(noResult: true);
      if (validated) {
        await _meta.upsert(cacheKey(category: category, cursor: cursor), now);
        // 每次成功回源后收敛过期条目,兑现 README 的保留窗口承诺。
        await pruneStale(now: now, retainFor: CacheTtlConfig.newsRetention);
      } else {
        await markValidationFailed(category: category, cursor: cursor);
      }
    } catch (e, st) {
      throw AppException(kind: AppExceptionKind.cache, cause: e, stack: st, meta: {'op': 'upsertPage'});
    }
  }

  /* 
  *缓存是否还新鲜:`true` = 距上次拉取不足 [ttl]。
  */
  Future<bool> isFresh({required AiNewsCategory? category, required String? cursor, required Duration ttl, required DateTime now}) async {
    final last = await _meta.lastFetched(cacheKey(category: category, cursor: cursor));
    if (last == null) {
      return false;
    }
    return now.difference(last) < ttl && !await _meta.hasFailedValidation(cacheKey(category: category, cursor: cursor));
  }

  Future<DateTime?> lastValidatedAt({AiNewsCategory? category, String? cursor}) async {
    final last = await _meta.lastFetched(cacheKey(category: category, cursor: cursor));
    return last == null || last.millisecondsSinceEpoch == 0 ? null : last;
  }

  Future<void> markValidationFailed({AiNewsCategory? category, String? cursor}) => _meta.markValidationFailed(cacheKey(category: category, cursor: cursor));

  /*
  *清理超过 [retainFor] 未再被任何一页重新写入的条目。
  *仅当最近 [retainFor] 内有过一次成功回源时才清理:离线多日后打开时,
  *过期缓存仍比空列表可用,留到恢复联网、新数据落盘后再收敛。
  *清理失败不影响已写入的页面,只留日志。
  */
  Future<void> pruneStale({required DateTime now, required Duration retainFor}) async {
    try {
      final cutoff = now.millisecondsSinceEpoch - retainFor.inMilliseconds;
      final rows = await _db.rawQuery('SELECT MAX(cached_at) AS newest FROM $_table');
      final newest = rows.first['newest'] as int?;
      if (newest == null || newest < cutoff) {
        return;
      }
      await _db.delete(_table, where: 'cached_at < ?', whereArgs: [cutoff]);
    } catch (e) {
      AppLogger.warn('aiNews.pruneFailed', meta: {'op': 'pruneStale', 'error': e.runtimeType.toString()});
    }
  }

  static AiNewsItem _rowToItem(Map<String, Object?> row) {
    return AiNewsItem(
      id: row['id'] as String,
      category: AiNewsCategoryCodec.decode(row['category'] as String?, op: 'cacheRow'),
      title: row['title'] as String,
      titleEn: row['title_en'] as String,
      summary: row['summary'] as String,
      source: row['source'] as String,
      url: row['url'] as String,
      permalink: row['permalink'] as String,
      publishedAt: DateTime.fromMillisecondsSinceEpoch(row['published_at'] as int, isUtc: true),
      score: row['score'] as int,
      selected: (row['selected'] as int) == 1,
      author: row['author'] as String? ?? '',
      content: row['content'] as String? ?? '',
      attributionSource: row['attribution_source'] as String? ?? '',
    );
  }

  static String _ftsQuery(String query) {
    final tokens = query.trim().split(RegExp(r'\s+')).where((token) => token.isNotEmpty).map((token) => '"${token.replaceAll('"', '""')}"*');
    return tokens.join(' AND ');
  }

  static bool _needsSubstringSearch(String query) {
    return query.runes.any((rune) => (rune >= 0x3400 && rune <= 0x9fff) || (rune >= 0xf900 && rune <= 0xfaff) || (rune >= 0x20000 && rune <= 0x323af)) ||
        !RegExp(r'[a-z0-9]', caseSensitive: false).hasMatch(query);
  }
}
