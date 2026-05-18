# TSJY-0 开发地图

## 1. 使用说明

这份文档只服务于当前工作主线 `TSJY-0`。

目标不是解释完整架构，而是回答一个更实际的问题：

```text
以后改某个功能时，应该优先进入哪些文件？
```

默认开发范围只包括：

- `TSJY-0/tsjy`
- `TSJY-0/tsjy-V`
- `TSJY-0/tsjy-relay`

默认不改：

- `管控1.0/`
- `管控2.0/`
- `管控3.0/`
- `VRsteam3.0/`
- `360素材/`
- 根目录 `tsjy/`

---

## 2. 三个子项目分别负责什么

### 2.1 `TSJY-0/tsjy`

Mac 边缘网关，负责：

- 摄像头采集
- H.264 编码
- 视频 WebSocket 分发
- 控制 WebSocket 分发
- 内容源管理与素材 HTTP 分发
- Bonjour 自动发现发布
- 现场设备桥接
- 控制安全状态机

### 2.2 `TSJY-0/tsjy-V`

Vision Pro 客户端，负责：

- 自动发现或手动连接网关
- 接收并解码实时视频
- 显示内容源
- 打开网页窗口、视频窗口、控制窗口
- 进入沉浸空间展示实时全景或全景素材
- 发送受限控制指令

### 2.3 `TSJY-0/tsjy-relay`

Node 中继服务，负责：

- 视频通道转发
- 控制通道转发
- `provider/consumer` 模式下的跨网段接入

---

## 3. 先记住这几个总入口

如果你还不确定从哪里下手，先看这些文件：

| 文件 | 作用 | 使用时机 |
| --- | --- | --- |
| `TSJY-0/tsjy/tsjy/AppModel.swift` | 网关总编排入口 | 改网关行为时先看 |
| `TSJY-0/tsjy-V/tsjy-V/AppModel.swift` | 客户端总编排入口 | 改客户端行为时先看 |
| `TSJY-0/tsjy/tsjy/StreamingModels.swift` | 网关协议与共享模型中心 | 改端口、快照、控制协议、内容源模型时先看 |
| `TSJY-0/tsjy-V/tsjy-V/StreamingModels.swift` | 客户端协议与共享模型中心 | 改客户端协议解析时先看 |
| `TSJY-0/tsjy/tsjy/WebSocketServers.swift` | 网关视频/控制/媒体服务 | 改网络分发时先看 |
| `TSJY-0/tsjy-relay/server.js` | 中继服务全部逻辑 | 改 relay 时直接看这里 |

一个实用经验：

- 改“流程”先看两个 `AppModel.swift`
- 改“协议”先看两个 `StreamingModels.swift`
- 改“传输”先看 `WebSocketServers.swift`、`VideoStreamClient.swift`、`ControlClient.swift`
- 改“界面”先看 `ContentView.swift` 或具体窗口文件

---

## 4. 按功能找文件

## 4.1 想改网关启动、停止、状态流转

优先进入：

- `TSJY-0/tsjy/tsjy/AppModel.swift`
- `TSJY-0/tsjy/tsjy/ContentView.swift`

通常一起看：

- `TSJY-0/tsjy/tsjy/DiscoveryPublisher.swift`
- `TSJY-0/tsjy/tsjy/WebSocketServers.swift`

改这里的典型需求：

- 启动网关时多做一步初始化
- 停止网关时补清理逻辑
- 修改网关状态文案
- 改启动按钮或状态展示

为什么先看这里：

- `AppModel.startGateway()` 和 `stopGateway()` 是总开关
- `ContentView.swift` 负责把这些状态和入口暴露到 UI

---

## 4.2 想改摄像头选择、采集或原始预览

优先进入：

- `TSJY-0/tsjy/tsjy/CameraCaptureService.swift`
- `TSJY-0/tsjy/tsjy/AppModel.swift`
- `TSJY-0/tsjy/tsjy/ContentView.swift`

通常一起看：

- `TSJY-0/tsjy/tsjy/H264VideoEncoder.swift`
- `TSJY-0/tsjy/tsjy/StreamingModels.swift`

改这里的典型需求：

- 改摄像头枚举规则
- 改默认摄像头选择逻辑
- 改采样格式、分辨率、帧率
- 改原始预览图显示
- 调整 Insta360 / ffmpeg 采集策略

判断原则：

- 只改设备枚举和采集，优先改 `CameraCaptureService.swift`
- 只改 UI 选择项和展示，优先改 `ContentView.swift`
- 采集行为影响启动流程时，再回到 `AppModel.swift`

---

## 4.3 想改视频编码、视频帧格式或视频分发

优先进入：

- `TSJY-0/tsjy/tsjy/H264VideoEncoder.swift`
- `TSJY-0/tsjy/tsjy/WebSocketServers.swift`
- `TSJY-0/tsjy/tsjy/StreamingModels.swift`

客户端联动文件：

- `TSJY-0/tsjy-V/tsjy-V/VideoStreamClient.swift`
- `TSJY-0/tsjy-V/tsjy-V/FrameDecodeService.swift`
- `TSJY-0/tsjy-V/tsjy-V/StreamingModels.swift`

改这里的典型需求：

- 改编码参数、码率、目标帧率
- 改 `VideoConfiguration`
- 改帧头 `VideoFrameHeader`
- 改视频 WebSocket 的发送方式
- 改客户端如何接收和解码视频帧

重要提醒：

- 视频协议一旦改动，通常要同时改网关和客户端两边
- `StreamingModels.swift` 两边都要同步
- `WebSocketServers.swift` 和 `VideoStreamClient.swift` 往往要成对检查

---

## 4.4 想改控制命令、控制通道或控制 UI

优先进入：

- `TSJY-0/tsjy-V/tsjy-V/ControlClient.swift`
- `TSJY-0/tsjy/tsjy/AppModel.swift`
- `TSJY-0/tsjy/tsjy/SiteControlBridge.swift`
- `TSJY-0/tsjy/tsjy/StreamingModels.swift`

客户端界面相关：

- `TSJY-0/tsjy-V/tsjy-V/DeviceControlWindow.swift`
- `TSJY-0/tsjy-V/tsjy-V/ContentView.swift`

通常一起看：

- `TSJY-0/tsjy-V/tsjy-V/StreamingModels.swift`
- `TSJY-0/tsjy/tsjy/WebSocketServers.swift`

改这里的典型需求：

- 新增一个控制命令
- 改辅助泵启停逻辑
- 改刀盘转速控制参数
- 改控制面板按钮
- 改控制消息收发格式

实用改法：

1. 先在两边 `StreamingModels.swift` 定义或调整消息结构
2. 再改 `ControlClient.swift` 发消息
3. 再改 `AppModel.swift` 的控制处理入口
4. 若涉及现场执行，再改 `SiteControlBridge.swift`
5. 最后补 `DeviceControlWindow.swift` 或客户端入口 UI

---

## 4.5 想改控制安全、授权、急停、超时释放

优先进入：

- `TSJY-0/tsjy/tsjy/StreamingModels.swift`
- `TSJY-0/tsjy/tsjy/AppModel.swift`

通常一起看：

- `TSJY-0/tsjy-V/tsjy-V/ControlClient.swift`
- `TSJY-0/tsjy-V/tsjy-V/AppModel.swift`

改这里的典型需求：

- 改 `arm` 行为
- 改心跳超时
- 改急停处理
- 改 rpm 范围限制
- 改会话释放逻辑

为什么不是先看 UI：

- 安全状态机是在网关侧做裁决
- UI 只是把结果显示出来，真正的约束点在网关

---

## 4.6 想改 Bonjour 自动发现或手动连接

优先进入：

- `TSJY-0/tsjy/tsjy/DiscoveryPublisher.swift`
- `TSJY-0/tsjy-V/tsjy-V/DiscoveryClient.swift`
- `TSJY-0/tsjy-V/tsjy-V/AppModel.swift`

通常一起看：

- `TSJY-0/tsjy/tsjy/StreamingModels.swift`
- `TSJY-0/tsjy-V/tsjy-V/StreamingModels.swift`
- `TSJY-0/tsjy-V/tsjy-V/ContentView.swift`

改这里的典型需求：

- 改广播名称或端口
- 改自动发现规则
- 改手动输入主机/IP 的解析方式
- 改客户端连接状态展示

实用判断：

- 服务端如何发布，看 `DiscoveryPublisher.swift`
- 客户端怎么发现，看 `DiscoveryClient.swift`
- 用户怎么输入、怎么连，看 `tsjy-V/AppModel.swift` 和 `ContentView.swift`

---

## 4.7 想改公网中继或 relay 模式

优先进入：

- `TSJY-0/tsjy-relay/server.js`
- `TSJY-0/tsjy/tsjy/AppModel.swift`
- `TSJY-0/tsjy-V/tsjy-V/AppModel.swift`

通常一起看：

- `TSJY-0/tsjy-V/tsjy-V/ContentView.swift`
- `TSJY-0/tsjy/tsjy/ContentView.swift`

改这里的典型需求：

- 改 relay 地址接入方式
- 改 `/provider`、`/consumer` 路径
- 改 relay 的转发规则
- 增加 relay 连接状态展示

边界提醒：

- 中继服务本身不做业务安全裁决
- 只改 `server.js` 往往不够，通常还要同步客户端或网关侧 URL 生成逻辑

---

## 4.8 想改内容源管理、网页窗口、视频窗口

优先进入：

- `TSJY-0/tsjy/tsjy/AppModel.swift`
- `TSJY-0/tsjy/tsjy/ContentView.swift`
- `TSJY-0/tsjy/tsjy/StreamingModels.swift`

客户端联动文件：

- `TSJY-0/tsjy-V/tsjy-V/AppModel.swift`
- `TSJY-0/tsjy-V/tsjy-V/WebViewWindow.swift`
- `TSJY-0/tsjy-V/tsjy-V/VideoWindow.swift`

通常一起看：

- `TSJY-0/tsjy/tsjy/WebSocketServers.swift`

改这里的典型需求：

- 新增网页源或视频源字段
- 改内容源编辑器
- 改内容源同步到 Vision Pro 的方式
- 改网页窗口刷新行为
- 改视频窗口静音、缩放、固定逻辑

实用判断：

- 源数据定义在 `StreamingModels.swift`
- 源数据管理和持久化主要在 `tsjy/AppModel.swift`
- 源编辑 UI 在 `tsjy/ContentView.swift`
- Vision Pro 打开方式在 `tsjy-V/AppModel.swift`
- 实际显示窗口分别在 `WebViewWindow.swift` 和 `VideoWindow.swift`

---

## 4.9 想改 360 素材导入、全景照片/视频、沉浸式展示

优先进入：

- `TSJY-0/tsjy/tsjy/AppModel.swift`
- `TSJY-0/tsjy/tsjy/WebSocketServers.swift`
- `TSJY-0/tsjy/tsjy/StreamingModels.swift`

客户端联动文件：

- `TSJY-0/tsjy-V/tsjy-V/AppModel.swift`
- `TSJY-0/tsjy-V/tsjy-V/ImmersiveView.swift`
- `TSJY-0/tsjy-V/tsjy-V/ContentView.swift`

必要时一起看：

- `TSJY-0/tsjy/tsjy/DualFisheyeConverter.swift`
- `TSJY-0/tsjy-V/tsjy-V/VideoWindow.swift`

改这里的典型需求：

- 导入新的全景照片/视频
- 改素材库路径
- 改全景缓存策略
- 改沉浸空间如何加载全景文件
- 改“实时视频”与“全景素材”之间的切换逻辑

判断原则：

- 网关负责“提供素材”
- 客户端负责“下载/缓存/打开素材”
- 沉浸空间渲染最终落在 `ImmersiveView.swift`

---

## 4.10 想改沉浸式交互、腕部菜单、多窗口行为

优先进入：

- `TSJY-0/tsjy-V/tsjy-V/ImmersiveView.swift`
- `TSJY-0/tsjy-V/tsjy-V/WristMenuView.swift`
- `TSJY-0/tsjy-V/tsjy-V/HandTrackingManager.swift`
- `TSJY-0/tsjy-V/tsjy-V/tsjy_VApp.swift`

通常一起看：

- `TSJY-0/tsjy-V/tsjy-V/ToggleImmersiveSpaceButton.swift`
- `TSJY-0/tsjy-V/tsjy-V/AppModel.swift`
- `TSJY-0/tsjy-V/tsjy-V/DeviceControlWindow.swift`
- `TSJY-0/tsjy-V/tsjy-V/VideoWindow.swift`
- `TSJY-0/tsjy-V/tsjy-V/WebViewWindow.swift`

改这里的典型需求：

- 改沉浸空间默认行为
- 改腕部菜单显示条件
- 改多窗口打开方式
- 改固定 UI、缩放、窗口偏好
- 改默认打开哪些内容源

核心判断：

- 场景和窗口注册看 `tsjy_VApp.swift`
- 沉浸空间主体逻辑看 `ImmersiveView.swift`
- 手部追踪看 `HandTrackingManager.swift`
- 菜单布局和入口看 `WristMenuView.swift`

---

## 4.11 想改网关控制台 UI

优先进入：

- `TSJY-0/tsjy/tsjy/ContentView.swift`

通常一起看：

- `TSJY-0/tsjy/tsjy/AppModel.swift`

改这里的典型需求：

- 改网关首页布局
- 改状态卡片
- 改日志区
- 改内容源编辑面板
- 改现场接口输入区

原则：

- 纯展示优先改 `ContentView.swift`
- 如果 UI 改动需要新状态或新行为，再回改 `AppModel.swift`

---

## 4.12 想改 Vision Pro 主界面 UI

优先进入：

- `TSJY-0/tsjy-V/tsjy-V/ContentView.swift`

通常一起看：

- `TSJY-0/tsjy-V/tsjy-V/AppModel.swift`
- `TSJY-0/tsjy-V/tsjy-V/DeviceControlWindow.swift`

改这里的典型需求：

- 改连接页面
- 改预览页
- 改内容源列表展示
- 改控制入口按钮
- 改连接模式切换

---

## 5. 按问题类型快速定位

### 5.1 看到“协议不一致”

先查：

- `TSJY-0/tsjy/tsjy/StreamingModels.swift`
- `TSJY-0/tsjy-V/tsjy-V/StreamingModels.swift`

再查：

- `TSJY-0/tsjy/tsjy/WebSocketServers.swift`
- `TSJY-0/tsjy-V/tsjy-V/VideoStreamClient.swift`
- `TSJY-0/tsjy-V/tsjy-V/ControlClient.swift`

### 5.2 看到“客户端连不上网关”

先查：

- `TSJY-0/tsjy/tsjy/AppModel.swift`
- `TSJY-0/tsjy/tsjy/DiscoveryPublisher.swift`
- `TSJY-0/tsjy-V/tsjy-V/DiscoveryClient.swift`
- `TSJY-0/tsjy-V/tsjy-V/AppModel.swift`

### 5.3 看到“有连接但没画面”

先查：

- `TSJY-0/tsjy/tsjy/CameraCaptureService.swift`
- `TSJY-0/tsjy/tsjy/H264VideoEncoder.swift`
- `TSJY-0/tsjy/tsjy/WebSocketServers.swift`
- `TSJY-0/tsjy-V/tsjy-V/VideoStreamClient.swift`
- `TSJY-0/tsjy-V/tsjy-V/FrameDecodeService.swift`

### 5.4 看到“控制按钮点了没反应”

先查：

- `TSJY-0/tsjy-V/tsjy-V/DeviceControlWindow.swift`
- `TSJY-0/tsjy-V/tsjy-V/ControlClient.swift`
- `TSJY-0/tsjy/tsjy/AppModel.swift`
- `TSJY-0/tsjy/tsjy/SiteControlBridge.swift`
- `TSJY-0/tsjy/tsjy/StreamingModels.swift`

### 5.5 看到“全景素材打不开”

先查：

- `TSJY-0/tsjy/tsjy/AppModel.swift`
- `TSJY-0/tsjy/tsjy/WebSocketServers.swift`
- `TSJY-0/tsjy-V/tsjy-V/AppModel.swift`
- `TSJY-0/tsjy-V/tsjy-V/ImmersiveView.swift`

### 5.6 看到“relay 模式不通”

先查：

- `TSJY-0/tsjy-relay/server.js`
- `TSJY-0/tsjy/tsjy/AppModel.swift`
- `TSJY-0/tsjy-V/tsjy-V/AppModel.swift`

---

## 6. 经常需要成组修改的文件

### 6.1 改协议字段

通常一起改：

- `TSJY-0/tsjy/tsjy/StreamingModels.swift`
- `TSJY-0/tsjy-V/tsjy-V/StreamingModels.swift`

### 6.2 改视频链路

通常一起改：

- `TSJY-0/tsjy/tsjy/H264VideoEncoder.swift`
- `TSJY-0/tsjy/tsjy/WebSocketServers.swift`
- `TSJY-0/tsjy-V/tsjy-V/VideoStreamClient.swift`
- `TSJY-0/tsjy-V/tsjy-V/FrameDecodeService.swift`

### 6.3 改控制链路

通常一起改：

- `TSJY-0/tsjy-V/tsjy-V/ControlClient.swift`
- `TSJY-0/tsjy/tsjy/AppModel.swift`
- `TSJY-0/tsjy/tsjy/SiteControlBridge.swift`
- `TSJY-0/tsjy/tsjy/StreamingModels.swift`
- `TSJY-0/tsjy-V/tsjy-V/StreamingModels.swift`

### 6.4 改内容源

通常一起改：

- `TSJY-0/tsjy/tsjy/StreamingModels.swift`
- `TSJY-0/tsjy/tsjy/AppModel.swift`
- `TSJY-0/tsjy/tsjy/ContentView.swift`
- `TSJY-0/tsjy-V/tsjy-V/AppModel.swift`
- `TSJY-0/tsjy-V/tsjy-V/WebViewWindow.swift`
- `TSJY-0/tsjy-V/tsjy-V/VideoWindow.swift`
- `TSJY-0/tsjy-V/tsjy-V/ImmersiveView.swift`

---

## 7. 最后给未来自己的建议

每次准备改功能时，先问自己三件事：

1. 这次改的是网关、客户端，还是 relay？
2. 这次改的是 UI、流程、协议，还是传输？
3. 这次改动会不会影响另一端？

如果答案里包含“协议”或“传输”，就不要只改单边。

最稳妥的进入顺序通常是：

1. 先看对应侧的 `AppModel.swift`
2. 再看对应的协议模型 `StreamingModels.swift`
3. 再看具体传输或窗口文件
4. 最后回到 UI 文件收口

一句话记忆：

```text
流程先看 AppModel
协议先看 StreamingModels
传输先看 WebSocket/Client
界面先看 ContentView 或具体 Window
```
