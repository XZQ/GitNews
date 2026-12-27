# AI资讯启动与发布指南

当前开发基线为 `1.6.0+6` 加 `Unreleased` 改动。Windows 桌面端是发布验证目标；紧凑窗口和移动端使用首页、AI、发现、监控、我的 5 Tab 导航。提交或发布前必须通过格式化、静态分析和全量测试；桌面影响改动还必须通过 Windows Release 构建和真实启动烟测。

## 1. 环境检查

可重复验证使用 Flutter `3.44.9` / Dart `3.12.2`；Windows CI 固定同一 SDK，并用锁文件解析依赖。SDK 升级应单独更新并验收格式、测试与视觉基线。

```bash
flutter doctor -v
flutter pub get --enforce-lockfile
```

若仓库缺少 Windows 平台目录，再执行：

```bash
flutter create --platforms=windows .
```

不要把仓库放在会同步 `.git/` 的同步盘目录内：同步冲突会生成 `*_冲突文件_*` 副本并复活已删除的旧文件，直接打红本地门禁；`repo.portability-check` 会在 `quick` 套件中明确报出这类文件。

## 2. Windows 启动

```bash
flutter run -d windows
```

应用可匿名访问 GitHub API；稳定使用建议在“设置 → 开发者选项”配置 Personal Access Token。Token 只存入系统安全存储，不写入仓库、日志或 SharedPreferences。

应用账号固定提供邮箱验证码、Google 和 GitHub 三种登录方式，不提供手机登录。正式安装包必须由发布方预置认证服务连接信息，用户不参与配置；下面的参数只用于仓库开发和发布流水线。`SUPABASE_PUBLISHABLE_KEY` 是可随客户端分发的公开 key，不要使用 service role key：

```bash
flutter run -d windows --dart-define=SUPABASE_URL=https://your-project.supabase.co --dart-define=SUPABASE_PUBLISHABLE_KEY=your_publishable_key --dart-define=AUTH_REDIRECT_URL=github-news://auth-callback/
```

发布前必须在 Supabase 配置邮箱 OTP 投递，并为 Google、GitHub 完成 OAuth App、provider 和 `AUTH_REDIRECT_URL` 对应的平台回调注册。三种方式随正式账号服务一起启用，不再使用单独的 `AUTH_*_ENABLED` 构建开关。认证 refresh token 与 PKCE verifier 使用系统安全存储，不写入 SharedPreferences，也不与 GitHub API Token 混用。

回调 scheme 的平台注册方式：Android 的 intent-filter 与 iOS/macOS 的 `CFBundleURLTypes` 在仓库内声明默认的 `github-news`；Windows 未打包分发没有安装器，应用在发起第三方登录时按 `AUTH_REDIRECT_URL` 的 scheme 幂等写入 `HKCU\Software\Classes\<scheme>`，并由 runner 把链接转发给已运行实例后退出（不会另起窗口或托盘）。若改用其它 scheme，必须同步修改 Android/iOS/macOS 的平台声明，Windows 侧无需改动。

GitHub OAuth 设备登录默认关闭。只有在拥有 OAuth App Client ID 时才在构建命令加入：

```bash
flutter build windows --release --dart-define=GITHUB_OAUTH_CLIENT_ID=your_client_id
```

没有该构建配置时，界面会明确引导到 Personal Access Token，不会尝试无效 OAuth 请求。

`UI_AUDIT_SHORTCUTS` 只用于本地桌面走查：加 `--dart-define=UI_AUDIT_SHORTCUTS=true` 后可用小键盘 1–8 切换主入口、F1–F4 与 F6–F8 直达二级页（F5 被占用为无操作键）；发布构建不要启用。

AI 页默认展示无需 Key 的 AI HOT 官方日报；总览当前热点与本地阅读也无需登录。“我的 AI 日报”和最终用户模型配置入口均已移除。新的资讯摘要/翻译通过发布方代理生成：客户端构建只配置公开的 `AI_ENRICHMENT_PROXY_URL` 服务 origin（HTTPS，或本机调试地址），并使用下方的 Supabase 应用账号配置。登录用户的短期会话只发送到该代理，不发送共享模型密钥；未配置代理、未登录或生成失败时隐藏新的 AI 内容，已有缓存仍可离线阅读。

发布方按 [服务端指南](server/README.md#ai-enrichment-proxy) 配置模型 Key、账号校验和额度。`AI_ENRICHMENT_AGNES_API_KEY` 只属于服务端环境变量，不再放入 Flutter 的 `env.json` 或 `--dart-define`。升级会清理旧版客户端安全存储中的模型 Key；已随旧安装包分发的共享 Key 应由发布方在服务商侧撤销并轮换。此仓库的本地门禁不验证外部代理已部署或真实模型调用已成功。

## 3. 质量检查

日常开发优先使用统一 Harness；它会保留结构化摘要与逐步日志：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/harness.ps1 -Doctor -Suite quick
powershell -NoProfile -ExecutionPolicy Bypass -File tools/harness.ps1 -Suite quick
powershell -NoProfile -ExecutionPolicy Bypass -File tools/harness.ps1 -Suite flutter
```

需要直接定位单项问题时，主要底层命令仍可单独运行（完整门禁还包含空白、链接、可移植性与改动文件格式检查，以 Harness 清单为准）：

```bash
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
```

## 4. Windows Release 构建

有真实桌面会话时，标准发布验证使用：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/harness.ps1 -Suite desktop
```

无交互 CI 当前使用 `-Suite ci-windows`，执行完整 `lib/test` 格式检查、
可移植性检查、analyzer、全量测试和 Release 构建；它与 `-Suite windows-build`
使用同一完整质量边界。两者都不把无桌面会话表述成窗口或托盘已经验证。
对应底层命令为：

```bash
flutter build windows --release
powershell -NoProfile -ExecutionPolicy Bypass -File tools/windows_release_smoke.ps1 -ReleaseDir build/windows/x64/runner/Release -TimeoutSeconds 15
powershell -NoProfile -ExecutionPolicy Bypass -File tools/windows_tray_smoke.ps1 -ReleaseDir build/windows/x64/runner/Release -StartupTimeoutSeconds 15
```

发布时如需混淆并保留符号文件：

```bash
flutter build windows --release --obfuscate --split-debug-info=build/symbols
```

- 产物目录：`build/windows/x64/runner/Release/`。分发时必须连同 DLL 和 `data/` 目录整体打包。
- `build/symbols/` 用于还原混淆后的崩溃栈，必须与发布版本对应保存。
- 版本来自 `pubspec.yaml`，无需手改 `windows/runner/Runner.rc`。
- Windows Runner 声明支持 Windows 10/11。
- 启动烟测检查完整产物结构、存活进程、主窗口，以及本次进程报告的存储可读与主壳首帧就绪；初始化恢复页不能通过。探针通过临时环境变量启用，只记录 PID、状态、时间与受控错误分类。托盘烟测进一步发送窗口关闭请求，并确认进程仍存活后再清理测试进程。
- SQLite DLL 与 `NativeAssetsManifest.json` 中的可移植绑定必须同时存在。如果 DLL 存在而绑定为空，应备份并移除本工作区 `.dart_tool/flutter_build/` 下对应的失效编译缓存，再重新构建；不要复制 Debug 的生成清单，也不要删除应用数据。烟测 `-ArtifactsOnly` 只检查打包结构，不能替代真实启动验证。

## 5. 其他平台

macOS 必须在安装 Xcode 的 Mac 上构建：

```bash
flutter run -d macos
flutter build macos --release
```

Android 可用于交互调试，但不属于当前发布门禁（Web 因依赖 `dart:io`、SQLite FFI 与 Windows 桌面能力暂不支持）：

```bash
flutter run -d android
```

## 6. 运行时数据行为

- 先读新鲜本地缓存；缓存缺失、过期或用户手动刷新时才请求远端。
- 远端失败时优先回退过期缓存；无缓存时部分列表使用种子数据。
- GitHub 单资源请求使用 ETag；服务端返回 `304` 时复用本地实体并刷新缓存时间。
- 仓库和报告活动来自 GitHub Events API；远端失败时只使用对应过期缓存或显示空态。
- 仓库监控规则仍在取得真实仓库数据时计算；AI 资讯在 Windows 桌面进程常驻（含托盘隐藏）时每 30 分钟比较 AI HOT 精选流指纹，仅在变化时读取条目并写入本地提醒中心。
- 告警、观测、快照和偏好都保存在本机；清除应用数据会同时清除这些历史。
- 启动初始化失败时应用保留现有数据并提供重试和打开数据目录；不会自动重建数据库。

## 7. 目录速览

```text
lib/
├── app/                     # 组合根:根 widget、首页(home/)、路由表(router/)、DI override(di/)
├── core/                    # 配置、网络、GitHub 协议、存储、领域边界、DI 契约、路由原语、主题
├── features/
│   ├── ai_news/             # AI 资讯与缓存
│   ├── trending/            # GitHub 热榜与 RepositoryFeed 适配
│   ├── tech_hotspot/        # AI 主题雷达
│   ├── discover/            # 仓库、Skills、官方账号、人物发现
│   ├── monitor/             # 观测、规则、告警与设置
│   ├── project/             # 仓库与贡献者报告
│   ├── repo_detail/         # 仓库详情
│   ├── profile/             # 本地内容、主题、Token 与数据管理
│   ├── settings/            # 源管理、自托管服务连接与同步
│   └── webview/             # 应用内 WebView(链接打开方式 = 应用内时)
└── shared/                  # 跨功能展示组件(widgets/)与工具(utils/)
server/                      # 可选 FastAPI 自托管服务、测试和容器部署
```

## 8. 可选自托管服务

完整服务端门禁可从仓库根目录运行：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/harness.ps1 -Suite server
```

需要单独定位时，在 `server/` 下运行：

```bash
cd server
uv sync --locked --all-groups
uv run ruff check .
uv run ruff format --check .
uv run pytest
uv run python tools/live_smoke.py
# 可选联网烟测：至少一个真实 RSS/Atom 源成功并完成落库往返。
uv run python tools/feed_live_smoke.py
```

本地启动前设置 `GITHUB_NEWS_MASTER_KEY`，再运行 `uv run uvicorn app.main:app --host 127.0.0.1 --port 8080`。Docker Compose、鉴权头、持久卷和多副本调度约束见 [server/README.md](server/README.md)。客户端在“设置 → 自托管服务与同步”中保存地址、工作区、成员和 Key，可测试连接并上传/拉取非敏感配置。

## 9. 明确边界

客户端默认不依赖服务端，完全退出后也不会继续执行托盘轮询。`server/` 已提供定时采集、同步、协作、推送 outbox 和 GH Archive 分析，但仓库没有任何外部云账号或 FCM/APNs/WNS 生产凭据；部署者必须自行配置 TLS、强 Key、备份和推送网关，不能把本地烟测表述为已经公网部署。
