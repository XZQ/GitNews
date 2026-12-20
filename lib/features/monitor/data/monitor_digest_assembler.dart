import '../../../core/domain/data_freshness.dart';
import '../../../core/domain/repo_check_status.dart';
import '../../../core/domain/repo_entity.dart';
import '../domain/entities.dart';
import '../domain/monitor_observation.dart';
import '../domain/monitor_repository.dart';
import '../domain/monitor_rule.dart';
import '../domain/monitor_rule_evaluator.dart';
import 'github_monitor_remote_repo_item.dart';
import 'monitor_alert_event_dao.dart';
import 'monitor_observation_dao.dart';

/*
*监控摘要装配器。
*
*仓库层数据的摘要只包含仓库与检查状态,告警列表固定为空:可见告警统一由
*应用层 [applyMonitorAlertEvents] 从持久化告警事件合并(读取/归档状态也在
*那里生效),避免两处各合并一次且口径漂移。
*/
class MonitorDigestAssembler {
  const MonitorDigestAssembler({required MonitorObservationDao observationDao, required MonitorAlertEventDao alertDao, required MonitorRuleEvaluator evaluator, required Set<String> enabledRuleIds})
    : _observationDao = observationDao,
      _alertDao = alertDao,
      _evaluator = evaluator,
      _enabledRuleIds = enabledRuleIds;

  final MonitorObservationDao _observationDao;
  final MonitorAlertEventDao _alertDao;
  final MonitorRuleEvaluator _evaluator;
  final Set<String> _enabledRuleIds;

  /* 基于完整仓库集合构建摘要;告警由应用层从持久存储合并。 */
  MonitorDigest fromRepos(List<RepoEntity> repos, {Map<String, RepoCheckStatus> checks = const {}}) {
    return MonitorDigest(
      monitoredRepos: repos,
      checks: checks,
      alerts: const [],
      stats: MonitorStats(monitoredCount: repos.length, unreadAlertCount: 0, triggeredTodayCount: 0, totalAlertCount: 0),
    );
  }

  /* 记录本次观测并持久化命中的规则告警,与调用方的写事务语义保持一致。 */
  Future<void> recordObservationsAndAlerts(List<GithubMonitorRemoteRepoItem> responses, DateTime now) async {
    final events = <MonitorAlertEvent>[];
    for (final item in responses) {
      final current = MonitorObservation(repoFullName: item.repo.fullName, stars: item.repo.starCount, forks: item.repo.forkCount, openIssues: item.openIssues, observedAt: now);
      final previous = await _observationDao.latestBefore(repoFullName: current.repoFullName, observedAt: current.observedAt);
      events.addAll(_evaluator.evaluate(previous: previous, current: current, enabledRuleIds: _enabledRuleIds));
      await _observationDao.record(current);
    }
    await _alertDao.upsertAll(events);
  }
}

/* 无远端快照时保留用户选择的仓库；数值明确标为尚未观测。 */
RepoEntity pendingMonitorRepo(String fullName) => RepoEntity(
  fullName: fullName,
  description: '',
  language: 'Unknown',
  starCount: 0,
  starDelta: 0,
  forkCount: 0,
  accentArgb: 0xff8b949e,
  valueBasis: MetricBasis.unavailable,
  trendBasis: MetricBasis.unavailable,
);
