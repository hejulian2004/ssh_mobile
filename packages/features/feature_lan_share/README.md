最新更新时间：2026-12-19

# feature_lan_share

## 放行网段

默认放行 `10.0.0.0/8`、`172.16.0.0/12` 和 `192.168.0.0/16`。设置页可保存
1 到 8 个互不重复的 IPv4 网段。前缀长度为 8 到 32 位，地址须与网络边界对齐。
清空或损坏的存储值会恢复默认范围。

手动添加的网段可以包含 VPN、覆盖网和公网单播地址。只添加你信任的网络。
编辑网段不会扫描网段或授权设备。键鼠共享仍需校验配对、直连权限和本机授权。
原生输入还会检查当前网卡的直连范围和已绑定设备的确切直连地址。

## 附近分享

`LanShareModule` 可接收 `LanShareNearbyDiscoveryPort` 和可选的
`LanShareNearbyNetworkPort`。未注入发现端口时仅提供局域网扫描。
注入后，两个发现开关并排显示，结果共用一个列表。仅已验证的设备合并附近标记。
点「蓝牙发现」后，
设备页借用一次最长 120 秒的扫描与广播窗口。离开设备页或应用进入后台即停止。
仅保留最近 30 秒内最多 32 个候选。临时热点由模块另行管理，发现结束后可继续传输。

广播只使用服务 UUID。附近设备可通过只读 GATT 读取临时标识、关联摘要、显示名、
系统类型、最多四个私网 IPv4 和 HTTPS 控制端口。选择后才向候选地址发送带本次
nonce 的 `GET /api/lan/nearby`。响应中的设备 ID 和 TLS 证书必须匹配关联摘要。
已配对设备还要通过存储的证书和本地直连授权校验，新设备继续走双向 PIN。
附近标记不会授予信任或令设备上线。切换 Wi-Fi 后需要重新开启蓝牙发现。

回归入口为 `flutter test test/services/lan_nearby_control_test.dart test/services/lan_nearby_test.dart test/services/lan_nearby_network_test.dart test/presentation/lan_share_device_list_test.dart`。

收到并成功保存的文字或剪贴板消息，以及传入文件申请和传入传输的终态，会发布不含正文和路径的通知事件。Feature 不调用系统通知插件；App 决定是否展示，点击不会自动接受传输。

mDNS 发现使用已解析的有效 IPv4，不能把 canonical hostname 当作 HTTPS 地址。
仍有效的 UDP/手动端点观察优先于同一设备其他网卡的 mDNS 地址；过期或移除后允许
重新发现。设备配对邀请和 PIN 验证都禁止重复连接，并提供终止入口；终止关闭该
操作的 HTTP 连接、使迟到结果失效，不移除已有 Trust 或释放 App Runtime。

设备列表将在线状态与配对状态分别展示，并按显示名称、再按 peer id 固定排序。
发现心跳只会刷新 lastSeen，不能带动卡片换位。当前发现、已连接控制通道或 native/Relay
在线观察可提供在线证据；旧配对记录本身不能证明在线。已配对设备离线后仍显示
已保存别名和最近上线时间（本地观测的非在线→在线时间，持续在线时不随心跳刷新），
首次没有观察记录时显示“未知”。这些非秘密信息使用
现有 `LanPairingMetadata`，不恢复保存的 IP/端口为可用路由。

Windows 和 Android 共用设备卡片：点击保留聊天/配对导航，长按、右键或更多按钮
可确认解除配对。解除配对先使进行中的认证失效并释放控制连接，再通过唯一 native
registry 删除信任与 peer，清理展示元数据及当前发现项；聊天历史保留，不屏蔽以后
重新扫描和重新配对。

LAN Quick Share 的独立 Feature Package。当前开发阶段只接受破坏性的
`LAN Control Protocol V2`：负责设备发现、配对、capabilities、authenticated
control HTTP、WSS Relay enrollment/编排、Web Share、传输历史和非秘密配对元数据。
二进制附件只有 Native `Network Protocol V2 Transfer` 一条正式数据面；按照 V2 控制面
决定，文本和剪贴板使用 authenticated HTTPS + application E2E。Android 可以选择
单个系统文档，先按块复制进沙箱，再交给这条发送路径；沙箱里的文件也可以按块导出
到用户选择的文档。复制按现有存储 Owner 独占预留文件并检查剩余空间，读取授权在
交给普通发送路径前释放。原生返回受理时文件仍保留，供后续异步读取和历史重试；
沿用沙箱七日清理。复制失败或 Module 关闭不留下未提交的部分文件。导出拒绝符号
链接逃逸，所有失败均中止目标写入。选择期间关闭页面会回收迟到的文档资源。
对端提供的 `localPath` 仍然忽略。其它平台继续使用路径选择器。

## 边界

- 只通过 `app_core`、`app_ui`、`network_sdk` 及本包定义的
  Port 使用 App 设置、日志、数据保护、网络和 Relay 能力；`network_sdk` 只提供
  Flutter 客户端契约和 canonical 网络模型，不拥有传输实现；本 Feature 不再维护
  本地网络模型桥接。页面只依赖本包 ViewModel：发现地址和传输结果由应用层转成
  `LanUiOutcome`，页面不导入 `network_sdk` 或 `LanDiscoveryService`。
- `LAN Control Protocol V2` 与 Native `Network Protocol V2` 版本域独立。LAN Control
  不得推动 Native wire schema 升级或恢复旧 V1/V2 双栈、旧 pairing migration、
  compatibility adapter 或 HTTPS binary fallback。
- 不依赖 SSH、其他 Feature 的实现或 App 的 `/src/` 路径。
- `LanShareModule` 独占 `lan_share.db`、历史 Repository 和接收器资源；App
  Shell 创建并注入 App Scope NetworkIdentity、NetworkRuntime 和共享 NetworkFacade，
  只负责配置是否激活接收器。
- Full App 启动时关闭自动接收；`LanShareFeatureScope` 在首次页面进入时激活共享
  接收器。`startReceiverOnInitialization` 控制自动监听，显式激活仍可使用网络。
  `ensureRelayEnrollment()` 只准备安全存储 enrollment 门禁，不创建网络身份或 TLS。
  全局配对宿主可通过 `initializeReceiver: false` 仅订阅已激活接收器的邀请。
- 设备聊天页顶栏可以通过注入的 `LanShareScreenSharePort` 发起
  screen-share secondary action。该 Port 只表达 `canShareWith`、
  `canReceiveScreenShareFrom` 和 `startScreenShare`；LAN Feature 不导入
  `feature_screen_share`，也不创建 Realtime session 或路由。
- `canReceiveScreenShareFrom` 是 incoming global host 的独立 trust/self/
  platform capability，不得用 outgoing `canShareWith` 代替。
- `LanReceiverCoordinator` 负责 LAN listener、discovery、pairing 和 ViewModel
  生命周期，借用 AppRuntime 的共享 Facade；它不得创建、启动、停止、释放或重新
  配置 NetworkRuntime/native handle。其内部 `LanRelayCoordinator` 独占 enrollment、
  credential refresh、Relay 事件订阅和有限重连状态机，只借用 App Shell 注入的
  Facade，并通过纯 Dart `LanRelay*Port` 借用 endpoint、日志、enrollment 和 capability，
  绝不停止或释放 App Scope Runtime。
- Trust、Discovery、Reachability、Route Availability 和 Relay
  Enrollment/Authorization 是五个独立状态域。Trust Record 只保留完整双向凭据和
  pinned identities；Discovery endpoint 与 runtime-generation native port 只保留在
 运行时快照。Local PIN trust 默认只有 `localDirect`，Relay authorization 必须显式
  授予并独立于本机 Relay enrollment。
- 数据库只保存传输历史和不含密钥、Token 的配对元数据；密钥、PIN、Bearer
  Token 和 Relay 凭据继续由安全存储边界管理。
- Native/WebShare 控制请求使用一次性租约，pending 与 active 共用并发上限；
  重放、重复元数据和中途失败都不得留下无 owner 写入。桌面导出通过
  目录选择和流式复制完成，不整体加载大文件。
- TLS context 与静态 X25519 密钥首次创建为单飞操作，TLS cache 绑定唯一
  device ID；TLS 证书生成在工作 isolate 执行，安全存储操作保留在平台 isolate。
  所有 LAN 客户端端点用结构化 URI 构造、固定证书并关闭自动重定向。
  重复广播会先收敛旧 mDNS/UDP owner，旧 socket 回调不得读取新代次数据。
- LAN HTTPS 控制端点与 native QUIC/TCP 文件端点使用独立端口。Receiver 让 native
  绑定系统分配端口，再通过 mDNS/UDP、受认证 capabilities 和新二维码字段发布；
  发送端不得把 `LanDiscoveredPeer.controlPort`（HTTPS）复用为 native 文件传输端口。
- 每一代 Receiver native runtime 在发布 native 端点前，必须从安全存储恢复所有
  仍有效且同时具备 32 字节 Network Identity/X25519 公钥的配对对端；缺失或畸形
  记录 fail closed，不得注册或覆盖 pinned identity；需要新一轮受认证 V2 pairing。
  配对成功由 Coordinator 主动刷新并注册，不依赖 LAN 页面是否已创建。
- `LanNativePeerRegistry` 是唯一的 Trust → `registerPeer` / 显式 unpair →
  `removePeer` 同步 Owner。Trust restore 使用 `endpointAddress=''`；Discovery
  只更新动态 direct endpoint，离线或 route loss 不删除 trust。Coordinator 持有
  稳定的传入文件 offer 广播流，并在 Facade 代际变化时替换其内部订阅；UI 不绑定
  某一代 native runtime。
- 二进制 image/video/audio/file 统一使用 Network V2 Transfer；不提供
  `POST /api/lan/upload` 或 HTTP binary fallback。按照 V2 控制面决定，已配对的文字和
  剪贴板使用 authenticated HTTPS + application E2E，不提供明文或逐消息加密开关。
- Relay 设置页只接收当前会话的 enrollment Token；Token 不进入偏好设置、数据库、
  日志或导出。Relay origin 可持久化，但更换 origin 会先断开旧 socket 并清除旧
  enrollment。原生层只保持一个 Relay socket，直连优先、Relay 兜底；断线按
  服务端 `retry_disposition` 重连（`retryAfter` 用建议秒数、`credentialExpired`
  静默刷新凭据、`noRetry`/`identityConflict` 终止），默认 `1/2/4/8/16/30` 秒
  指数退避最多六次，传输历史记录实际的 Direct/Relay 路线。
- Wave 1 中唯一的数据面配置仍走现有 `ConfigureRuntime`，该入口会无条件初始化直接
  QUIC/TCP 基础设施；QUIC-free WSS-only 数据面路径推迟到后续协议能力切换（Wave 2），
  当前并不存在。`NetworkCapability.runtime` 只表示 native command-worker handle
  存在，不代表 WSS 数据面已独立配置。

## 本地地址选择与配对路由

- 可选 `LanShareDiscoveryBridgePort` 由 App Shell 注入，由 Discovery 广播生命周期
  激活、停止和最终关闭。平台适配器只发布 discovery-only peer 与临时端口映射，
  不建立 Trust，不改变 PIN/TLS/原生身份认证。UDP PONG 回复实际来源端口，适应 NAT；
  普通 UDP 不把 loopback 来源当作可连接的对端，loopback 端点只由拥有映射的适配器发布。
- 配对/announce 返回保留实际联系的控制端口；远端内部端口不能覆盖端口映射。
  Native capabilities 仍先验证配对证书和静态身份，再通过该 Port 解析 native 端口；
  映射失效返回 noRoute，不猜测端口或降级 HTTPS 文件传输。

- WebShare Automatic 只按 Feature 定义的地址选择 Port 选址，不依赖
  `NetworkInterface.list()` 顺序。candidate 带有当前 IPv4、接口名和仅本次使用的
  `interfaceIndex`；接口索引不持久化。显式 override 仅在地址仍属于当前 eligible
  candidate 时有效，stale override fail closed，不静默退回 Automatic。
- Windows route/interface API 和 FFI 由 App composition root 选择并注入，Feature
  不检查 Windows 平台或依赖 Windows 类型。Windows 按接口聚合 IPv4 default routes，
  使用 route metric + interface metric；同接口重复最低 routes 等价，跨接口并列或
  被选接口有多个 IPv4 时要求手动选择。无 eligible route 时，仅一个候选可回退；
  route 查询失败不执行回退。其他平台只在候选唯一时自动选择。网页快传遇到多个
  地址时打开现有地址选择器，选定具体地址后继续启动会话；只提示文案而不打开
  选择器是不完整的。
- QR 永不发布 loopback。地址无法确定或 override 过期时只停止 WebShare HTTPS
  session、清空 QR URL，LAN Control listener 保持运行。QR 字段保持
  `deviceId`、`lanPort`、`nativePort`、`access` 和 `certFingerprint`；WebShare
  HTTPS port、LAN Control HTTPS port 和 native transfer port 继续分开。
- `LanPairingNavigationHost` 是唯一创建根配对路由的入口。Pairing request stream
  和路由完成回调都通过单一 post-frame scheduler 打开路由；活动 pairing/chat
  flow 内部导航仍由其页面管理。

旧 `apps/ssh_mobile_full/lib/features/lan_share/**`、
`apps/ssh_mobile_full/lib/services/lan_share/**`、V1 pairing/trust helpers 和 Relay
facade 已删除；App Shell 只保留 `lan_share_feature_adapters.dart`、LAN Control V2
HTTP/identity adapters 以及 Native Network V2 的共享 facade 借用边界。当前 LAN
Control 只暴露 V2 pairing/upload contract。

## Package contract

`LanNativeTransferCoordinator.prepareRealtimeConnection` 为 App 共享入口准备已认证的
可靠信令通道，复用身份钉扎能力查询、模拟器映射及 `LanNativePeerRegistry` 的信任/
动态端点 Owner；该操作不发送文件、不创建 Realtime 或媒体资源。Direct/Relay
授权保持独立，发现的 deviceId 必须与所选已配对设备一致。

- 职责：提供 LAN Control V2 发现/配对/capabilities/control HTTP、WSS Relay
  enrollment/状态、Web Share 和传输历史；二进制数据面只消费 Network V2 Transfer。
  本机发出的图片、视频、音频和文件会记下源路径；失败或取消后，源文件仍在且
  失败原因可重试或未知时，可以按同一条历史记录重试。
- 不负责：SSH、其他 Feature 实现、App `/src/`、未审批的网络写入或秘密持久化。
- Public API：`package:feature_lan_share/feature_lan_share.dart`，包括 Module、
  Receiver 配置、页面和 Port。不再保留旧 `AppLanguage`、`AppSettings`、`AppStrings` 别名
  或 `services/*.dart` 兼容导入 shim。纯 Dart WebShare route worker 使用
  `package:feature_lan_share/lan_web_share.dart`；该窄入口只导出生产
  `LanWebShareRequestHandler` 及其 DTO/回调契约，不携带 Flutter 服务或页面。
  worker 只验证真实 TLS listener 与 production route handler；Native Network V2
  transfer 由独立测试负责。
- 依赖：`app_core`、`app_ui`、`network_sdk` 及 LAN 直接插件。运行时准备走
  `LanShareNetworkRuntimePort`，不依赖 `network_transport`。
- 数据库：`LanShareModule` 独占 `lan_share.db`，只存历史和非秘密配对 metadata。
  Android 上执行器留在当前 isolate（`openLanShareDatabaseExecutor`）：drift_flutter 每库
  `Isolate.spawn` 一个 worker 是冷启动地板；文件名与存储位置不变，其它平台仍走 drift_flutter。
- 生命周期与资源 Owner：Module 负责数据库、历史 Repository、Receiver、TrustStore
  和 `LanNativePeerRegistry`；Receiver 内部 Relay Owner 负责 Relay Timer、credential
  client 和事件订阅，Module 仍负责等待两者关闭及 WebSocket/HTTPS 资源；
  AppRuntime/NetworkRuntime 负责 NetworkIdentity、native handle 和共享
  NetworkFacade。Feature 只能释放自己的订阅、HTTP/Discovery/Transfer 资源和
  Session 使用状态，不能停止或释放 App Scope 网络资源。
  Receiver 初始化只调用 `LanShareNetworkRuntimePort.ensureRuntime`。App Shell
  adapter 把它映射为 `NetworkCapability.runtime`，把 Runtime-owned
  `NetworkCommandGateway`（因此不隐式要求 QUIC）适配为
  `network_sdk.SessionClient`，并把控制面请求执行器组装为
  `network_sdk.BootstrapClient`；Feature 只能释放自己的订阅和 Session 使用状态。
  最终释放先等待 Discovery/WebShare 停止，再等待 Transfer 关闭全部
  socket/server 和事件流；ViewModel 在释放前还会收敛 keep-alive、历史迁移和
  持久化队列，单项 cleanup 失败不跳过后续 owner。同步 `dispose()` 只是
  Flutter 兼容入口。
- 测试命令：`dart format --output=none --set-exit-if-changed lib test`、
  `flutter analyze --no-pub`、`flutter test --no-pub`。

## Breaking-refactor implementation ledger (2026-08-25)

本表是当前代码审查快照，不把设计目标误报为已完成：

| Contract | 当前状态 |
| --- | --- |
| AppRuntime single NetworkRuntime/identity/facade owner | App Shell 已组装共享 identity、runtime 和 facade；AppRuntime/App adapter 测试覆盖一次 runtime capability/gateway 初始化、共享 facade 借用和幂等 dispose。 |
| Explicit `registerPeer` → `connectPeer` → `removePeer` | `network_sdk` 与 App adapter 已提供显式链；`LanNativePeerRegistry`/`LanNativeTransferCoordinator` 已承接 restore、endpoint、connect、transfer，ViewModel forget action 统一经 Coordinator/Registry 完成显式 trust revoke。 |
| V2 atomic trust / no half-pair | pairing server/client 绑定双类静态 identity，并只写完整 `LanPeerTrustRecord`；旧 V1 pairing/trust helpers 已删除，当前持久化入口只有 V2 atomic record。 |
| Trust/discovery/route/relay separation | `LanPeerTrustRecord`、Discovery-only models、`LanPeerViewState`、route flags、registry restore/invalidate 和 Relay authorization 已有实现及定向测试；生产 UI、配对入口和 ViewModel 已统一消费分离后的模型。 |
| Binary Network V2 only | `/api/lan/upload` 已不再暴露；HTTP metadata 明确拒绝 binary，regular-file Network V2 coordinator 统一负责发送。 |
| Text/clipboard | 按 V2 控制面决定，Feature-facing `NetworkFacade.sendMessage` 保持稳定 unavailable 边界；text/clipboard 使用 authenticated HTTPS + application E2E。 |

上表记录的是当前代码与定向测试已经观察到的粒度。AppRuntime exactly-once、双
Runtime/device-restart transfer、V2 pairing/storage safety 和显式 peer removal 均由
当前 App/Feature/SDK/native 定向测试覆盖；text/clipboard 的 HTTPS + application E2E
是本 breaking refactor 的明确数据面决定。
