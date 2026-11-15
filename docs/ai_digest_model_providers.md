# AI 深度解读的模型与凭据边界

核对日期：2026-11-15。

资讯详情的 AI 摘要/翻译/实体由**发布方代理**生成，最终用户不接触模型凭据。
客户端不再提供服务商、Base URL、模型或 API Key 配置，也不再把模型 Key 写入
本机安全存储；旧版用户可编辑的服务商/模型/Key 会被清理。

## 凭据与调用链

- 客户端构建只配置公开的 `AI_ENRICHMENT_PROXY_URL`（HTTPS 服务 origin，或本机
  调试地址）与应用账号所需的 Supabase 公开连接信息（见 `env.example.json` 与
  [RUN.md](../RUN.md)）。登录用户的短期会话只发送到该代理，不发送共享模型密钥。
- 模型 Key（`AI_ENRICHMENT_AGNES_API_KEY`）**只属于服务端环境变量**，不进入
  Flutter 的 `env.json` 或 `--dart-define`。服务端每次生成先校验当前用户会话
  （Supabase `/auth/v1/user`），并按用户/全局每日额度限流。
- 未配置代理、未登录或生成失败时隐藏新的 AI 内容，已有缓存仍可离线阅读。

## 内置协议参数（服务端）

代理背后使用一组内置协议参数，定义在服务端
`server/app/ai_enrichment_service.py` 与 `server/app/ai_enrichment_models.py`：

| 服务商 | 请求地址 | 模型 |
| --- | --- | --- |
| Agnes AI | `https://apihub.agnes-ai.com/v1/chat/completions` | `agnes-2.0-flash` |

部署、账号校验与额度配置见 [服务端指南](../server/README.md#ai-enrichment-proxy)。
此仓库的本地门禁验证代理契约与额度边界，不验证外部代理已部署或真实模型调用成功。
