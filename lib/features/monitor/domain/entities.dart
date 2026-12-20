/* 
*监控告警严重级别。
*/
enum AlertSeverity { info, success, warning, danger }

/* 
*监控告警实体。
*
*相对时间不在实体内预格式化:展示层按 [observedAt] 即时本地化,
*避免把某一种语言的文案写进数据层或持久化缓存。
*/
class AlertEntity {
  const AlertEntity({required this.repoFullName, required this.metric, required this.value, required this.severity, this.id, this.ruleId, this.observedAt, this.readAt, this.archivedAt});

  final String repoFullName;
  final String metric;
  final String value;
  final AlertSeverity severity;
  final String? id;
  final String? ruleId;
  final DateTime? observedAt;
  final DateTime? readAt;
  final DateTime? archivedAt;

  bool get isRead => readAt != null;
  bool get isArchived => archivedAt != null;
}

/*
*监控统计摘要。
*
*只保留有真实数据来源的计数;此前的四个 *Delta 字段在生产代码里恒为 0,
*界面上的「变化」行从未显示过,已删除。
*/
class MonitorStats {
  const MonitorStats({required this.monitoredCount, required this.unreadAlertCount, required this.triggeredTodayCount, required this.totalAlertCount});

  // 正在监控的仓库数。
  final int monitoredCount;

  // 未读告警数。
  final int unreadAlertCount;

  // 今天触发的告警数。
  final int triggeredTodayCount;

  // 可见告警总数。
  final int totalAlertCount;
}
