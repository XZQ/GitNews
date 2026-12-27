import '../domain/ai_news_feedback.dart';
import '../domain/ai_news_item.dart';

/* 先聚类再应用兴趣排序,避免聚类打乱兴趣排名。 */
List<AiNewsEventCluster> clusterAndRankAiNewsEvents(List<AiNewsItem> items, AiNewsInterestProfile profile) {
  final clusters = clusterAiNewsEvents(items);
  final byId = {for (final cluster in clusters) cluster.primary.id: cluster};
  final ranked = rankAiNewsByInterest(clusters.map((cluster) => cluster.primary).toList(), profile);
  return [for (final item in ranked) byId[item.id]!];
}

class AiNewsEventCluster {
  const AiNewsEventCluster({required this.primary, required this.items});

  final AiNewsItem primary;
  final List<AiNewsItem> items;

  List<String> get sources => items.map((item) => item.source).toSet().toList();
}

/*
*按标题词元相似度和时间窗合并多源报道。算法完全本地、确定性运行；
*单条事件也以 cluster 返回，便于 UI 统一渲染。
*/
List<AiNewsEventCluster> clusterAiNewsEvents(List<AiNewsItem> items, {Duration timeWindow = const Duration(hours: 48), double similarityThreshold = 0.52}) {
  final clusters = <List<AiNewsItem>>[];
  // 每个簇的比较基准(首条)只分词一次;逐对比较时不再重复分词。
  final benchmarkTokens = <Set<String>>[];
  for (final item in items) {
    final tokens = _titleTokens(item.title.isEmpty ? item.titleEn : item.title);
    List<AiNewsItem>? match;
    for (var index = 0; index < clusters.length; index++) {
      final distance = item.publishedAt.difference(clusters[index].first.publishedAt).abs();
      if (distance > timeWindow) {
        continue;
      }
      if (_jaccard(tokens, benchmarkTokens[index]) >= similarityThreshold) {
        match = clusters[index];
        break;
      }
    }
    if (match == null) {
      match = <AiNewsItem>[];
      clusters.add(match);
      benchmarkTokens.add(tokens);
    }
    match.add(item);
  }

  final result = [for (final cluster in clusters) AiNewsEventCluster(primary: _primary(cluster), items: List.unmodifiable(cluster))];
  result.sort((left, right) => right.primary.publishedAt.compareTo(left.primary.publishedAt));
  return result;
}

AiNewsItem _primary(List<AiNewsItem> items) {
  final sorted = [...items]
    ..sort((left, right) {
      final score = right.score.compareTo(left.score);
      return score != 0 ? score : right.publishedAt.compareTo(left.publishedAt);
    });
  return sorted.first;
}

final RegExp _kNoise = RegExp(r'[^a-z0-9\u4e00-\u9fff]+');
final RegExp _kToken = RegExp(r'[a-z0-9]+|[\u4e00-\u9fff]+');
final RegExp _kHan = RegExp(r'^[\u4e00-\u9fff]+$');

Set<String> _titleTokens(String title) {
  final normalized = title.toLowerCase().replaceAll(_kNoise, ' ');
  final result = <String>{};
  for (final match in _kToken.allMatches(normalized)) {
    final token = match.group(0)!;
    if (_stopWords.contains(token)) {
      continue;
    }
    if (_kHan.hasMatch(token) && token.length > 2) {
      for (var index = 0; index < token.length - 1; index++) {
        result.add(token.substring(index, index + 2));
      }
    } else if (token.length > 1) {
      result.add(token);
    }
  }
  return result;
}

double _jaccard(Set<String> left, Set<String> right) {
  if (left.isEmpty || right.isEmpty) {
    return 0;
  }
  final intersection = left.intersection(right).length;
  final union = left.union(right).length;
  return intersection / union;
}

const _stopWords = {'the', 'a', 'an', 'and', 'for', 'with', 'to', 'of', 'in', 'ai'};
