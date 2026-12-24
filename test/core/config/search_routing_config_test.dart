import 'package:flutter_test/flutter_test.dart';
import 'package:github_news/core/config/search_routing_config.dart';

/*
*全局搜索路由的关键词匹配。
*
*此前按子串匹配:输入 rails、container、airflow 等普通仓库名时,因为内部含有
*ai/rag 等片段而被路由到 AI 动态或 AI 雷达,无法搜索仓库。
*/
void main() {
  List<SearchRouteEntry> entries() => GlobalSearchRouter.build(aiNewsSetter: (_) {}, techHotspotSetter: (_) {}, monitorSetter: (_) {}, projectSetter: (_) {}, trendingSetter: (_) {});

  String routeFor(String query) {
    var routed = GlobalSearchRouter.fallbackRouteName;
    GlobalSearchRouter.route(rawQuery: query, entries: entries(), fallbackSetter: (_) {}, onRouteName: (routeName) => routed = routeName);
    return routed;
  }

  test('普通仓库名不再因包含 ai/rag 片段被误路由', () {
    for (final query in ['rails', 'container', 'airflow', 'maintainer', 'training', 'storage', 'graphrag']) {
      expect(routeFor(query), GlobalSearchRouter.fallbackRouteName, reason: query);
    }
  });

  test('英文关键词按整词匹配,长关键词允许前缀', () {
    expect(routeFor('OpenAI Codex'), 'ai_news');
    expect(routeFor('ai agent framework'), 'ai_news');
    expect(routeFor('agents'), 'tech_hotspot');
    expect(routeFor('mcp servers'), 'tech_hotspot');
    expect(routeFor('developer tools'), 'project');
  });

  test('中文关键词按包含匹配,空查询不路由', () {
    expect(routeFor('AI 新闻'), 'ai_news');
    expect(routeFor('本地推理'), 'tech_hotspot');
    expect(routeFor('仓库监控'), 'monitor');
    expect(routeFor('   '), GlobalSearchRouter.fallbackRouteName);
  });

  test('路由后把裁剪后的查询交给对应模块的搜索框', () {
    final received = <String>[];
    final routed = GlobalSearchRouter.build(aiNewsSetter: received.add, techHotspotSetter: (_) {}, monitorSetter: (_) {}, projectSetter: (_) {}, trendingSetter: (_) {});
    var route = '';
    GlobalSearchRouter.route(rawQuery: ' OpenAI ', entries: routed, fallbackSetter: (_) => fail('不应走 fallback'), onRouteName: (value) => route = value);

    expect(route, 'ai_news');
    expect(received, ['OpenAI']);
  });
}
