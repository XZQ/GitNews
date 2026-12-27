import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:github_news/core/domain/data_freshness.dart';
import 'package:github_news/core/errors/app_exception.dart';
import 'package:github_news/core/github/github_resource_cache.dart';
import 'package:github_news/core/storage/cache_meta_dao.dart';
import 'package:github_news/core/storage/json_snapshot_cache_dao.dart';
import 'package:github_news/core/storage/local_database.dart';
import 'package:mocktail/mocktail.dart';

class _MockDio extends Mock implements Dio {}

void main() {
  late LocalDatabase database;
  late CacheMetaDao meta;
  late JsonSnapshotCacheDao cache;
  late _MockDio dio;
  late GitHubResourceCache resources;
  final now = DateTime.utc(2026, 7, 10, 10);

  setUpAll(() {
    registerFallbackValue(Options());
  });

  setUp(() async {
    database = await LocalDatabase.openInMemory();
    meta = CacheMetaDao(database.executor);
    cache = JsonSnapshotCacheDao(database.executor, meta);
    dio = _MockDio();
    resources = GitHubResourceCache(dio: dio, cache: cache, now: () => now);
  });

  tearDown(() => database.close());

  test('200 stores payload and ETag, then 304 reuses fresh cache', () async {
    var call = 0;
    when(
      () => dio.get<Object?>(
        any(),
        queryParameters: any(named: 'queryParameters'),
        options: any(named: 'options'),
      ),
    ).thenAnswer((invocation) async {
      final options = invocation.namedArguments[#options] as Options;
      call++;
      if (call == 1) {
        expect(options.headers?['If-None-Match'], isNull);
        return _response(statusCode: 200, data: <String, Object?>{'id': 1}, etag: 'W/"repo-1"');
      }
      expect(options.headers?['If-None-Match'], 'W/"repo-1"');
      return _response(statusCode: 304);
    });

    final live = await resources.getObject(url: '/repos/openai/codex');
    final cached = await resources.getObject(url: '/repos/openai/codex');

    expect(live.freshness, DataFreshness.live);
    expect(cached.freshness, DataFreshness.freshCache);
    expect(cached.data, {'id': 1});
    expect(call, 2);
  });

  test('304 without a cached payload throws a cache error', () async {
    final key = GitHubResourceCache.cacheKey(scope: 'anonymous', method: 'GET', url: '/repos/openai/codex');
    await meta.writeValidators(key, const HttpCacheValidators(etag: 'W/"orphan"'));
    when(
      () => dio.get<Object?>(
        any(),
        queryParameters: any(named: 'queryParameters'),
        options: any(named: 'options'),
      ),
    ).thenAnswer((_) async => _response(statusCode: 304));

    expect(() => resources.getObject(url: '/repos/openai/codex'), throwsA(isA<AppException>().having((error) => error.kind, 'kind', AppExceptionKind.cache)));
  });

  test('malformed cached payload is deleted and request omits ETag', () async {
    final key = GitHubResourceCache.cacheKey(scope: 'anonymous', method: 'GET', url: '/repos/openai/codex');
    await cache.upsertWithValidators(
      key: key,
      payload: const {'kind': 'list', 'data': []},
      validators: const HttpCacheValidators(etag: 'W/"wrong-kind"'),
      now: now,
    );
    when(
      () => dio.get<Object?>(
        any(),
        queryParameters: any(named: 'queryParameters'),
        options: any(named: 'options'),
      ),
    ).thenAnswer((invocation) async {
      final options = invocation.namedArguments[#options] as Options;
      expect(options.headers?['If-None-Match'], isNull);
      return _response(statusCode: 200, data: <String, Object?>{'id': 2}, etag: 'W/"repo-2"');
    });

    final result = await resources.getObject(url: '/repos/openai/codex');

    expect(result.data, {'id': 2});
    expect(result.freshness, DataFreshness.live);
  });

  test('list resources use a token-scoped URL and preserve list payloads', () async {
    final scoped = GitHubResourceCache(dio: dio, cache: cache, cacheScope: 'token_abcd', token: 'secret', now: () => now);
    when(
      () => dio.get<Object?>(
        any(),
        queryParameters: any(named: 'queryParameters'),
        options: any(named: 'options'),
      ),
    ).thenAnswer(
      (_) async => _response(
        statusCode: 200,
        data: <Object?>[
          <String, Object?>{'login': 'octocat'},
        ],
      ),
    );

    final result = await scoped.getList(url: '/repos/openai/codex/contributors', queryParameters: const {'per_page': 12});

    expect(result.data.single, {'login': 'octocat'});
    final key = GitHubResourceCache.cacheKey(scope: 'token_abcd', method: 'GET', url: '/repos/openai/codex/contributors', queryParameters: const {'per_page': 12});
    expect(await cache.read(key), isNotNull);
    expect(key, isNot(contains('secret')));
  });

  test('rate limit responses are still surfaced instead of being masked by cache', () async {
    var call = 0;
    when(
      () => dio.get<Object?>(
        any(),
        queryParameters: any(named: 'queryParameters'),
        options: any(named: 'options'),
      ),
    ).thenAnswer((_) async {
      call++;
      if (call == 1) {
        return _response(
          statusCode: 200,
          data: <Object?>[
            <String, Object?>{'login': 'octocat'},
          ],
        );
      }
      throw DioException(
        requestOptions: RequestOptions(path: '/resource'),
        response: _response(
          statusCode: 403,
          headers: const {
            'x-ratelimit-remaining': ['0'],
            'x-ratelimit-reset': ['4102444800'],
          },
        ),
        type: DioExceptionType.badResponse,
      );
    });

    await resources.getList(url: '/repos/openai/codex/contributors');

    await expectLater(() => resources.getList(url: '/repos/openai/codex/contributors'), throwsA(isA<AppException>().having((error) => error.kind, 'kind', AppExceptionKind.rateLimit)));
  });

  test('forced refresh keeps the previous snapshot when the request fails', () async {
    var call = 0;
    when(
      () => dio.get<Object?>(
        any(),
        queryParameters: any(named: 'queryParameters'),
        options: any(named: 'options'),
      ),
    ).thenAnswer((invocation) async {
      final options = invocation.namedArguments[#options] as Options;
      call++;
      if (call == 1) {
        return _response(statusCode: 200, data: <String, Object?>{'id': 1}, etag: 'W/"repo-1"');
      }
      expect(options.headers?['If-None-Match'], isNull, reason: '强制刷新必须跳过条件请求头');
      throw DioException.connectionError(
        requestOptions: RequestOptions(path: '/resource'),
        reason: 'offline',
      );
    });

    await resources.getObject(url: '/repos/openai/codex');
    // 失败原样抛出(由仓库决定降级),但强制刷新不得预删缓存,旧快照必须原样保留。
    await expectLater(() => resources.getObject(url: '/repos/openai/codex', force: true), throwsA(isA<AppException>()));

    final key = GitHubResourceCache.cacheKey(scope: 'anonymous', method: 'GET', url: '/repos/openai/codex');
    expect((await cache.read(key))?['data'], {'id': 1});
  });

  test('a 200 response without ETag clears the stale validator', () async {
    var call = 0;
    when(
      () => dio.get<Object?>(
        any(),
        queryParameters: any(named: 'queryParameters'),
        options: any(named: 'options'),
      ),
    ).thenAnswer((invocation) async {
      final options = invocation.namedArguments[#options] as Options;
      call++;
      if (call == 1) {
        return _response(statusCode: 200, data: <String, Object?>{'id': 1}, etag: 'W/"old"');
      }
      if (call == 2) {
        return _response(statusCode: 200, data: <String, Object?>{'id': 2});
      }
      expect(options.headers?['If-None-Match'], isNull, reason: '上一次 200 未带 ETag,旧校验器不得继续绑定新 payload');
      return _response(statusCode: 200, data: <String, Object?>{'id': 3});
    });

    await resources.getObject(url: '/repos/openai/codex');
    await resources.getObject(url: '/repos/openai/codex');
    final last = await resources.getObject(url: '/repos/openai/codex');

    expect(last.data, {'id': 3});
  });
}

Response<Object?> _response({required int statusCode, Object? data, String? etag, Map<String, List<String>> headers = const {}}) {
  return Response<Object?>(
    requestOptions: RequestOptions(path: '/resource'),
    statusCode: statusCode,
    data: data,
    headers: Headers.fromMap({
      if (etag != null) 'etag': [etag],
      ...headers,
    }),
  );
}
