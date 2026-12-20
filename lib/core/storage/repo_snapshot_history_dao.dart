import 'dart:async';

import '../domain/data_freshness.dart';
import '../errors/app_exception.dart';
import '../github/github_api_support.dart';
import '../utils/app_logger.dart';
import 'json_snapshot_cache_dao.dart';

const int repoSnapshotHistoryMaxPoints = 30;

/*
*按仓库记录每日 Star/Fork 观测点,供趋势图与累计净变化使用。
*
*观测历史保存在通用 JSON 快照缓存里且不参与启动清理,所以读取必须容忍
*损坏:单个坏点只跳过自身,payload 整体损坏时按空历史处理并留痕,
*让下一次记录覆盖写回自愈,而不是让该仓库的历史永久不可用。
*/
class RepoSnapshotHistoryDao {
  RepoSnapshotHistoryDao(this._cache);

  final JsonSnapshotCacheDao _cache;

  // 同仓库的 record 串行执行:trending/monitor/repo_detail 可能并发
  // 记录同一仓库,读-改-写不串行会互相覆盖观测点。
  final Map<String, Future<void>> _recordLocks = {};

  /* 记录一次观测;同仓库的并发记录按提交顺序串行。 */
  Future<void> record({required String fullName, required int stars, required int forks, required DateTime capturedAt}) {
    final key = _cacheKey(fullName);
    final previous = _recordLocks[key] ?? Future<void>.value();
    final next = previous.then((_) => _record(key, fullName: fullName, stars: stars, forks: forks, capturedAt: capturedAt));
    // 链上吞错保持后续记录可用;调用方仍从 next 拿到真实错误。
    final settled = next.catchError((Object _) {});
    _recordLocks[key] = settled;
    // 链尾完成且期间没有新记录排入时释放锁条目,避免 Map 随仓库数无限增长。
    unawaited(
      settled.whenComplete(() {
        if (identical(_recordLocks[key], settled)) {
          _recordLocks.remove(key);
        }
      }),
    );
    return next;
  }

  Future<void> _record(String key, {required String fullName, required int stars, required int forks, required DateTime capturedAt}) async {
    final points = await _storedPoints(key);
    final dayKey = GitHubApiSupport.formatDate(capturedAt.toUtc());
    final nextPoint = RepoSnapshotPoint(day: dayKey, stars: stars, forks: forks, capturedAt: capturedAt.toUtc());
    final byDay = {for (final point in points) point.day: point, dayKey: nextPoint};
    final next = byDay.values.toList()..sort((a, b) => a.capturedAt.compareTo(b.capturedAt));
    final bounded = next.length <= repoSnapshotHistoryMaxPoints ? next : next.sublist(next.length - repoSnapshotHistoryMaxPoints);
    await _cache.upsert(key: key, payload: {'fullName': fullName, 'points': bounded.map((point) => point.toJson()).toList()}, now: capturedAt);
  }

  /* 同一仓库在真实观测日上的 Star 序列;不足两个观测点时返回 null。 */
  Future<RepoTrendSnapshot?> starTrend(String fullName) async {
    final points = await _storedPoints(_cacheKey(fullName));
    if (points.length < 2) {
      return null;
    }
    return RepoTrendSnapshot(values: [for (final point in points) point.stars.toDouble()], dates: [for (final point in points) DateTime.parse('${point.day}T00:00:00Z')], basis: MetricBasis.observed);
  }

  /* 读取已存观测点;payload 损坏时按空历史处理并留痕,下一次记录会覆盖自愈。 */
  Future<List<RepoSnapshotPoint>> _storedPoints(String key) async {
    try {
      final payload = await _cache.read(key);
      return payload == null ? const [] : _pointsFromPayload(payload);
    } on AppException catch (error) {
      // 存储读取失败(非内容损坏)继续上抛,避免把一次 I/O 异常当成空历史写回。
      if (error.cause is! FormatException && error.cause is! TypeError) {
        rethrow;
      }
      AppLogger.warn('repoSnapshotHistory.corrupted', meta: {'reason': error.cause.runtimeType.toString()});
      return const [];
    }
  }

  List<RepoSnapshotPoint> _pointsFromPayload(Map<String, Object?> payload) {
    final raw = payload['points'];
    if (raw is! List<Object?>) {
      return const [];
    }
    final points = <RepoSnapshotPoint>[];
    for (final item in raw) {
      try {
        points.add(RepoSnapshotPoint.fromJson(item));
      } on FormatException {
        // 单个坏点只跳过自身,不让整段历史不可用。
        AppLogger.warn('repoSnapshotHistory.badPoint', meta: {'op': 'decode'});
      } on TypeError {
        AppLogger.warn('repoSnapshotHistory.badPoint', meta: {'op': 'decode'});
      }
    }
    points.sort((a, b) => a.capturedAt.compareTo(b.capturedAt));
    return points;
  }

  String _cacheKey(String fullName) {
    return 'repo_snapshot_history:v1:${fullName.toLowerCase()}';
  }
}

/*
*同一仓库的真实观测趋势序列。
*/
class RepoTrendSnapshot {
  const RepoTrendSnapshot({required this.values, required this.dates, required this.basis});

  // 每个观测日的数值。
  final List<double> values;

  // 与 values 对齐的 UTC 观测日。
  final List<DateTime> dates;

  // 口径:这里的趋势只来自真实观测。
  final MetricBasis basis;
}

/*
*单个仓库某一天的观测点。
*/
class RepoSnapshotPoint {
  const RepoSnapshotPoint({required this.day, required this.stars, required this.forks, required this.capturedAt});

  // UTC 观测日(YYYY-MM-DD)。
  final String day;

  // 当日 Star 总量。
  final int stars;

  // 当日 Fork 总量。
  final int forks;

  // 实际采集时刻(UTC)。
  final DateTime capturedAt;

  /* 序列化为缓存 JSON。 */
  Map<String, Object?> toJson() {
    return {'day': day, 'stars': stars, 'forks': forks, 'capturedAt': capturedAt.toIso8601String()};
  }

  /* 从缓存 JSON 还原;字段缺失或格式错误时抛 FormatException/TypeError。 */
  static RepoSnapshotPoint fromJson(Object? raw) {
    final json = GitHubJson.map(raw);
    return RepoSnapshotPoint(
      day: GitHubJson.string(json['day']),
      stars: GitHubJson.intValue(json['stars']),
      forks: GitHubJson.intValue(json['forks']),
      capturedAt: DateTime.parse(GitHubJson.string(json['capturedAt'])).toUtc(),
    );
  }
}
