/*
*紧凑数字格式化:1234 → 1.2k,2_360_000 → 2.36M。
*
*全应用统一走这一处并使用小写 k(与 GitHub 站点一致);此前有十份各自
*实现且 K/k 混用,同一数值在不同页面显示不同。负数保留符号。
*/
String formatCompactCount(num value, {int decimals = 1}) {
  final absolute = value.abs();
  final sign = value.isNegative ? '-' : '';
  if (absolute >= 1000000) {
    return '$sign${(absolute / 1000000).toStringAsFixed(decimals)}M';
  }
  if (absolute >= 1000) {
    return '$sign${(absolute / 1000).toStringAsFixed(decimals)}k';
  }
  return '$sign$absolute';
}
