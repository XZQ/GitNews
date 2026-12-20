import 'package:flutter_test/flutter_test.dart';
import 'package:github_news/shared/utils/format_compact_count.dart';

/*
*紧凑数字格式化的统一口径。
*
*此前十处各自实现且 K/k 混用:1500 在首页仓库表显示 1.5K,在仓库卡片显示 1.5k。
*/
void main() {
  test('千位与百万位统一使用小写 k 与大写 M', () {
    expect(formatCompactCount(999), '999');
    expect(formatCompactCount(1000), '1.0k');
    expect(formatCompactCount(1500), '1.5k');
    expect(formatCompactCount(527000), '527.0k');
    expect(formatCompactCount(2360000), '2.4M');
    expect(formatCompactCount(2360000, decimals: 2), '2.36M');
  });

  test('负数保留符号,小数位数可调', () {
    expect(formatCompactCount(-1200), '-1.2k');
    expect(formatCompactCount(-1500000, decimals: 0), '-2M');
    expect(formatCompactCount(0), '0');
  });
}
