import 'dart:async';

import '../../../core/domain/data_freshness.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/github/github_api_support.dart';
import '../../../core/storage/json_snapshot_cache_dao.dart';
import '../../../core/utils/app_logger.dart';

const int techHotspotHistoryMaxPoints = 30;

class TechHotspotHistoryDao {
  TechHotspotHistoryDao(this._cache);

  final JsonSnapshotCacheDao _cache;

  // 同主题的 record 串行执行,避免并发读-改-写互相覆盖观测点。
  final Map<String, Future<void>> _recordLocks = {};

  Future<void> record({required String id, required int heat, required int mentions, required int relatedRepos, required DateTime capturedAt}) {
    final key = _cacheKey(id);
    final previous = _recordLocks[key] ?? Future<void>.value();
    final next = previous.then((_) => _record(key, id: id, heat: heat, mentions: mentions, relatedRepos: relatedRepos, capturedAt: capturedAt));
    // 链上吞错保持后续记录可用;调用方仍从 next 拿到真实错误。
    final settled = next.catchError((Object _) {});
    _recordLocks[key] = settled;
    // 链尾完成且期间没有新记录排入时释放锁条目,避免 Map 长期持有已完成 Future。
    unawaited(
      settled.whenComplete(() {
        if (identical(_recordLocks[key], settled)) {
          _recordLocks.remove(key);
        }
      }),
    );
    return next;
  }

  Future<void> _record(String key, {required String id, required int heat, required int mentions, required int relatedRepos, required DateTime capturedAt}) async {
    final points = await _storedPoints(key);
    final dayKey = GitHubApiSupport.formatDate(capturedAt.toUtc());
    final nextPoint = TechHotspotHistoryPoint(day: dayKey, heat: heat, mentions: mentions, relatedRepos: relatedRepos, capturedAt: capturedAt.toUtc());
    final byDay = {for (final point in points) point.day: point, dayKey: nextPoint};
    final next = byDay.values.toList()..sort((a, b) => a.capturedAt.compareTo(b.capturedAt));
    final bounded = next.length <= techHotspotHistoryMaxPoints ? next : next.sublist(next.length - techHotspotHistoryMaxPoints);
    await _cache.upsert(key: key, payload: {'id': id, 'points': bounded.map((point) => point.toJson()).toList()}, now: capturedAt);
  }

  Future<TechHotspotTrendSnapshot?> trend(String id) async {
    final points = await _storedPoints(_cacheKey(id));
    if (points.length < 2) {
      return null;
    }
    final first = points.first;
    final last = points.last;
    return TechHotspotTrendSnapshot(heatValues: [for (final point in points) point.heat.toDouble()], growth: _growthPercent(first.relatedRepos, last.relatedRepos), basis: MetricBasis.observed);
  }

  /* 读取已存观测点;payload 损坏时按空历史处理并留痕,下一次记录覆盖自愈。 */
  Future<List<TechHotspotHistoryPoint>> _storedPoints(String key) async {
    try {
      final payload = await _cache.read(key);
      return payload == null ? const [] : _pointsFromPayload(payload);
    } on AppException catch (error) {
      if (error.cause is! FormatException && error.cause is! TypeError) {
        rethrow;
      }
      AppLogger.warn('techHotspotHistory.corrupted', meta: {'reason': error.cause.runtimeType.toString()});
      return const [];
    }
  }

  List<TechHotspotHistoryPoint> _pointsFromPayload(Map<String, Object?> payload) {
    final raw = payload['points'];
    if (raw is! List<Object?>) {
      return const [];
    }
    final points = <TechHotspotHistoryPoint>[];
    for (final item in raw) {
      try {
        points.add(TechHotspotHistoryPoint.fromJson(item));
      } on FormatException {
        AppLogger.warn('techHotspotHistory.badPoint', meta: {'op': 'decode'});
      } on TypeError {
        AppLogger.warn('techHotspotHistory.badPoint', meta: {'op': 'decode'});
      }
    }
    points.sort((a, b) => a.capturedAt.compareTo(b.capturedAt));
    return points;
  }

  double _growthPercent(int first, int last) {
    if (first <= 0) {
      return 0;
    }
    return ((last - first) / first * 100).clamp(-99, 999).toDouble();
  }

  String _cacheKey(String id) {
    return 'tech_hotspot_history:v1:${id.toLowerCase()}';
  }
}

class TechHotspotTrendSnapshot {
  const TechHotspotTrendSnapshot({required this.heatValues, required this.growth, required this.basis});

  final List<double> heatValues;
  final double growth;
  final MetricBasis basis;
}

class TechHotspotHistoryPoint {
  const TechHotspotHistoryPoint({required this.day, required this.heat, required this.mentions, required this.relatedRepos, required this.capturedAt});

  final String day;
  final int heat;
  final int mentions;
  final int relatedRepos;
  final DateTime capturedAt;

  Map<String, Object?> toJson() {
    return {'day': day, 'heat': heat, 'mentions': mentions, 'relatedRepos': relatedRepos, 'capturedAt': capturedAt.toIso8601String()};
  }

  static TechHotspotHistoryPoint fromJson(Object? raw) {
    final json = GitHubJson.map(raw);
    return TechHotspotHistoryPoint(
      day: GitHubJson.string(json['day']),
      heat: GitHubJson.intValue(json['heat']),
      mentions: GitHubJson.intValue(json['mentions']),
      relatedRepos: GitHubJson.intValue(json['relatedRepos']),
      capturedAt: DateTime.parse(GitHubJson.string(json['capturedAt'])).toUtc(),
    );
  }
}
