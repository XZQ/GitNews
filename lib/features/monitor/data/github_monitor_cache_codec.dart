import '../../../core/domain/repo_check_status.dart';
import '../../../core/github/github_api_support.dart';
import '../../../core/github/github_repo_entity_codec.dart';
import '../domain/entities.dart';
import '../domain/monitor_repository.dart';

/*
*监控摘要快照的序列化。
*
*快照只保存仓库与检查状态;可见告警由应用层从持久化告警事件即时合并,
*旧缓存里的 alerts 数组与 stats 中的 *Delta 键读取时直接忽略。
*/
Map<String, Object?> monitorDigestToJson(MonitorDigest digest) {
  return {
    'repos': digest.monitoredRepos.map(githubRepoEntityToJson).toList(),
    'stats': _statsToJson(digest.stats),
    'checks': {for (final entry in digest.checks.entries) entry.key: _checkToJson(entry.value)},
  };
}

/* 从快照还原摘要;告警列表固定为空,由应用层合并真实告警。 */
MonitorDigest monitorDigestFromJson(Map<String, Object?> json) {
  return MonitorDigest(
    monitoredRepos: GitHubJson.list(json['repos']).map(githubRepoEntityFromJson).toList(),
    alerts: const [],
    stats: _statsFromJson(GitHubJson.map(json['stats'])),
    checks: {for (final entry in (json['checks'] == null ? <String, Object?>{} : GitHubJson.map(json['checks'])).entries) entry.key: _checkFromJson(GitHubJson.map(entry.value))},
  );
}

/* 检查状态独立于指标，兼容没有该字段的旧缓存。 */
Map<String, Object?> _checkToJson(RepoCheckStatus check) => {
  'attemptedAt': check.attemptedAt?.toUtc().toIso8601String(),
  'validatedAt': check.validatedAt?.toUtc().toIso8601String(),
  'failure': check.failure?.name,
};

/* 未知失败码保持失败，缺失时间不生成成功观测。 */
RepoCheckStatus _checkFromJson(Map<String, Object?> json) => RepoCheckStatus(
  attemptedAt: DateTime.tryParse(json['attemptedAt'] as String? ?? ''),
  validatedAt: DateTime.tryParse(json['validatedAt'] as String? ?? ''),
  failure: json['failure'] == null ? null : RepoCheckFailure.values.firstWhere((value) => value.name == json['failure'], orElse: () => RepoCheckFailure.unknown),
);

Map<String, Object?> _statsToJson(MonitorStats stats) {
  return {'monitoredCount': stats.monitoredCount, 'unreadAlertCount': stats.unreadAlertCount, 'triggeredTodayCount': stats.triggeredTodayCount, 'totalAlertCount': stats.totalAlertCount};
}

MonitorStats _statsFromJson(Map<String, Object?> json) {
  return MonitorStats(
    monitoredCount: GitHubJson.intValue(json['monitoredCount']),
    unreadAlertCount: GitHubJson.intValue(json['unreadAlertCount']),
    triggeredTodayCount: GitHubJson.intValue(json['triggeredTodayCount']),
    totalAlertCount: GitHubJson.intValue(json['totalAlertCount']),
  );
}
