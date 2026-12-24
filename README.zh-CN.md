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

SSH Mobile 是一个基于 Flutter 的 SSH / SFTP 客户端，支持 Android、iOS、macOS、Windows 和 Web。

## 主要功能

- **SSH 终端**支持多会话、跳板机、密码与密钥认证、主机密钥验证及 tmux。
- **SFTP 文件管理**支持上传、下载、预览、编辑和收藏路径。
- **服务器监控**可查看性能、端口、进程和服务。
- **AI 辅助运维**支持 OpenAI 兼容模型服务、流式对话和需要审批的工具调用。
- **设备间共享**支持加密文件传输和屏幕共享。

长时间运行的远程任务可放在服务器的 tmux 会话中，客户端断开后仍可继续运行。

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

可选：执行一次 `git config --global submodule.recurse true`，之后 `git pull` 与切换分支会自动将 `native/network_core` 同步到主仓库锁定的提交。

在应用内添加服务器配置即可使用 SSH、SFTP 和监控。使用 AI 功能时需配置模型服务。

## 文档

- [完整客户端](apps/ssh_mobile_full/README.md)与[构建脚本](scripts/README.md)
- [Android 工具链与插件版本](docs/ANDROID_TOOLCHAIN_VERSIONS.md)
- [中继部署](relay/README.zh-CN.md)与[管理控制台](front/README.md)
- [模块架构](docs/architecture/MODULE_DEPENDENCY.md)与[屏幕共享](docs/architecture/WEBRTC_SCREEN_SHARING_ARCHITECTURE.md)
- [覆盖率规则](docs/COVERAGE_POLICY.md)与[发布检查清单](docs/RELEASE_CHECKLIST.md)

## 许可证

本项目采用 [Apache License 2.0](LICENSE) 开源许可证；版权与第三方归属声明（含按原 MIT 协议保留的 `third_party/xterm`）见 [NOTICE](NOTICE)。安全漏洞私密披露流程见 [SECURITY.md](SECURITY.md)。
