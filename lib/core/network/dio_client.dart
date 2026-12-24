import 'package:dio/dio.dart';

import '../config/api_endpoints_config.dart';
import '../github/github_api_support.dart';

/* 
*dio 客户端工厂:统一超时与拦截器链。
* 当前只挂 `RetryInterceptor`;业务层需要时在其后追加
*- 5xx / 网络错误重试 2 次,指数退避(500ms / 1000ms)
*- 429 不重试,把 `Retry-After` 留给异常层处理
*/
class DioClient {
  const DioClient._();

  static Dio create({String? baseUrl, Map<String, Object?>? headers}) {
    final dio = Dio(
      BaseOptions(
        baseUrl: baseUrl ?? ApiEndpointsConfig.githubBaseUrl,
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 10),
        sendTimeout: const Duration(seconds: 10),
        headers: headers ?? const {'Accept': GitHubApiSupport.githubAccept, 'X-GitHub-Api-Version': GitHubApiSupport.apiVersion},
      ),
    );
    dio.interceptors.add(_RetryInterceptor(dio: dio));
    return dio;
  }
}

class _RetryInterceptor extends Interceptor {
  const _RetryInterceptor({required this.dio});

  final Dio dio;
  static const int maxRetries = 2;
  static const Duration baseDelay = Duration(milliseconds: 500);

  @override
  Future<void> onError(DioException err, ErrorInterceptorHandler handler) async {
    final attempt = (err.requestOptions.extra['retryAttempt'] as int?) ?? 0;
    if (!_shouldRetry(err) || attempt >= maxRetries) {
      return handler.next(err);
    }

    // 指数退避:500ms、1000ms。
    final delay = baseDelay * (1 << attempt);
    await Future<void>.delayed(delay);

    final req = err.requestOptions..extra['retryAttempt'] = attempt + 1;
    try {
      // 复用同一个 dio 实例,重试时请求头、超时与鉴权设置保持不变。
      final response = await dio.fetch<dynamic>(req);
      return handler.resolve(response);
    } on DioException catch (e) {
      return handler.next(e);
    }
  }

  bool _shouldRetry(DioException e) {
    switch (e.type) {
      case DioExceptionType.connectionError:
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.transformTimeout:
        return true;
      case DioExceptionType.badResponse:
        final code = e.response?.statusCode ?? 0;
        return code >= 500 && code < 600;
      case DioExceptionType.cancel:
      case DioExceptionType.badCertificate:
      case DioExceptionType.unknown:
        return false;
    }
  }
}
