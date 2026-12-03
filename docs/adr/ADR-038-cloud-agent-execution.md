最新更新时间：2026-12-03

# ADR-038：云端 Agent 执行（每用户独立 Sandbox 与客户端回调模型）

## 状态

Accepted（设计冻结，分阶段落地）。

## 背景

当前 SSH Mobile 的 AI Agent 仅在 Flutter 客户端（`packages/features/feature_ai`）本地运行，依赖前端持续保活。用户希望为 Agent 增加**云端执行**能力：在服务器端为每个用户账号分配一个独立 Sandbox，用户可在客户端按会话选择「本地运行」或「云端运行」；选择云端运行时，手机离线后 Agent 仍可在 Sandbox 内继续执行。

但仓库现有架构有以下刚性约束：
1. Relay（`relay/cmd/relay`）是不可信的不透明转发层，遵循 ADR-023/ADR-028，不持有任何业务明文、应用根密钥或 Noise 状态。
2. 现有 Relay 只有设备身份（Ed25519 + 24h HMAC 凭据），没有用户账号、租户、配额或服务端计算能力。
3. 客户端 SSH/SFTP 凭据与私钥保存在平台 Secure Storage 中，不得泄露到日志、后端或第三方。
4. 现有生产主机为 2C4G 单机（Compose + Caddy），无余量承载多租户容器负载。

## 决策

### 1. 信任域划分（不破坏 Relay E2EE）

- **Relay 保持零明文不透明转发**：云端 Agent 绝不复用 Relay 控制面/数据面，也不由 Relay 解密任何数据。
- **云端 Agent 为独立受信域**：新增独立服务 `agent-gateway` 与独立计算节点上的 `sandbox-orchestrator` + 每账号 Sandbox 容器。
- **显式知情同意**：用户首次启用云端执行前，客户端必须展示明文进入云端 Sandbox 与 LLM 的知情同意；本地会话默认保持纯本地运行。

### 2. 混合工具执行与凭据不上云

- **Sandbox 本地工具**（在用户 Sandbox 内执行，手机离线可继续）：`sandbox.shell`（受超时、输出上限与破坏性命令策略约束）、`sandbox.fs.read/write/list`（严格限制在 `/workspace` 目录内）、`web.fetch`。
- **客户端回调工具**（始终回调客户端执行，**SSH 凭据、主机密钥与本地设备能力永不上云**）：SSH 一次性命令、SFTP、服务器监控、设备能力、WebView、Playbook。
- **审批与脱敏留在客户端**：所有远程写操作、敏感读取和危险命令的审批必须在客户端基于不可变目标/动作快照完成；回调结果在上云前必须在客户端经过 `ToolSecretPolicy` 脱敏。

### 3. 轻量账号体系与多设备绑定

- 新增轻量账号体系（一期采用邮箱 + Argon2id 密码，数据模型预留 `email_verified_at`）。
- 同一账号可绑定多台设备（复用设备 Ed25519 公钥签名 proof 换取短期 access token），共享同一个云端 Sandbox。
- `agent-gateway` 独占独立 MySQL schema `agent_control`（仅存账号、设备绑定、Sandbox 状态与 run 元数据，不存对话明文与 API Key）；数据库打开失败 fail closed，不静默回退到内存。

### 4. BYOK 仅存内存与离线失败语义

- LLM API Key 采用 BYOK（用户自带 Key），每次启动 run 时由客户端通过 WSS 下发，仅驻留在 Sandbox 进程内存中，严禁写盘、写日志或写入事件流。
- **离线续跑**：已启动的 run 在客户端离线后继续执行 Sandbox 内工具，事件按单调递增 `seq` 追加写入工作区卷 `runs/<runId>.log`；客户端重连后通过 `Resume(runId, lastSeq)` 补拉事件并加密缓存到 `ai.db`。
- **可预期暂停与 fail closed**：
  - 遇到客户端回调工具或审批请求而客户端离线时，run 进入 `awaiting_client`（默认超时 30 分钟），超时后该工具调用以失败结束，绝不静默跳过。
  - 若 Sandbox 被回收/重启导致内存中的 Key 丢失，run 进入 `awaiting_key`，等待客户端上线后通过 `ProvideKey` 补发才能继续。
  - 无人值守/定时任务不在本 ADR 范围内。

### 5. 共享纯 Dart Agent 核心与自建 gVisor 沙箱

- 从 `packages/features/feature_ai` 抽出纯 Dart 包 `packages/core/ai_agent_core`（零 Flutter 依赖），由客户端与云端 `apps/agent_sandbox_server`（Dart AOT）共享同一套 tool loop、预算、安全审计、脱敏与计划校验逻辑。
- 计算节点一期采用 Docker + gVisor（`runsc`，`systrap` 平台），每账号 1 容器 + 1 持久化卷（默认 1 vCPU / 2GiB RAM / 10GiB 卷 / 256 pids，空闲 15 分钟停机保留卷；**自动删除默认关闭（`auto_delete_after_days = 0`，永不自动删除）**，由管理员按需在管理台配置自动删除天数）。
- 客户端交互简化：用户在聊天界面**只需一个「本地 / 云端」切换按钮**即可选择执行模式，底层 Sandbox 生命周期、认证与回调全部对用户屏蔽。
- `sandbox-orchestrator` 通过 `SandboxDriver` 接口隔离运行时实现，预留向 Firecracker / Kata Containers 演进路径。
- Sandbox 出网默认走专用 bridge + egress 代理（放行公网，黑名单拦截 RFC1918、链路本地、`169.254.169.254`、后端内网与 SMTP 25 端口，支持单账号切换白名单模式）。

## 后果

- `packages/core/ai_agent_core` 成为新的 Workspace Member，需通过架构守卫锁定零 Flutter / 零 `ssh_core` / 零 `feature_playbook` 依赖；`feature_ai` 退回为客户端适配器与 UI 层。
- 云端协议冻结在 `protocol/proto/cloud_agent/v1/cloud_agent.proto` 与 `protocol/CLOUD_AGENT_V1_CONTRACT.md`。
- 云端会话的权威记录位于 Sandbox 工作区卷，`ai.db` 作为客户端本地加密缓存；本地会话语义保持完全不变。
- `relay` 与 `admin` 的现有数据库、密钥和 E2EE 保证零变更。
