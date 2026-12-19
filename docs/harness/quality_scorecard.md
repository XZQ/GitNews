# Agent Harness 质量记分卡

更新时间：2026-12-19

等级含义：`A` 表示已有机器执行且有证据；`B` 表示边界清楚但仍依赖部分人工
判断；`C` 表示已有入口但可观察性或执行力不足。记分卡描述当前能力，不是对
未来实现的承诺。

| 维度 | 等级 | 当前证据 | 主要缺口 |
|---|---:|---|---|
| 知识导航 | B | 根 `AGENTS.md` 指向样式、产品、运行和 Harness 文档 | 只能检查链接，不能判断内容新鲜度 |
| 可恢复计划 | A | `.agent/PLANS.md` 定义适用条件、必备章节和完成标准 | 需要在下一项复杂功能中继续验证可用性 |
| 命令与失败语义 | A | `tools/harness.json` + `tools/harness.ps1` 提供分层 suite、超时、非零退出与 dry-run；脚本边界另有 Dart 静态契约测试（格式检查数组类型、烟测清单校验、可移植性脚本 ASCII-only 与冲突副本检测）与 CI 真实单文件 diff 验证 | 尚无独立 PowerShell 单元测试框架 |
| 运行证据 | A | 每次运行生成清单哈希、Git 状态、逐步日志与 `summary.json` | 暂未聚合跨运行趋势 |
| Flutter 质量门禁 | A | Dart 3.12 全量格式基线、可移植性（机器本地路径、Xcode 重复对象、同步盘 `*_冲突文件_*` 副本）、analyzer 和全量测试均由 Harness 执行 | 仍需持续维护跨平台测试 fixture |
| Windows 发布门禁 | B | Release 构建、真实存储及主壳首帧就绪探针、窗口和托盘烟测均在 `desktop` suite | 无交互 CI 只能执行到 `windows-build`，页面内容与视觉需另验收 |
| 服务端质量门禁 | A | Ruff（含 PL/BLE，宽泛 `except`/`global` 必须 noqa 说明）、pytest 和真实本地 Uvicorn 往返共享统一入口 | 联网 feed smoke 仍是显式可选检查 |
| 架构边界 | A | feature-first 规则、`lib/app/` 组合根边界与 `test/core/architecture/layer_imports_test.dart` 把「feature 互不引用」「展示层不碰 data」「组合根不碰 data」「core 不碰 feature」全部锁死为 0 | 更细的领域边界（单 provider 职责、跨层数据契约）仍靠评审 |
| UI 可读性 | B | 存在当前 Windows Release 截图、Golden、可访问性树和窗口生命周期烟测 | 当前截图仍需在真实桌面会话中人工刷新 |
| 并行工作区隔离 | B | 运行产物按 run id 隔离，命令从脚本位置解析仓库根 | 应用进程名和部分本地端口仍可能在并行运行时冲突 |
| CI 机械执行 | B | `.github/workflows/harness.yml` 固定 Flutter 3.44.9、强制锁文件，调用完整 `ci-windows`/`server` 并上传证据 | 桌面交互烟测仍需本机环境 |

## 下一批提升触发条件

只有出现真实重复失败或明确产品风险时再升级对应项：跨层导入从零回退时先
修复而不是调低断言；视觉回归无法靠现有证据判断时增加当前截图流程；并行工作树
发生端口或进程冲突时再引入资源分配器。每次升级都应修改一个可归因的
Harness 组件，并对比升级前后的失败证据。单文件改动格式检查曾因 PowerShell
splatting 退化反复失败，现已按此原则把边界固化为契约与行为回归测试。
