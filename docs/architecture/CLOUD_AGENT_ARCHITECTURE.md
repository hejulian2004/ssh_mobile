最新更新时间：2026-12-24

# 云端 Agent 架构设计（Cloud Agent Architecture）

本架构文档配合 [ADR-038](../adr/ADR-038-cloud-agent-execution.md) 与
[Cloud Agent V1 协议契约](../../protocol/CLOUD_AGENT_V1_CONTRACT.md)，描述系统组件、
信任边界、威胁模型、容量估算与运维基线。

## 1. 系统拓扑

```mermaid
flowchart LR
  subgraph Client["Flutter 客户端"]
    VM["AiChatViewModel"] --> SEL{"执行目标"}
    SEL -->|本地| LR["LocalAgentRunExecutor"]
    SEL -->|云端| CR["CloudAgentRunExecutor"]
    LR --> CORE1["ai_agent_core"]
    CR <--> BR["ClientToolBridge"]
    BR --> TOOLS["AiToolService + 审批 + ToolSecretPolicy"]
    CORE1 --> TOOLS
    TOOLS --> SSH["SSH / SFTP / 设备 Port（凭据留本机）"]
  end

  subgraph Edge["控制面主机（Caddy + Compose）"]
    GW["agent-gateway（Go）"]
    DB[("MySQL: agent_control")]
    GW --- DB
  end

  subgraph Compute["独立计算节点（Linux + Docker + gVisor）"]
    ORCH["sandbox-orchestrator（Go）"]
    EGRESS["egress-proxy（黑/白名单）"]
    SB["用户 Sandbox（runsc）: agent_sandbox_server + /workspace"]
    ORCH --> SB
    SB --> EGRESS
  end

  CR <-->|"WSS /v3/agent/ws (cloud_agent.v1)"| GW
  GW <-->|"私有 HTTPS 代理 + 令牌（目标加固：mTLS）"| ORCH
  GW <-->|"内部 WS 转发"| SB
  EGRESS -->|"BYOK HTTPS"| LLM["LLM Providers"]
```

## 2. 模块与所有权边界

| 组件 | 路径（当前实现） | 职责 | 禁止事项 |
| --- | --- | --- | --- |
| 纯 Dart Agent 核心 | `packages/core/ai_agent_core/` | LLM providers、tool loop、预算、安全审计、脱敏、计划校验、`AgentRunExecutor` 契约 | 零 Flutter 依赖；不依赖 `ssh_core`、`connection_core`、`feature_playbook` |
| 客户端 AI Feature | `packages/features/feature_ai/` | UI、ViewModel、`ai.db` 加密存储、`LocalAgentRunExecutor`、`CloudAgentRunExecutor`、`ClientToolBridge` | 不绕过 `AiToolService` 可见性/审批/脱敏门禁 |
| Sandbox Agent Server | `apps/agent_sandbox_server/` | Dart AOT 服务、run 宿主、`runs/<runId>.log` 追记回放、当前开放 workspace 目录列表及客户端 SSH/SFTP 文本读写代理（shell、workspace 文件读写与 web fetch 仍对模型关闭） | 严禁落盘/打印 BYOK API Key；严禁越出 `/workspace` |
| 控制面网关 | `relay/cmd/agent-gateway/`、`relay/internal/agentgw/` | 账号认证、设备绑定、配额、WSS 路由与背压、`agent_control` schema | 不读 Relay DB；不解密 Relay 流量；不存对话明文与 Key |
| 沙箱编排器 | `relay/cmd/sandbox-orchestrator/`、`relay/internal/sandbox/` | `SandboxDriver` 接口、gVisor 容器/卷生命周期、空闲停机与过期清理（当前容器索引与保留策略驻留进程内存） | 不直接暴露公网；当前默认监听 `127.0.0.1:8092` 并校验 `ORCHESTRATOR_INTERNAL_TOKEN`，依赖部署侧私有 HTTPS 代理（mTLS 为目标加固） |
| 管理台扩展 | `front/src/features/cloud-agent/` | 账号/Sandbox 列表、强停/销毁、配额与出网模式切换 | 不承担认证策略或协议实现 |

## 3. 威胁模型与缓解措施

| 威胁 | 攻击面 | 缓解措施 |
| --- | --- | --- |
| 跨租户容器逃逸 | 恶意代码在 Sandbox 内发起内核/文件系统攻击 | gVisor（`runsc`，`systrap` 用户态内核）；非 root 用户；只读根文件系统；`--cap-drop=ALL`；`no-new-privileges`；独立持久化卷 |
| SSRF / 云元数据探测 | Sandbox 内脚本请求 `169.254.169.254`、RFC1918 或后端内网 | 使用 gVisor netstack（禁用 `--network=host`），所有出网经专用 `egress-proxy` 过滤黑名单网段与 25 端口；支持按账号切换白名单 |
| BYOK API Key 泄露 | 日志、trace、数据库、崩溃转储、工作区文件 | Key 仅存 Sandbox 进程内存；`gateway` 不记录帧载荷；自动化测试扫描事件日志与 stderr 断言无 Key 出现 |
| SSH 凭据泄露 | 云端被攻破时窃取用户服务器凭据 | SSH 凭据与私钥永不上云；SSH/SFTP 工具回调客户端执行，结果先经客户端 `ToolSecretPolicy` 脱敏再回传 |
| 审批绕过 / 重放 | 篡改工具参数或伪造过期审批 | 审批留在客户端，绑定不可变 `TargetBindingSnapshot`；WSS 握手校验 Ed25519 时间戳 + nonce 防重放 |
| 资源耗尽 / DoS | Fork bomb、内存炸弹、磁盘写满、并发刷屏 | cgroup 限额（1 vCPU / 2GiB RAM / 256 pids / 10GiB 卷）；单帧 1MiB 上限；按账号并发 run 与消息速率限流 |

## 4. 容量估算与生命周期基线

- **控制面主机（现有 2C4G）**：仅新增 `agent-gateway`（限额 0.5 CPU / 256MiB），不运行任何 Sandbox。
- **计算节点（独立 4C8G 起步）**：
  - 单 Sandbox 配额：1 vCPU / 2GiB RAM / 10GiB 持久化卷 / 256 pids。
  - 空闲 Sandbox（仅 Dart AOT `agent_sandbox_server` 常驻）预计 40–80MiB 内存；活跃执行期按超卖比 2–3x 估算，单台 4C8G 节点约承载 8–12 个并发活跃 Sandbox。具体实测数据将在阶段 2 前的 Linux gVisor 原型验证后回填。
- **回收策略**（管理员可配置）：
  - 空闲 15 分钟无活跃 run → 停止容器，保留工作区卷。
  - **自动删除默认关闭**（`auto_delete_after_days = 0`，永不自动删除）；管理员可通过管理台 `/cloud-agent` 或 `/internal/agent/v1/retention` 配置自动删除天数（`> 0` 时定期清理超期未活跃 Sandbox 与卷）。当前 `orchestrator` 的容器索引与 `autoDeleteAfterDays` 均驻留内存，重启后自动删除会重置为关闭；变更既有容器的出网模式需在计算节点重建容器隔离网络（见 [`cloud_agent/agent_sandbox_server/README.zh-CN.md`](../../cloud_agent/agent_sandbox_server/README.zh-CN.md)）。

## 5. 运维 Runbook 要点（预留）

- **紧急止损**：管理台可按账号强制停止/销毁 Sandbox 或切换为白名单出网；`agent-gateway` 支持全局关闭云端入口（fail closed，本地模式不受影响）。
- **版本升级**：通过滚动更新计算节点上的 `agent_sandbox_server` 镜像，在 Sandbox 下次冷启动时生效，不强杀运行中的 run。
- **运行时演进触发条件**：当真实工作负载频繁需要 Docker-in-Docker 或遭遇 gVisor I/O 瓶颈（>2x 劣化）时，替换 `SandboxDriver` 为 Kata Containers / Firecracker，上层协议与客户端零改动。
