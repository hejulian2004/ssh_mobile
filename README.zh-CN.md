> 最新更新时间：2026-12-24

<p align="center">
  <img src="apps/ssh_mobile_full/assets/app_icon_1024.png" alt="SSH Mobile 图标" width="112" />
</p>

<h1 align="center">SSH Mobile</h1>

<p align="center">
  面向长时间远程会话的跨平台 SSH / SFTP、服务器监控与 AI 辅助运维客户端
</p>

<p align="center">
  <a href="./README.md">English</a> | <strong>简体中文</strong>
</p>

<p align="center">
  <a href="https://github.com/hejulian2004/ssh_mobile/actions/workflows/flutter.yml"><img src="https://github.com/hejulian2004/ssh_mobile/actions/workflows/flutter.yml/badge.svg" alt="Flutter CI" /></a>
  <a href="./LICENSE"><img src="https://img.shields.io/badge/License-Apache_2.0-blue.svg" alt="License: Apache-2.0" /></a>
</p>

SSH Mobile 是一个基于 Flutter 的 SSH / SFTP 客户端，面向 Android、iOS、macOS 和 Windows（并提供不包含原生网络能力的 Web 外壳）。

## 主要功能

- **SSH 终端**支持多会话、跳板机、密码与密钥认证、主机密钥验证、tmux 集成、Android 前台保活、可取消的连接验证与新建终端，以及 Android Keystore 生物识别凭据保护（API 30+）。
- **SFTP 与系统文件**支持上传、下载、预览、编辑、收藏与最近路径、Android SAF 单文件导入导出、Apple 文件预览与保存副本（含 iCloud Drive），以及在 macOS 访达中以只读 File Provider 方式浏览直连 SFTP 服务器。
- **服务器监控与系统管理**可查看性能指标、端口、进程、服务和告警规则，提供系统管理操作以及 Android 原生桌面监控小组件（Jetpack Glance）。
- **AI 辅助运维与云端 Agent**支持 OpenAI 兼容模型服务、流式对话、绑定目标快照且需审批的工具调用、Skills、Playbook 剧本、本地 RAG 检索、MCP 服务接入，以及可选的 HTTPS 网关与隔离 gVisor 沙箱云端 Agent 执行（SSH 凭据保留在本机）。
- **设备间共享与实时媒体**支持加密局域网快传（文字、剪贴板与可断点续传文件传输，以及编译开关控制的蓝牙发现与临时热点）、点对点 WebRTC 屏幕共享（支持直连 QUIC/TCP 信令与中继回退、H.264 硬件优先与 CPU 兜底、涂鸦标注、全屏/旋转及 Android 画中画），以及桌面端键鼠共享。
- **外观、中继与管理控制台**支持可选的液态玻璃视觉风格（OS 26+ 原生 UIKit `UIGlassEffect` / AppKit `NSGlassEffectView`，其他平台回落为 Flutter 着色器），并提供自托管 Go 中继/管理后端与 React 可观测性控制台。

长时间运行的远程任务可放在服务器的 tmux 会话中，客户端断开后仍可继续运行。

## 桌面键鼠共享

在已配对且本机授权的两台 **macOS / Windows** 电脑之间，可通过设备聊天页开启键鼠共享，并在菜单栏或系统托盘中快捷管理。

- **跨屏布局与输入**：可配置目标显示器、共享边缘、边缘映射与回报率（`125` / `250` / `500` / `1000` Hz，默认 `1000` Hz），修改后的布局会镜像并经加密局域网双向同步。支持 Mac 触控板双指滚动，以及 Windows 控制 Mac 时单独轻按 Shift（500 毫秒内松开）发送 `Control + 空格` 切换输入源。
- **局域网优先与可选蓝牙备用**：默认为仅局域网。两端都在设置中选择**局域网优先**后，局域网不可直连时可自动回落至经典蓝牙 RFCOMM，并支持在键鼠共享页或托盘显式发起系统蓝牙配对。蓝牙认证后，双方会通过加密通道交换放行网段内的 IPv4 和 HTTPS 端口并无缝交接回局域网直连（失败时重试间隔从 1 秒递增至最多 30 秒），无需重新授权。
- **后台保活与自动重连**：默认开启。关闭主窗口隐藏到菜单栏或系统托盘后仍会保持连接（防止 macOS App Nap 节流定时器）。遇到网络抖动、蓝牙断链、休眠唤醒、锁屏解锁或显示器热插拔时，按 1 秒至 15 秒的抖动指数退避静默重试，并在局域网发现对端上线时立即唤醒。共享页和托盘会显示重连状态，并提供**立即重试连接**和**停止自动重连**操作；手动停止后暂停自动重连。
- **剪贴板同步与原生拖放**：支持纯文本（最长 262,144 字符）、PNG 图片（最大 32 MiB）和文件的双向临时端到端加密剪贴板同步。按住左键将文件拖过共享边缘后，Mac 和 Windows 会直接接入系统原生拖拽承诺，松手投放到桌面、文件夹或目标应用后才开始传输文件内容（按 `Esc` 可取消；Windows 投放时单个文件最长等待 60 秒）。剪贴板与拖放仍需网络连接。
- **多显示器与轻量模式**：macOS 优先使用外接屏并在热插拔时自动切换（原本正在共享时会在 10 秒内尝试恢复）。Windows 和 macOS 的轻量模式会延后加载完整模式模块与数据库（若剧本正在运行或暂停则保留），同时保持键鼠共享继续运行。

使用与约束详情见 [完整客户端键鼠共享说明](apps/ssh_mobile_full/README.zh-CN.md#桌面键鼠共享) 与 [设备协作包说明](packages/features/feature_device_collaboration/README.zh-CN.md)。

## 本地运行

按 [Flutter 和 Android 工具链配置](gradle/android-versions.properties)以及 [Rust 工具链配置](native/network_core/rust-toolchain.toml)安装对应版本，并准备目标平台的构建工具。

```bash
git clone --recursive https://github.com/hejulian2004/ssh_mobile.git
cd ssh_mobile
# 若已克隆但未拉取子模块，可执行：
# git submodule update --init --recursive
dart pub get --enforce-lockfile
cd apps/ssh_mobile_full
flutter devices
flutter run --no-pub -d <device-id>
```

可选：执行一次 `git config --global submodule.recurse true`，之后 `git pull` 与切换分支会自动将 `native/network_core`、`front` 和 `relay` 子模块同步到主仓库锁定的提交。

在应用内添加服务器配置即可使用 SSH、SFTP 和监控；使用 AI 功能时需配置模型服务；使用桌面键鼠共享时需先在两台 Windows/macOS 电脑间完成配对与授权。

## 文档

- [完整客户端](apps/ssh_mobile_full/README.zh-CN.md)、[设备协作包](packages/features/feature_device_collaboration/README.zh-CN.md)与[构建脚本](scripts/README.zh-CN.md)
- [Android 工具链与插件版本](docs/ANDROID_TOOLCHAIN_VERSIONS.md)
- [中继部署](relay/README.zh-CN.md)、[管理控制台](front/README.zh-CN.md)与[云端 Agent 沙箱](apps/agent_sandbox_server/README.zh-CN.md)
- [模块架构](docs/architecture/MODULE_DEPENDENCY.md)、[屏幕共享](docs/architecture/WEBRTC_SCREEN_SHARING_ARCHITECTURE.md)与[云端 Agent 架构](docs/architecture/CLOUD_AGENT_ARCHITECTURE.md)
- [覆盖率规则](docs/COVERAGE_POLICY.md)与[发布检查清单](docs/RELEASE_CHECKLIST.md)

## 许可证

本项目采用 [Apache License 2.0](LICENSE) 开源许可证；版权与第三方归属声明（含按原 MIT 协议保留的 `third_party/xterm`）见 [NOTICE](NOTICE)。安全漏洞私密披露流程见 [SECURITY.zh-CN.md](SECURITY.zh-CN.md)。
