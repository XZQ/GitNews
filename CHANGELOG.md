# Changelog

本项目遵循 [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) 和[语义化版本](https://semver.org/spec/v2.0.0.html)。

## [Unreleased]

### Added

- 全项目复查第四轮(2026-12-24):新增 `formatSignedDelta` 作为带符号数值的统一口径(此前 15 处分别用 `> 0`/`>= 0`/`isUp || isZero`,同一个零值在不同页面显示成 `0.0`、`+0.0` 与 `+0.0`);Windows 新增 `registerOAuthCallbackProtocol`,发起第三方登录前按 `AUTH_REDIRECT_URL` 的 scheme 幂等写入 `HKCU\Software\Classes\<scheme>`(app_links 只读命令行、不代为注册协议,未打包分发也没有安装器);配置导出/导入补上成员 ID(`self_hosted_server_member`),并与工作区标识共用同一条校验规则。
- 全项目复查第三轮(2026-12-20):新增 `AppInfoConfig` 作为版本号与 User-Agent 的单一来源,由 `test/core/config/app_info_config_test.dart` 对照 `pubspec.yaml` 机械校验;监控告警数值格式统一为 `monitorAlertValueLabel`;日报页手动刷新新增强制回源计数(`aiHotDailyRefreshTickProvider`);服务端校验错误响应在输入含 NaN/Infinity 时改为可渲染的 422。
- 全项目复查第三轮·整改(2026-12-20):新增 `formatCompactCount` 作为紧凑数字的统一口径(此前十处实现 K/k 混用)、共享的资讯过滤 SQL 构造器 `AiNewsFilterQuery`、`AiNewsCacheDao.pruneStale` 与 `AiNewsReminderDao.deleteReadBefore`(`readReminderRetention`)、`GitHubResourceCache` 的显式离线回退 `fallbackToCache`(开发者资料详情启用,限流不掩盖)、`JsonSnapshotCacheDao.touch`(304 只推进验证时间)、`writePreference`(偏好写入失败留痕)与 `AppLocalizations.trFor`(无 BuildContext 的取词);服务端新增 `DELETE /v1/push/subscriptions/{id}`、投递连接固定到刚校验过的地址、GH Archive 上游 404/502 映射与归一化小时表达式索引、feeds 的 `<content>`/`content:encoded` 兜底与 32 KiB 摘要上限。
- 全项目清扫(2026-11-15,详见 `docs/plans/exec/2026-11-15-project-sweep.md`):Harness 空白检查新增 `tools/check_diff_whitespace.ps1`,覆盖工作区 + 暂存 + CI base 区间(原先 `git diff --check` 在干净 checkout 上是空操作,漏报提交引入的空白错误)。
- 深度审查整改(2026-11-11,详见 `docs/plans/exec/2026-11-11-deep-review-remediation.md`):报告页头新增二级页菜单(探索/活动速览/发现推荐/Star 增长趋势),热榜页头新增语言趋势入口,五个已实现但不可达的页面恢复导航。
- 「链接打开方式」偏好真正生效:资讯原文与仓库活动按偏好走应用内 WebView 或系统浏览器(新增共享 `openContentLink`);认证流仍固定系统浏览器。
- 首页预览卡与移动总览雷达话题趋势补齐错误态与重试(共享 `PreviewErrorRow`),失败不再显示与空数据不可区分的空白或永久骨架。
- 服务端 webhook 投递携带 `X-GitHub-News-Event-Id` 幂等键;outbox 新增 `failed` 死信状态可查询;新增 `GITHUB_NEWS_WEBHOOK_ALLOW_PRIVATE` 与 `GITHUB_NEWS_CORS_ORIGINS` 配置。
- GitHub OAuth 设备登录入口在注入 `GITHUB_OAUTH_CLIENT_ID` 的构建中接入应用账号登录页;未配置构建仍只提供 Personal Access Token 路径。
- 新增 `lib/app/` 组合根:首页迁入 `lib/app/home/`,根 widget 迁入 `lib/app/app.dart`;结构测试从「跨 feature 展示层引用基线 9」升级为「feature 之间互相 import 必须为 0」,并新增「组合根不得触达 feature `data/` 层」与「首页必须留在 `lib/app/home/`」断言。
- `lib/app/` 组合根补齐 `router/`(路由表与分支)与 `di/`(override 清单);`lib/core/` 不再 import 任何 feature,需要的 feature 能力改为 core 声明占位 provider、由 `lib/app/di/app_overrides.dart` 注入(`repositoryFeedProvider`、`configInvalidationHooksProvider`)。结构测试新增「core 不得反向依赖 feature」与「组合根持有路由与装配」两条断言。
- `DataFreshness` 新增 `partial`;发现页白名单条目部分拉取失败时降级标注「部分实时」(zh/en),不再把不完整结果标成实时。
- 多来源新鲜度的合并口径收敛到 `core/domain/data_freshness.dart` 的 `combineFreshness`,由 `FreshnessRole` 的穷举 switch 驱动;新增 `DataFreshness` 成员时编译器会强制补齐角色,不再静默降级成最差档。
- 组合根装配清单新增守卫测试(`test/app/di/app_overrides_test.dart`):断言每个占位 provider 都被 override、override 指向正确实现、配置失效钩子真的会失效 feature 侧的偏好项。
- `flutter.changed-format-check` 新增静态契约测试:固定 PowerShell splat 目标的 `[string[]]` 数组类型与 root 路径规范化;单改动文件场景由 CI 自身的真实 diff 直接验证。
- 设置页主题色预设名称接入 i18n(zh/en 各 10 个 key),英文环境不再显示中文预设名;新增开发者选项页、趋势总览页、看板选择器与监控规则示例文案的完整英译。

### Changed

- 全项目复查第七轮·整改(2026-12-31):资讯详情中文正文段的语种标记由硬编码「中」改为与英文段对称的 `ZH`,英文界面不再残留中文字符(同步 3 处测试断言);`server/README.md` 的调度段补上网关 outbox 行 30 天清理,消除与代码及同文件 outbox 段的矛盾;README 的依赖解析命令补 `--enforce-lockfile`,与 CI/RUN/CONTRIBUTING 一致;CONTRIBUTING 搭建步骤的 macOS 编号由重复的「3」改为「4」。

- 全项目复查第六轮·整改(2026-12-29):清除 GitHub Token 时同步调用 `clearCachedUser()`(此前只写不读,清凭据后侧栏与「我的」页仍显示「已连接」);中文 i18n 表 `discover.profile.followers`/`discover.profile.repos` 由英文短语改为中文文案;AI 雷达种子热度曲线 label 由中文星期改为稳定语义标记,新增 zh/en 各 7 个星期键并由展示层兼容旧缓存中文标签;补 2 条回归测试并强化 1 处中文文案断言。
- 全项目复查第五轮(2026-12-27):补齐英文界面多处硬编码中文回退(`GitHubTokenState.maskedToken` 改用中性掩码、AI 雷达主题/摘要与热度图横轴接入 i18n、雷达信号板改按稳定 ID 筛选、账号默认昵称由 UI 层按 locale 兜底、桌面托盘/窗口名按系统语言切换并限定 Windows 托盘图标路径);Android 包名与 `applicationId` 由 `com.github_news.app` 统一为 `com.githubnews.app`;`openContentLink` 改走命名路由 `webview`;`RUN.md` 移除不可编译的 Web 调试命令并注明边界;`cache_meta.ext2` DDL 类型由 `INTEGER` 对齐为 `TEXT`;`MonitorObservationDao` 补齐按仓库串行锁与单坏点自愈;`DeviceFlowStatus.polling` 真正接入轮询状态;服务端 `outbox()` 不再重复返回 `payload_json`,AI 额度清理同步并入定时调度。
- 全项目复查第四轮(2026-12-24):导航统一走命名路由——34 个路由名此前有 19 个从未被使用,`SecondaryPageScaffold.fallbackPath`、全局搜索路由表、发现页详情跳转、桌面走查快捷键与各处 `context.go('/…')` 全部改为路由名,不再拼接路径字符串;iOS/macOS 的 bundle id 由模板默认值 `com.example.githubNews` 改为 `com.githubnews.app`(macOS 版权行同步);`win32` 由传递依赖转为直接依赖。
- 全项目复查第三轮(2026-12-20):监控告警相对时间改由展示层按观测时间即时本地化,`AlertEntity` 不再携带预格式化文案,缓存不再持久化 `time`;英文相对时间补单数文案(不再出现「1 minutes ago」);语言趋势页环形图中心改为真实的领先语言与占比;AI 雷达热度趋势在没有观测历史时显示「积累中」,不再合成示例周曲线;GitHub 单资源缓存的强制刷新不再预删缓存,200 响应一律覆盖校验器;全局搜索改为英文整词(4 字母以上允许前缀)+ 中文包含匹配。
- 全项目复查第三轮·整改(2026-12-20):监控告警只由应用层合并一次(数据层不再二次读取持久告警),`MonitorStats` 去掉恒为 0 的四个 delta 字段;后台资讯提醒的检查点改以主源验证为准,不再被单个失败的 RSS 源否决;系统通知文案与已读/稍后读失败提示接入 i18n;标题去重只在发布时间相差 48 小时内生效;资讯 DTO 逐条宽松解码,未知分类回退并留痕;陈旧缓存页不再算翻页成功;数据库 schema 升到 v8(补 `published_at` 与 `cached_at` 索引);设备流登录加入代际令牌并在离开登录页时取消;工作区/成员标识限定为可打印 ASCII;AI 资讯导航统一走命名路由。
- 全项目复查第二轮(2026-12-19):`SyncService.push` 改为每批一次分块 SELECT + 一次 `sync_clock` 更新(替代逐记录 SELECT/UPDATE);webhook 投递结果在一个事务内持久化,同一端点每批只做一次 DNS 复查;新增 push 订阅与出队索引;WAL 只在初始化设置、sync 迁移先做廉价检查再进入写事务;四个 RSS 源并行抓取;AI 额度 14 天清理移到启动时;代理配置校验在构造时完成一次。
- 全项目复查第二轮(2026-12-19)工程边界:Ruff 启用 PL/BLE(现有 4 处 `# noqa` 真正生效,移除 2 处本就允许的冗余标注,3 个魔法数字命名化);并发协调、httpx mock 与网关订阅等重复测试脚手架收敛到 `conftest.py`;补 `POST /v1/ingest/run` 与 `GET /v1/gharchive/trends` 200 路径测试;新增 `server/.dockerignore`,Dockerfile 基础镜像按 digest 固定;`check_repository_portability.ps1` 检测同步盘 `*_冲突文件_*` 副本(ASCII 码点正则)并把全部发现合并为一条错误,`.gitignore` 忽略该模式,新增对应 Dart 契约测试。
- 全项目复查(2026-12-19):`server/compose.yaml` 透传 `GITHUB_NEWS_SCHEDULER_ENABLED`/`GITHUB_NEWS_INGEST_INTERVAL`/`GITHUB_NEWS_PUSH_INTERVAL`/`GITHUB_NEWS_REQUEST_TIMEOUT`/`GITHUB_NEWS_WEBHOOK_ALLOW_PRIVATE`/`GITHUB_NEWS_CORS_ORIGINS`(原先写死或缺失,README 声称可通过 Compose `.env` 设置的项实际无法生效);`Settings.master_key` 加 `repr=False`,`repr(Settings)` 不再泄露密钥;`server/README.md` 新增环境变量配置表,本地/Compose 启动示例改为生成真实随机密钥(照抄占位值会被启动校验拒绝)。
- 全项目复查(2026-12-19)文档对齐代码:README/产品方案的首页移动端区块数由"8+1=9"改为"7+1=8"(五条雷达主题卡已删);README/RUN/CONTRIBUTING 的"等价底层命令"改为真实门禁命令并注明完整清单以 `tools/harness.json` 为准;CONTRIBUTING 更新 SDK 最低版本、`lib/app/` 目录树、`dart format lib test` 与 `uv sync --locked --all-groups`,并移除已不存在的客户端"LLM Key"描述;RUN/产品方案的托盘刷新时机改为"进程常驻(含托盘隐藏)";docs 索引补 `ui_design/` 与 `ai_digest_model_providers.md`。
- 全项目清扫(2026-11-15):AI 资讯分类标签、「已关注」、深度报告指标 delta、桌面仓库表分类兜底、MaterialApp 窗口标题等硬编码文案接入 i18n(分类展示统一走 `tr(labelKey)`,中文 label 仅留作搜索索引);监控告警改在 SQL 层过滤归档行,首页近期告警预览 capped 为 5 条(未读计数与全部已读仍作用全量)。
- Harness 兼容 Windows PowerShell 5.1:脚本保持 ASCII-only(无 BOM 时按系统 ANSI 读取,中文注释会损坏解析),git/taskkill 的 stderr 不再把全绿运行翻成假失败,超时清理改限时等待;CI job 超时上调(flutter-windows 45→60、server-linux 20→30 分钟);`setup_android_env.ps1` 去除硬编码机器路径,改从参数/环境变量/默认位置推导。
- 移除未使用的 `cupertino_icons` 依赖;服务端 `pyproject.toml` 显式声明直接依赖 `pydantic`(原先靠 fastapi 传递引入)。
- 深度审查整改(2026-11-11):发现页白名单结果按 kind 落盘共享 TTL,新鲜缓存命中零远端请求(原先每次串行 10 个条件请求),部分失败回退过期白名单并整体标陈旧;热榜同键并发请求合并,刷新链路加 `force` 参数。
- 快照缓存 payload 与 meta(+ETag/校验器)同事务写入,`CacheMetaDao` 改单条 UPSERT;启动清理联动删除孤儿 payload,豁免观测历史用户数据键,保留仅存 ETag/失败标记的占位行;仓库/主题观测历史按 key 串行化。
- 服务端 master key 要求 ≥16 字符并拒绝 `.env.example` 占位值;sync payload 64KiB / push payload 1MiB 上限;gharchive 小时重 ingest 原子化并设下载/解压硬上限(超限 413);`/health` 不再泄露数据库路径。
- AI 雷达 heat 是加权公式,口径由实测改标估算(含旧缓存兜底);search 限定符逐 OR 分支绑定(发现页 skills 与雷达各 topic),不再只约束最后一个分支。
- 自托管服务请求路径与请求头集中到 `ApiEndpointsConfig` / `SelfHostedApiSupport`;可清理缓存表清单改名为 `_kClearableCacheTables` 并写清用户数据的甄别标准。
- 桌面托盘与窗口控制、认证初始化、后台资讯刷新、发现白名单、未匹配路由等关键失败路径统一走 `AppLogger` 留痕;修复三处编码损坏的中文注释。
- 固定 Harness CI 使用 Flutter 3.44.9 / Dart 3.12.2，Flutter 与服务端依赖解析严格使用现有锁文件。
- 主题基线收敛为冷静工具风(Slate 低饱和色阶、发丝边框、扁平化共享组件与导航)。
- 按 300 行约束拆分超大文件(star_trend_chart / ai_news_providers / home_mobile_trending_overview / ai_news_feed_parser / ai_news_detail_components),并升级依赖基线。
- GitHub Token 卡的「检查配额」异步状态由页面 `setState` 迁到 `githubRateLimitCheckProvider`;保存或清除 token 后主动作废旧配额结果。
- 趋势总览页按数据归属迁到 project 特性(`StarGrowthPage`,路由 `/project/growth`),i18n 键由 `trending.overview.*` 改为 `project.star_growth.*`;`repo_detail/domain/entities.dart` 这一只转发 core 的 barrel 删除,改为直接依赖 `core/domain/contributor_entity.dart`。
- 路由装配(`app_router` / `app_route_branches`)迁到 `lib/app/router/`,`core/router/` 只保留 `route_specs` 与错误视图;投影仓库装配(`project_composition`)按归属迁回 `features/project/application/`,project 不再认识 trending。
- 搜索防抖、启动并行加载与聚类缓存。
- 共享模型凭据迁入鉴权限额代理,源码不再接触明文凭据。
- 首页栏目入口、AI 资讯详情、引导页与活动流的强调色统一跟随主题主色(`colors.primary`),清除硬编码品牌青残留;侧边栏头像由渐变改纯色,与扁平化基线一致。
- 服务端连接默认值(baseUrl / workspaceId / memberId)与资讯保留窗口(2 天)提取为单一常量,消除重复字面量。

### Removed

- 全项目复查第五轮(2026-12-27):删除 `lib/` 内零引用的 `LocalMonitorRepository`、`MetricCard`(主屏完整 chrome 黄金图改用生产组件 `BorderedRow` 并刷新基线)、`trendingDataSourceStatusProvider`/`TrendingDataSourceStatus` 及 4 个零引用 `trending.source.*` i18n 键,以及已被 `Validators` 取代的旧版单 ETag DAO API(`readEtag`/`writeEtag`/`readWithEtag`/`upsertWithEtag`/`EtaggedEntry`)。
- 全项目复查第四轮(2026-12-24):删除运行时无人引用的 `windows/runner/resources/app_icon.png` 及其图标脚本输出;删除 `.gitignore` 中已被 `/.workbuddy/` 覆盖的 `.workbuddy/memory/`。
- 全项目复查第三轮(2026-12-20):删除零引用的 Agent Skills 排行占位端点(自注 404)、`LocalContentState.monitoredSkills` 残留状态与三个无调用方法(「我的」监控计数随之只统计真实监控仓库)、`DiscoverSeed.seedProfiles` 及约 200 行无人使用的种子数据、两组重复的估算指标函数、`LocalDatabase.enforceCap`、`filterAiNewsItems`、`AppLogger.error`、`Breakpoints.isMedium`、`AuthCapabilities.hasAnyMethod`/`TrendingQuery.hasBoardFilter`、7 个零引用主题 token 与 7 个零引用 i18n 键。
- 全项目复查第三轮·整改(2026-12-20):删除镜像类型 `TrendingDataSnapshot`、`AiNewsDigest.count`、`AiHotFingerprint.all` 与 `AiHotVersion` 从未展示的四个字段、`AiNewsCategory.label`、`AiNewsLibraryFilter.copyWith`、`AiNewsDetailSectionTitle.trailing`、仅测试使用的 `AiNewsApiClient.create`/`AiNewsCacheDao.clear`/`RepoSnapshotHistoryDao.forkTrend`/`AppTheme.defaultSeed`/`RateLimitGateStatus.remainingSeconds`/`ProjectReportCopy.zhCN,enUS`、仓库接口从未被传参的 `since`/`query`/`selectedOnly`、新建库里从未读写的 `ext*` 列,以及仅测试引用的 `common.search` 键。
- 全项目复查第二轮(2026-12-19):仅测试/工具使用的 `FeedIngestor.persist` 与从未读取的 `app.state.scheduler`;零引用的一次性格式迁移脚本 `tools/format/*.py` 与被 `tools/icons/generate_branch_pulse_icon.py` 取代的 `tools/generate_app_icon.py`;已完全合并进 main 的 BaiduSync 冲突分支 `main_冲突文件_XZQ_20261124101106`(本地)。
- 全项目复查(2026-12-19):零引用的 `LocalTrendingRepository`;详情页重构后无任何显示方的三张 `assets/ai_news/article_*.png`(约 305 KB,随每个安装包分发)及其 pubspec 资产声明;`ai_news_page_scroll_test` 中针对这三张图的无效 `precacheImage`。
- 深度核实(2026-11-15):删除中窗口总览的伪造指标 widget(`home_tablet_metrics_row.dart`/`home_today_stack.dart`)与产生 demo 数据的死归档 `home_chart_models.dart`(及其测试)、孤儿 `DemoData.generateStarTrend`;删除 177 个零引用 i18n key(zh/en 同步,985→808,独立脚本+抽查核实);删除死 provider `discoverFreshnessProvider`/`monitorFreshnessProvider`/`projectFreshnessProvider`/`trendingFreshnessProvider`/`repoDetailDigestProvider`(后者测试改测 live provider);删除孤儿资产 `detail_memory_sync_hero.png`(1.3MB)。
- 全项目清扫(2026-11-15)死代码清理:零引用 widget `AppLogo`/`MiniBars`/`Sparkline`(整文件 `mini_charts.dart`)/`ProfileCollectListCard`/`ProfileMonitorListCard`/`ProfileSettingsListCard`/`AiNewsDetailLanguageCard`/`DragRegionSpacer`/`HomeLegendDot`/`RepoPill`、死枚举 `TechStack`,以及 6 个零引用 provider(`localMonitorRepositoryProvider`/`localRepoDetailRepositoryProvider`/`localTechHotspotRepositoryProvider`/`localTrendingRepositoryProvider`/`techHotspotFreshnessProvider`/`filteredFeaturedProfilesProvider`);删除自声明可删的跳转桩 `design-qa.md`。
- 删除零生产者的 `discoverRefreshTickProvider` 死触发器(刷新按钮直接调 `refresh()`);删除设计稿已移除、仅被测试保活的 `HomeMobileRadarTopicList` 及其私有 helper 与对应测试片段。
- 删除未使用的演示告警数据(`DemoData.alerts`、`DemoAlertFixture` 与 `alertSeverity*` 常量)及其 mapper,`core/demo_data_mappers.dart` 因此不再依赖 monitor 的 domain。
- 删除全仓库零引用的死代码:`ai_news_grouping.dart`、`core/di/feature_providers.dart`(同时消除 7 条 `core → features` 依赖)、`core/platform/platform_extensions.dart`、`app/home/widgets/home_alerts_panel.dart`、`devintel_demo.dart`。

### Fixed

- 全项目复查第五轮(2026-12-27):修复 AI 资讯事件聚类匹配旧簇后错加到 `clusters.last` 的逻辑错误;启动清理补豁免 `tech_hotspot_history:`,避免 2 天未刷新清除 AI 雷达 30 天观测历史;发现页/仓库详情/AI 雷达缓存读取与解码补全损坏自愈;监控首次加载触发新告警后同步刷新告警列表、回退路径改不区分大小写、裁剪改为单条 SQL 防变量上限;发现页 Notifier 与热榜 `_inFlight` 补齐刷新竞态保护;GitHub Device Flow 取消与 `launchUrl` 竞态防孤儿定时器并改用 `dioProvider`;AI 增强客户端按服务端上限安全截断字段;后台资讯刷新由聚合结果直传 `primaryValidated` 避免主源失败后重复回源;WebView 外跳限定安全协议白名单;异步控制器销毁后不再写状态;Windows 烟测脚本清理临时探针文件并释放句柄;服务端 feed 摘要改为按 32 KiB UTF-8 字节截断(避免多字节文章撑爆 1 MiB 推送上限)、GH Archive 分块流式限长防无换行压缩炸弹并把损坏压缩/JSON 映射为 502。
- 全项目复查第四轮(2026-12-24):`8da2e80` 引入的 4 个文件相对导入多一层 `../`(指向不存在的仓库根 `core/`),main 分支此前无法编译;OAuth 回调 scheme `github-news://` 在任何平台都未注册,Google/GitHub 登录的授权结果回不到应用(已补 Android intent-filter 与 iOS/macOS `CFBundleURLTypes`,Windows runner 接入 `SendAppLinkToInstance()` 避免重复实例);重试退避注释与代码不符(实际 500ms/1000ms);RUN.md 的走查快捷键写成 F1–F8(实际 F5 为无操作键);`artifacts/design-qa-ai-detail/source-mobile-390.png` 被跟踪却与 `.gitignore` 的 `/artifacts/` 冲突(移入 `docs/audits/` 并更新引用);`_isFresh` 静默吞缓存异常未留说明;`docs/plans/ai_news_roadmap.md` 补历史快照标注。
- 全项目复查第三轮·整改(2026-12-20)CI:`subosito/flutter-action` 的固定版本由 v2.23.0 升到 v2.24.0——`windows-latest` 切换到 Windows Server 2025 镜像后不再自带 `unzip`,旧版在「Install Flutter」步骤以 exit 127 失败(2026-12-19 起的运行均因此没跑到 Flutter 与 Windows 构建门禁);新版本在缺少 `unzip` 时回退到系统 `tar.exe`。
旧版本应用打开更高版本数据库时不再被 sqflite 默认降级删库(改为抛错进入恢复页,文件原样保留);仓库观测历史快照损坏时跳过坏点并由新观测覆盖自愈,不再让该仓库每次刷新都判成「返回数据无效」;设备登录轮询间隔限定在 1–300 秒,重新开始登录时停掉上一轮定时器;全局搜索不再把 rails、container 等普通词误路由到 AI 动态;实心按钮前景色取 `onPrimary`(琥珀、橙红等预设对比度达标);`Retry-After` 支持 HTTP 日期并拒绝负数;启动清理的 `IN` 列表分批,避免超过 SQLite 变量上限;回收旧通知失败不再拦下后续通知;AI HOT 原文链接的收尾标点正则修正(此前中文句号残留在链接里);日报页刷新按钮此前命中 30 分钟缓存、看起来无效;「关于」卡片版本写死 1.5.0/5、GitHub User-Agent 停在 `GitHubNews/0.1`、`DiscoverQueries.slice` 对非正数页码抛 RangeError、发布版崩溃兜底文案只有中文、32 行 `///` 文档注释、`onboarding_dialog.dart` 的包内自引用以及若干与代码不符的注释均已修正;STYLE.md 注释块说明去掉与空白门禁冲突的「`/*` 后跟空格」。
- 全项目复查第三轮(2026-12-20)服务端:payload 与整数输入补 NaN/Infinity 及 SQLite 64 位上限校验(此前可写入不可渲染的行,或让后续每次读取 500);Dockerfile 的 `uv run` 加 `--no-sync`(容器启动不再重装开发依赖或依赖网络);pytest 对 `example.com` 的 webhook 校验改为离线解析;README 更正 AI 额度计数器的清理时机。
- 全项目复查第三轮·整改(2026-12-20):README 承诺的资讯 2 天保留窗口此前只作用于元数据,条目表只增不减(现已按保留期清理,离线期间保留过期缓存);GitHub 仓库链接抽取误把 `gist.github.com` 子域与仿冒域名当作仓库;发布时间在未来的条目会永久置顶并反复触发提醒;WebView 在桌面沿用手机 UA,`target=_blank` 与非 http(s) 链接静默无响应;导出目录沿用旧品牌名 `GitHubIntelligence`;合并去重会把隔期复用同一标题的周报/版本公告并成一条;旧版迁移的 Token 带首尾空白入库;离开登录页后设备流仍在后台轮询到过期;令牌刷新事件把进行中的登录界面重置回初始状态;已读/稍后读写入失败无任何提示;服务端:webhook 投递在两次 DNS 解析之间存在重绑定窗口、孤立代理项写入导致 500、feeds 的 `<atom:link rel="self">` 覆盖原文链接、`<content>`/`content:encoded` 被忽略、每次抓取都重写未变化的文章、`ingest_runs` 无限增长、订阅更新重置 `created_at`、GH Archive 解析阻塞事件循环且上游故障一律 500、422 响应体回显违规输入时自身无法渲染。
- 全项目复查第二轮(2026-12-19)服务端:`GET /v1/news?source=` 同时接受 `/v1/news/sources` 广告的 id(行内只存显示名,原先按 id 过滤返回空);webhook 订阅的畸形 URL(如 `http://[::1`)与 `getaddrinfo` 的非 `gaierror` 异常统一返回 400 而非 500;订阅响应不再回显调用方提供的 secret;无网关确认的 fcm/apns/wns outbox 行 30 天后清理,不再无限增长。
- 全项目复查第二轮(2026-12-19)文档:为 13 份已完成的 exec 计划、审计、UI 规格与账号规划补"历史快照"标注(`docs/README.md` 此前声称存在);README 缓存表补 2 天资讯保留窗口;RUN 记录仅本地验收用的 `UI_AUDIT_SHORTCUTS`;AI HOT User-Agent 版本号 1.5→1.6。
- 全项目复查(2026-12-19):修正 `home_mobile_body.dart`/`home_mobile_radar_overview.dart` 中与实际构建顺序不符的注释(首页区块数、Agent 榜位置、雷达摘要块数)。
- 深度核实(2026-11-15):中窗口(600–1024px)总览不再渲染写死的伪造指标,改为纯真实数据(当前热点 + 真实 Star 趋势图 + 主题/贡献者);`ProfileOverviewListCard` 计数改接本机真实内容状态(收藏/关注/监控/启用规则),不再用示例数字。托盘烟测关闭后追加窗口隐藏断言(`MainWindowHandle`),窗口未真正隐藏即失败;force-push 后格式检查 base 不可达时降级为工作区检查(不再误红);CI `push` 限定 `branches:[main]`,PR 分支不再重复跑两份完整 CI。核实纠正:`app_links` 实为 supabase_flutter 的 OAuth 深链传递依赖,不可移除(已在 pubspec 加注)。
- 全项目清扫(2026-11-15):Windows 原生 `WM_FONTCHANGE` 处理补空指针守卫(销毁阶段控制器置空后收到字体变更广播不再崩溃);`env.example.json` 由已废弃的服务端模型密钥改为客户端实际读取的 dart-define 键;`docs/ai_digest_model_providers.md` 重写为当前发布方代理架构(模型密钥仅服务端持有);修正 RUN 目录树(补 `lib/app/` 与 `webview/`、删已迁出的 `features/home/`)、docs 索引版本号(1.5.0+5→1.6.0+6)、移动首 Tab 名称(总览→首页)、README 技术栈表删除不存在的 `cached_network_image`、合并 CHANGELOG 重复的 Removed 段。
- 深度审查整改(2026-11-11)服务端:webhook 订阅与投递双重 SSRF 校验(拒绝内网/回环/link-local/云元数据,含 IPv4-mapped IPv6,DNS rebinding 投递时复查);outbox 12 次重试后置死信、delivered 7 天/failed 30 天清理、ack 仅接受 pending;调度循环异常兜底不再一次 DB 异常永久停摆;`run_feeds` busy 判定原子化;非 ASCII bearer token 不再触发 500。
- 深度审查整改(2026-11-11)客户端:发现页 profile 缓存解码读回 `enriched/enrichFailed`,修复分页计数失效、补全队列跳过与 0 粉丝当真实值展示;force 刷新不再预删缓存,失败保留过期缓存回退;资讯 DTO 逐条跳过坏 id 条目不毁整页主源;雷达 403 配额耗尽正确触发全局限流闸门;热榜坏缓存行删除自愈、远端失败无缓存回退种子;监控空仓库 `pushed_at=null` 不再误判解析失败;project 最弱环新鲜度补 `partial` 档消除 null 断言地雷;仓库详情种子兜底构造同名 unavailable 占位,不借用无关仓库数据;自托管 pullConfig 跳过坏 version 行不泄漏裸 TypeError。
- 多源聚合的资讯列表不再把「部分实时」静默当成实时或最差的种子:聚合仓库原先用手写白名单挑档位,新增的 `partial` 落不到任何分支,`[partial]` 单独出现会被判成 `seed`、`[live, partial]` 会宣称 `live`;现改为 core 层穷举式合并,任一来源缺条目即整体降级为 `partial`。
- 快照文本损坏时不再把 hydrate 后的占位数据整体写回;观测历史读取失败(非数据损坏)时保留原 payload,避免用空历史覆盖持久化数据。
- 热榜在 GitHub 限流且无缓存时回退种子数据并标注示例口径,不再继续消耗受限配额或伪装成实时数据。
- 服务端 feed 缺少或无法解析发布时间时不再用当前时间顶替,避免旧文章排到最前并被 `since` 增量反复返回。
- 配置导出失败改用自己的 zh/en 提示文案,不再误报「导入失败」。
- 修复 Harness 在「仅 1 个改动 Dart 文件」时把文件路径逐字符传给 `dart format` 的问题:单元素数组经 `if` 表达式赋值会退化成标量字符串,splat 后按字符展开,导致 `No file or directory found at "t"` 并误扫系统卷目录。
- 自托管 API Key 绑定服务器地址，配置导入与凭据迁移/保存串行；GitHub Token 清除旧明文，避免重启恢复与初始化覆盖新设置。
- 托盘初始化失败恢复普通窗口关闭，避免窗口隐藏后无法重新打开。
- AI HOT 条件请求保留重验证状态；普通资讯翻页失败保留游标并提供重试，缓存写失败不推进页码。
- 深度报告聚合失败保留完整快照，活动数据降级参与整份报告的可信度。
- 自托管批注隔离工作区；同步版本更新原子化并提供 revision 游标、精确配置过滤与删除记录处理。
- GH Archive 校验有效小时，修复跨小时排序与旧表示重复计数；采集条目和所有通知 outbox 同事务提交。
- 外链启动、缓存清理和监控历史解析捕获实际异步异常，避免 Future 越过原有错误边界。
- 发布模式启动验证并校验 SQLite 绑定。
- 热榜按真实日期计算 Star 净变化并统一图表口径;修复热榜加载态在窄窗口溢出。
- 中文词内检索并支持完整结果分页。
- 主动刷新穿透资讯与 RSS 缓存;保留真实验证时间并显示资讯降级状态。
- 打通示例资讯详情并保持分类与来源一致;兴趣偏好作用于聚类后的最终列表。
- 统一稍后读筛选并即时更新阅读状态。
- 后台更新确认与失败重试;保留后台资讯的真实验证时间。
- 监控:保留强制刷新失败时的持久快照、保留部分失败仓库及真实观测状态、展示真实检查状态并完善刷新重试。
- 总览指标校正并适配窄窗口大字号;开放聚类报道访问并改善列表可读性。
- 完善正文阅读及资讯到仓库监控流程;修复搜索与详情页回归。
- Harness:扫描免疫不可读产物并钉住 pytest 临时根。

## [1.6.0+6] - 2026-08-10

### Added

- 新增 BestBlogs.dev 内置资讯源(AI 分类精选 RSS,官方公开端点,2026-07-16 核验);可在设置页停用。
- 完整接入 AI HOT 7 个匿名 REST 端点与精选 RSS：AI 页新增官方日报、历史日报和当前热点，REST/RSS 使用 ID/permalink 去重，并解析作者、分类、原文与可再分发正文。

### Changed

- CI 的 Windows 门禁从增量格式检查升级为完整 `lib/test` 格式、可移植性、
  analyzer、全量测试和 Release 构建；Dart 3.12 格式基线已完成迁移。
- AI 视觉测试改用仓库内带许可证与哈希记录的 Noto Sans SC 测试子集，并统一
  加载 Flutter Material Icons，不再依赖 Windows 字体或本机 Flutter SDK 路径。
- sqlite3 恢复默认原生资产打包，Windows 测试和干净构建不再依赖系统
  `sqlite3.dll`；仓库检查同时阻止 Xcode 工程对象重复定义回归。
- 刷新真实 Windows Release 界面证据，移除重复、过时及误入的桌面截图。
- 应用账号删除手机号与短信验证码登录，只保留邮箱 OTP、Google OAuth 和 GitHub OAuth；移除三个独立登录方式构建开关，正式账号服务配置完成后三种入口固定展示。
- 当前热点移动到总览顶部，移动端首个底栏入口由“今日”改为“首页”；AI 页移除“我的 AI 日报”主流程入口，热点详情复用精简标题栏。
- TTL 内有效缓存不再显示口径徽章，过期缓存、在线数据、种子与估算口径仍按信任风险显式标记。
- AI HOT 请求保存 ETag/Last-Modified 并支持 `304` 复用；桌面轮询由每 15 分钟全量读取改为每 30 分钟先比较精选流指纹。
- 资讯列表重设计为「标题优先」的安静排版(参照 Apple News / Google News / 少数派范式):标题不再被分类彩标和徽章挤压;来源/分类/相对时间收进底部一行小字,分类改为颜色点;精选与热度合并为行尾小元素;移除左侧时间线槽(占约 15% 行宽且与相对时间重复),改为留白 + 细分隔线;相对时间与「精选」文案接入 i18n,消除组件内硬编码中文。
- 按 AGENTS.md 的 300 行约束拆分 5 个超标文件:`star_trend_chart.dart` 抽出
  `mini_charts.dart`(MiniBars/Sparkline),`ai_news_providers.dart` 抽出
  `ai_news_items_notifier.dart`,`home_mobile_trending_overview.dart` 拆为热门仓库卡与
  Star 增长卡,`ai_news_feed_parser.dart` 抽出 `feed_date_parser.dart`;原文件保留
  `export` 转发,现有调用方无需改动。
- `discover_repo_row.dart` 改为复用 `discover_profile_metrics.dart` 的
  `DiscoverProfileMetricPill`/`DiscoverProfileIconMetric`/`shortNumber`,移除本地重复实现。
- 文档治理:`docs/plans/` 下 4 份计划补状态头(已完成快照 / 活跃维护),一次性设计走查
  记录归档为 `docs/audits/ai_news_detail_design_qa.md`。

## [1.5.0+5] - 2026-07-16

### Added

- CI 新增 `server-quality` 任务：uv 环境下运行 ruff 检查/格式校验、pytest 与真实进程冒烟,自托管服务与客户端同门禁。
- 独立 `settings` feature 与 AI 资讯源管理：支持 RSS/Atom 源增删、启停、健康状态和非敏感配置导入导出。
- AI 资讯阶段二：逐条 LLM 摘要/翻译/重要性与实体缓存、时间窗事件聚类、SQLite FTS5 全文检索、按源/时间/已读筛选，以及“更多此类/不感兴趣”本地排序反馈。
- Windows 托盘常驻、周期刷新、应用内提醒中心和本机系统通知；新增可验证关闭窗口后进程驻留的托盘烟测。
- 可选 `server/` 自托管服务：FastAPI + SQLite 定时 RSS/Atom 采集、版本化跨设备配置同步、成员与共享批注、可靠 push outbox、签名 webhook、GH Archive 小时聚合、Docker 部署文件和真实进程烟测。
- 客户端自托管服务设置页：API Key 安全存储、连通性检查、成员注册和非敏感配置手动推送/拉取。

### Changed

- 本地数据库升级至 schema v6，新增 FTS5 索引、增强缓存、兴趣反馈和提醒表，并覆盖迁移回填与触发器同步。
- 品牌与信息架构：中文产品名统一为“AI资讯”，落地 Branch Pulse 全平台图标；紧凑窗口与移动端导航调整为今日、AI、发现、监控、我的 5 个目的地。
- 移动端滚动性能:热榜/项目/监控/告警中心的 `ListView(children:) + shrinkWrap` 反模式全部改为 `CustomScrollView` + Sliver 懒构建,长列表不再一次性构建全部条目;滚动内容中的 fl_chart 图表统一包 `RepaintBoundary` 隔离重绘。
- 移动端视觉密度:`RepoTile` 新增 `dense` 紧凑变体(小头像/单行描述/收紧内边距),移动列表去掉外层 AppCard 嵌套,直接以卡片条目呈现。
- 移动端顶部沉浸式:启动开启 edge-to-edge,状态栏/导航栏透明并关闭系统对比度遮罩;`AppBarTheme.systemOverlayStyle` 按主题亮暗钉死状态栏样式,防止 AppBar 默认样式覆盖全局设置(MIUI 等 ROM 上的灰色顶条随之消失)。
- 移动端第二轮打磨(对照真机截图):总览页补 AppBar、无告警时告警卡收成单行入口;趋势图轴标签防重叠(纵轴等距 5 刻度、横轴整数间隔并丢弃边界重复标签、量程比例留白);发现页去掉双头部(徽章/刷新并入 AppBar、紧凑搜索框内联)、分段选择器改单行横向滚动;零增量仓库不再显示「+0 ↗」噪声;AI 日报未配置态收成单行引导,安全说明挪进配置对话框。

### Fixed

- 监控页移动分支此前把自滚动的 `MonitorMonitoredRepos`(内含 CustomScrollView)嵌入 `ListView` children,存在高度无界的布局风险;改为 Sliver 化的紧凑监控行。
- 托盘后台提醒的已见集合改为与历史合并而非整表覆盖:此前单源临时失败会把旧条目挤出 head 页,源恢复后被误判为新条目而重复提醒。
- 自托管配置推送冲突不再被吞成笼统「操作失败」:新增 `settings.server.conflict` 提示引导先拉取;健康检查与冲突异常统一收敛到 `AppException` 边界。
- `.gitignore` 排除 `server/.venv`、`server/data/` 与 `__pycache__`,防止本地虚拟环境和运行时数据库被意外提交。

### Security

- 服务端 master key 改为 fail-fast:未设置或保留默认值 `change-me` 时拒绝启动(compose 已有 `:?` 强制,本修复覆盖裸 uvicorn 路径);`app.main:app` 入口改为 PEP 562 惰性构造,import 不再隐式读取环境。
- 推送订阅 upsert 限定在调用方工作区:客户端自报的订阅 id 与他人碰撞时返回 409,不再可能改写其他工作区的 endpoint/secret;新增跨工作区抢占回归测试与 master key 校验测试。

## [1.4.0+4] - 2026-07-15

### Added

- AI 动态多源聚合:主源之外并行接入 OpenAI News、Hugging Face Blog、Google AI Blog、arXiv cs.AI 四个 RSS/Atom 源,规范化 URL/标题去重合并;单源失败隔离,主源失效时模块仍有实时数据。
- 资讯库:关键词搜索改查 SQLite 全部本地沉淀条目;新增已读与稍后读状态(schema v5 `ai_news_state`,实体快照模式,清缓存不丢用户状态),列表页可只看稍后读。
- 资讯 ↔ GitHub 打通:详情页从标题/摘要/链接抽取相关仓库,一键跳转仓库详情(`/ai_news/repo/:fullName`)。
- 今日 AI 日报:用户自带 OpenAI 兼容 API Key(secure storage),基于本地资讯库当天条目生成中文日报,按天缓存不重复计费;未配置不发请求,失败明确报错。
- SQLite 迁移链 v1→v5 往返测试覆盖全链路与部分链路,锁死 onUpgrade 数据守卫。
- 主屏视觉 Golden 在原页头基线之外,新增「完整 chrome」基线(PageHeader + MetricCard 行 + AppCard + Skeleton),锁定桌面端 B/C 区域真实组合。
- `feature_providers` DI 桶补齐 `themeModeControllerProvider`/`themePresetControllerProvider`/`sidebarWidthProvider` 的 re-export,消除历史 TODO。

### Changed

- 统一仓库列表设计语言:`RepoTile` 升级为全局一致的卡片式条目(细边框 + md 圆角 + 排名角标 + 尾部插槽),深度报告「本周热门/最近活跃」、仓库监控、热榜、收藏、监控主题等页统一改为间距卡片列表,替换原分隔线扁平行。
- 数据口径诚实化:列表右侧趋势曲线只在存在真实观测历史时绘制;无历史时展示 Star 增量与趋势箭头,不再用合成曲线兜底(消除千篇一律的假曲线)。视觉基线需在 Windows 上 `flutter test --update-goldens` 重新生成 `repo_tile.png`。
- 发现页继续按 AGENTS.md 300 行约束拆分:`discover_repository` 的 profile 抽取到 `discover_profile_composition`;3 个 Notifier 抽到 `discover_notifiers`;`discover_page` 的三个 section 抽到 `discover_sections`;`discover_profile_row` 的 _Pill/_IconMetric 抽到 `discover_profile_metrics`。4 个原超长文件全部回到 300 行以内。
- 移动端趋势、热门仓库二级页、语言趋势、项目仓库列表、监控最近告警等 6 个用户可见文件全部接入 i18n,新增 30+ 文案 key,消除裸中文字面量。

### Fixed

- 将像素 Golden 基线固定在 Windows 执行，并在 Windows CI 中显式运行全部视觉回归，避免 Ubuntu 字体与渲染差异造成伪失败。
- 告警列表从 `for` 循环改为 `ListView.separated` + `RepaintBoundary`,大列表滚动重绘开销下降。
- `HeaderSearchField` 用 `ListenableBuilder` 替换受保护的 `setState`,彻底消除输入时的双重 rebuild。
- 发现页 3 个 `loadMore` 补齐 `catch → AsyncError`,网络异常不再被 `try/finally` 吞掉,UI 能正确展示错误并阻止重试风暴。

## [1.3.0+3] - 2026-07-11

### Added

- 收藏、监控仓库和关注开发者保存真实实体快照，重启后不再依赖演示目录恢复展示。
- 仓库详情与深度报告接入 GitHub Events API 真实活动，并提供按仓库集合和凭据隔离的聚合缓存降级。
- 启动初始化失败恢复页，支持安全重试和打开数据目录，不自动删除用户数据。
- Linux 格式化/分析/覆盖率测试与 Windows Release/可见主窗口烟测双平台 CI。

### Changed

- 监控 Star/Fork 阈值统一按本地自然日归一化，跨多日观测不再把累计变化误报为单日变化。
- OAuth Client ID 改为构建时配置；未配置版本只展示 Personal Access Token 入口并保持零 OAuth 网络请求。
- 配置导出收敛为非敏感白名单；导入执行信封、键和值域完整预检，写入失败自动回滚并刷新运行中状态。
- 深度报告 Markdown 文案跟随当前语言，中英文键保持对称；活动相对时间、主要操作语义和三档窗口布局完成回归。

### Fixed

- 修复空监控集合被默认仓库重新填充、贡献者缓存跨仓库或凭据串用、窄窗口仓库元数据溢出等可信度问题。
- 移除仓库与报告活动中的静态样例流，远端和缓存均不可用时诚实显示空态。

## [1.2.0+2] - 2026-07-10

### Added

- 桌面端新增“发现”主入口，形成 8 个主入口；紧凑窗口和移动端收敛为今日、AI、项目、设置 4 Tab。
- 仓库每日 Star/Fork 真实观测、增长/停更/活跃下降/贡献者集中度规则计算和 SQLite 告警事件存储。
- 告警已读、归档、恢复以及唯一真实可用的应用内告警开关。
- GitHub Repository、Contributors 和 User 请求的单资源 ETag 条件缓存。
- 统一的数据新鲜度与指标口径标识：在线、有效缓存、过期缓存、种子，以及真实观测、估算、种子。
- `RepositoryFeed` 核心领域边界，供报告功能消费仓库摘要，避免功能模块反向依赖数据实现。

### Changed

- 所有远端仓库统一为“有效缓存 → 远端 → 过期缓存 → 种子/错误”的降级策略，并按模块使用集中 TTL。
- 报告、发现、登录流程、偏好设置和监控聚合拆分为更小的职责文件；业务 Dart 文件控制在 300 行左右，i18n 与机械种子数据除外。
- 发现页官方账号和人物入口统一进入应用壳内的代表仓库详情。
- GitHub Token 改用 `flutter_secure_storage`，旧版 SharedPreferences 明文值会自动迁移并清除。
- 删除无服务端或商业系统支撑的 PRO 升级入口、每日报告和外部推送承诺。

### Fixed

- 修复通知控制器只有一个开关、桌面卡片仍按四项读取导致的越界崩溃。
- 修复 AI 动态缺少下一页游标时持续显示底部加载的问题。
- 补齐深色模式状态色、键盘焦点与关键入口语义标签。

## [0.1.0+1] - 2026-06-27

### Added

- 初始 Flutter 桌面工作台、Feature-first 目录、响应式布局、主题、基础缓存和四态页面。
- 当时提供总览、AI 动态、GitHub 热榜、技术热点、仓库监控、深度报告、设置 7 个入口。
