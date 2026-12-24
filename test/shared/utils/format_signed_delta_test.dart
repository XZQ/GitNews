import 'package:flutter_test/flutter_test.dart';
import 'package:github_news/shared/utils/format_signed_delta.dart';

/*
*带符号数值的统一口径。
*
*此前各页面分别用 `> 0`、`>= 0` 与 `isUp || isZero`,零值在不同页面显示成
*`0.0`、`+0.0` 与 `+0.0`。
*/
void main() {
  test('正数补加号,零与负数不补', () {
    expect(formatSignedDelta(12.34), '+12.3');
    expect(formatSignedDelta(0), '0.0');
    expect(formatSignedDelta(-12.34), '-12.3');
  });

  test('整数口径按 0 位小数输出', () {
    expect(formatSignedDelta(1280, decimals: 0), '+1280');
    expect(formatSignedDelta(0, decimals: 0), '0');
    expect(formatSignedDelta(-1280, decimals: 0), '-1280');
  });
}
