/* 
*全局搜索关键词路由配置。
*首页搜索框根据用户输入的关键词智能路由到对应功能模块。
*关键词匹配规则：查询小写化后,英文关键词按整词匹配(4 字母及以上允许前缀),
*中文关键词按包含匹配,避免 rails、container 这类普通词因含有 ai/rag 片段被误路由。
*/
class SearchRouteEntry {
  const SearchRouteEntry({required this.routeName, required this.keywords, required this.searchQueryProviderSetter});

  // 目标路由名(导航统一走 goNamed)。
  final String routeName;

  // 触发关键词列表（小写）。
  final List<String> keywords;

  /* 
  *匹配后执行的 searchQueryProvider setter（由调用方注入）。
  */
  final void Function(String query) searchQueryProviderSetter;
}

/* 
*全局搜索关键词路由表。
*匹配顺序：从上到下，首个命中即返回。
*默认 fallback：`trending`。
*/
class GlobalSearchRouter {
  const GlobalSearchRouter._();

  /* 
  *构建路由表。setter 回调由调用方注入（避免 config 层依赖 feature providers）。
  */
  static List<SearchRouteEntry> build({
    required void Function(String) aiNewsSetter,
    required void Function(String) techHotspotSetter,
    required void Function(String) monitorSetter,
    required void Function(String) projectSetter,
    required void Function(String) trendingSetter,
  }) {
    return [
      SearchRouteEntry(routeName: 'ai_news', keywords: const ['ai', 'openai', 'anthropic', 'gemini', '模型', '资讯', '新闻', '论文'], searchQueryProviderSetter: aiNewsSetter),
      SearchRouteEntry(routeName: 'tech_hotspot', keywords: const ['agent', 'mcp', 'coding', 'rag', '智能体', '雷达', '本地推理'], searchQueryProviderSetter: techHotspotSetter),
      SearchRouteEntry(routeName: 'monitor', keywords: const ['monitor', 'alert', '告警', '监控', '规则'], searchQueryProviderSetter: monitorSetter),
      SearchRouteEntry(routeName: 'project', keywords: const ['report', '报告', '贡献者', 'developer', 'contributor'], searchQueryProviderSetter: projectSetter),
    ];
  }

  // 默认 fallback 路由名。
  static const String fallbackRouteName = 'trending';

  // ASCII 词元(字母或数字连续段),英文关键词按词匹配。
  static final RegExp _wordPattern = RegExp(r'[a-z0-9]+');

  // 允许前缀匹配的最短英文关键词长度;更短的关键词(如 ai、mcp、rag)只做整词匹配。
  static const int _prefixMatchMinLength = 4;

  /* 判断已小写化的查询是否命中任一关键词。 */
  static bool matchesKeywords(String normalizedQuery, List<String> keywords) {
    final words = [for (final match in _wordPattern.allMatches(normalizedQuery)) match.group(0)!];
    for (final keyword in keywords) {
      final isAscii = keyword.codeUnits.every((code) => code <= 0x7F);
      if (!isAscii) {
        if (normalizedQuery.contains(keyword)) {
          return true;
        }
        continue;
      }
      for (final word in words) {
        if (word == keyword || (keyword.length >= _prefixMatchMinLength && word.startsWith(keyword))) {
          return true;
        }
      }
    }
    return false;
  }

  /* 
  *执行搜索路由。
  */
  static void route({required String rawQuery, required List<SearchRouteEntry> entries, required void Function(String) fallbackSetter, required void Function(String routeName) onRouteName}) {
    final query = rawQuery.trim();
    if (query.isEmpty) {
      return;
    }

    final normalized = query.toLowerCase();
    for (final entry in entries) {
      if (matchesKeywords(normalized, entry.keywords)) {
        entry.searchQueryProviderSetter(query);
        onRouteName(entry.routeName);
        return;
      }
    }

    fallbackSetter(query);
    onRouteName(fallbackRouteName);
  }
}
