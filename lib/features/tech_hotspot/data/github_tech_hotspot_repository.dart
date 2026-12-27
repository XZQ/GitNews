import 'package:dio/dio.dart';

import '../../../core/config/api_endpoints_config.dart';
import '../../../core/config/cache_ttl_config.dart';
import '../../../core/domain/data_freshness.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/github/github_api_support.dart';
import '../../../core/network/parallel.dart';
import '../../../core/storage/json_snapshot_cache_dao.dart';
import '../../../core/utils/app_logger.dart';
import '../domain/tech_hotspot_models.dart';
import '../domain/tech_hotspot_repository.dart';
import 'github_tech_hotspot_cache_codec.dart';
import 'github_tech_hotspot_digest_builder.dart';
import 'github_tech_hotspot_queries.dart';
import 'local_tech_hotspot_repository.dart';
import 'tech_hotspot_history_dao.dart';

const Duration techHotspotRemoteCacheTtl = CacheTtlConfig.techHotspot;

/* 
*基于 GitHub Search 的 AI 雷达远端仓库。
*/
class GithubTechHotspotRepository implements TechHotspotRepository {
  const GithubTechHotspotRepository({
    required Dio dio,
    required JsonSnapshotCacheDao cache,
    String? token,
    DateTime Function()? now,
    TechHotspotHistoryDao? history,
    TechHotspotRepository fallback = const LocalTechHotspotRepository(),
    bool Function()? isRateLimited,
    void Function(int retryAfterSeconds)? onRateLimited,
  }) : _dio = dio,
       _cache = cache,
       _token = token,
       _now = now ?? DateTime.now,
       _history = history,
       _fallback = fallback,
       _isRateLimited = isRateLimited,
       _onRateLimited = onRateLimited;

  final Dio _dio;
  final JsonSnapshotCacheDao _cache;
  final String? _token;
  final DateTime Function() _now;
  final TechHotspotHistoryDao? _history;
  final TechHotspotRepository _fallback;
  final bool Function()? _isRateLimited;
  final void Function(int retryAfterSeconds)? _onRateLimited;

  static const String _cacheKey = 'tech_hotspot:github:default:v1';

  @override
  Future<DataResult<TechHotspotDigest>> getDigest() async {
    final now = _now();
    final cached = await _readCached();
    if (cached != null && await _cache.isFresh(key: _cacheKey, ttl: techHotspotRemoteCacheTtl, now: now)) {
      return DataResult(data: cached, freshness: DataFreshness.freshCache);
    }
    if (_isRateLimited?.call() ?? false) {
      if (cached != null) {
        return DataResult(data: cached, freshness: DataFreshness.staleCache);
      }
      return _fallback.getDigest();
    }

    try {
      final digest = await _fetchDigest(now);
      await _cache.upsert(key: _cacheKey, payload: techHotspotDigestToJson(digest), now: now);
      return DataResult(data: digest, freshness: DataFreshness.live);
    } catch (e) {
      _maybeReportRateLimit(e);
      AppLogger.warn('githubTechHotspotFallback', meta: {'error': e.runtimeType.toString()});
      if (cached != null) {
        return DataResult(data: cached, freshness: DataFreshness.staleCache);
      }
      return _fallback.getDigest();
    }
  }

  void _maybeReportRateLimit(Object error) {
    if (error is AppException && error.kind == AppExceptionKind.rateLimit && _onRateLimited != null) {
      _onRateLimited(error.retryAfterSeconds ?? 60);
    }
  }

  @override
  Future<TechTopic?> getById(String id) async {
    final digest = (await getDigest()).data;
    return digest.topics.where((topic) => topic.id == id).firstOrNull;
  }

  @override
  Future<List<TechTopic>> allTopics() async => (await getDigest()).data.topics;

  Future<TechHotspotDigest?> _readCached() async {
    try {
      final json = await _cache.read(_cacheKey);
      if (json == null) {
        return null;
      }
      return techHotspotDigestFromJson(json);
    } catch (e) {
      AppLogger.warn('githubTechHotspotCacheParse', meta: {'error': e.runtimeType.toString()});
      try {
        await _cache.delete(_cacheKey);
      } catch (_) {
        // 删除失败不阻断远端回退。
      }
      return null;
    }
  }

  Future<TechHotspotDigest> _fetchDigest(DateTime now) async {
    final fetched = await gatherAll<GithubTechHotspotTopicResult>([for (final query in techHotspotTopicQueries) _fetchTopic(query, now)], tag: 'githubTechHotspotFetch');
    final results = await _withObservedHistory(fetched, now);
    final languages = buildTechHotspotLanguages(results);
    final tags = buildTechHotspotTags(results);
    return TechHotspotDigest(languages: languages, topics: results.map((result) => result.topic).toList(growable: false), heatTrend: buildTechHotspotHeatTrend(results), hotTags: tags);
  }

  Future<GithubTechHotspotTopicResult> _fetchTopic(TechHotspotTopicQuery query, DateTime now) async {
    try {
      // 限定最近 30 天内有 push 的仓库,排除长期归档项目。
      final cutoff = now.toUtc().subtract(const Duration(days: 30));
      final response = await _dio.get<Map<String, Object?>>(
        ApiEndpointsConfig.githubSearchRepositoriesPath,
        queryParameters: {'q': _topicSearchQuery(query, cutoff), 'sort': 'stars', 'order': 'desc', 'per_page': 10},
        options: Options(headers: GitHubApiSupport.headers(token: _token)),
      );
      final data = response.data;
      if (data == null) {
        throw const AppException(kind: AppExceptionKind.parse);
      }
      return _parseTopic(query, data);
    } on DioException catch (e) {
      // 必须走 GitHub 专用映射:裸 DioException.toAppException 把配额耗尽的
      // 403 一律当 unauthorized。限流在分类点立即上报:gatherAll 全失败时
      // 会包成 network 异常,等到外层 catch 再识别就丢了限流信号。
      final mapped = GitHubApiSupport.toAppException(e, now: _now);
      _maybeReportRateLimit(mapped);
      throw mapped;
    } on FormatException catch (e, st) {
      throw AppException(kind: AppExceptionKind.parse, cause: e, stack: st);
    } on TypeError catch (e, st) {
      throw AppException(kind: AppExceptionKind.parse, cause: e, stack: st);
    }
  }

  /*
  *把限定符逐 OR 分支重复。
  *
  *GitHub 经典搜索不支持括号分组,限定符只作用于相邻子句:
  *`a OR b stars:>30` 的星级/时间/归档门槛只约束 b,a 分支会混入
  *低星、停更、归档仓库,污染 total_count 与 heat。
  */
  static String _topicSearchQuery(TechHotspotTopicQuery query, DateTime cutoff) {
    final qualifiers = 'in:name,description,readme stars:>30 pushed:>=${GitHubApiSupport.formatDate(cutoff)} archived:false';
    return query.query.split(' OR ').map((branch) => '$branch $qualifiers').join(' OR ');
  }

  GithubTechHotspotTopicResult _parseTopic(TechHotspotTopicQuery query, Map<String, Object?> data) {
    final total = GitHubJson.intValue(data['total_count']);
    final items = GitHubJson.list(data['items']).map(GitHubJson.map).toList(growable: false);
    final stars = items.fold<int>(0, (sum, item) => sum + GitHubJson.intValue(item['stargazers_count']));
    final languages = <String, int>{};
    for (final item in items) {
      final language = GitHubJson.nullableString(item['language']) ?? 'Unknown';
      languages.update(language, (value) => value + 1, ifAbsent: () => 1);
    }
    final heat = ((stars / 1200) + (total / 80)).round().clamp(35, 100);
    final relatedRepos = total.clamp(0, 99999);
    final growth = (heat / 3.2).clamp(4, 42).toDouble();
    return GithubTechHotspotTopicResult(
      topic: TechTopic(
        id: query.id,
        name: query.name,
        category: query.category,
        heat: heat,
        growth: growth,
        mentions: total,
        relatedRepos: relatedRepos,
        summary: query.summary,
        // heat 是 stars/total 的加权公式,不是观测量;mentions/relatedRepos
        // 虽来自真实计数,但主展示值 heat 必须标估算,不得冒充实测。
        valueBasis: MetricBasis.estimated,
        growthBasis: MetricBasis.estimated,
      ),
      languages: languages,
    );
  }

  Future<List<GithubTechHotspotTopicResult>> _withObservedHistory(List<GithubTechHotspotTopicResult> results, DateTime now) async {
    final history = _history;
    if (history == null || results.isEmpty) {
      return results;
    }
    return Future.wait([for (final result in results) _withTopicHistory(result, history, now)]);
  }

  Future<GithubTechHotspotTopicResult> _withTopicHistory(GithubTechHotspotTopicResult result, TechHotspotHistoryDao history, DateTime now) async {
    final topic = result.topic;
    await history.record(id: topic.id, heat: topic.heat, mentions: topic.mentions, relatedRepos: topic.relatedRepos, capturedAt: now);
    final trend = await history.trend(topic.id);
    if (trend == null) {
      return result;
    }
    return GithubTechHotspotTopicResult(
      topic: copyTechHotspotTopic(topic, growth: trend.growth, growthBasis: trend.basis),
      languages: result.languages,
      heatTrend: recentTechHotspotHeatValues(trend.heatValues),
    );
  }
}
