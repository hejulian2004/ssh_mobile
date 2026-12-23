> 最新更新时间：2026-12-23

<p align="center">
  <a href="./README.md">English</a> | <strong>简体中文</strong>
</p>

# agent_sandbox_server

运行在每用户独立 gVisor（`runsc`）Sandbox 容器内的纯 Dart AOT 服务，负责宿主云端 AI Agent 运行循环、工作区工具执行、事件日志追记/回放以及客户端回调代理。遵循 [ADR-038](../../docs/adr/ADR-038-cloud-agent-execution.md)。

## 集成测试部署

以下步骤只适用于隔离的测试环境。使用独立的计算节点和数据库，避免让网关或
Relay 进程访问 Docker socket。所有密钥、DSN 和令牌从部署环境的密钥管理服务注入。

1. 计算节点准备 Linux Docker、gVisor `runsc` 和独立出网网络
   `SANDBOX_EGRESS_NETWORK`。网络侧需要限制容器互访、内网和元数据访问，
   存储侧需要设置卷配额。驱动本身不创建防火墙或存储配额。
2. 从仓库根构建镜像，使用 `docker build -f apps/agent_sandbox_server/docker/Dockerfile -t ssh-mobile/agent-sandbox:latest .`。
   从 `relay` 目录构建 `go build ./cmd/sandbox-orchestrator`。为编排进程设置
   `SANDBOX_PROVIDER_BASE_URL`（HTTPS 模型 API 基址）和
   `ORCHESTRATOR_INTERNAL_TOKEN`。编排服务默认监听 `127.0.0.1:8092`，
   由私有 HTTPS 代理转发 `/internal/sandboxes` 及其子路径，支持 WebSocket 升级。
3. 网关使用独立 MySQL 数据库 `agent_control`。预先创建数据库并配置受限账号，
   将 DSN 写入 `AGENT_MYSQL_DSN`。配置独立的 `AGENT_TOKEN_SECRET`、
   `AGENT_INTERNAL_TOKEN`，以及编排服务的 `ORCHESTRATOR_URL` 和
   `ORCHESTRATOR_INTERNAL_TOKEN`。网关启动时建表，失败即退出。
4. 在已有 Compose 环境叠加 `docker compose -f compose.yaml -f compose.agent.yaml up -d`。
   Caddy 将 `/v3/agent/*` 转到网关。管理台经 Admin 会话和同源检查访问管理 API。
   [完整客户端](../ssh_mobile_full/README.md) 使用对应公网 HTTPS 源。
5. 用测试账号验证注册、设备绑定、流式响应、取消和断线回放。切回本地后确认没有
   新的云端请求。使用第二个账号验证工作卷和运行 ID 隔离。

## 当前运行范围

- 支持 OpenAI Chat Completions 流式文本和最多八次顺序工具调用。
  模型仅可使用已启用的工作区目录列表和客户端 SSH 命令、SFTP 文本读写。
  Shell、工作区文件读写和 Web 抓取仍未向模型开放。
- 事件以递增序号追加至工作卷。API Key 只用于内存请求。
  尚未执行的待补 Key 任务可恢复。执行中重启且没有安全检查点的任务会明确失败，
  避免重复执行有副作用的工具。
- 控制面保留策略与容器索引目前在编排进程内存中，重启后默认关闭自动删除。
  调整已有容器的出网模式后需要在计算节点重新配置隔离策略和容器。
  生产发布前仍需验证实际网络隔离、卷配额、数据库、运行恢复和负载。

## Public API

`package:agent_sandbox_server/agent_sandbox_server.dart` 与可执行入口 `bin/server.dart`。

## 验证

```text
dart format --output=none --set-exit-if-changed bin lib test
dart analyze
dart test
```
