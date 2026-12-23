> 最新更新时间：2026-12-23

<p align="center">
  <a href="./README.md">English</a> | <strong>简体中文</strong>
</p>

# realtime_media_windows

`realtime_media_windows` 是公共 `realtime_media` 端点生命周期的 Windows 平台适配器，将 App Shell 的原生端点租约后端与 Windows 平台 Owner 组合。原生 Owner 实现了面向显示器/窗口源的 Windows Graphics Capture、Media Foundation H.264 发送采集工作线程，以及拥有原生 Flutter 纹理的接收解码器。默认 `automatic` 模式优先硬件 H.264、不可用时回退软件 H.264；显式 `cpu` 模式不改动原生媒体 ABI 或编解码协商。

Dart 侧刻意不携带帧字节、编码数据、原生地址或 GPU 缓冲；MethodChannel 仅传有界端点标识、源元数据、不透明纹理 ID、生命周期操作与低频无载荷统计。原生插件缺失或不支持会作为类型化失败返回，绝不伪造软件回退。

App Shell 通过绑定代次的不透明原生 owner token 将端点登记至既有 `NetworkRuntime`，不传递 Dart 运行时指针；高频率 H.264 推拉路径完全保留在原生层。同一 token 支持无载荷 `requestKeyframe`、`resetDecoder` 与有界 `applyAdaptation`（码率通过 MFT 应用、帧率受采集状态约束、分辨率变更须显式 stop/release/recreate）。释放顺序为先解除平台绑定并关闭，再释放原生端点租约。

采集与接收端均复用 Flutter 既有 COM apartment。硬件编码器遵循 Media Foundation 异步事件并使用 SDP 协商的 Baseline H.264 Profile；显式 CPU 采集使用独立 WARP 设备与同步软件 MFT，无需独立 GPU。BGRA/RGBA 回读对奇数窗口尺寸最多复制 1 行/列补齐 NV12 色度块（源尺寸变化检测仍用原始尺寸）。针对静态窗口仅产出单帧的特性，采集 Owner 缓存最新 NV12 快照并在静默期以 5 fps 重编码发送，保证解码启动与关键帧恢复。

`test/windows/hardware_h264_encoder_probe.cpp` 与 `test/windows/hardware_h264_decoder_probe.cpp` 使用固定合成纹理/码流验证编解码、奇数补齐（`--odd`）、静默重编码（`--repeat`）、CPU WARP/PixelBufferTexture（`--cpu`）、裁剪尺寸（`--cropped`）、延迟注销安全（`--defer-unregister`）及停止期帧租约保护（`--retain-frame`）；解码计数仅在 Flutter 实际取走帧描述符时递增。

## 当前阶段边界

已实现 runtime owner-token 桥接、显示器/窗口采集生命周期、Media Foundation H.264 发送入口以及硬件/CPU 接收表面 Owner。硬件可用性与 Windows E2E 仍为独立验收门禁，能力缺失或过期时一律 fail closed。

## 验证

```sh
flutter analyze --no-pub
flutter test --no-pub
```

构建 Windows Full App 后，可从仓库根使用 CMake 构建并运行原生探针：

```powershell
cmake -S packages/infrastructure/realtime_media_windows/test/windows -B apps/ssh_mobile_full/build/native-probes -A x64
cmake --build apps/ssh_mobile_full/build/native-probes --config Release
./apps/ssh_mobile_full/build/native-probes/Release/encoder_probe.exe --cpu --odd
./apps/ssh_mobile_full/build/native-probes/Release/decoder_probe.exe --cpu --retain-frame --defer-unregister
```

使用 `decoder_probe.exe --automatic` 可用固定软件编码样例验证默认硬件优先接收策略；去掉 `--cpu` 检查硬件编码，去掉 `--odd` 检查偶数尺寸，添加 `--repeat` 检查静态源路径。
