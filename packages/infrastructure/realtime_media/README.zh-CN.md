> 最新更新时间：2026-12-23

<p align="center">
  <a href="./README.md">English</a> | <strong>简体中文</strong>
</p>

# realtime_media

`RealtimeMediaCodecMode.automatic` 为默认策略：原生平台 Owner 优先尝试 H.264 硬件编解码器，不可用时回退软件 H.264。显式 `hardware` 与 `cpu` 保留给内部调用方与设备探针。策略在端点租约上不可变，发送与接收端独立选择，应用 UI 不暴露编解码切换开关。所有路径均保留用户同意、加密传输、有界队列与不透明原生渲染。

`realtime_media` 拥有不透明原生屏幕媒体端点的 Dart 生命周期契约。它属于基础设施层，不拥有 `NetworkRuntime`、WebRTC 对端、信令、网络套接字、采集、编码、解码或渲染实现。

公共 API 仅包含端点/会话标识、生命周期、采集源选择元数据、渲染器能力与不含载荷的统计快照。统计通过低频 `readStats` 快照读取（非媒体流）；有界 QoS 计数与自适应决策仅为元数据，原始帧或编码帧永不跨越本包 Dart API。

可选 `RealtimeMediaKeyframeBackend` 暴露绑定代次的 `requestKeyframe` 与 `resetDecoder` 命令（不含帧载荷），仅供原生 Owner/WebRTC 执行有界 codec/RTCP 恢复。

可选 `RealtimeMediaAdaptationBackend` 向原生 Owner 传递一条有界的码率/帧率/分辨率决策。码率与帧率可在不改动固定 3 帧队列的情况下生效；分辨率变更须显式 stop/release/recreate。`RealtimeMediaAdaptationController` 提供滞后控制：拥塞持续 3 秒降级一档，健康状态（丢包/RTT/队列）持续 10 秒恢复一档，仅保留有界目标与时间戳。

`RealtimeMediaStats` 为低频无载荷快照。屏幕视频 RTP 的 `packetsLost` 在单一端点代次内单调递增：原生层在 128 包乱序窗口内暂存缺失序列号，仅对滑出窗口的丢包最终确认，防止迟到乱序拉低累计值；新端点代次从 0 开始。Dart 自适应控制器对低于基线的新样本按 0 增量重定基线，避免误判为丢包突发。

## 所有权与释放

`RealtimeMediaSessionController` 拥有其端点租约，按以下顺序释放：解除原生源/Surface 绑定 → 释放原生端点租约 → 标记渲染能力已释放。`stop()` 在原生清理成功后进入幂等终态，`dispose()` 为其别名（可在 `start()` 前安全调用）。首次终态调用立即关闭控制器接受新工作，等待在途获取回收并向并发调用共享清理结果；可重试的原生清理失败会保留租约并允许后续重试。新获取的晚到端点在清理前登记，确保可重试。租约绑定 realtime ID、peer ID、generation、方向与本地编解码模式，禁止跨代次复用。

Feature 仅通过注入的业务端口发起操作并释放自己的操作/订阅，绝不释放 App 拥有的网络运行时或原生句柄。

平台准备所有权位于本契约之外（Android App Shell 跨路由串行化单次投屏准备，Android 专有 `abandon`/`cleanup_deferred` 细节不进入通用媒体 ABI）。App Shell 原生适配器原样转发 `network_sdk` 的 `RealtimeSessionToken` 代次，拒绝用信令 revision 替代。Windows 侧通过独立的 `realtime_media_windows` 基础设施包实现本契约，采集缓冲、H.264 数据、解码器状态与纹理均保留在原生层。

## 验证

```sh
flutter analyze --no-pub
flutter test --no-pub
```
