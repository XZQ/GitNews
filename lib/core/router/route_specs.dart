import 'package:flutter/material.dart';

class TabSpec {
  const TabSpec({required this.labelKey, required this.pathSegment, required this.routeName, required this.icon, required this.selectedIcon});

  // i18n key,渲染时由调用方通过 [AppLocalizations.tr] 解析为本地化文案。
  final String labelKey;

  // 路由路径段(无前导斜杠),用于把 location 解析回 tab index。
  final String pathSegment;

  // 一级入口的路由名;导航统一走 goNamed,不再拼接路径。
  final String routeName;
  final IconData icon;
  final IconData selectedIcon;
}

class MobileTabSpec {
  const MobileTabSpec({required this.labelKey, required this.branchIndex});

  final String labelKey;
  final int branchIndex;
}

// 桌面侧栏 IA:
// 总览 → AI 动态 → GitHub热榜 → AI雷达 → 发现 → 仓库监控 → 深度报告 → 设置
const List<TabSpec> appTabs = <TabSpec>[
  TabSpec(labelKey: 'tab.home', pathSegment: 'home', routeName: 'home', icon: Icons.dashboard_outlined, selectedIcon: Icons.dashboard_rounded),
  TabSpec(labelKey: 'tab.ai_news', pathSegment: 'ai_news', routeName: 'ai_news', icon: Icons.auto_awesome_outlined, selectedIcon: Icons.auto_awesome_rounded),
  TabSpec(labelKey: 'tab.trending', pathSegment: 'trending', routeName: 'trending', icon: Icons.local_fire_department_outlined, selectedIcon: Icons.local_fire_department_rounded),
  TabSpec(labelKey: 'tab.tech_hotspot', pathSegment: 'tech_hotspot', routeName: 'tech_hotspot', icon: Icons.device_hub_outlined, selectedIcon: Icons.device_hub_rounded),
  TabSpec(labelKey: 'discover.title', pathSegment: 'discover', routeName: 'discover', icon: Icons.explore_outlined, selectedIcon: Icons.explore_rounded),
  TabSpec(labelKey: 'tab.monitor', pathSegment: 'monitor', routeName: 'monitor', icon: Icons.notifications_outlined, selectedIcon: Icons.notifications_rounded),
  TabSpec(labelKey: 'tab.project', pathSegment: 'project', routeName: 'project', icon: Icons.insights_outlined, selectedIcon: Icons.insights_rounded),
  TabSpec(labelKey: 'tab.profile', pathSegment: 'profile', routeName: 'profile', icon: Icons.person_outline, selectedIcon: Icons.person_rounded),
];

// 移动端底部 IA(5 项):
// 首页 → AI → 发现 → 监控 → 我的
// tech_hotspot 已由「首页」直接承接;trending / project 保留二级路由。
const List<MobileTabSpec> mobileAppTabs = <MobileTabSpec>[
  MobileTabSpec(labelKey: 'mobile.home', branchIndex: 0),
  MobileTabSpec(labelKey: 'mobile.ai', branchIndex: 1),
  MobileTabSpec(labelKey: 'mobile.discover', branchIndex: 4),
  MobileTabSpec(labelKey: 'mobile.monitor', branchIndex: 5),
  MobileTabSpec(labelKey: 'mobile.settings', branchIndex: 7),
];

int mobileDestinationIndex(int branchIndex) {
  return switch (branchIndex) {
    0 || 3 => 0,
    1 => 1,
    2 || 4 => 2,
    5 => 3,
    6 || 7 => 4,
    _ => 0,
  };
}

extension TabIndexLookup on List<TabSpec> {
  int indexOfLocation(String location) {
    for (var i = 0; i < length; i++) {
      final segment = this[i].pathSegment;
      if (location == '/$segment' || location.startsWith('/$segment/') || location.startsWith('/$segment?')) {
        return i;
      }
    }
    return 0;
  }
}
