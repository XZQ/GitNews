import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:github_news/core/errors/app_exception.dart';

/*
*Retry-After 解析的边界测试。
*
*此前只接受整数秒:HTTP 日期形式被丢弃(没有倒计时),负数会原样透传。
*/
void main() {
  final now = DateTime.utc(2026, 12, 20, 12);

  AppException convert(String? retryAfter) {
    final error = DioException(
      requestOptions: RequestOptions(path: '/resource'),
      response: Response<Object?>(
        requestOptions: RequestOptions(path: '/resource'),
        statusCode: 429,
        headers: Headers.fromMap({
          if (retryAfter != null) 'retry-after': [retryAfter],
        }),
      ),
      type: DioExceptionType.badResponse,
    );
    return error.toAppException();
  }

  test('整数秒原样返回,负数与 0 归零,缺失返回 null', () {
    expect(retryAfterSeconds('30', now: now), 30);
    expect(retryAfterSeconds(' 0 ', now: now), 0);
    expect(retryAfterSeconds('-5', now: now), 0);
    expect(retryAfterSeconds('', now: now), isNull);
    expect(retryAfterSeconds(null, now: now), isNull);
  });

  test('HTTP 日期换算为剩余秒数,过去的日期归零', () {
    expect(retryAfterSeconds(HttpDate.format(now.add(const Duration(seconds: 90))), now: now), 90);
    expect(retryAfterSeconds(HttpDate.format(now.subtract(const Duration(minutes: 5))), now: now), 0);
    expect(retryAfterSeconds('not a date', now: now), isNull);
  });

  test('429 响应携带 retry-after 时进入异常 meta', () {
    expect(convert('60').retryAfterSeconds, 60);
    expect(convert(null).retryAfterSeconds, isNull);
  });
}
