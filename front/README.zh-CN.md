> 最新更新时间：2026-12-23

<p align="center">
  <a href="./README.md">English</a> | <strong>简体中文</strong>
</p>

# SSH Mobile Relay 管理与可观测性控制台

本目录包含 SSH Mobile Relay 及 Telemetry 可观测性套件的独立 React + Vite + TypeScript 管理控制台。它仅负责浏览器端 UI；`../relay/` 中的 Go 服务负责认证、设备注册、可选 Relay MySQL/Redis 状态、Relay 会话、隔离的 Analytics 遥测存储以及 v2 控制面/数据面 WebSocket 协议。

## 架构与治理

- 工作区约束：[`AGENTS.md`](AGENTS.md)
- 完整 UI 架构与设计系统：[`../docs/architecture/FRONT_ADMIN_UI_ARCHITECTURE.md`](../docs/architecture/FRONT_ADMIN_UI_ARCHITECTURE.md)
- 记忆文档参考：[`../memory_docs/front/overview.md`](../memory_docs/front/overview.md)
- UI 基线入口：
  - 基础原语：`src/components/ui.tsx`
  - 样式规则：`src/styles.css`
  - 壳层与导航：`src/layout/app-shell.tsx`

## 目录归属

```text
diagnostics-plugin.ts # Vite 开发服务器本地诊断端点插件
src/
├── api/             # 类型化 API 适配器（含 cloud-agent.ts）与 HTTP 错误归一化
├── app-copy.ts      # 共享壳层/导航文案
├── components/      # 跨 Feature 的通用 Admin UI 原语
├── diagnostics/     # 按需启用的浏览器诊断上报适配器
├── features/        # 页面与作用域内的组件
│   ├── access/      # 注册令牌（Enrollment Token）管理与轮换
│   ├── auth/        # 管理员登录门禁
│   ├── cloud-agent/ # 云端 Agent 账号、沙箱、出网策略与保留策略
│   ├── devices/     # 设备目录、在线状态与吊销
│   ├── overview/    # Relay 运行时指标与信号链路
│   └── telemetry/   # 可观测性大盘、事件浏览、诊断日志与设置
├── generated/       # 生成的 Telemetry Catalog 产物
├── hooks/           # TanStack Query hooks、query keys 与缓存策略
├── layout/          # AppShell、常驻导航与会话顶栏
├── schemas/         # Zod 运行时校验 DTO 契约
├── style-tokens.css # 语义化 CSS 自定义属性与排版/圆角 token
├── styles.css       # 共享布局与组件样式
├── test/            # Vitest 初始化辅助代码
└── utils/           # 时间、时长与字符串格式化工具
tests/               # 功能与集成测试
```

## 本地开发

```sh
cp .env.example .env
npm ci
npm run dev
```

Vite 从 `.env` 读取 `FRONT_DEV_PORT`、`RELAY_DEV_API_ORIGIN` 与 `ADMIN_DEV_API_ORIGIN`（默认回落至 `RELAY_DEV_API_ORIGIN`），将 `/api/admin/v1` 代理至 `ADMIN_DEV_API_ORIGIN`，将 `/healthz` 与 `/v2` 代理至 `RELAY_DEV_API_ORIGIN`。Vite **不代理 `/api/v1`**。生产环境通过 Caddy 使用相对路径转发，以保持 HttpOnly 管理员会话同源。

浏览器端 API 使用 `/api/admin/v1` 版本前缀。Overview 与 Devices 使用独立响应 DTO；Overview 每 3 秒轮询，设备列表每 15 秒刷新。Cloud Agent（`/cloud-agent`）每 15 秒轮询账号与沙箱状态。Telemetry 套件包含：
- Telemetry 概览（`/api/admin/v1/telemetry/overview`）：每 5 秒轮询；展示上报指标、错误计数与 `receivedAt` 趋势（空/`1h`/`1d`/`24h` 按 UTC 小时分桶，其余范围含 `7d`/`30d`/`all` 按 UTC 日分桶）。业务成功率与无错会话率均使用显式分母，分母为 0 时显示 `No data`。
- 事件浏览器（`/api/admin/v1/telemetry/events`）：可筛选的事件日志与属性查看器。
- 诊断数据流（`/api/admin/v1/telemetry/diagnostics`）：每 5 秒轮询；后端当前始终查询权威 MySQL（返回 `"mysql"`）。
- 策略与保留设置（`/api/admin/v1/telemetry/settings`）：动态上报策略与数据保留策略配置。

不再支持旧版 `/api/*` 控制台路由。

## 校验

```sh
npm run dev
npm run typecheck
npm run typecheck:tests
npm run lint
npm run test
npm run test:run
npm run test:coverage
npm run build
npm run preview
```

`npm run test:coverage` 强制执行 `vite.config.ts` 中配置的 90% Vitest 覆盖率门禁。

在仓库根目录执行 `bash scripts/bash/contracts/admin_api_contract.sh`，可将真实 Go 管理员处理器生成的响应回放至生产 Front 请求客户端与 Zod schema。Fixture 每次在私有临时目录生成，凭据已脱敏且永不提交。

Docker 镜像由 `Dockerfile` 构建，并通过 Nginx 托管 Vite 构建产物。请勿将管理员会话或注册令牌存入浏览器存储或 URL。

## 本地开发诊断

Front 通过 `src/diagnostics/` 与 `diagnostics-plugin.ts`（由 `VITE_SSH_MOBILE_LOG_RUN_ID` 启用）按需输出本地开发诊断，遵循[本地诊断契约](../docs/agent/runtime-diagnostics.md)。开发查询与进程管理工具不进入运行时打包产物。
