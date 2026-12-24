> 最新更新时间：2026-12-24

<p align="center">
  <a href="./README.md">English</a> | <strong>简体中文</strong>
</p>

# SSH Mobile Network Native

本 Dart FFI 包构建并打包来自 `native/network_core` Git submodule（`hejulian2004/ssh_mobile_network_core`，统一 C 头文件 `include/ssh_net_sdk.h`）的 Rust `network-ffi` crate，暴露托管的 `NativeNetworkRuntime`，用于发送带版本的 Protobuf 命令并将原始 Protobuf 事件流回传至 Dart。

`NativeNetworkProtocol.startRealtimeSessionCommand(screenVideo: true)` 会设置本地 Network V2 字段 3，以在 Offer 前请求 H.264 屏幕轨道协商；默认省略该字段并保持普通 Realtime 命令字节不变，此标志不会绕过显式屏幕共享同意门禁。

因 Rust 轮询调用可能阻塞，原生事件轮询运行在辅助 isolate 上。运行时释放会先通知辅助 isolate 停止并等待其退出，然后才销毁 Rust 句柄。

`NativeNetworkProtocol` 保持稳定静态 API，内部按职责拆分为命令信封编码、事件信封分发、Peer/环境映射、Delivery/Transfer 映射、Realtime/SSH Stream 映射及有界 FFI 值校验，不改变线协议 tag 或暴露原生资源。

当前 Network Protocol V2 运行时支持固定 Ed25519/X25519 公钥的对端注册、按对端 `PathManager` 选路、认证 Quinn 会话、经审批与校验的文件接收、取消、进度/完成事件、原生 WSS Relay 数据面，以及运行在当前 `ConnectionSession` 上的 WebRTC Realtime 路由。`RealtimeIoDriver` 拥有各 WebRTC UDP 套接字并在 `RuntimeTaskSupervisor` 下驱动无 I/O ICE/DTLS/SRTP/SCTP/DataChannel 与超时泵。Rust 始终拥有全部长生命周期网络状态、套接字、WebRTC 对端与 Relay 数据帧；不支持的命令或路由显式返回错误。

每条已认证传输连接创建唯一的 `ConnectionSession`（全新 `SessionId` 与 Noise 根密钥）；传输丢失即销毁，Delivery/Transfer 业务状态在其上方保留并在新连接恢复。桌面键鼠共享租约将临时 IPv4 与 HTTPS 端口放入绑定代次的票据供 App 侧证书校验，仅活跃蓝牙发起方可提交已验证票据尝试直连，输入、地址交换与有序交接均留在 Rust。

## Network Protocol V2 契约

- Network Protocol V2 是唯一活跃的原生 SDK/数据契约；Relay Bootstrap V1 仍属独立注册/版本域。
- `NativeNetworkRuntime` 仅向 Dart 暴露类型化操作状态，隐藏原始 FFI 整数。
- `startRealtimeSession`、`stopRealtimeSession` 与 `sendRealtimeSignal` 仅暴露稳定 ID、revision、枚举与有界字节载荷，并携带 native-authoritative `generation`（绝不用信令 `revision` 替代）。
- `createRealtimeMediaEndpoint` / `releaseRealtimeMediaEndpoint` 为不透明屏幕媒体端点的附加生命周期控制，校验预期 Realtime 代次并保留类型化错误分类；采集缓冲、H.264、解码输出、RTP 与渲染资源永不跨 Dart FFI 或事件流。
- 伴随的纯原生 C ABI 使用绑定代次的不透明 owner token 在平台采集/解码 Owner 与 Rust 间传递编码 H.264 与控制操作，未在本 Dart 包中声明。
- Delivery 应用层确认使用当前 `ConnectionSession` 的 Session ID、Channel ID 与 Message ID；恢复 epoch 由原生 Delivery 维护，`SessionBoundOrdered` 同样由原生层保证按序投递。
- 全部原生后台任务由 `RuntimeTaskSupervisor` 拥有，根取消作用域拥有运行时任务，各 `ConnectionSession` 拥有可取消子组；`stop()` 取消根作用域、关闭 Relay/WebRTC/QUIC 并等待全部已登记任务退出。
- 应用载荷加密归 `ConnectionSession` 拥有，无逐消息加密模式开关，始终应用 E2EE；Relay 仅看到密文。
- NAT 穿透与 Quinn 复用同一原生 UDP 套接字。可选 STUN 通过 `SSH_MOBILE_STUN_SERVERS=host:port,...` 配置；WebRTC TURN 通过 `SSH_MOBILE_TURN_SERVERS`（或 `SSH_MOBILE_TURN_URL`）、`SSH_MOBILE_TURN_USERNAME`、`SSH_MOBILE_TURN_CREDENTIAL` 配置（`SSH_MOBILE_TURN_RELAY_ONLY=true` 禁用直连 ICE 候选）。
- 运行时释放顺序为 `Running -> Stopping -> Stopped -> Destroyed`；原生事件采用独立的 Result、Control、Data 有界通道。`boundLocalPort` 仅作只读诊断暴露。LAN WebShare 仅支持 HTTPS。

## 支持的构建目标

- Windows：x64、arm64
- Android：arm64、x64、armv7
- iOS：arm64 真机、arm64 模拟器、x64 模拟器
- macOS：arm64、x64
- Linux：arm64、x64

构建 hook 使用 `cargo --locked`，需要提前安装目标 Rust target（Android 需 NDK）。macOS/iOS 经 Xcode 构建时将解析到的 Cargo 目录与目标 OS 版本传给 Cargo；缺少 `DEVELOPER_DIR` 时使用 Flutter 解析到的 Xcode 工具链查找 iOS SDK。

## 验证

在本包目录运行：

```sh
dart analyze
dart test
```

在 `native/network_core` 运行：

```sh
cargo fmt --all -- --check
cargo test --workspace --locked
cargo clippy --workspace --all-targets --locked -- -D warnings
# 在 127.0.0.1:3478 监听 coturn 时：
cargo test -p network-webrtc --locked -- --ignored relay_only_drivers_exchange_data_channel_payloads
```

## Package contract

- 职责：提供 Rust `network-ffi` 的 Dart FFI facade、native asset hook 和 Network Protocol V2 绑定。
- 不负责：Feature 业务、App Shell 生命周期、数据库或第二套 Dart 网络协议实现。
- Public API：`package:ssh_mobile_network_native/ssh_mobile_network_native.dart`。
- 依赖：Dart FFI、`code_assets`、`hooks` 和 Rust `native/network_core` 构建产物。
- 数据库：不拥有数据库，也不持久化配对凭据、Token 或业务历史。
- 生命周期与资源 Owner：调用方拥有 `NativeNetworkRuntime`；必须先停止 helper isolate，再销毁 Rust handle，并保持 stop/destroy 幂等。
- 测试命令：`dart analyze`、`dart test`、Cargo format/test/clippy 检查。

## 本地开发诊断

运行时输出与 Agent 查询遵循[本地诊断契约](../../../docs/agent/runtime-diagnostics.md)。App 组合根通过公共 Core 日志契约注入 `app_diagnostics`；Feature 依赖保持不变。开发工具负责管理启动的进程与文件查询，运行时包永不导入它们。`createRuntime` 的可选 `NativeDiagnosticOptions` 参数按原生运行时拥有本地输出，不改变 Network Protocol V2 命令/事件。
