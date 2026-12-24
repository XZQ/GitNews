/*
*带符号数值:正数补 `+`,零与负数不补(零不是增长)。
*
*此前各页面分别用 `> 0`、`>= 0` 与 `isUp || isZero`,同一个零值在不同页面
*显示成 `0.0`、`+0.0` 与 `+0.0`。小数位数由调用方按展示口径决定。
*/
String formatSignedDelta(num value, {int decimals = 1}) => '${value > 0 ? '+' : ''}${value.toStringAsFixed(decimals)}';
