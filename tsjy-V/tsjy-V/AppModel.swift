import Foundation
import Observation
import SwiftUI

@MainActor
@Observable
final class AppModel {
    enum ImmersiveSpaceState {
        case closed
        case inTransition
        case open
    }

    enum ConnectionMode: String, CaseIterable, Identifiable {
        case automatic
        case manual

        var id: String { rawValue }

        var title: String {
            switch self {
            case .automatic:
                "自动发现"
            case .manual:
                "手动输入"
            }
        }
    }

    let immersiveSpaceID = "ImmersiveSpace"
    var immersiveSpaceState = ImmersiveSpaceState.closed

    var discoveredGateways: [DiscoveredGateway] = []
    var selectedGateway: DiscoveredGateway?
    var connectionStatus = "未连接"
    var controlStatus = "未连接"
    var videoStatus = "未连接"
    var latestSnapshot: GatewaySnapshot?
    var videoConfiguration: VideoConfiguration?
    var latestFrameImage: CGImage?
    var latestFrameSequence: UInt64 = 0
    var latestFrameLabel = "暂无视频画面"
    var latestFrameLatencyMs: Int = 0
    var latestFrameAspectRatio: Double = 0
    var latestFrameType = "未知"
    var isPanoramaEligible = false
    var isSessionArmed = false
    var requestedRPM: Double = 0
    var lastServerMessage = "等待连接"
    var isUIFixed = false
    var sources: [ContentSourceItem] = []
    var sourceDetails: [String: ContentSourceItem] = [:]
    var defaultSourceIDs: [String] = []
    var selectedSource: ContentSourceItem?
    var immersivePanoramaSourceID: String?
    var sourceWindowPrefs: [String: WindowPreference] = [:]
    var connectionMode: ConnectionMode = .automatic
    var manualGatewayHost = ""
    var useRelayServer = false
    var manualVideoURLText = ""
    var manualControlURLText = ""
    var lastConnectionAttempt = ""
    var panoramaCacheStatusBySourceID: [String: String] = [:]

    enum PendingOpen {
        case web
        case video
        case immersivePanorama
    }

    struct WindowPreference: Codable, Hashable {
        var pinned: Bool
        var scale: Double
    }

    var pendingOpen: PendingOpen?

    private let discoveryClient = DiscoveryClient()
    private let videoClient = VideoStreamClient()
    private let controlClient = ControlClient()
    private let frameDecoder = FrameDecodeService()
    private var panoramaDownloadTasks: [String: Task<URL?, Never>] = [:]
    private let panoramaCacheDirectoryURL: URL = {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport.appendingPathComponent("tsjy-V/panorama-cache", isDirectory: true)
    }()

    init() {
        ensurePanoramaCacheDirectory()
        let frameDecoder = frameDecoder
        discoveryClient.onGatewaysChanged = { [weak self] gateways in
            self?.discoveredGateways = gateways
            if self?.selectedGateway == nil {
                self?.selectedGateway = gateways.first
            }
        }
        videoClient.onStatus = { [weak self] status in
            Task { @MainActor in
                self?.videoStatus = status
                self?.refreshConnectionStatus()
            }
        }
        videoClient.onConfiguration = { [weak self] configuration in
            Task { @MainActor in
                self?.videoConfiguration = configuration
            }
            frameDecoder.update(configuration: configuration)
        }
        videoClient.onFrame = { frame in
            frameDecoder.enqueue(frame: frame)
        }
        controlClient.onStatus = { [weak self] status in
            self?.controlStatus = status
            self?.refreshConnectionStatus()
        }
        controlClient.onServerMessage = { [weak self] message in
            self?.handle(serverMessage: message)
        }
        frameDecoder.onDecodedFrame = { [weak self] decoded in
            self?.latestFrameImage = decoded.image
            self?.latestFrameLabel = "帧 #\(decoded.sequence)  \(Int(decoded.size.width))x\(Int(decoded.size.height))"
            self?.latestFrameLatencyMs = max(0, Int(decoded.latency * 1000))
            let ratio = decoded.size.height > 0 ? Double(decoded.size.width / decoded.size.height) : 0
            self?.latestFrameAspectRatio = ratio
            if abs(ratio - 2.0) < 0.05 {
                self?.latestFrameType = "2:1 全景候选"
                self?.isPanoramaEligible = true
            } else if abs(ratio - (16.0 / 9.0)) < 0.05 {
                self?.latestFrameType = "普通 16:9 / 非360"
                self?.isPanoramaEligible = false
            } else {
                self?.latestFrameType = "未识别输入"
                self?.isPanoramaEligible = false
            }
            self?.latestFrameSequence = decoded.sequence
        }
    }

    func startDiscovery() {
        discoveryClient.start()
    }

    func stopDiscovery() {
        discoveryClient.stop()
    }

    func connectSelectedGateway() {
        guard let gateway = selectedGateway,
              let videoURL = gateway.videoURL,
              let controlURL = gateway.controlURL else {
            connectionStatus = "请选择可用网关"
            return
        }

        connect(videoURL: videoURL, controlURL: controlURL, description: "\(gateway.name) \(gateway.host)")
    }

    func connectManualGateway() {
        guard let resolved = resolveManualConnection() else {
            connectionStatus = "请输入主机/IP，或完整的视频/控制 WebSocket 地址"
            return
        }

        connect(
            videoURL: resolved.videoURL,
            controlURL: resolved.controlURL,
            description: resolved.description
        )
    }

    private func connect(videoURL: URL, controlURL: URL, description: String) {
        disconnect()
        latestFrameImage = nil
        latestFrameSequence = 0
        latestFrameLabel = "正在等待视频画面"
        latestFrameLatencyMs = 0
        latestFrameAspectRatio = 0
        latestFrameType = "未知"
        isPanoramaEligible = false
        videoClient.connect(url: videoURL)
        controlClient.connect(url: controlURL)
        lastConnectionAttempt = "视频 \(videoURL.absoluteString) | 控制 \(controlURL.absoluteString)"
        connectionStatus = "正在连接 \(description)"
    }

    func disconnect() {
        videoClient.disconnect()
        controlClient.disconnect()
        latestSnapshot = nil
        isSessionArmed = false
        sources = []
        sourceDetails = [:]
        defaultSourceIDs = []
        selectedSource = nil
        immersivePanoramaSourceID = nil
        pendingOpen = nil
        panoramaCacheStatusBySourceID = [:]
        lastConnectionAttempt = ""
        refreshConnectionStatus()
    }

    func armControl() {
        controlClient.arm()
    }

    func startPump() {
        controlClient.startPump()
    }

    func stopPump() {
        controlClient.stopPump()
    }

    func applyRequestedRPM() {
        controlClient.setCutterRPM(requestedRPM)
    }

    func emergencyStop() {
        controlClient.emergencyStop(reason: "Vision Pro 操作员触发")
    }

    func openSource(id: String) {
        guard let source = sources.first(where: { $0.id == id }) else { return }
        sourceDetails[id] = source
        selectedSource = source
        if source.type.isPanoramaScene {
            immersivePanoramaSourceID = source.id
            pendingOpen = .immersivePanorama
        } else {
            pendingOpen = source.type == .url ? .web : .video
        }
    }

    func useLivePanoramaFeed() {
        immersivePanoramaSourceID = nil
        pendingOpen = nil
    }

    func sourceURLWithAuth(_ source: ContentSourceItem) -> URL? {
        if source.type == .url, let raw = source.url, var components = URLComponents(string: raw) {
            if source.requiresAuth == true, let user = source.username, !user.isEmpty {
                components.user = user
                if let password = source.password, !password.isEmpty {
                    components.password = password
                }
            }
            return components.url
        }
        if source.type == .video || source.type.isPanoramaScene, let raw = source.streamUrl {
            return URL(string: raw)
        }
        return nil
    }

    func localPlaybackURL(for source: ContentSourceItem) async -> URL? {
        guard source.type.isPanoramaScene else {
            return sourceURLWithAuth(source)
        }

        ensurePanoramaCacheDirectory()

        if let localURL = existingCachedURL(for: source) {
            panoramaCacheStatusBySourceID[source.id] = "本地已缓存"
            return localURL
        }

        if let existingTask = panoramaDownloadTasks[source.id] {
            panoramaCacheStatusBySourceID[source.id] = "缓存中"
            return await existingTask.value
        }

        guard let remoteURL = sourceURLWithAuth(source) else {
            panoramaCacheStatusBySourceID[source.id] = "缓存失败"
            return nil
        }

        panoramaCacheStatusBySourceID[source.id] = "缓存中"
        let task = Task<URL?, Never> { [weak self] in
            guard let self else { return nil }
            do {
                let (temporaryURL, response) = try await URLSession.shared.download(from: remoteURL)
                if let http = response as? HTTPURLResponse, !(200...399).contains(http.statusCode) {
                    await MainActor.run {
                        self.panoramaCacheStatusBySourceID[source.id] = "缓存失败"
                        self.panoramaDownloadTasks[source.id] = nil
                    }
                    return nil
                }

                let destinationURL = self.cacheFileURL(for: source)
                try self.replaceCachedFile(at: destinationURL, with: temporaryURL, sourceID: source.id)
                await MainActor.run {
                    self.panoramaCacheStatusBySourceID[source.id] = "本地已缓存"
                    self.panoramaDownloadTasks[source.id] = nil
                }
                return destinationURL
            } catch {
                await MainActor.run {
                    self.panoramaCacheStatusBySourceID[source.id] = "缓存失败"
                    self.panoramaDownloadTasks[source.id] = nil
                }
                return nil
            }
        }
        panoramaDownloadTasks[source.id] = task
        return await task.value
    }

    func prefetchPanoramaSourcesIfNeeded() {
        for source in sources where source.type.isPanoramaScene {
            if existingCachedURL(for: source) != nil {
                panoramaCacheStatusBySourceID[source.id] = "本地已缓存"
                continue
            }
            if panoramaDownloadTasks[source.id] != nil {
                continue
            }
            Task {
                _ = await localPlaybackURL(for: source)
            }
        }
    }

    func cacheStatusText(for sourceID: String) -> String? {
        panoramaCacheStatusBySourceID[sourceID]
    }

    var immersivePanoramaSource: ContentSourceItem? {
        guard let immersivePanoramaSourceID else { return nil }
        return sourceDetails[immersivePanoramaSourceID] ?? sources.first(where: { $0.id == immersivePanoramaSourceID })
    }

    func setWindowPreference(sourceID: String, pinned: Bool, scale: Double) {
        sourceWindowPrefs[sourceID] = WindowPreference(pinned: pinned, scale: scale)
    }

    func windowPreference(sourceID: String) -> WindowPreference {
        sourceWindowPrefs[sourceID] ?? WindowPreference(pinned: false, scale: 1.0)
    }

    private func handle(serverMessage: ControlServerMessage) {
        lastServerMessage = serverMessage.message
        if let snapshot = serverMessage.snapshot {
            latestSnapshot = snapshot
            sources = snapshot.contentSources
                .filter { $0.enabled && $0.showOnVisionPro }
                .sorted { $0.sortOrder < $1.sortOrder }
            for source in sources {
                sourceDetails[source.id] = source
            }
            defaultSourceIDs = snapshot.defaultSourceIDs
            if let cutter = snapshot.devices.first(where: { $0.id == "cutterhead" }),
               let rpm = cutter.rpm {
                requestedRPM = rpm
            }
            if let immersivePanoramaSourceID,
               !sources.contains(where: { $0.id == immersivePanoramaSourceID }) {
                self.immersivePanoramaSourceID = nil
            }
            prefetchPanoramaSourcesIfNeeded()
        }
        isSessionArmed = serverMessage.snapshot?.lockState.contains("已授权") ?? false
        refreshConnectionStatus()
    }

    private func refreshConnectionStatus() {
        if controlStatus.contains("断开") || controlStatus.contains("失败")
            || videoStatus.contains("断开") || videoStatus.contains("失败") {
            if lastConnectionAttempt.isEmpty {
                connectionStatus = "连接失败 | 视频: \(videoStatus) | 控制: \(controlStatus)"
            } else {
                connectionStatus = "连接失败 | \(lastConnectionAttempt)"
            }
        } else if controlStatus.contains("连接中") || videoStatus.contains("连接中") {
            if lastConnectionAttempt.isEmpty {
                connectionStatus = "连接中 | 视频: \(videoStatus) | 控制: \(controlStatus)"
            } else {
                connectionStatus = "连接中 | \(lastConnectionAttempt)"
            }
        } else if controlStatus.contains("已连接") || videoStatus.contains("已连接") {
            connectionStatus = "视频: \(videoStatus) | 控制: \(controlStatus)"
        } else {
            connectionStatus = "未连接"
        }
    }

    var manualConnectionPreviewText: String {
        guard let resolved = resolveManualConnection() else {
            return "待生成 WebSocket 地址"
        }
        return "视频: \(resolved.videoURL.absoluteString)\n控制: \(resolved.controlURL.absoluteString)"
    }

    private func resolveManualConnection() -> (videoURL: URL, controlURL: URL, description: String)? {
        let host = manualGatewayHost.trimmingCharacters(in: .whitespacesAndNewlines)
        let videoText = manualVideoURLText.trimmingCharacters(in: .whitespacesAndNewlines)
        let controlText = manualControlURLText.trimmingCharacters(in: .whitespacesAndNewlines)

        let videoURL = !videoText.isEmpty
            ? normalizeSocketURL(videoText, defaultPort: TSJYNetwork.videoPort)
            : (!host.isEmpty ? makeSocketURL(host: host, port: TSJYNetwork.videoPort) : nil)
        let controlURL = !controlText.isEmpty
            ? normalizeSocketURL(controlText, defaultPort: TSJYNetwork.controlPort)
            : (!host.isEmpty ? makeSocketURL(host: host, port: TSJYNetwork.controlPort) : nil)

        guard let videoURL, let controlURL else { return nil }
        let description = host.isEmpty ? (videoURL.host ?? videoURL.absoluteString) : host
        return (videoURL, controlURL, description)
    }

    private func normalizeSocketURL(_ text: String, defaultPort: Int) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.contains("://") {
            let normalizedText = normalizedSocketURLString(trimmed)
            guard var components = URLComponents(string: normalizedText) else { return nil }
            if components.scheme == nil {
                components.scheme = "ws"
            }
            if components.port == nil {
                components.port = defaultPort
            }
            if useRelayServer, components.path.isEmpty || components.path == "/" {
                components.path = "/consumer"
            }
            return components.url
        }
        return makeSocketURL(host: trimmed, port: defaultPort)
    }

    private func makeSocketURL(host: String, port: Int) -> URL? {
        let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let hostOnly = normalizedURLHost(trimmed)
        if let components = URLComponents(string: trimmed), components.host != nil {
            var normalized = components
            normalized.scheme = normalized.scheme ?? "ws"
            normalized.port = normalized.port ?? port
            if useRelayServer {
                normalized.path = "/consumer"
            }
            return normalized.url
        }

        var components = URLComponents()
        components.scheme = "ws"
        components.host = hostOnly
        components.port = port
        if useRelayServer {
            components.path = "/consumer"
        }
        return components.url
    }

    private func normalizedURLHost(_ host: String) -> String {
        let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return trimmed }
        if trimmed.hasPrefix("[") && trimmed.hasSuffix("]") {
            return String(trimmed.dropFirst().dropLast())
        }
        return trimmed
    }

    private func normalizedSocketURLString(_ value: String) -> String {
        guard let schemeRange = value.range(of: "://") else {
            return value
        }
        let prefix = value[..<schemeRange.upperBound]
        let suffix = value[schemeRange.upperBound...]
        guard !suffix.hasPrefix("["),
              let slashIndex = suffix.firstIndex(where: { $0 == "/" || $0 == "?" || $0 == "#" }) else {
            let authority = String(suffix)
            if authority.filter({ $0 == ":" }).count >= 2 {
                return "\(prefix)[\(authority)]"
            }
            return value
        }

        let authority = String(suffix[..<slashIndex])
        let remainder = String(suffix[slashIndex...])
        if authority.filter({ $0 == ":" }).count >= 2 {
            return "\(prefix)[\(authority)]\(remainder)"
        }
        return value
    }

    private func ensurePanoramaCacheDirectory() {
        do {
            try FileManager.default.createDirectory(at: panoramaCacheDirectoryURL, withIntermediateDirectories: true)
        } catch {
            lastServerMessage = "创建本地缓存目录失败: \(error.localizedDescription)"
        }
    }

    private func existingCachedURL(for source: ContentSourceItem) -> URL? {
        let candidate = cacheFileURL(for: source)
        if FileManager.default.fileExists(atPath: candidate.path) {
            return candidate
        }
        return nil
    }

    private func cacheFileURL(for source: ContentSourceItem) -> URL {
        let ext = cacheFileExtension(for: source)
        let updatedSlug = source.updatedAt
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: ".", with: "-")
        return panoramaCacheDirectoryURL
            .appendingPathComponent("\(source.id)-\(updatedSlug)", isDirectory: false)
            .appendingPathExtension(ext)
    }

    private func cacheFileExtension(for source: ContentSourceItem) -> String {
        if let relativePath = source.mediaRelativePath,
           !relativePath.isEmpty,
           let ext = relativePath.split(separator: "/").last?.split(separator: ".").last,
           !ext.isEmpty {
            return String(ext)
        }
        if let streamURL = source.streamUrl,
           let url = URL(string: streamURL) {
            let ext = url.pathExtension
            if !ext.isEmpty {
                return ext
            }
        }
        switch source.type {
        case .panoramaPhoto:
            return "jpg"
        case .panoramaVideo:
            return "mp4"
        default:
            return "bin"
        }
    }

    private func replaceCachedFile(at destinationURL: URL, with temporaryURL: URL, sourceID: String) throws {
        let fileManager = FileManager.default
        let prefix = "\(sourceID)-"
        if let existingFiles = try? fileManager.contentsOfDirectory(at: panoramaCacheDirectoryURL, includingPropertiesForKeys: nil) {
            for fileURL in existingFiles where fileURL.lastPathComponent.hasPrefix(prefix) {
                try? fileManager.removeItem(at: fileURL)
            }
        }
        if fileManager.fileExists(atPath: destinationURL.path) {
            try fileManager.removeItem(at: destinationURL)
        }
        try fileManager.moveItem(at: temporaryURL, to: destinationURL)
    }
}
