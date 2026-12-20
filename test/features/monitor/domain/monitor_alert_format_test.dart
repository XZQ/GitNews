import 'package:flutter_test/flutter_test.dart';
import 'package:github_news/features/monitor/domain/monitor_alert_format.dart';
import 'package:github_news/features/monitor/domain/monitor_rule.dart';

/*
*告警数值展示文本的格式约定。
*
*此前数据层 assembler 与应用层 providers 各有一份格式化逻辑,非整数增量的
*输出不一致(四舍五入 vs 保留 1 位小数);现在两处共用同一个函数。
*/
void main() {
  test('monitorAlertValueLabel 按规则输出百分比、倍数与带符号增量', () {
    expect(monitorAlertValueLabel(MonitorRuleIds.starDailyRate, 12.34), '12.3%');
    expect(monitorAlertValueLabel(MonitorRuleIds.issueHeatRatio, 1.5), '1.5x');
    expect(monitorAlertValueLabel(MonitorRuleIds.starDailyDelta, 52), '+52');
    expect(monitorAlertValueLabel(MonitorRuleIds.forkDailyDelta, 12.5), '+12.5');
    expect(monitorAlertValueLabel('unknown_rule', 3), '+3');
  });
}
