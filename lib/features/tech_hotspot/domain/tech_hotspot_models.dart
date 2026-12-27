// AI 雷达领域模型(纯 Dart)。
library;

import '../../../core/domain/data_freshness.dart';

/*
*编程语言排行条目。
*/
class LanguageStat {
  const LanguageStat({required this.name, required this.percent, required this.delta, required this.color, required this.repoCount, this.basis = MetricBasis.seed});

  final String name;
  final double percent;
  final double delta;
  final int color;
  final int repoCount;
  final MetricBasis basis;
}

/* 
*AI 雷达主题(雷达型卡片)。
*/
class TechTopic {
  const TechTopic({
    required this.id,
    required this.name,
    required this.category,
    required this.heat,
    required this.growth,
    required this.mentions,
    required this.relatedRepos,
    required this.summary,
    this.valueBasis = MetricBasis.seed,
    this.growthBasis = MetricBasis.seed,
  });

  final String id;
  final String name;
  final String category;

  // 热度分(0-100)。
  final int heat;

  // 周环比(%)。
  final double growth;

  // 相关讨论条数。
  final int mentions;

  // 相关仓库数。
  final int relatedRepos;
  final String summary;
  final MetricBasis valueBasis;
  final MetricBasis growthBasis;

  // 展示名称的 i18n key;自定义/未知 id 在 UI 层回退到 [name]。
  String get nameKey => 'tech_hotspot.topic.$id.name';

  // 展示摘要的 i18n key;自定义/未知 id 在 UI 层回退到 [summary]。
  String get summaryKey => 'tech_hotspot.topic.$id.summary';
}

/* 
*AI 雷达时间序列(用于趋势小图)。
*/
class TechHeatPoint {
  const TechHeatPoint({required this.label, required this.value});

  final String label;
  final double value;
}

/* 
*AI 雷达页需要的一组本地情报数据。
*/
class TechHotspotDigest {
  const TechHotspotDigest({required this.languages, required this.topics, required this.heatTrend, required this.hotTags});

  final List<LanguageStat> languages;
  final List<TechTopic> topics;
  final List<TechHeatPoint> heatTrend;
  final List<String> hotTags;
}
