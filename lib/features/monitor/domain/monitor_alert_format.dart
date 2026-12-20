import 'monitor_rule.dart';

/* 告警数值的展示文本:比率为百分比/倍数,其余为带符号的增量(整数不带小数)。 */
String monitorAlertValueLabel(String ruleId, double value) {
  switch (ruleId) {
    case MonitorRuleIds.starDailyRate:
      return '${value.toStringAsFixed(1)}%';
    case MonitorRuleIds.issueHeatRatio:
      return '${value.toStringAsFixed(1)}x';
    default:
      final formatted = value == value.roundToDouble() ? value.toInt().toString() : value.toStringAsFixed(1);
      return '+$formatted';
  }
}
