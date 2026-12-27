import 'package:dio/dio.dart';

import '../../../core/config/cache_ttl_config.dart';
import '../../../core/domain/data_freshness.dart';
import '../../../core/domain/repo_entity.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/github/github_api_support.dart';
import '../../../core/github/github_resource_cache.dart';
import '../../../core/storage/json_snapshot_cache_dao.dart';
import '../../../core/utils/app_logger.dart';
import '../domain/discover_entities.dart';
import 'discover_cache_codec.dart';
import 'discover_profile_client.dart';
import 'discover_profile_composition.dart';
import 'discover_queries.dart';
import 'discover_search_client.dart';
import 'discover_seed.dart';
import 'discover_users_search_client.dart';

/*
 *发现页数据仓库。
 *
 *两个数据源均走「GitHub Search API → 本地缓存 → 种子」三级回退,
 *与监控/热榜一致的离线路优先策略。
 */
class DiscoverRepository {
  DiscoverRepository({
    required Dio dio,
    required JsonSnapshotCacheDao cache,
    String? token,
    String cacheScope = 'anonymous',
    DateTime Function()? now,
    bool Function()? isRateLimited,
    void Function(int retryAfterSeconds)? onRateLimited,
  }) : _cache = cache,
       _searchClient = DiscoverSearchClient(dio, token),
       _usersSearchClient = DiscoverUsersSearchClient(dio, token),
       _profileClient = DiscoverProfileClient(GitHubResourceCache(dio: dio, cache: cache, token: token, cacheScope: cacheScope, now: now)),
       _now = now ?? DateTime.now,
       _isRateLimited = isRateLimited,
       _onRateLimited = onRateLimited;

  final JsonSnapshotCacheDao _cache;
  final DiscoverSearchClient _searchClient;
  final DiscoverUsersSearchClient _usersSearchClient;
  final DiscoverProfileClient _profileClient;
  final DateTime Function() _now;
  final bool Function()? _isRateLimited;
  final void Function(int retryAfterSeconds)? _onRateLimited;

  Future<DataResult<List<RepoEntity>>> fetchTrendingRepos({bool force = false, int page = 1, int perPage = 20}) async {
    final now = _now();
    final key = DiscoverQueries.pageKey(DiscoverQueries.trendingCache, page, perPage);
    // force 只跳过新鲜度检查,不预删缓存:远端失败时仍要回退过期缓存,
    // 成功后 upsert 自然覆盖旧值。
    if (!_blocked()) {
      if (!force && await _isFresh(key, CacheTtlConfig.discover, now)) {
        final cached = await _readReposCache(key);
        if (cached != null) {
          return DataResult(data: cached, freshness: DataFreshness.freshCache);
        }
      }
      try {
        final repos = await _searchClient.search(DiscoverQueries.trending, page: page, perPage: perPage);
        await _cache.upsert(key: key, payload: DiscoverCacheCodec.repoListToJson(repos), now: now);
        return DataResult(data: repos, freshness: DataFreshness.live);
      } on DioException catch (e) {
        _report(GitHubApiSupport.toAppException(e, now: _now));
      } on AppException catch (e) {
        _report(e);
      } catch (e) {
        AppLogger.warn('discoverTrending', meta: {'error': e.runtimeType.toString()});
      }
    }
    final cached = await _readReposCache(key);
    if (cached != null) {
      return DataResult(data: cached, freshness: DataFreshness.staleCache);
    }
    return DataResult(
      data: DiscoverQueries.slice(DiscoverSeed.seedPopularRepos, page: page, perPage: perPage),
      freshness: DataFreshness.seed,
    );
  }

  Future<DataResult<List<SkillEntity>>> fetchAgentSkills({bool force = false, int page = 1, int perPage = 20}) async {
    final now = _now();
    final key = DiscoverQueries.pageKey(DiscoverQueries.skillsCache, page, perPage);
    if (!_blocked()) {
      if (!force && await _isFresh(key, CacheTtlConfig.skills, now)) {
        final cached = await _readSkillsCache(key);
        if (cached != null) {
          return DataResult(data: cached, freshness: DataFreshness.freshCache);
        }
      }
      try {
        final repos = await _searchClient.search(DiscoverQueries.skills, page: page, perPage: perPage);
        final offset = (page - 1) * perPage;
        final skills = [
          for (var i = 0; i < repos.length; i++)
            SkillEntity(repo: repos[i], category: DiscoverQueries.deriveSkillCategory(repos[i]), source: 'github_search', rank: offset + i + 1, summary: repos[i].description),
        ];
        await _cache.upsert(key: key, payload: DiscoverCacheCodec.skillsToJson(skills), now: now);
        return DataResult(data: skills, freshness: DataFreshness.live);
      } on DioException catch (e) {
        _report(GitHubApiSupport.toAppException(e, now: _now));
      } on AppException catch (e) {
        _report(e);
      } catch (e) {
        AppLogger.warn('discoverSkills', meta: {'error': e.runtimeType.toString()});
      }
    }
    final cached = await _readSkillsCache(key);
    if (cached != null) {
      return DataResult(data: cached, freshness: DataFreshness.staleCache);
    }
    return DataResult(
      data: DiscoverQueries.slice(DiscoverSeed.seedAgentSkills, page: page, perPage: perPage),
      freshness: DataFreshness.seed,
    );
  }

  Future<DataResult<List<DiscoverProfileEntity>>> fetchProfiles({required DiscoverProfileKind kind, bool force = false, int page = 1, int perPage = 20}) async {
    return fetchProfilesPage(
      profileClient: _profileClient,
      usersSearchClient: _usersSearchClient,
      cache: _cache,
      now: _now,
      isBlocked: _blocked,
      report: _report,
      kind: kind,
      force: force,
      page: page,
      perPage: perPage,
    );
  }

  Future<DataResult<DiscoverProfileEntity>> fetchProfileDetail({required String login, required DiscoverProfileKind kind}) async {
    final result = await _profileClient.fetch(login, kind, fallbackToCache: true);
    return result.map((p) => p.copyWith());
  }

  bool _blocked() => _isRateLimited?.call() ?? false;

  Future<bool> _isFresh(String key, Duration ttl, DateTime now) async {
    try {
      return await _cache.isFresh(key: key, ttl: ttl, now: now);
    } catch (_) {
      return false;
    }
  }

  Future<List<RepoEntity>?> _readReposCache(String key) => _readCache(key, DiscoverCacheCodec.decodeRepos);

  Future<List<SkillEntity>?> _readSkillsCache(String key) => _readCache(key, DiscoverCacheCodec.decodeSkills);

  Future<T?> _readCache<T>(String key, T Function(Map<String, Object?> json) decode) async {
    try {
      final cached = await _cache.read(key);
      return cached == null ? null : decode(cached);
    } catch (e) {
      AppLogger.warn('discoverCacheParse', meta: {'error': e.runtimeType.toString()});
      try {
        await _cache.delete(key);
      } catch (_) {
        // 删除失败不阻断远端/种子回退。
      }
      return null;
    }
  }

  void _report(Object error) {
    AppLogger.warn('discover', meta: {'error': error.runtimeType.toString()});
    if (error is AppException && error.kind == AppExceptionKind.rateLimit && _onRateLimited != null) {
      _onRateLimited(error.retryAfterSeconds ?? 60);
    }
  }
}
