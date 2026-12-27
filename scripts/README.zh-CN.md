> 最新更新时间：2026-12-27

<p align="center">
  <a href="./README.md">English</a> | <strong>简体中文</strong>
</p>

# 仓库脚本

请根据实际宿主机选择对应脚本树：

- `bash/` 用于 Linux 与 WSL；
- `powershell/` 用于原生 Windows PowerShell 7。

两棵脚本树采用相同的功能目录布局：`ci`、`coverage`、`contracts`、`e2e`、`terminal`、`platform` 与 `common`。同一相对路径、同名基干的 `.sh` 与 `.ps1` 构成一个维护单元，需同步更新其参数、环境变量、步骤、超时、清理逻辑、退出语义与校验范围。

`powershell/platform/` 包含仅限 Windows 的工具链与 MSI 打包任务，`powershell/common/` 包含共享原生进程运行时。对应的 Bash 目录在出现 Linux 专用脚本前仅保留说明文档。

原生网络质量检查脚本在双平台执行统一的 Rust 格式化、工作区测试与 Clippy 门禁。其中的 coturn 宿主机网络回退测试仅支持 Linux：PowerShell 汇总入口在完成公共检查后会将该步骤报告为显式环境 GAP。

CI 汇总入口为轻薄分发器：`ci/full_test.sh` 与 `ci/full_test.ps1` 加载配对的配置、运行时、执行器、App 与工作区/服务辅助模块。每个辅助文件按功能与职责内聚控制在 500 行审阅上限以内，禁止按编号拆分（`part_01`、`file_01`）或无意义的过度拆分。跨宿主机保留一致的任务名、参数、超时、清理与退出状态。何时执行 `bash scripts/bash/ci/full_test.sh` 或其 PowerShell 对应脚本由 `.agents/skills/ssh-mobile-ci/SKILL.md` 规定（仅作可选的手动/排错全量套件；日常 PR 依赖本机聚焦检查与 GitHub Actions）。

`--platform-only` 与 `-PlatformOnly` 选择当前 CI 宿主机负责的构建及其 Dart、Flutter 和 Cargo 依赖准备。Bash 选择 `android-build`，PowerShell 选择 `windows-build`。依赖已安装时可使用 `--no-bootstrap` 或 `-NoBootstrap`。

托管 CI 将带 Gradle 缓存的 Android JVM/Widget 测试（`android-unit-tests`）与完整 APK 构建（`android-build`）拆分，按 OS 目录触发平台构建（添加 `ci:platform-build` 标签、`main` 基线或 `force_full` 触发四端；合并后通过 `.github/workflows/release.yml` 发布），并将 Full App 单元测试拆分到 6 个 Ubuntu 分片及仅限 Linux 的 Golden 基线上运行。`android-build` 复用 Cargo release 与 Gradle 缓存，并回收未使用的 .NET/Haskell 工具链。

`native-linux-build` 对每个提交构建一次 Linux FFI 动态库并上传其 Cargo release 依赖与指纹。Linux SDK/Feature/App/E2E 消费方依赖该产出任务，并通过 `.github/actions/restore-native-linux` 恢复同一提交的产物；该 action 会校验 revision/校验和、恢复构建脚本权限，并保留 Cargo 的编译器与配置检查。其他平台与 Android ABI 仍保持独立构建目标。此机制只复用编译产物，不复用测试结果：各消费方仍须运行现有测试与覆盖率门禁。

`e2e/online_e2e.sh` 与 `e2e/online_e2e.ps1` 是面向外部部署环境的显式门禁，仅限手动运行，不会启动 Compose 或进入日常 CI 汇总。

## 页面与导航冒烟测试

安装工作区依赖后，在仓库根目录运行 Full App 页面与导航冒烟测试：

```sh
dart run tool/page_smoke.dart --list
dart run tool/page_smoke.dart
```

运行器会发现 Full App 与客户端 Feature 包中的 widget 测试文件，使用宿主机 Flutter SDK 逐包执行，报告失败包并在任意套件失败时以非零状态退出。命名路由测试覆盖 App Shell，Feature 测试覆盖从文件浏览器打开 SFTP 预览与编辑器等交互。覆盖范围遵循既有 widget 测试；系统文件选择器、签名应用、线上服务、原生崩溃及其他设备专属行为需另行验收。

## 本地开发诊断

运行时输出与 Agent 查询遵循[本地诊断契约](../docs/agent/runtime-diagnostics.md)。App 组合根通过公共 Core 日志契约注入 `app_diagnostics`；Feature 依赖保持不变。开发工具负责管理启动的进程与文件查询，运行时包永不导入它们。
