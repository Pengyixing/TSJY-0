import Foundation

@MainActor
final class SiteControlBridge {
    var onStateChanged: ((String) -> Void)?
    var onLog: ((String) -> Void)?

    private var websocket: URLSessionWebSocketTask?
    private var devices = GatewaySnapshot.placeholder.devices
    private var currentState = "未连接现场接口，当前使用内置模拟设备"

    func connect(to endpoint: String) async throws {
        let trimmed = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            currentState = "未配置现场接口，当前使用内置模拟设备"
            onStateChanged?(currentState)
            return
        }
        guard let url = URL(string: trimmed) else {
            throw NSError(domain: "tsjy.site", code: 1, userInfo: [NSLocalizedDescriptionKey: "现场 WebSocket 地址无效"])
        }
        disconnect()
        let task = URLSession.shared.webSocketTask(with: url)
        websocket = task
        task.resume()
        currentState = "已连接现场接口: \(trimmed)"
        onStateChanged?(currentState)
        onLog?("现场接口已连接: \(trimmed)")
        receiveLoop()
    }

    func disconnect() {
        websocket?.cancel(with: .goingAway, reason: nil)
        websocket = nil
        currentState = "未连接现场接口，当前使用内置模拟设备"
        onStateChanged?(currentState)
    }

    func snapshot() -> GatewaySnapshot {
        GatewaySnapshot(
            gatewayName: "tsjy-gateway",
            gatewayStatus: "已启动",
            siteStatus: currentState,
            videoStatus: "暂无视频帧",
            lockState: "未锁定",
            videoPort: Int(TSJYNetwork.videoPort),
            controlPort: Int(TSJYNetwork.controlPort),
            videoClientCount: 0,
            controlClientCount: 0,
            devices: devices,
            contentSources: [],
            defaultSourceIDs: []
        )
    }

    func execute(deviceID: String, action: String, parameters: [String: Double], commandID: String) async -> SiteCommandResult {
        if let websocket {
            let payload = ControlClientMessage(
                type: "siteCommand",
                clientID: "tsjy-gateway",
                sessionID: nil,
                commandID: commandID,
                deviceID: deviceID,
                action: action,
                parameters: parameters,
                reason: nil
            )
            do {
                let data = try JSONEncoder.tsjy.encode(payload)
                try await websocket.send(.string(String(decoding: data, as: UTF8.self)))
                applyMockMutation(deviceID: deviceID, action: action, parameters: parameters)
                onStateChanged?(currentState)
                return SiteCommandResult(accepted: true, message: "命令已转发到现场接口")
            } catch {
                onLog?("现场接口发送失败，已切换到本地模拟执行: \(error.localizedDescription)")
            }
        }
        applyMockMutation(deviceID: deviceID, action: action, parameters: parameters)
        return SiteCommandResult(accepted: true, message: "已在本地模拟设备上执行 \(deviceID).\(action)")
    }

    func emergencyStop(reason: String) -> SiteCommandResult {
        devices = devices.map { device in
            switch device.id {
            case "auxPump":
                return SiteDeviceState(id: device.id, name: device.name, summary: "已急停", isRunning: false, rpm: nil, minRPM: nil, maxRPM: nil)
            case "cutterhead":
                return SiteDeviceState(id: device.id, name: device.name, summary: "已急停", isRunning: false, rpm: 0, minRPM: 0, maxRPM: 6)
            default:
                return device
            }
        }
        onLog?("执行急停: \(reason)")
        return SiteCommandResult(accepted: true, message: "已执行急停")
    }

    private func applyMockMutation(deviceID: String, action: String, parameters: [String: Double]) {
        devices = devices.map { device in
            guard device.id == deviceID else { return device }
            switch (deviceID, action) {
            case ("auxPump", "start"):
                return SiteDeviceState(id: device.id, name: device.name, summary: "运行中", isRunning: true, rpm: nil, minRPM: nil, maxRPM: nil)
            case ("auxPump", "stop"):
                return SiteDeviceState(id: device.id, name: device.name, summary: "已停止", isRunning: false, rpm: nil, minRPM: nil, maxRPM: nil)
            case ("cutterhead", "setRPM"):
                let rpm = max(0, min(6, parameters["rpm"] ?? device.rpm ?? 0))
                return SiteDeviceState(id: device.id, name: device.name, summary: "转速 \(String(format: "%.2f", rpm)) rpm", isRunning: rpm > 0, rpm: rpm, minRPM: 0, maxRPM: 6)
            default:
                return device
            }
        }
        onStateChanged?(currentState)
    }

    private func receiveLoop() {
        guard let websocket else { return }
        Task {
            do {
                let message = try await websocket.receive()
                switch message {
                case .string(let text):
                    handleIncomingText(text)
                case .data(let data):
                    if let text = String(data: data, encoding: .utf8) {
                        handleIncomingText(text)
                    }
                @unknown default:
                    break
                }
                receiveLoop()
            } catch {
                currentState = "现场接口已断开，当前使用内置模拟设备"
                onStateChanged?(currentState)
                onLog?("现场接口接收失败: \(error.localizedDescription)")
                self.websocket = nil
            }
        }
    }

    private func handleIncomingText(_ text: String) {
        guard let data = text.data(using: .utf8),
              let serverMessage = try? JSONDecoder.tsjy.decode(ControlServerMessage.self, from: data),
              let snapshot = serverMessage.snapshot else {
            onLog?("现场接口原始消息: \(text)")
            return
        }
        devices = snapshot.devices
        currentState = serverMessage.message
        onStateChanged?(currentState)
    }
}
