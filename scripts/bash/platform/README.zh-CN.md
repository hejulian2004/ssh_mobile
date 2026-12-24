> 最新更新时间：2026-12-23

<p align="center">
  <a href="./README.md">English</a> | <strong>简体中文</strong>
</p>

# Bash 平台脚本

该镜像分类目录预留用于平台专用的 Bash 任务。当前的 Windows 工具链与 MSI 打包脚本位于 `powershell/platform/`。

- `sync_and_debug_desktop.sh`：通过 SSH+Git 将本地 macOS 改动同步到远端 Windows checkout（默认 `vcc-h`，`D:\coding\ssh_mobile`），并行构建 macOS 与 Windows 桌面端应用，并可选启动应用或探测跨网段连通性（`--launch`、`--probe`）。
