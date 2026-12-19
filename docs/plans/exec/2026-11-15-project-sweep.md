# 全项目清扫：损坏 / 不一致 / 低效 / 冗余

> 历史快照：本文记录编写当时的决策输入与行号，不是当前实施清单；其中已被后续版本取代的描述（版本号、页面路径、密钥边界等）不再代表现状。当前事实请以 [产品、数据与系统边界](../product_ia_data_plan.md)、[README](../../README.md) 和实际代码为准。

状态：Complete（确信项已修；其余列入「待审查」）

本计划遵循 `.agent/PLANS.md`。用户要求：阅读整个项目，找出所有损坏、不一致、
低效或不再需要的东西；修复确信的部分，其余列出供审查。本轮在 2026-11-11
深度审查（35 项已修）之上，聚焦上轮未深入的区域：工具脚本/CI、i18n/文档、
死代码/依赖/资产、Windows 原生层。

## Purpose / Big Picture

三路并行审计 + 人工核实，共确认约 40 项发现。已修复其中确信且可本地验证的
部分（i18n 硬编码、死代码、监控低效、原生守卫、过时文档/配置、Harness/CI
缺陷、未用依赖），其余涉及产品决策、跨平台验证或大规模清理的列入待审查。

观察方式：`dart format --set-exit-if-changed lib test` 0 差异、`flutter analyze`
零问题、`flutter test` 667 全过、server ruff/pytest/live-smoke 全过、Harness
`docs` 与 `quick` suite 在 Windows PowerShell 5.1 下 PASSED。

## Progress

- [x] 三路审计代理（工具/CI、i18n/文档、死代码/依赖）+ 原生层自审。
- [x] 人工核实关键论断，纠正 3 处代理误报（见下）。
- [x] i18n：分类标签 8 处展示点改走 `tr(labelKey)`（中文 label 仅留作搜索索引）；
      「已关注」、报告指标 delta（新增 3 key）、仓库表分类兜底（新增 1 key）、
      MaterialApp 标题（`onGenerateTitle`）、`app_localizations` 过时头注释。
- [x] 死代码：删 8 个零引用 widget + `TechStack` 枚举 + 整文件 `mini_charts.dart`
      + 6 个零引用 provider；`dart fix --code=unused_import` 清 8 个连带 import。
- [x] 监控低效：告警 `includeArchived:false`（SQL 层过滤）；首页近期告警预览
      `take(5)`（未读计数/全部已读仍作用全量）。
- [x] 原生：`flutter_window.cpp` `WM_FONTCHANGE` 补空指针守卫。
- [x] 配置/文档：`env.example.json` 改为客户端真实 dart-define 键；
      `ai_digest_model_providers.md` 重写为代理架构；RUN 目录树、docs 版本号、
      移动首 Tab 名（首页）、README 依赖表、CHANGELOG 重复 Removed 段；删 `design-qa.md`。
- [x] Harness/CI：新增 `check_diff_whitespace.ps1`（覆盖 base 区间）；PS 5.1
      ASCII-only + stderr 假失败修复 + 超时清理限时；job 超时上调；
      `setup_android_env.ps1` 去硬编码路径；托盘烟测 `Stop-Process` 容错。
- [x] 依赖：移除 `cupertino_icons`；服务端显式声明 `pydantic`。
- [x] 门禁全绿（见 Purpose）。

## Surprises & Discoveries（含代理误报纠正）

- **PS 5.1 编码陷阱（本轮最关键发现）**：`tools/*.ps1` 无 BOM，Windows
  PowerShell 5.1 按系统 ANSI(GBK) 读取。加入中文注释（UTF-8）会损坏解析，
  表现为「变量 `$previousPreference` 未设置」等误导性运行时错误。纯 ASCII
  镜像测试正常、真实脚本失败正是此因。`setup_android_env.ps1` 头部早已注明
  「ASCII only」。修复：所有 PS 脚本注释改英文。
- **代理误报 1（C7）**：`file_size.dart` 被判死代码，实际 `toHumanReadableSize()`
  在 `profile_data_card.dart:57,118` 真实使用。保留。
- **代理误报 2（C14）**：`DemoLanguageFixture` 被判死链，实际 `DemoData.languages`
  在 `local_trending_data_source.dart:23` 真实使用。保留。
- **代理误报 3（C17）**：macOS `GeneratedPluginRegistrant.swift` 被跟踪判为
  「不一致」，实际与 Windows 一致，且符合 Flutter 桌面模板默认（移动平台才
  gitignore）。保留。
- `gatherAll` 全失败包成 network 异常会吞掉限流信号（上轮已在分类点上报）。

## Decision Log

- 确信且可本地验证的项直接修；涉及产品决策（tablet 假数据）、跨平台验证
  （app_links/资产删除需 macOS/iOS/Windows golden）、大规模清理（164 死 key）
  或 CI 策略（双触发）的项列入待审查，不擅自改动。
- 分类标签保留中文 `label` 作搜索索引，展示走 i18n：兼顾中文搜索命中与英文 UI。
- Harness 空白检查 base 不可达（force-push）时降级为工作区检查而非硬失败。

## 深度核实阶段（用户要求逐条确认后修复）

对上轮「待审查」12 项逐条人工核实，确认是问题的已修，误报已纠正：

### 已确认并修复
1. **中窗口伪造指标**（属实，最严重）：medium 分支重写为纯真实数据
   （`HomeAiHotTopicsCard` + 真实 Star 趋势图 + `HomeTopicsPanel`）；删除
   `home_tablet_metrics_row.dart`/`home_today_stack.dart` 与产生 demo 数据的
   死归档 `home_chart_models.dart`（及其 330 行测试）；`ProfileOverviewListCard`
   计数改接 `localContentControllerProvider` 真实状态；连带删除孤儿
   `DemoData.generateStarTrend`。
3. **死资产**（部分属实）：`detail_memory_sync_hero.png` 全仓库零引用，已删
   （省 1.3MB）。`article_*.png` 被 Windows golden 渲染，本地无法重生成 golden，
   保留（见下「仍待审」）。
4. **死 i18n key**（属实）：独立脚本（字面引用 + 精确动态模板双重判定）算出
   177 个死 key，抽查 6 个均 0 引用，zh/en 两侧同步删除（985→808，对称守卫
   测试已过）。动态模板：`home.entry.$section.kpi_suffix`、
   `settings.ai_sources.category.$code`、`monitor.check.failed.${name}`、
   `discover.tab.$x.compact`、`profile.settings.theme_color.preset.$id`、
   `trending.board.$value`。
5. **discoverFreshnessProvider**（属实，零引用）：已删。四个 StateProvider 仍被
   测试引用，保留（避免侵入 notifier）。
6. **死 freshness provider**（属实）：`monitorFreshnessProvider`/
   `projectFreshnessProvider`/`trendingFreshnessProvider` 生产零读取，已删并
   移除测试空 override；`repoDetailDigestProvider` 薄包装已删，3 个测试改测
   live `repoDetailResultProvider`（保留覆盖）。
9. **托盘烟测假通过**（属实）：关闭后追加 `MainWindowHandle -ne 0` 断言，
   窗口未隐藏即失败（契约测试仅要求含 `MainWindowHandle`，仍满足）。
11. **force-push 格式检查红**（属实）：base 不可达时降级为工作区检查，与空白
    检查一致（正常推送 base 可达仍走区间检查）。
12. **CI 双触发**（属实）：`push` 限定 `branches:[main]`，PR 分支不再跑两份。

### 纠正的误报（核实后保留，不改）
2. **app_links「未用」是误报**：`supabase_flutter` 传递依赖它做 OAuth 深链回调
   （`dart pub deps` 证实）。一度移除后核实还原，并在 pubspec 加注「不可移除」。
   这是本轮第 4 处代理误报（前 3 处：file_size.dart、DemoLanguageFixture、
   macOS registrant 跟踪）。
6. **trendingDataSourceStatusProvider**：虽生产未读，但是内聚的被测单元
   （status 标签逻辑 + 3 测试 + 4 i18n key），移除会级联删覆盖；保留作为待接线
   seam，不视为缺陷。

### 仍待审（低收益/高风险，本轮未改）
3. `article_*.png`（~300KB）：被 Windows golden 渲染，删除需 Windows 重生成
   golden（本机 Developer Mode 未开启无法验证）。
7. 监控观测逐仓库串行 DB（2N 次）：可事务化，但触及上轮修过数据丢失的敏感
   路径，本地 SQLite 收益有限，暂留。
8. 资讯详情每次 `readAll()`：可按窗口查询优化，触及推荐逻辑，收益有限，暂留。
10. Markdown 链接正则缺口：当前仓库无触发链接，改正则有误伤 docs 门禁风险，暂留。

## Outcomes & Retrospective

两轮共修复约 50 项确信问题，纠正 4 处审计代理误报。最大教训：代理论断必须
逐条人工核实（app_links 误报若未核实会破坏 OAuth 深链）；Windows PowerShell
5.1 脚本必须 ASCII-only（无 BOM 按 GBK 读取，中文注释会损坏解析）。

## Validation and Acceptance

- `dart format --output=none --set-exit-if-changed lib test`：0 changed。
- `flutter analyze`：No issues found。
- `flutter test`：630 全过（删除死代码测试后；含 tooling 契约测试）。
- server：`uv run ruff check .` / `pytest` / `tools/live_smoke.py` 全过。
- Harness：`-Suite docs` 与 `-Suite quick` 在 PS 5.1 下 PASSED。
- 本机 Windows Release 构建未跑（Developer Mode 未开启）；由 CI ci-windows 覆盖。

## Idempotence and Recovery

纯代码/文档/配置改动，无数据迁移；重复运行门禁无副作用。Harness 改动经
docs/quick suite 实跑验证；PS 脚本保持 ASCII-only 以免 PS 5.1 解析损坏。
