import '../data/ai_news_seed_data.dart';
import '../domain/ai_news_item.dart';

/* 内置示例的只读兜底;永远不会把远端缓存标记为新鲜。 */
AiNewsItem? aiNewsExampleItemById(String id) => AiNewsSeedData.items.where((item) => item.id == id).firstOrNull;

/* 判断条目是否为内置示例。 */
bool isAiNewsExample(AiNewsItem item) => aiNewsExampleItemById(item.id) != null;
