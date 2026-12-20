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

/*
*离线回退必须由调用方显式开启:默认仍然抛出,限流任何时候都不能被缓存掩盖。
*/
void main() {
  setUpAll(() => registerFallbackValue(Options()));

  test('opt-in fallback returns the last snapshot as stale cache, never for rate limits', () async {
    final database = await LocalDatabase.openInMemory();
    addTearDown(database.close);
    final dio = _MockDio();
    final resources = GitHubResourceCache(dio: dio, cache: JsonSnapshotCacheDao(database.executor, CacheMetaDao(database.executor)));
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
        return Response<Object?>(
          requestOptions: RequestOptions(path: '/users/octocat'),
          statusCode: 200,
          data: <String, Object?>{'login': 'octocat'},
          headers: Headers.fromMap({
            'etag': ['e1'],
          }),
        );
      }
      if (call <= 3) {
        throw DioException(
          requestOptions: RequestOptions(path: '/users/octocat'),
          type: DioExceptionType.connectionError,
        );
      }
      throw DioException(
        requestOptions: RequestOptions(path: '/users/octocat'),
        response: Response<Object?>(
          requestOptions: RequestOptions(path: '/users/octocat'),
          statusCode: 403,
          headers: Headers.fromMap({
            'x-ratelimit-remaining': ['0'],
            'x-ratelimit-reset': ['4102444800'],
          }),
        ),
        type: DioExceptionType.badResponse,
      );
    });

    await resources.getObject(url: '/users/octocat');

    // 默认不回退:调用方依赖异常做自己的降级与限流上报。
    await expectLater(() => resources.getObject(url: '/users/octocat'), throwsA(isA<AppException>()));
    final cached = await resources.getObject(url: '/users/octocat', fallbackToCache: true);
    expect(cached.freshness, DataFreshness.staleCache);
    expect(cached.data['login'], 'octocat');

    // 限流闸门依赖这个异常,显式开启回退也必须抛出。
    await expectLater(() => resources.getObject(url: '/users/octocat', fallbackToCache: true), throwsA(isA<AppException>().having((error) => error.kind, 'kind', AppExceptionKind.rateLimit)));
  });

  test('a 304 touch keeps the payload and reports the validation time', () async {
    final database = await LocalDatabase.openInMemory();
    addTearDown(database.close);
    final dio = _MockDio();
    final now = DateTime.utc(2026, 7, 10, 10);
    final cache = JsonSnapshotCacheDao(database.executor, CacheMetaDao(database.executor));
    final resources = GitHubResourceCache(dio: dio, cache: cache, now: () => now);
    var call = 0;
    when(
      () => dio.get<Object?>(
        any(),
        queryParameters: any(named: 'queryParameters'),
        options: any(named: 'options'),
      ),
    ).thenAnswer((_) async {
      call++;
      return Response<Object?>(
        requestOptions: RequestOptions(path: '/users/octocat'),
        statusCode: call == 1 ? 200 : 304,
        data: call == 1 ? <String, Object?>{'login': 'octocat'} : null,
        headers: Headers.fromMap({
          'etag': ['e1'],
        }),
      );
    });

    await resources.getObject(url: '/users/octocat');
    final revalidated = await resources.getObject(url: '/users/octocat');

    expect(revalidated.freshness, DataFreshness.freshCache);
    expect(revalidated.revalidated, isTrue);
    expect(revalidated.validatedAt, now);
    expect(revalidated.data['login'], 'octocat');
  });
}
