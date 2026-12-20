import 'dart:io';

import 'package:dio/dio.dart';

/* 
*业务异常分类。Repository 在边界将 DataSourceException 转换为 AppException 后再抛出。
*/
enum AppExceptionKind { network, rateLimit, parse, notFound, unauthorized, server, cache, unknown }

/* 
*统一业务异常。所有 Notifier / Widget 只应见到 AppException。
*/
class AppException implements Exception {
  const AppException({required this.kind, this.cause, this.stack, this.meta = const {}});

  final AppExceptionKind kind;

  // 原始异常。
  final Object? cause;

  // 原始堆栈。
  final StackTrace? stack;

  // 额外元数据,例如 429 的 `retryAfter`。
  final Map<String, Object?> meta;

  /* 
  *限流重试倒计时(秒),仅在 [AppExceptionKind.rateLimit] 下有值。
  */
  int? get retryAfterSeconds {
    final v = meta['retryAfter'];
    if (v is int) {
      return v;
    }
    if (v is Duration) {
      return v.inSeconds;
    }
    return null;
  }

  @override
  String toString() => 'AppException($kind)';
}

/* 
*DioException → AppException 扩展,在 Repository 边界调用。
*文案由 UI 层根据 [kind] 通过 i18n key 渲染(见 [ErrorView])。
*/
extension DioExceptionToApp on DioException {
  AppException toAppException() {
    switch (type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.transformTimeout:
      case DioExceptionType.connectionError:
        return AppException(kind: AppExceptionKind.network, cause: this);
      case DioExceptionType.badResponse:
        final code = response?.statusCode ?? 0;
        if (code == 401 || code == 403) {
          return AppException(kind: AppExceptionKind.unauthorized, cause: this);
        }
        if (code == 404) {
          return AppException(kind: AppExceptionKind.notFound, cause: this);
        }
        if (code == 429) {
          return AppException(kind: AppExceptionKind.rateLimit, cause: this, meta: {'retryAfter': retryAfterSeconds(response?.headers.value('retry-after'))});
        }
        if (code >= 500) {
          return AppException(kind: AppExceptionKind.server, cause: this, meta: {'statusCode': code});
        }
        return AppException(kind: AppExceptionKind.unknown, cause: this, meta: {'statusCode': code});
      case DioExceptionType.cancel:
      case DioExceptionType.badCertificate:
      case DioExceptionType.unknown:
        return AppException(kind: AppExceptionKind.unknown, cause: this);
    }
  }
}

/* 
*解析 Retry-After 响应头:既支持「秒数」也支持 HTTP 日期,统一换算成非负等待秒数;
*缺失或无法解析时返回 null。
*/
int? retryAfterSeconds(String? raw, {DateTime? now}) {
  final text = raw?.trim();
  if (text == null || text.isEmpty) {
    return null;
  }
  final seconds = int.tryParse(text);
  if (seconds != null) {
    return seconds < 0 ? 0 : seconds;
  }
  final DateTime retryAt;
  try {
    retryAt = HttpDate.parse(text);
  } on HttpException {
    return null;
  } on FormatException {
    return null;
  }
  final remaining = retryAt.difference(now ?? DateTime.now()).inSeconds;
  return remaining < 0 ? 0 : remaining;
}

/*
*`Object → AppException` 的兜底转换。
*Notifier 内部 `AsyncValue.error` 可能携带任意 `Object`,
*UI 层通过 `error.asAppException()` 统一拿到业务异常。
*/
extension ObjectAsAppException on Object {
  AppException asAppException([StackTrace? stack]) {
    if (this is AppException) {
      return this as AppException;
    }
    return AppException(kind: AppExceptionKind.unknown, cause: this, stack: stack);
  }
}
