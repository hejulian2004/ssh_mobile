> 最新更新时间：2026-12-23

<p align="center">
  <a href="./README.md">English</a> | <strong>简体中文</strong>
</p>

# realtime_media_android

`realtime_media_android` 是公共 `realtime_media` 端点生命周期的 Android 平台 Owner。Kotlin 拥有 `MediaProjection`、带类型前台服务、选定的 H.264 `MediaCodec` 实例与 Flutter `SurfaceTexture` 资源；轻量 JNI 桥接调用既有的仅限原生 owner-token ABI，编码后的 H.264 数据永不进入 Dart。

Dart MethodChannel 仅传输有界端点标识、源元数据、投影/生命周期命令、不透明纹理 ID、低频计数与归一化涂鸦路径快照。引导浮窗使用 `SYSTEM_ALERT_WINDOW`（不拦截触摸，随采集前台服务移除，拒绝权限不影响采集）。不暴露任何运行时指针、原始/编码帧、`Uint8List` 媒体 API 或 Surface 句柄。默认使用 `automatic` 模式（H.264 硬件优先、软件兜底），显式 `cpu` 模式保留系统录屏授权、清理语义与原生帧路径；未知模式与不可用编解码器返回类型化错误。API 34+ 通过 `MediaProjectionConfig.createConfigForDefaultDisplay()` 默认选择主屏幕并保留系统同意框；离开共享页不会释放授权或前台服务。每个失败候选在尝试下一个前须确认释放。

绑定代次的 owner token 同时携带无载荷 `requestKeyframe`、`resetDecoder` 与有界 `applyAdaptation`（码率/帧率直接应用，分辨率变更须显式 stop/release/recreate；内容旋转沿用下方投屏缩放路径）。

编码器维护最大 64 KiB 的 SPS/PPS 缓存，统一规范为 Annex-B，在完整 CSD+IDR 被原生 `pushH264` 接收（返回 `0`）前丢弃 P/delta 帧。接收端每次收到有效参数集更新（含随 IDR 携带）都会重新锁定恢复门禁，先回放 codec-config 再重检 IDR。解码器仅从 Annex-B 接入单元学习 CSD，跨 `flush()` 保留，输入背压下最多缓冲 1 帧并在 reset 时清空。

`DecoderOutputPump` 独立于新输入异步轮询解码输出（即使静态画面仅输出 1 帧也能响应）。`DecoderPresentationGate` 将渲染与解码分离：Activity 不可见时继续解码并只保留最新帧，可见时仅在 Flutter 消费上一帧后才提交下一帧，防止 Surface 队列阻塞。

远端视频播放使用独立的原生 `mediaPlayback` 前台服务及局部 Wake/Wi-Fi 锁，借用既有原生端点/运行时而不新建 Flutter 后台引擎或释放 SSH 锁。服务就绪前不挂载解码器，服务实例 epoch 隔离延迟销毁回调，进程被杀后不自动重启。

解码尺寸统计取当前输出格式的有效裁剪矩形，使竖屏/横屏切换能正确缩减对应维度。内部 encoder/decoder/teardown 扩展共用同一 `AndroidMediaOwner` 锁与 token。纯逻辑泵、H.264 门禁、单帧缓冲、投影租约、渲染背压、裁剪校验与前台就绪竞争均由宿主 JVM 单测覆盖；Activity 观察、缩放、播放服务与电源锁包装须通过 Android 真机验收。

## 投影租约与清理

系统授权后插件等待前台服务就绪回调再获取 `MediaProjection`（Android 强制顺序）。每次用户授权为一次性 `ProjectionLease`（`granted -> consumed -> released`），`consumed` 仅允许调用一次 `createVirtualDisplay()`。正常停止先释放 VirtualDisplay、codec 与 surface，再注销回调并调用 `MediaProjection.stop()`；若 `stopCapture` 返回 `cleanup_deferred`，租约留在原 Owner 以便重试。捕获尺寸变化（API 34+ `onCapturedContentResize` 或显示尺寸监听）在同一租约内重建 codec/surface 并调整 VirtualDisplay 大小，保持序列号与时间戳连续，绝不二次创建 VirtualDisplay。

App Shell 跨路由复用单个 `AndroidRealtimeMediaBackend` 串行化投影准备，避免异步路由销毁影响后续授权。

## 当前阶段边界

已实现确定性的 MediaProjection/MediaCodec/Texture Owner 生命周期与原生 owner-token 桥接；权限、投影撤销、硬件能力、旋转/后台与双设备 E2E 仍需真机验收。

## 验证

```sh
flutter analyze --no-pub
flutter test --no-pub
```

`test/android/DecoderSingleFrameProbe.java` 与 `test/android/EncoderCapabilityProbe.java` 为独立设备诊断探针（使用 `android.jar` + D8 打包后通过 `app_process` 运行），用于检查软件解码器缓冲与 `MediaCodecList` AVC 编码器能力，不读取用户数据也不代替完整渲染验收。
