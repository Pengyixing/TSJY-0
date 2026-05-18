# 远程管控项目 Code Wiki

## 1. 文档目标

本文档用于对当前工作主线 `TSJY-0` 做源码导览，帮助接手者快速理解：

- `TSJY-0` 的项目结构与开发边界
- 项目整体架构与运行链路
- 主要模块职责与关键类/函数
- 关键数据模型与依赖关系
- 当前推荐的运行方式与接入方式

本文档基于仓库现状分析编写，并采用以下约束：

- 后续开发只在 `TSJY-0` 内进行
- `TSJY-0` 之外的目录只作为历史参考、运行归档或素材存放区
- 除非明确需要做历史对比，否则不应把其他目录纳入当前开发范围

---

## 2. 仓库结论速览

### 2.1 一句话总结

这是一个面向盾构施工现场远程观察与受限控制的多端系统，核心形态是：

`Mac 网关(tsjy) + Vision Pro 客户端(tsjy-V) + 可选 WebSocket 中继(tsjy-relay)`

### 2.2 当前工作主线

按你最新的目录约定，当前应该这样理解仓库：

1. `TSJY-0/tsjy`
2. `TSJY-0/tsjy-V`
3. `TSJY-0/tsjy-relay`

其中：

- `TSJY-0/tsjy` 是当前维护中的 Mac 边缘网关工程
- `TSJY-0/tsjy-V` 是当前维护中的 visionOS 客户端工程
- `TSJY-0/tsjy-relay` 是当前体系内配套的 Node.js WebSocket 中继服务

### 2.3 开发边界

从现在开始，默认开发边界只包括以下目录：

- `TSJY-0/tsjy`
- `TSJY-0/tsjy-V`
- `TSJY-0/tsjy-relay`

以下目录不属于当前开发主线：

- `管控1.0/`、`管控2.0/`、`管控3.0/`
- `VRsteam3.0/`
- `360素材/`
- 根目录 `tsjy/`

它们可以用于参考，但不应作为默认修改位置。

---

## 3. TSJY-0 结构

### 3.1 顶层说明

`TSJY-0` 是当前唯一需要持续开发的工作区，内部由三个子项目组成：

| 目录 | 作用 | 开发建议 |
| --- | --- | --- |
| `TSJY-0/tsjy` | Mac 侧边缘网关当前工作工程 | 日常开发重点 |
| `TSJY-0/tsjy-V` | Vision Pro 客户端当前工作工程 | 日常开发重点 |
| `TSJY-0/tsjy-relay` | Node WebSocket 中继服务 | 需要公网接入时开发 |

### 3.2 推荐阅读顺序

1. `TSJY-0/tsjy/docs/远程管控及安全控制总体方案.md`
2. `TSJY-0/tsjy/tsjy/StreamingModels.swift`
3. `TSJY-0/tsjy/tsjy/AppModel.swift`
4. `TSJY-0/tsjy-V/tsjy-V/AppModel.swift`
5. `TSJY-0/tsjy/tsjy/WebSocketServers.swift`
6. `TSJY-0/tsjy-relay/server.js`

原因：

- 方案文档先交代业务边界和安全原则
- `StreamingModels.swift` 是协议中心
- 两端 `AppModel.swift` 是各自业务总编排
- `WebSocketServers.swift` 和 `server.js` 分别解释局域网直连和公网中继

### 3.3 TSJY-0 子项目关系

```text
TSJY-0/
├── tsjy
│   └── Mac 网关：采集、编码、分发、控制、安全编排
├── tsjy-V
│   └── Vision Pro 客户端：观看、沉浸展示、控制入口
└── tsjy-relay
    └── 中继服务：跨网段时转发视频与控制消息
```

---

## 4. 整体架构

### 4.1 系统角色

系统主要由三部分组成：

- `tsjy`：运行在 macOS 的边缘网关
- `tsjy-V`：运行在 visionOS 的沉浸式客户端
- `tsjy-relay`：可选的公网/跨网段 WebSocket 中继

### 4.2 只围绕 TSJY-0 的逻辑架构图

```text
                    +-------------------------+
                    |   Vision Pro 客户端     |
                    |       tsjy-V            |
                    |-------------------------|
                    | - 自动发现/手动连接      |
                    | - 视频解码              |
                    | - 沉浸式全景展示         |
                    | - 网页/视频子窗口        |
                    | - 远程受限控制入口       |
                    +-----------+-------------+
                                |
                局域网直连        | ws://8800 / ws://8801 / http://8802
                                |
                    +-----------v-------------+
                    |      Mac 边缘网关       |
                    |         tsjy            |
                    |-------------------------|
                    | - 摄像头采集            |
                    | - H.264 编码            |
                    | - 视频 WebSocket 服务    |
                    | - 控制 WebSocket 服务    |
                    | - 素材 HTTP 服务         |
                    | - Bonjour 服务发布       |
                    | - 现场设备桥接与安全状态机 |
                    +-----------+-------------+
                                |
                                | 现场接口 / 模拟设备
                                |
                    +-----------v-------------+
                    |  SiteControlBridge / PLC |
                    |  设备接口 / 现场控制系统   |
                    +-------------------------+

                    可选公网路径：
                    TSJY-0/tsjy(provider) <-> TSJY-0/tsjy-relay <-> TSJY-0/tsjy-V(consumer)
```

### 4.3 TSJY-0 开发架构图

```text
                           TSJY-0

    +---------------------------------------------------------+
    |                        tsjy-V                           |
    |---------------------------------------------------------|
    | ContentView / ImmersiveView / ControlClient /          |
    | VideoStreamClient / FrameDecodeService / AppModel      |
    +--------------------------+------------------------------+
                               |
                               | video ws / control ws / media http
                               |
    +--------------------------v------------------------------+
    |                         tsjy                            |
    |---------------------------------------------------------|
    | CameraCaptureService / H264VideoEncoder /              |
    | VideoWebSocketServer / ControlWebSocketServer /        |
    | StaticFileHTTPServer / SiteControlBridge / AppModel    |
    +--------------------------+------------------------------+
                               |
                               | optional relay path
                               |
    +--------------------------v------------------------------+
    |                     tsjy-relay                          |
    |---------------------------------------------------------|
    | server.js / ws / provider-consumer forwarding          |
    +---------------------------------------------------------+
```

### 4.4 双通道设计

项目遵循“视频链路与控制链路解耦”的设计：

- 视频通道负责“看见现场”
- 控制通道负责“安全地下发和回传控制消息”
- 素材通道负责“把网页、普通视频、全景照片/视频作为内容源分发给 Vision Pro”

### 4.5 默认端口

三套核心端口在两端模型中保持一致：

- 视频 WebSocket：`8800`
- 控制 WebSocket：`8801`
- 素材 HTTP：`8802`
- Bonjour 类型：`_tsjy._tcp`

---

## 5. 当前主线一：`TSJY-0/tsjy`

### 5.1 项目定位

`tsjy` 是整个系统的边缘网关与业务编排中心，负责：

- 从摄像头采集现场视频
- 编码成低延迟 H.264
- 向客户端广播视频流
- 提供控制会话与状态快照
- 管理网页/视频/全景素材内容源
- 提供素材 HTTP 分发
- 对接现场控制接口或本地模拟设备
- 实现最基础的控制安全状态机

### 5.2 目录结构

```text
TSJY-0/tsjy/
├── docs/
│   └── 远程管控及安全控制总体方案.md
├── tsjy/
│   ├── tsjyApp.swift
│   ├── ContentView.swift
│   ├── AppModel.swift
│   ├── CameraCaptureService.swift
│   ├── H264VideoEncoder.swift
│   ├── WebSocketServers.swift
│   ├── DiscoveryPublisher.swift
│   ├── SiteControlBridge.swift
│   ├── StreamingModels.swift
│   ├── DualFisheyeConverter.swift
│   └── tsjy.entitlements
└── tsjy.xcodeproj
```

### 5.3 模块职责

| 模块/文件 | 职责 |
| --- | --- |
| `tsjyApp.swift` | 应用入口，创建并注入 `AppModel` |
| `ContentView.swift` | 网关控制台 UI，展示摄像头、地址、日志、内容源、现场状态 |
| `AppModel.swift` | 系统总编排，连接 UI、采集、编码、分发、控制、安全与站点桥接 |
| `CameraCaptureService.swift` | 枚举摄像头、启动采集、输出预览帧和编码输入 |
| `H264VideoEncoder.swift` | 用 VideoToolbox 进行 H.264 编码 |
| `WebSocketServers.swift` | 实现视频 WS、控制 WS、素材 HTTP 三类服务 |
| `DiscoveryPublisher.swift` | 用 Bonjour 发布网关服务 |
| `SiteControlBridge.swift` | 桥接现场控制接口；不可用时回退本地模拟设备 |
| `StreamingModels.swift` | 定义端口、视频模型、控制消息、快照和内容源模型 |
| `DualFisheyeConverter.swift` | 双鱼眼投影转换实验能力，当前不是主流程核心 |

### 5.4 启动流程

#### 应用启动阶段

`tsjyApp.swift` 创建 `AppModel`，但此时还未真正开始推流。

#### `AppModel` 初始化阶段

`AppModel.init` 会提前完成以下准备：

- 加载内容源配置
- 绑定各服务回调
- 刷新本机可达地址
- 启动素材 HTTP 服务
- 自动扫描默认素材目录
- 启动健康检查与快照刷新

#### 用户点击“启动网关”后

`startGateway()` 负责正式拉起服务：

1. 刷新网络地址
2. 选择摄像头
3. 启动视频采集
4. 启动视频 WebSocket 服务
5. 启动控制 WebSocket 服务
6. 发布 Bonjour
7. 更新状态快照

### 5.5 关键类与函数

#### `AppModel`

这是最重要的核心类，承担 coordinator/view model 角色。

关键职责：

- 生命周期管理：`startGateway()`、`stopGateway()`
- 服务编排：`wireServices()`
- 站点连接：`connectSite()`、`disconnectSite()`
- 控制处理：`handleControlMessage()`、`executeCommand()`
- 状态聚合：`currentSnapshot()`
- 内容源管理：导入、排序、启用、默认展示、转为 HTTP 可访问地址

关键说明：

- 项目使用“单一 `AppModel` + 多 service”风格
- 优点是联调集中
- 缺点是 `AppModel.swift` 体积较大，存在状态与业务耦合

#### `CameraCaptureService`

职责：

- 枚举可用摄像头
- 启动 AVCapture 流程
- 对 Insta360 等设备优先尝试 ffmpeg 采集
- 产出原始预览帧与编码输入帧

关键点：

- ffmpeg 依赖是“可选依赖”
- 找不到 ffmpeg 时会回退原生 AVCapture

#### `H264VideoEncoder`

职责：

- 建立 VideoToolbox 编码会话
- 输出 H.264 NAL 数据
- 在参数集变化时发布 `VideoConfiguration`

关键点：

- 解码端依赖 SPS/PPS 等参数集初始化解码器
- 因此配置消息和帧消息是分开下发的

#### `VideoWebSocketServer`

职责：

- 管理视频客户端连接
- 广播视频配置
- 广播二进制编码帧

#### `ControlWebSocketServer`

职责：

- 管理控制客户端
- 接收客户端信令
- 下发 `helloAck`、`snapshot`、执行结果等消息

#### `StaticFileHTTPServer`

职责：

- 将本地 360 素材暴露为 `http://host:8802/media/...`
- 支持 `GET`、`HEAD`、`Range`

这部分是全景照片/视频可在 Vision Pro 端打开的关键基础设施。

#### `SiteControlBridge`

职责：

- 对接现场 WebSocket 控制接口
- 不可达时切回本地模拟设备
- 向上层提供“统一设备执行接口”

#### `ControlSafetyManager`

定义在 `StreamingModels.swift` 中，职责包括：

- 会话注册
- `arm` 授权
- 心跳超时释放
- 急停
- 参数范围校验

这是当前主线中“最小可运行”的控制安全闭环。

### 5.6 主要数据模型

`StreamingModels.swift` 是协议中心，核心模型包括：

| 模型 | 作用 |
| --- | --- |
| `TSJYNetwork` | 定义视频/控制/素材端口和 Bonjour 类型 |
| `VideoConfiguration` | 编码参数、分辨率、参数集 |
| `EncodedVideoFrame` | 编码后视频帧 |
| `VideoFrameHeader` | 视频二进制帧头 |
| `SiteDeviceState` | 设备状态摘要 |
| `ContentSourceType` | URL、普通视频、全景照片、全景视频 |
| `ContentSourceItem` | 内容源完整描述 |
| `GatewaySnapshot` | 网关状态快照 |
| `ControlClientMessage` | 客户端控制请求 |
| `ControlServerMessage` | 网关控制回包 |

### 5.7 对外能力

`tsjy` 对外暴露四类能力：

- 视频 WebSocket：实时 H.264
- 控制 WebSocket：状态快照与受限控制
- 素材 HTTP：全景照片/视频与其他内容源分发
- Bonjour：局域网自动发现

---

## 6. 当前主线二：`TSJY-0/tsjy-V`

### 6.1 项目定位

`tsjy-V` 是 visionOS 客户端，主要负责：

- 自动发现或手动连接网关
- 接收并解码实时视频
- 显示设备状态和内容源列表
- 打开网页窗口、普通视频窗口
- 在沉浸空间中展示实时全景或全景素材
- 作为受限控制入口发送控制指令

### 6.2 目录结构

```text
TSJY-0/tsjy-V/
├── Packages/
│   └── RealityKitContent/
├── tsjy-V/
│   ├── tsjy_VApp.swift
│   ├── AppModel.swift
│   ├── ContentView.swift
│   ├── DiscoveryClient.swift
│   ├── VideoStreamClient.swift
│   ├── FrameDecodeService.swift
│   ├── ControlClient.swift
│   ├── ImmersiveView.swift
│   ├── HandTrackingManager.swift
│   ├── WristMenuView.swift
│   ├── DeviceControlWindow.swift
│   ├── VideoWindow.swift
│   ├── WebViewWindow.swift
│   ├── ToggleImmersiveSpaceButton.swift
│   ├── StreamingModels.swift
│   └── Info.plist
└── tsjy-V.xcodeproj
```

### 6.3 模块职责

| 模块/文件 | 职责 |
| --- | --- |
| `tsjy_VApp.swift` | 应用入口，注册主窗口、沉浸空间和多个辅助窗口 |
| `AppModel.swift` | 客户端总状态中心，管理发现、连接、解码回调、内容源与窗口行为 |
| `ContentView.swift` | 主控制面板，包含发现、连接、预览、内容源与状态展示 |
| `DiscoveryClient.swift` | 基于 Bonjour 的网关发现 |
| `VideoStreamClient.swift` | 接收视频 WebSocket 数据 |
| `FrameDecodeService.swift` | 解码 H.264 并输出 `CGImage` |
| `ControlClient.swift` | 建立控制通道并发送控制消息 |
| `ImmersiveView.swift` | 沉浸空间渲染全景球体与全景内容 |
| `HandTrackingManager.swift` | 手部追踪与腕部菜单可见性判断 |
| `WristMenuView.swift` | 腕部快捷菜单 |
| `DeviceControlWindow.swift` | 独立控制面板 |
| `VideoWindow.swift` | 普通视频窗口 |
| `WebViewWindow.swift` | 网页窗口 |
| `StreamingModels.swift` | 与网关对应的数据契约 |

### 6.4 启动与连接流程

#### 应用启动

`tsjy_VApp.swift` 注册以下场景：

- 主窗口
- `ImmersiveSpace`
- `webViewWindow`
- `videoWindow`
- `controlWindow`

#### `AppModel` 初始化

会在构造中统一装配：

- `DiscoveryClient`
- `VideoStreamClient`
- `ControlClient`
- `FrameDecodeService`

所有网络回调最终都汇总到 `AppModel` 更新 UI 状态。

#### 主窗口出现后

`ContentView` 会自动触发 `startDiscovery()`，开始 Bonjour 搜索。

#### 建立连接

用户可以通过两种方式连接：

- 自动发现网关后直接连接
- 手动输入主机/IP 生成 `ws://host:8800` 与 `ws://host:8801`

#### 连接成功后

客户端会同时维护两条链路：

- 视频链路：接收配置消息和 H.264 二进制帧
- 控制链路：发送 `hello`、`heartbeat`、`arm`、`command`、`emergencyStop`

### 6.5 关键类与函数

#### `AppModel`

这是 Vision Pro 端最重要的业务中枢。

主要职责：

- 发现与连接：`startDiscovery()`、`connectSelectedGateway()`、`connectManualGateway()`
- 会话管理：`connect(videoURL:controlURL:)`、`disconnect()`
- 内容源打开：`openSource(...)`
- 本地缓存：`localPlaybackURL(...)`
- 状态处理：`handle(serverMessage:)`

关键点：

- `handle(serverMessage:)` 会接收网关快照并刷新内容源、控制锁、设备状态
- 沉浸式内容的切换逻辑也由 `AppModel` 决定

#### `DiscoveryClient`

职责：

- 扫描 `_tsjy._tcp`
- 解析 TXT 信息和端口
- 产出 `DiscoveredGateway`

#### `VideoStreamClient`

职责：

- 连接视频 WebSocket
- 接收文本配置消息
- 接收二进制视频帧

帧协议特点：

- 文本消息是 `VideoConfiguration`
- 二进制消息是 `JSON header + 换行 + payload`

#### `FrameDecodeService`

职责：

- 根据 `VideoConfiguration` 初始化 H.264 解码器
- 按帧解码
- 输出 `CGImage`

关键点：

- 解码器依赖配置中的参数集
- 对旧帧有丢弃策略，保证低延迟优先

#### `ControlClient`

职责：

- 建立控制通道
- 发送 `hello`
- 定时发送 `heartbeat`
- 暴露控制 API：`arm()`、`startPump()`、`stopPump()`、`setCutterRPM()`、`emergencyStop()`

#### `ImmersiveView`

职责：

- 在内向球体上展示全景内容
- 当没有指定全景素材时可展示实时视频帧
- 当选择全景照片/视频内容源时使用本地缓存文件切换沉浸内容

#### `HandTrackingManager` 与 `WristMenuView`

职责：

- 检测左手腕姿态
- 在满足条件时显示腕部菜单
- 提供控制窗口、网页窗口和视频窗口的快捷入口

### 6.6 多窗口模型

`tsjy-V` 的交互不是单窗口结构，而是“主窗口 + 专用窗口 + 沉浸空间”组合：

- 主窗口：连接、预览、状态、内容源入口
- 网页窗口：展示 HMI、参数页或其他网页
- 视频窗口：播放普通视频流或媒体地址
- 控制窗口：提供设备控制入口
- 沉浸空间：展示实时全景或缓存的全景素材

### 6.7 依赖的上游服务

`tsjy-V` 本身不提供后端能力，而是依赖 `tsjy` 提供：

- 视频 WebSocket：`8800`
- 控制 WebSocket：`8801`
- 素材 HTTP：`8802`
- Bonjour 服务：`_tsjy._tcp`

---

## 7. 可选中继：`TSJY-0/tsjy-relay`

### 7.1 项目定位

`tsjy-relay` 是一个非常轻量的 Node.js WebSocket 中继服务，不承担业务安全逻辑，只做消息转发。

适用场景：

- 不在同一局域网
- 需要跨 NAT 或公网接入
- 希望将 `provider` 和 `consumer` 分离部署

### 7.2 目录结构

```text
TSJY-0/tsjy-relay/
├── server.js
├── package.json
├── package-lock.json
├── Dockerfile
└── docker-compose.yml
```

### 7.3 结构特点

这个服务只有一个核心文件：`server.js`

它拆为两条独立中继通道：

- 视频中继：`8800`
- 控制中继：`8801`

并在每条通道里区分两类角色：

- `provider`
- `consumer`

### 7.4 消息模型

#### 视频通道

- `provider` 通常是 `tsjy`
- `consumer` 通常是 `tsjy-V`
- 中继服务收到视频 provider 的消息后，广播给所有视频 consumer

#### 控制通道

- `provider` 通常是 `tsjy`
- `consumer` 通常是 `tsjy-V`
- consumer 发来的控制消息转发给 provider
- provider 回包后再广播给所有 consumer

### 7.5 关键实现逻辑

| 文件/部分 | 作用 |
| --- | --- |
| `server.js` | 全部中继逻辑 |
| `wssVideo` | 视频中继服务 |
| `wssControl` | 控制中继服务 |
| `videoProvider` / `controlProvider` | 当前唯一上游提供者 |
| `videoConsumers` / `controlConsumers` | 当前所有下游消费者 |

### 7.6 架构限制

该中继设计很简单，也意味着它存在明确边界：

- 每种通道仅允许一个 provider
- 不做鉴权
- 不做日志审计
- 不做状态持久化
- 不理解业务协议
- 控制安全仍然依赖 `tsjy` 网关侧实现

因此它更像“转发器”而不是“完整后端”。

---

## 8. 关键协议与数据模型

### 8.1 视频协议

视频链路分为两类消息：

#### 配置消息

由 `VideoConfiguration` 表示，字段包括：

- `codec`
- `width`
- `height`
- `targetFPS`
- `bitrate`
- `nalUnitHeaderLength`
- `parameterSets`
- `streamName`

用途：

- 告诉客户端如何初始化解码器
- 下发 SPS/PPS 等关键参数集

#### 帧消息

帧消息由两部分构成：

1. `VideoFrameHeader`
2. 编码 payload

头中包括：

- 序号
- 时间戳
- 尺寸
- 编码类型
- 是否关键帧

### 8.2 控制协议

控制通道使用 JSON 消息，核心模型：

#### `ControlClientMessage`

用于客户端发起：

- `hello`
- `heartbeat`
- `arm`
- `command`
- `emergencyStop`

关键字段：

- `clientID`
- `sessionID`
- `commandID`
- `deviceID`
- `action`
- `parameters`
- `reason`

#### `ControlServerMessage`

用于网关回包：

- `accepted`
- `message`
- `sessionID`
- `snapshot`
- `commandID`

### 8.3 状态快照

`GatewaySnapshot` 是两端共享的聚合状态模型，包含：

- 网关名
- 网关状态
- 现场状态
- 视频状态
- 控制锁状态
- 视频/控制端口
- 当前客户端数量
- 设备状态列表
- 内容源列表
- 默认内容源列表

### 8.4 内容源模型

`ContentSourceItem` 统一表达可分发内容：

- 网页 URL
- 普通视频
- 全景照片
- 全景视频

这使 `tsjy` 可以把现场“辅助信息层”统一下发给 `tsjy-V`。

---

## 9. 依赖关系

### 9.1 技术栈

#### `tsjy` 技术栈

- Swift
- SwiftUI
- AVFoundation
- VideoToolbox
- Network
- SceneKit
- CoreImage
- AppKit

#### `tsjy-V` 技术栈

- Swift
- SwiftUI
- RealityKit
- ARKit
- AVFoundation / AVKit
- WebKit
- VideoToolbox
- Foundation / Network / NetService

#### `tsjy-relay` 技术栈

- Node.js
- `ws`
- Docker / Docker Compose

### 9.2 运行依赖图

```text
tsjy-V
  -> 依赖 tsjy 的视频 WS / 控制 WS / 素材 HTTP / Bonjour

tsjy
  -> 依赖本机摄像头
  -> 可选依赖 ffmpeg
  -> 可选依赖现场 WebSocket 控制接口

tsjy-relay
  -> 仅依赖 Node.js + ws
```

### 9.3 代码依赖关系

#### `tsjy`

```text
ContentView
  -> AppModel

AppModel
  -> CameraCaptureService
  -> H264VideoEncoder
  -> VideoWebSocketServer
  -> ControlWebSocketServer
  -> StaticFileHTTPServer
  -> DiscoveryPublisher
  -> SiteControlBridge
  -> ControlSafetyManager
  -> StreamingModels
```

#### `tsjy-V`

```text
ContentView
  -> AppModel

AppModel
  -> DiscoveryClient
  -> VideoStreamClient
  -> FrameDecodeService
  -> ControlClient
  -> StreamingModels

ImmersiveView
  -> AppModel
  -> HandTrackingManager
```

#### `tsjy-relay`

```text
server.js
  -> ws
```

---

## 10. 运行方式

### 10.1 局域网直连模式

这是当前最自然的运行方式。

#### 启动顺序

1. 启动 `TSJY-0/tsjy`
2. 在 `tsjy` 中选择摄像头并点击“启动网关”
3. 启动 `TSJY-0/tsjy-V`
4. 让 `tsjy-V` 自动发现或手动输入网关地址
5. 建立视频与控制双通道连接

#### `tsjy` 运行方式

- 用 Xcode 打开 `TSJY-0/tsjy/tsjy.xcodeproj`
- 选择 macOS target 运行

运行前提：

- 摄像头权限
- 网络服务端/客户端权限
- 若要使用现场设备桥接，需要现场接口可达

#### `tsjy-V` 运行方式

- 用 Xcode 打开 `TSJY-0/tsjy-V/tsjy-V.xcodeproj`
- 选择 visionOS 真机或模拟器运行

运行前提：

- 局域网访问权限
- Bonjour 权限
- 手部追踪权限

### 10.2 中继模式

适用于跨网段或公网接入。

#### 启动顺序

1. 启动 `TSJY-0/tsjy-relay`
2. 在 `tsjy` 网关端配置 relay 主机，并以 `/provider` 身份连接
3. 在 `tsjy-V` 客户端选择 relay 模式，并以 `/consumer` 身份连接

#### `tsjy-relay` 本地运行

```bash
cd TSJY-0/tsjy-relay
npm install
npm start
```

#### Docker 运行

```bash
cd TSJY-0/tsjy-relay
docker compose up -d
```

### 10.3 现场接口模式

`tsjy` 支持连接现场 WebSocket 控制接口，默认地址示例是：

```text
ws://127.0.0.1:9001
```

若现场服务不可达，系统会退回本地模拟设备，以保证演示链路不断。

---

## 11. 关键业务链路

### 11.1 视频链路

```text
CameraCaptureService
  -> H264VideoEncoder
  -> VideoWebSocketServer
  -> VideoStreamClient
  -> FrameDecodeService
  -> AppModel.latestFrameImage
  -> ContentView / ImmersiveView
```

说明：

- 视频链路追求低延迟
- 客户端根据配置消息动态初始化解码器
- 沉浸空间可以直接使用实时帧

### 11.2 控制链路

```text
ControlClient
  -> ControlWebSocketServer
  -> AppModel.handleControlMessage
  -> ControlSafetyManager
  -> SiteControlBridge
  -> ControlWebSocketServer
  -> tsjy-V AppModel.handle(serverMessage:)
```

说明：

- 控制入口在 Vision Pro
- 控制裁决在 Mac 网关
- 最终执行仍应受现场控制系统和 PLC 约束

### 11.3 内容源链路

```text
tsjy 内容源配置
  -> StaticFileHTTPServer 生成可访问媒体 URL
  -> GatewaySnapshot.contentSources
  -> tsjy-V AppModel.sources
  -> WebViewWindow / VideoWindow / ImmersiveView
```

说明：

- 这条链路负责“网页/HMI/视频/全景素材”的统一分发
- 它是系统中除实时视频之外的第二条内容分发路径

---

## 12. 安全与控制边界

仓库中的方案文档明确了几个重要原则，代码实现也基本围绕这些原则展开：

- 远程系统不替代现场控制系统
- 不绕过 PLC
- 不绕过现场急停
- 不绕过设备原有联锁
- 远程控制能力必须小于等于现场安全体系允许的能力
- 网络异常、审批失效、状态未知、心跳超时都应自动释放远程控制态

当前代码中已经落地的，是“轻量版本”的安全闭环：

- 会话注册
- `arm` 授权
- 心跳保活
- 超时释放
- 急停
- RPM 范围限制

尚未看到完整落地、但方案文档已经提出的能力包括：

- 多人确认
- 审批服务
- 审计后台
- 更完整的风险分级
- 更复杂的 PLC 联锁抽象

因此，当前工作主线更适合理解为：

“远程观察 + 受限控制原型/早期产品化版本”

---

## 13. 测试与工程成熟度

### 13.1 自动化测试现状

仓库中虽包含：

- `tsjyTests`
- `tsjyUITests`
- `tsjy-VTests`

但当前测试文件基本仍是模板或空壳，说明自动化测试尚未成为当前工程主轴。

### 13.2 工程成熟度判断

已经较成熟的部分：

- 双通道架构
- H.264 低延迟视频链路
- Bonjour 自动发现
- Vision Pro 多窗口与沉浸空间
- 内容源统一分发
- 基础控制状态机

仍偏原型/早期产品化的部分：

- 大量逻辑集中在 `AppModel`
- 中继服务过于轻量
- 自动化测试薄弱
- 权限审批与审计体系未完全工程化
- 多版本目录并存，仓库信息噪声较大

---

## 14. 开发约束

### 14.1 当前唯一开发范围

后续开发默认只允许进入以下目录：

- `TSJY-0/tsjy`
- `TSJY-0/tsjy-V`
- `TSJY-0/tsjy-relay`

### 14.2 非开发目录

以下目录不作为默认修改对象：

- `管控1.0/`
- `管控2.0/`
- `管控3.0/`
- `VRsteam3.0/`
- `360素材/`
- 根目录 `tsjy/`

### 14.3 何时才参考其他目录

只有在以下场景才建议查看非 `TSJY-0` 目录：

- 需要追溯历史实现
- 需要比对老版本交互或功能
- 需要借鉴旧实验代码或素材组织方式

---

## 15. 接手建议

### 15.1 如果目标是继续开发当前产品

建议只聚焦：

1. `TSJY-0/tsjy`
2. `TSJY-0/tsjy-V`
3. `TSJY-0/tsjy-relay`

### 15.2 如果目标是梳理协议

先看：

1. `TSJY-0/tsjy/tsjy/StreamingModels.swift`
2. `TSJY-0/tsjy-V/tsjy-V/StreamingModels.swift`
3. `TSJY-0/tsjy/tsjy/AppModel.swift`
4. `TSJY-0/tsjy-V/tsjy-V/AppModel.swift`

### 15.3 如果目标是理解运行链路

先看：

1. `TSJY-0/tsjy/docs/远程管控及安全控制总体方案.md`
2. `TSJY-0/tsjy/tsjy/WebSocketServers.swift`
3. `TSJY-0/tsjy-V/tsjy-V/VideoStreamClient.swift`
4. `TSJY-0/tsjy-V/tsjy-V/ControlClient.swift`
5. `TSJY-0/tsjy-relay/server.js`

### 15.4 如果目标是做代码重构

建议的优先方向：

- 拆分 `AppModel.swift`
- 把协议、状态、安全、内容源持久化进一步模块化
- 给视频链路和控制链路补充集成测试
- 继续保持只在 `TSJY-0` 内开发

---

## 16. 最终结论

当前需要维护的不是整个仓库里的所有目录，而是 `TSJY-0` 这一套围绕“远程沉浸式观察 + 远程受限控制”构建的多端系统。

从代码结构上看，最值得关注的是三部分：

- `TSJY-0/tsjy`：Mac 边缘网关与控制编排中心
- `TSJY-0/tsjy-V`：Vision Pro 客户端与沉浸式交互入口
- `TSJY-0/tsjy-relay`：当前体系内的 WebSocket 中继服务

如果只保留一句话来记住它，可以理解为：

```text
tsjy 负责“采集、编码、分发、控制与安全编排”
tsjy-V 负责“观察、沉浸展示与受限控制入口”
tsjy-relay 负责“在必要时做无状态消息转发”
```
