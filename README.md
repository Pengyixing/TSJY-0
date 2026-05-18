# TSJY-0

TSJY-0 是一套面向施工现场远程观察与受限控制场景的多端系统原型，当前以 `Mac 边缘网关 + Vision Pro 客户端 + 可选 WebSocket 中继` 为核心形态。

项目目标不是替代现场安全系统，而是在不绕过现场联锁和审批机制的前提下，提供更直观的沉浸式远程观察、协同决策与受限控制能力。

## 项目概览

当前仓库包含三条主线：

- `tsjy/`：运行在 macOS 的边缘网关，负责视频采集、H.264 编码、WebSocket 分发、内容源管理与现场控制桥接
- `tsjy-V/`：运行在 visionOS 的 Vision Pro 客户端，负责设备发现、视频接收解码、沉浸式全景展示与控制入口
- `tsjy-relay/`：可选的 Node.js WebSocket 中继服务，用于跨网段或公网环境下转发视频与控制消息

## 系统架构

```text
Vision Pro Client (tsjy-V)
  |  video ws / control ws / media http
  v
Mac Gateway (tsjy)
  |  local device bridge / site control interface
  v
Site Device / PLC / Local Control System

Optional public path:
tsjy provider <-> tsjy-relay <-> tsjy-V consumer
```

系统默认采用三条链路协同工作：

- 视频链路：负责远程实时观看现场
- 控制链路：负责安全地下发和回传控制消息
- 素材链路：负责向 Vision Pro 分发网页、普通视频、全景照片和全景视频

默认端口：

- 视频 WebSocket：`8800`
- 控制 WebSocket：`8801`
- 素材 HTTP：`8802`

## 当前能力

- 支持 Mac 侧采集现场视频并编码为低延迟 H.264 流
- 支持 Vision Pro 侧接收、解码并展示实时视频
- 支持沉浸式全景观看与内容源切换
- 支持局域网自动发现与手动地址连接
- 支持将网页、普通视频、全景照片、全景视频作为内容源分发
- 支持受限控制入口与网关侧现场桥接
- 支持通过 `tsjy-relay` 进行跨网段中继转发

## 仓库结构

| 路径 | 说明 |
| --- | --- |
| `tsjy/` | Mac 边缘网关 Xcode 工程 |
| `tsjy-V/` | Vision Pro 客户端 Xcode 工程 |
| `tsjy-relay/` | Node.js WebSocket 中继服务 |
| `docs/` | 架构、源码导览与开发地图文档 |

## 快速开始

### 1. Mac 边缘网关

- 使用 Xcode 打开 `tsjy/tsjy.xcodeproj`
- 选择 macOS 目标并运行 `tsjy`
- 在网关界面中配置摄像头、启动服务并确认端口可用

### 2. Vision Pro 客户端

- 使用 Xcode 打开 `tsjy-V/tsjy-V.xcodeproj`
- 选择 Vision Pro 模拟器或真机运行 `tsjy-V`
- 通过自动发现或手动输入地址连接网关

### 3. 可选中继服务

在 `tsjy-relay/` 目录下运行：

```bash
npm install
npm start
```

或使用 Docker：

```bash
docker compose up --build
```

## 适用场景

- 施工现场远程观察与专家协同
- 基于 Vision Pro 的沉浸式远程巡检
- 跨网段视频与控制消息转发
- 受限控制流程验证与原型演示

## 安全说明

- 本仓库当前为系统原型与工程验证项目
- 任何远程控制能力都不应绕过现场 PLC、联锁、急停和人工确认机制
- 若用于真实生产环境，仍需补齐权限、审批、审计、工况校验和现场安全闭环

## 文档导航

- `docs/Code-Wiki.md`：源码导览、模块关系与推荐阅读顺序
- `docs/TSJY-0-开发地图.md`：按功能定位应优先修改的文件
- `tsjy/docs/远程管控及安全控制总体方案.md`：业务目标与安全控制总体思路

## 开发方式

建议直接在本仓库内进行持续开发：

1. 在 Trae 或 Xcode 中修改代码
2. 使用 Git 提交本地变更
3. 推送到 GitHub 远程仓库

## 说明

- 当前仓库聚焦于 `TSJY-0` 主线开发
- 历史目录、旧版本工程或外部素材目录不属于默认修改范围
- 欢迎基于当前架构继续扩展网关能力、客户端交互和安全控制流程
