import 'package:flutter_test/flutter_test.dart';
import 'package:github_news/core/domain/data_freshness.dart';
import 'package:github_news/features/tech_hotspot/data/github_tech_hotspot_digest_builder.dart';
import 'package:github_news/features/tech_hotspot/domain/tech_hotspot_models.dart';

/*
*雷达热度趋势来源的回归测试。
*
*此前没有观测历史时会按当前热度合成一条固定的「周一…周日」上升曲线,
*被界面当成真实趋势展示;现在无观测即返回空,由界面显示积累中。
*/
void main() {
  TechTopic topic(int heat) => TechTopic(id: 't', name: 'Agent', category: 'Agent', heat: heat, growth: 0, mentions: 0, relatedRepos: 0, summary: '', valueBasis: MetricBasis.observed);

  test('没有观测历史时不合成示例周曲线', () {
    final results = [
      GithubTechHotspotTopicResult(topic: topic(80), languages: const {}),
      GithubTechHotspotTopicResult(topic: topic(60), languages: const {}, heatTrend: [40]),
    ];

    expect(buildTechHotspotHeatTrend(results), isEmpty);
    expect(buildTechHotspotHeatTrend(const []), isEmpty);
  });

  test('有观测历史时按共同观测点取平均', () {
    final results = [
      GithubTechHotspotTopicResult(topic: topic(80), languages: const {}, heatTrend: [10, 20, 30]),
      GithubTechHotspotTopicResult(topic: topic(60), languages: const {}, heatTrend: [30, 40]),
    ];

    final trend = buildTechHotspotHeatTrend(results);

    // 两条历史长度不同时,按最短长度取各自最后两个观测点再求平均。
    expect(trend.map((point) => point.value).toList(), [25, 35]);
    expect(trend.map((point) => point.label).toList(), ['start', 'today']);
  });
}
