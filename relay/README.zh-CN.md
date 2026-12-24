> 最新更新时间：2026-12-23

# SSH Mobile 控制、Relay 与 Admin 后端服务

<p align="center">
  <a href="./README.md">English</a> | <strong>简体中文</strong>
</p>

本模块包含 SSH Mobile 的独立 Go 后端服务（`cmd/`）：

1. **Relay 后端** (`cmd/relay`、`internal/relay`):
   - 处理设备 Bootstrap（纯 V2 协议：`POST /v2/devices/enroll`、`POST /v2/devices/refresh`）。
   - 管理长连接 Protobuf V2 控制面（`GET /v2/control`）与 reservation 作用域的不透明数据面（`GET /v2/relay/{reservation_id}`）。
   - 独占设备生命周期、凭据签发与校验、在线状态 Presence 以及 MySQL/Redis 持久化。
   - 暴露受 `RELAY_INTERNAL_TOKEN` 保护的内部管理接口（`/internal/v2/*`）。

2. **Admin 后端** (`cmd/admin`、`internal/admin`):
   - 处理管理员登录认证、Session 会话存储（默认为进程内内存；配置 `ADMIN_SESSION_REDIS_URL` 时切换为 Redis，仅保存 SHA-256 摘要，异常或配置错误时 fail-closed 返回 503）以及登录防爆破限流。
   - 对外提供 `front/` 控制台消费的公开 Admin REST API（`/api/admin/v1/*`）。
   - 通过 `RelayManagementClient` 在私有网络中调用 Relay 的内部管理接口（`/internal/v2/*`）。
   - 不持有 Relay 设备数据库、在线状态 Redis 或设备签名凭据密钥。
     启用 Telemetry 时，Admin 进程通过 `internal/telemetry` 使用隔离的
     Analytics MySQL 与可选 Redis 写入缓冲；这些不是 Relay 业务状态。

3. **云端 Agent 服务** (`cmd/agent-gateway`、`internal/agentgw`、`cmd/sandbox-orchestrator`、`internal/sandbox`):
   - 通过 `compose.agent.yaml` 与 Caddy `/v3/agent/*` 叠加部署，详情见 [`apps/agent_sandbox_server/README.md`](../apps/agent_sandbox_server/README.md)。
   - `cmd/relay-v2-descriptor-check` 为协议描述符校验工具，不是常驻服务。

React + Vite + TypeScript 前端控制台位于 `../front/`，在 Caddy 背后由 `front` 容器提供静态资源。

## 接口列表

### Relay 公开端点
- `GET /healthz` — 服务存活探测（返回 204 No Content）。
- `POST /v2/devices/enroll` — 设备注册（要求 `protocol_version=2`）。
- `POST /v2/devices/refresh` — 设备凭据刷新（要求 Ed25519 签名绑定 V2 transcript）。
- `POST /v2/turn/credentials` — 设备鉴权的短期 coturn REST 凭据签发；共享密钥仅保存在服务端。
- `GET /v2/control` — 长连接 WebSocket 控制面（`RelayFrame` protobuf）。
- `GET /v2/relay/{reservation_id}` — Reservation 作用域 WebSocket 数据面（`RelayDataFrame` protobuf）。

不存在 `/v1/connect` 路由，仅支持 V2 控制面与数据面路由。

### Relay 内部管理端点 (`Authorization: Bearer <RELAY_INTERNAL_TOKEN>`)
- `GET /internal/v2/status` — 运行时快照（goroutines、内存、活跃传输、设备数）。
- `GET /internal/v2/devices` — 已注册设备列表与在线状态。
- `POST /internal/v2/devices/{deviceId}/revoke` — 权威吊销设备（断开 socket、写入墓碑、广播事件）。
- `GET /internal/v2/access/enrollment-token` — 查询当前有效注册 Token。
- `POST /internal/v2/access/enrollment-token/rotate` — 轮换注册 Token（内存模式）。
- `POST /internal/v2/telemetry/attest` — 为 Admin Telemetry 校验既有 Relay 设备证明；不返回密钥、不写入 Analytics。

### Admin 公开端点 (`/api/admin/v1/*`)
- `GET /healthz` — Admin 独立存活探测，不依赖 Relay（返回 204 No Content）。
- `POST /api/admin/v1/auth/login` — 管理员登录（设置 HttpOnly Session Cookie）。
- `POST /api/admin/v1/auth/logout` — 管理员退出（销毁 Session）。
- `GET /api/admin/v1/auth/session` — 检查会话状态。
- `GET /api/admin/v1/overview` — 系统概览状态。
- `GET /api/admin/v1/devices` — 设备列表及在线状态。
- `POST /api/admin/v1/devices/{deviceId}/revoke` — 吊销设备。
- `GET /api/admin/v1/access/enrollment-token` — 查看注册 Token。
- `POST /api/admin/v1/access/enrollment-token/rotate` — 轮换注册 Token（内存模式；`mysql` 模式返回 409）。
- `GET /api/admin/v1/agent/accounts`、`GET /api/admin/v1/agent/sandboxes`、`GET /api/admin/v1/agent/retention` — 查询云端 Agent 账号、沙箱与保留策略。
- `POST /api/admin/v1/agent/retention`、`POST /api/admin/v1/agent/accounts/{account}/{policy,stop,destroy}` — 管理云端 Agent 保留策略、出网策略与沙箱生命周期。
- `GET /api/admin/v1/telemetry/overview` — 埋点监控大盘指标与错误分类分布。`businessOperationSuccessRate` 仅统计 Catalog 中声明的终结业务事件（不限 `recordType`），`coreOperationSuccessRate` 为弃用兼容别名；`eventsTrend` 仅统计 Analytics 记录，空/`1h`/`1d`/`24h` 按 UTC 小时分桶，其余范围（含 `7d`/`30d`/`all`）按 UTC 日分桶。分母为 0 表示无数据，不代表 0% 或 100%。
- `GET /api/admin/v1/telemetry/events` — 多维过滤埋点事件浏览器。
- `GET /api/admin/v1/telemetry/diagnostics` — 诊断数据流，当前实现始终从权威 MySQL 读取并返回 `"mysql"`（Redis 仅作健康探测，不再写入无消费方的诊断副本）。
- `GET /api/admin/v1/telemetry/settings` — 获取当前动态策略与保留策略。
- `PUT /api/admin/v1/telemetry/settings` — 更新动态上报策略与数据保留配置。

### 埋点采集公开端点 (`/api/v1/telemetry/*`)
- `POST /api/v1/telemetry/enroll` — 设备使用既有 Relay 身份证明并一次性获取 Telemetry 密钥；服务端只存储哈希。
- `POST /api/v1/telemetry/enroll/rotate` — 使用新的 Relay 证明显式轮换 Telemetry 密钥。
- `POST /api/v1/telemetry/auth` — 客户端设备认证与临时 Token 签发。
- `GET /api/v1/telemetry/policy` — 动态获取最新上报策略。
- `POST /api/v1/telemetry/ingest` — 批量上报事件/诊断日志（使用 `Authorization: Bearer <token>` 与 `X-Device-Id` 绑定校验，Token 由 `/auth` 签发且带 HMAC 签名，配合持久幂等收据）。

Telemetry 上报针对 2C4G 部署做了有界保护：请求体上限为 1 MiB，单批最多
100 条记录，默认最多并发 4 个数据库写入（配置值会限制在 4–8）。已通过
Bearer Token 验证的设备使用带 TTL 清理的有界令牌桶，限流键取认证 Token
绑定的设备身份，不取请求体中的设备字段。写入槽位耗尽或设备突发额度耗尽时
返回 `429 Too Many Requests`、有界整数 `Retry-After` 以及结构化的
`INGEST_OVERLOADED` 或 `INGEST_RATE_LIMITED` 错误；请求体/批次超限在持久化
前返回 `413 Request Entity Too Large`。可通过 `TELEMETRY_MAX_*`、
`TELEMETRY_RATE_LIMIT_*` 与 `TELEMETRY_RETRY_AFTER_SECONDS` 在硬上限内调整，
详见 `.env.example`。

## 容器部署

使用项目根目录的 Docker Compose 部署：

```sh
# 命令从仓库根目录执行。
# 复制环境变量配置
cp .env.example .env
# 启动前替换所有 replace-with-* 占位符。Relay 默认启用持久化 MySQL + Redis；
# RELAY_DATABASE_URL/RELAY_REDIS_URL 必须与 Relay 存储凭据一致，
# RELAY_CREDENTIAL_KEY 必须在重启间保持不变。还要让
# TELEMETRY_MYSQL_DSN/TELEMETRY_REDIS_URL 与 Analytics 容器密码一致。

# 构建并启动服务、持久化 Relay 存储及 Analytics 存储
docker compose --env-file .env --profile storage up -d --build
```

生产配置要求 Relay 的 `RELAY_DATABASE_URL`、`RELAY_REDIS_URL`、
`RELAY_REDIS_PASSWORD`、`MYSQL_ROOT_PASSWORD`、`MYSQL_PASSWORD`，以及
`TELEMETRY_MYSQL_DSN`、`TELEMETRY_REDIS_URL`、`TELEMETRY_AUTH_SECRET`、
`ANALYTICS_MYSQL_PASSWORD`、`ANALYTICS_MYSQL_ROOT_PASSWORD` 和
`ANALYTICS_REDIS_PASSWORD`。根目录 `.env.example` 中所有 `replace-with-*` 占位符（含至少 16 位字符的 `RELAY_REDIS_PASSWORD`）均需在启动前替换；`relay/.env.example` 则按 `TestEnvironmentExampleLeavesRuntimeSecretsUnset` 要求保持 `RELAY_ENROLLMENT_TOKEN`、`RELAY_CREDENTIAL_KEY`、`RELAY_INTERNAL_TOKEN` 与 `RELAY_REDIS_PASSWORD` 为空。`compose.yaml` 中 `admin-api` 强依赖位于 `storage` profile 的 `analytics-mysql`（同 profile 的 `analytics-redis` 不阻塞 `admin-api` 启动），因此启动完整栈必须携带 `--profile storage`。可选 Relay 运行变量包括 `RELAY_SERVER_HEARTBEAT_INTERVAL`（默认 `20s`）、`RELAY_SERVER_HEARTBEAT_MISSES`（默认 `2`）、`RELAY_TURN_URL`、`RELAY_TURN_SHARED_SECRET` 与 `RELAY_TURN_CREDENTIAL_TTL`（默认 `5m`）；可选 `ADMIN_SESSION_REDIS_URL` 启用 Redis 管理会话（留空保留进程内会话）。云端 Agent 变量（`AGENT_*`、`ADMIN_AGENT_GATEWAY_URL`、`ORCHESTRATOR_*`、`SANDBOX_*`）见 [`compose.agent.yaml`](../compose.agent.yaml) 与 [`apps/agent_sandbox_server/README.zh-CN.md`](../apps/agent_sandbox_server/README.zh-CN.md)。

## 本地开发诊断

Go 后端服务通过 `internal/diagnostics` 输出本地结构化诊断，遵循[本地诊断契约](../docs/agent/runtime-diagnostics.md)。查询与进程管理脚本不进入运行时二进制。
