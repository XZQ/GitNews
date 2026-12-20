/* 
*远端缓存 TTL 配置。
*集中管理各模块的缓存时长,避免散落的 `Duration(minutes: 5)`。
*分级原则:
*- 列表/榜单(trending / ai_news / tech_hotspot):用户感知最强,5 分钟
*- 监控仓库(monitor):后台监控可略长,10 分钟
*- 仓库详情(repo_detail):相对稳定,30 分钟
*- 项目报告(project):聚合产物,30 分钟
*/
class CacheTtlConfig {
  const CacheTtlConfig._();

  // 热榜(GitHub Search 聚合)。
  static const Duration trending = Duration(minutes: 5);

  // AI 资讯(分类列表)。
  static const Duration aiNews = Duration(minutes: 5);

  // AI HOT 当前热点。
  static const Duration aiHotTopics = Duration(minutes: 5);

  // AI HOT 官方日报与日期索引。
  static const Duration aiHotDaily = Duration(minutes: 30);

  // RSS/Atom 源条件轮询。
  static const Duration aiNewsRss = Duration(minutes: 30);

  // AI HOT 后台指纹轮询。
  static const Duration aiHotFingerprint = Duration(minutes: 30);

  // AI HOT 版本信息。
  static const Duration aiHotVersion = Duration(hours: 24);

  // Windows 托盘常驻期间的 AI 资讯轮询。
  static const Duration aiNewsBackgroundRefresh = Duration(minutes: 30);

  // 技术热点(AI 雷达多 topic 聚合)。
  static const Duration techHotspot = Duration(minutes: 5);

  // 监控仓库(后台聚合)。
  static const Duration monitor = Duration(minutes: 10);

  // 仓库详情(基本字段 + contributors + 相关仓库)。
  static const Duration repoDetail = Duration(minutes: 30);

  // 深度报告(基于 trending + contributors 的二次聚合)。
  static const Duration project = Duration(minutes: 30);

  // 发现页(流行仓库 / AI Agent Skills 搜索,用户感知较实时)。
  static const Duration discover = Duration(hours: 6);

  // 发现页 Agent Skills 榜(GitHub Search 结果,榜单变化慢)。
  static const Duration skills = Duration(hours: 24);

  // 资讯与缓存元数据的保留窗口(后台去重裁剪与启动清理共用)。
  static const Duration newsRetention = Duration(days: 2);

  // 已读提醒的保留窗口;过期后在后台刷新时清理,未读提醒不自动清理。
  static const Duration readReminderRetention = Duration(days: 30);
}
