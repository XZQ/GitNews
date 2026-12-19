# Agent Harness

本工程的 Harness 是帮助编码 Agent 稳定理解、修改和验证仓库的工程环境，
不是新的应用运行时，也不把 Flutter 客户端改成依赖服务端。它把知识入口、
工程边界、验证命令和运行证据放回仓库，减少不同 Agent 在隐含约定上反复猜测。

## 组成

```text
AGENTS.md（地图）
  -> STYLE / 产品边界 / RUN / 本文（按需展开）
  -> .agent/PLANS.md（复杂工作的可恢复计划）
  -> tools/harness.json（机器可读的 suite 与 step）
  -> tools/harness.ps1（超时、执行、退出码、证据）
  -> build/harness/<run-id>/（summary.json 与逐步日志）
  -> 把重复失败提升为文档、lint、测试或新 step
```

`AGENTS.md` 继续作为短入口和优先级最高的仓库规则。详细产品与技术事实保留在
它引用的文档中。`tools/harness.json` 是完整门禁的单一命令清单，运行器不拼接
任意 shell 字符串，只按清单中的命令和参数数组执行。

## 使用

在仓库根目录运行：

```powershell
# 查看可用 suite。
powershell -NoProfile -ExecutionPolicy Bypass -File tools/harness.ps1 -List

# 只检查清单、平台、脚本和命令是否可用，不执行门禁。
powershell -NoProfile -ExecutionPolicy Bypass -File tools/harness.ps1 -Doctor -Suite desktop

# 查看将执行什么，并生成机器可读的计划摘要。
powershell -NoProfile -ExecutionPolicy Bypass -File tools/harness.ps1 -Suite quick -DryRun

# 运行日常快速反馈。
powershell -NoProfile -ExecutionPolicy Bypass -File tools/harness.ps1 -Suite quick
```

Suite 分层如下：

| Suite | 用途 | 内容 |
|---|---|---|
| `docs` | 文档或非运行时代码 | 空白检查（工作区 + 暂存 + CI base 区间）、本地 Markdown 链接 |
| `quick` | 日常 Flutter 快速反馈 | `docs`、改动 Dart 文件格式、仓库可移植性、静态分析 |
| `flutter` | Flutter 完整门禁 | `quick`、`lib/test` 全量格式、全量测试 |
| `ci-windows` | 无交互 Windows CI | `windows-build` 的完整质量边界 |
| `windows-build` | 无交互 Windows CI | `flutter`、Windows Release 构建 |
| `desktop` | 可见桌面的发布验证 | `windows-build`、主窗口与托盘烟测 |
| `server` | 可选服务端完整门禁 | `docs`、Ruff、pytest、本地 Uvicorn 往返 |
| `all` | Windows 发布前全工程门禁 | `desktop` 与 `server` |

开发迭代仍应先运行与改动直接相关的最小检查。上述 suite 用于把完整门禁变成
同一个可重复入口，不替代 `AGENTS.md` 中对聚焦测试和实际 UI 验证的要求。

## 结果与失败语义

每次运行创建独立的 `build/harness/<run-id>/`：

- `summary.json` 记录 suite、平台、Git 提交和脏状态、清单哈希、每步耗时、
  状态、退出码和日志文件名。
- `<nn>-<step>.log` 保留该步骤的标准输出与错误输出。
- `<nn>-<step>.input.json` 保存实际执行的结构化命令，便于复现和审计。

任一步非零退出或超时都会让 Harness 以非零状态结束。默认在首个失败后停止；
`-KeepGoing` 会继续收集其余步骤结果。`-VerboseSteps` 会把成功步骤的完整输出也
显示到终端。`-OutputFormat Json` 让标准输出只返回最终摘要，适合外部 Agent 或
CI 解析。清单不得包含 Token、密码或其他敏感参数，Harness 也不会采集环境变量。

## 修改 Harness

新增检查时先判断它是否是稳定、可机械判断的工程不变量。满足条件后：

1. 在 `tools/harness.json` 的 `steps` 中增加一个小而明确的步骤。
2. 使用参数数组，不把多个命令塞进一段 shell 字符串。
3. 设置现实但有限的 `timeoutSeconds`，并指定准确工作目录。
4. 把步骤加入最小适用 suite，再通过 `includes` 让更完整的 suite 继承。
5. 运行 `-Doctor`、`-DryRun` 和至少一个真实包含该步骤的 suite。
6. 更新本文和 [质量记分卡](quality_scorecard.md)，说明新增保障或仍存在的缺口。

`flutter.changed-format-check` 对「恰好 1 个改动 Dart 文件」的边界有静态契约
测试（`test/tooling/changed_dart_format_contract_test.dart`）：固定 splat 目标的
`[string[]]` 数组类型、根因注释与 root 路径规范化，防止 PowerShell 把单元素
数组退化成标量后按字符传参。行为侧由 CI 自身验证——每次只有 1 个 Dart 文件
改动时，`flutter.changed-format-check` 就是该边界的真实回归用例。曾尝试用
合成临时 Git 仓库做行为测试，但它在无交互 CI 上引入了与被测逻辑无关的路径
边界依赖，按「修窄组件」原则移除，并顺手加固了脚本的 root 规范化。

重复出现的 Agent 失败不应靠追加泛化提示解决。优先把它归类为缺失知识、缺失
工具、不可见运行状态或未机械执行的边界，然后分别补进文档、脚本、测试或
静态检查。清单与运行器的修改必须保持小步、可回退，并用运行产物证明效果。

## CI 与本机边界

GitHub Actions 直接调用同一个 Harness。当前 Windows 任务运行 `ci-windows`：
执行完整 `lib/test` 格式、可移植性、analyzer、全量测试与 Release 构建。Linux
服务任务运行 `server`。可见主窗口和关闭后托盘存活需要真实 Windows 桌面会话，因此保留在
本机 `desktop` suite，不把无交互 CI 结果伪装成 UI 已验证。CI 无论成功失败都会
上传 `build/harness/` 作为诊断证据。Windows CI 固定 Flutter `3.44.9` / Dart
`3.12.2`，依赖解析使用 `flutter pub get --enforce-lockfile`；服务端使用
`uv sync --locked --all-groups`。SDK 升级作为独立改动验收，避免滚动 stable
自动改写依赖和格式/视觉基线。

## 当前限制

- 启动烟测通过 `GITHUB_NEWS_STARTUP_REPORT` 为本次进程记录受控状态，要求
  本地资讯表可读、初始化成功和主壳首帧完成；错误恢复页不能通过。普通运行
  不写探针文件，探针不记录异常原文或用户内容。它不替代页面内容与视觉验收。
- 目前没有自动采集当前 UI 截图或视频；托盘烟测证明窗口关闭后进程存活，
  不证明通知实际送达。
- 架构依赖方向由 `test/core/architecture/layer_imports_test.dart` 机械约束：
  feature 之间互相 import 必须为 0，展示层与组合根都不得触达 feature 的
  `data/` 层，首页固定在 `lib/app/home/`，路由与装配固定在 `lib/app/router/`
  与 `lib/app/di/`，且 `lib/core/` 不得 import 任何 feature。core 需要 feature
  能力时改为声明占位 provider（缺省抛错）并交由组合根 override。更细的领域
  边界（如单个 provider 的职责划分）仍依靠目录约定、代码评审和 analyzer。
- 文档检查能发现本地断链，但还不能自动判断内容是否陈旧。
- 仓库可移植性检查会阻止测试重新引用机器本地字体/Flutter 路径，阻止 Xcode
  工程对象重复定义，并拒绝同步盘生成的 `*_冲突文件_*` 副本（这类副本会被
  analyzer、pytest 收集，产生与真实代码无关的错误）；它不替代在 macOS 真机上
  的 Xcode 构建。

这些限制记录在质量记分卡中，后续应依据真实失败频率逐项机械化，而不是一次
加入大量暂时没有反馈价值的流程。

## 依据

- [OpenAI：Harness engineering](https://openai.com/index/harness-engineering/)
- [OpenAI Cookbook：使用持久化执行计划](https://cookbook.openai.com/articles/codex_exec_plans)
- [AGENTS.md 开放格式](https://agents.md/)
