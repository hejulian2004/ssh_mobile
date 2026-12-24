> 最新更新时间：2026-12-23

<p align="center">
  <a href="./README.md">English</a> | <strong>简体中文</strong>
</p>

# 项目记忆（Project Memory）

`memory_docs/` 存放简洁、已验证、可复用的项目事实，不是变更日志、完整架构规范或测试报告。请仅加载[记忆地图](../.agents/skills/ssh-mobile-maintenance/references/memory-map.md)选中的领域：

- `client/`：Flutter App、Core/Feature 包与 SSH 基础设施；
- `sdk/`：Dart 契约、原生绑定、Rust 运行时与线协议；
- `backend/`：Go 控制面与 Relay；
- `front/`：React 管理控制台。

正式决策与设计保存在 `docs/adr/`、`docs/architecture/` 及专项文档中；代码与测试定义当前行为。业务行为遵循[维护工作流](../.agents/skills/ssh-mobile-maintenance/references/workflow.md)中的测试优先流程。

## 验证与 CI

`scripts/bash/` 与 `scripts/powershell/` 按功能分类镜像对齐。同相对路径的 `.sh`/`.ps1` 须保持参数、环境变量、范围、超时、清理与退出语义一致；使用当前宿主机原生脚本树。

完整本地 CI 与重跑参数归[验证说明](../.agents/skills/ssh-mobile-maintenance/references/validation.md)维护，此处不重复。`full_test.sh` 默认不收集 Flutter 覆盖率。

大型重构、覆盖率变更或发布评审时，在仓库根目录运行四大独立归属门禁：

```bash
bash scripts/bash/coverage/front_coverage.sh
bash scripts/bash/coverage/backend_coverage.sh
bash scripts/bash/coverage/client_coverage.sh
bash scripts/bash/coverage/sdk_coverage.sh
```

每个门禁在其文档规定范围内强制 90% 覆盖率；新手写生产文件还须具备独立测试并达到 90% 文件级覆盖率。原 `coverage_test.sh`/`.ps1` 别名继续保留为客户端门禁别名。范围、Docker 服务与 WSL Flutter 排障方法见 [`docs/COVERAGE_POLICY.md`](../docs/COVERAGE_POLICY.md)。原生 Windows MSI/客户端流程保存在 [`client/current-state.md`](client/current-state.md)，且须保持 WSL/WiX ICE 环境缺口可见。

维护治理见[Skill 与记忆维护](../docs/agent/skill-memory-maintenance.md)。
