import 'package:dio/dio.dart';

import '../domain/data_freshness.dart';
import '../errors/app_exception.dart';
import '../storage/cache_meta_dao.dart';
import '../storage/json_snapshot_cache_dao.dart';
import 'github_api_support.dart';

/*
*GitHub 单资源的 ETag 条件缓存。
*
*读取总是带 If-None-Match 重新验证(304 不消耗 GitHub 配额);远端失败默认
*原样抛出,由调用方决定限流上报;没有自己缓存层的调用方可开启
*`fallbackToCache` 退回陈旧快照。
*/
class GitHubResourceCache {
  const GitHubResourceCache({required Dio dio, required JsonSnapshotCacheDao cache, String? token, String cacheScope = 'anonymous', DateTime Function()? now})
    : _dio = dio,
      _cache = cache,
      _token = token,
      _cacheScope = cacheScope,
      _now = now ?? DateTime.now;

  final Dio _dio;
  final JsonSnapshotCacheDao _cache;
  final String? _token;
  final String _cacheScope;
  final DateTime Function() _now;

  Future<DataResult<Map<String, Object?>>> getObject({required String url, Map<String, Object?>? queryParameters, bool force = false, bool fallbackToCache = false}) {
    return _get<Map<String, Object?>>(url: url, queryParameters: queryParameters, force: force, fallbackToCache: fallbackToCache, kind: 'object', decode: (raw) => GitHubJson.map(raw));
  }

  Future<DataResult<List<Object?>>> getList({required String url, Map<String, Object?>? queryParameters, bool force = false, bool fallbackToCache = false}) {
    return _get<List<Object?>>(url: url, queryParameters: queryParameters, force: force, fallbackToCache: fallbackToCache, kind: 'list', decode: GitHubJson.list);
  }

  /*
  *[fallbackToCache] 显式开启离线回退:网络或服务端故障时退回上一次成功的
  *快照,并如实标记为 [DataFreshness.staleCache]。限流与鉴权失败照常抛出:
  *限流闸门与登录提示依赖这些异常。默认关闭,调用方按自己的口径决定降级。
  */
  Future<DataResult<T>> _get<T>({
    required String url,
    required String kind,
    required T Function(Object? raw) decode,
    Map<String, Object?>? queryParameters,
    bool force = false,
    bool fallbackToCache = false,
  }) async {
    final key = cacheKey(scope: _cacheScope, method: 'GET', url: url, queryParameters: queryParameters);
    var entry = await _readEntry(key);
    final cachedValidatedAt = entry.validatedAt;
    T? cached;
    if (entry.payload != null) {
      try {
        final payloadKind = entry.payload!['kind'];
        if (payloadKind != kind || !entry.payload!.containsKey('data')) {
          throw const FormatException('Unexpected cached resource payload');
        }
        cached = decode(entry.payload!['data']);
      } catch (_) {
        await _cache.delete(key);
        entry = const ValidatedCacheEntry();
      }
    }

    try {
      final response = await _dio.get<Object?>(
        url,
        queryParameters: queryParameters,
        options: Options(
          // 强制刷新时不带 If-None-Match:既能拿到 200 的新数据,也不必预删缓存,
          // 刷新失败时旧快照仍可用于回退。
          headers: GitHubApiSupport.headers(token: _token, etag: force ? null : entry.validators.etag),
          validateStatus: (status) => status == 200 || status == 304,
        ),
      );
      if (response.statusCode == 304) {
        if (cached == null) {
          throw AppException(kind: AppExceptionKind.cache, meta: {'op': 'githubResource.304WithoutPayload', 'key': key});
        }
        // payload 未变化,只推进验证时间;回退缓存时报告的也是这次验证的时间。
        await _cache.touch(key: key, validators: entry.validators, now: _now());
        return DataResult(data: cached, freshness: DataFreshness.freshCache, validatedAt: _now(), revalidated: true);
      }
      if (response.statusCode != 200) {
        throw AppException(kind: AppExceptionKind.server, meta: {'statusCode': response.statusCode});
      }
      final data = decode(response.data);
      // 200 响应一律整体覆盖校验器:响应未带 ETag 时清空旧值,避免旧 ETag 绑定到新 payload。
      await _cache.upsertWithValidators(
        key: key,
        payload: {'kind': kind, 'data': data},
        now: _now(),
        validators: HttpCacheValidators(etag: response.headers.value('etag')),
      );
      return DataResult(data: data, freshness: DataFreshness.live);
    } on DioException catch (error) {
      final exception = GitHubApiSupport.toAppException(error, now: _now);
      if (fallbackToCache && cached != null && (exception.kind == AppExceptionKind.network || exception.kind == AppExceptionKind.server)) {
        return DataResult(data: cached, freshness: DataFreshness.staleCache, validatedAt: cachedValidatedAt);
      }
      // 其余失败原样抛出:调用方依赖异常触发限流闸门与整体新鲜度降级,
      // 是否回退缓存由各仓库按自己的口径决定。
      throw exception;
    } on FormatException catch (error, stack) {
      throw AppException(kind: AppExceptionKind.parse, cause: error, stack: stack);
    } on TypeError catch (error, stack) {
      throw AppException(kind: AppExceptionKind.parse, cause: error, stack: stack);
    }
  }

  Future<ValidatedCacheEntry> _readEntry(String key) async {
    try {
      return await _cache.readWithValidators(key);
    } on AppException {
      await _cache.delete(key);
      return const ValidatedCacheEntry();
    }
  }

  static String cacheKey({required String scope, required String method, required String url, Map<String, Object?>? queryParameters}) {
    final query = queryParameters == null || queryParameters.isEmpty ? '' : GitHubApiSupport.canonicalQuery(queryParameters);
    return 'github_resource:v1:$scope:${method.toUpperCase()}:$url$query';
  }
}
