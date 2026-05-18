import AVFoundation
import Darwin
import Foundation
import Observation
import CoreGraphics

@MainActor
@Observable
final class AppModel {
    struct LogEntry: Identifiable {
        let id = UUID()
        let timestamp: String
        let message: String
    }

    private enum PanoramaAssetKind {
        case photo
        case video
    }

    var gatewayName = Host.current().localizedName ?? "tsjy-gateway"
    var isGatewayRunning = false
    var gatewayStatus = "未启动"

    var availableCameras: [CameraDeviceInfo] = []
    var selectedCameraID: String?
    var selectedCameraName = "未选择"

    var siteEndpointText = "ws://127.0.0.1:9001"
    var siteStatus = "未连接现场接口，当前使用内置模拟设备"

    var connectedVideoClients = 0
    var connectedControlClients = 0
    var lastFrameInfo = "暂无视频帧"
    var latestSnapshot = GatewaySnapshot.placeholder
    var logEntries: [LogEntry] = []
    var panoramaSettings = PanoramaProjectionSettings.default
    var supportedFormats: [CameraFormatInfo] = []
    var rawPreviewImage: CGImage?
    var processedPreviewImage: CGImage?
    var rawFrameWidth = 0
    var rawFrameHeight = 0
    var rawFrameAspectRatio = 0.0
    var rawFrameType = "未知"
    var projectionMode = "Raw"
    var isSpherePreviewEnabled = false
    var rawFramesDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("tsjy-raw-frames", isDirectory: true).path
    var contentSources: [ContentSourceItem] = AppModel.defaultContentSources
    var selectedContentSourceID: String?
    var gatewayReachableHosts: [String] = []
    var manualGatewayHost = ""
    var relayServerHost = ""
    private var currentVideoConfiguration = VideoConfiguration(
        codec: "h264",
        width: 2880,
        height: 1440,
        targetFPS: 30,
        bitrate: 16_000_000,
        nalUnitHeaderLength: 4,
        parameterSets: [],
        streamName: "Insta360 Panorama"
    )

    static let defaultContentSources: [ContentSourceItem] = [
        .makeURL(
            id: "site-dashboard",
            name: "管理平台",
            url: "https://yz.yangzhoumetro.com:16000",
            sortOrder: 0,
            group: "现场系统",
            description: "现场管理平台网页"
        ),
        .makeURL(
            id: "tunnel-status",
            name: "掘进平台",
            url: "https://www.apple.com",
            sortOrder: 1,
            group: "测试页面",
            description: "内容窗口联调占位源"
        )
    ]

    private let cameraService = CameraCaptureService()
    private let videoServer = VideoWebSocketServer()
    private let controlServer = ControlWebSocketServer()
    private let videoRelay = VideoRelayProvider()
    private let controlRelay = ControlRelayProvider()
    private let mediaServer = StaticFileHTTPServer()
    private let discoveryPublisher = DiscoveryPublisher()
    private let siteBridge = SiteControlBridge()
    private let safetyManager = ControlSafetyManager()
    private var contentSourceHealthTimer: Timer?
    private let sourceStoreURL: URL = {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("tsjy", isDirectory: true)
        return dir.appendingPathComponent("sources.json")
    }()
    private let panoramaLibraryRootURL: URL = {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("tsjy/panorama-library", isDirectory: true)
        return dir
    }()
    private let suggestedPanoramaImportURL = URL(
        fileURLWithPath: "/Users/pengyixing/Desktop/远程管控/360素材",
        isDirectory: true
    )

    private func refreshGatewayReachableHosts() {
        gatewayReachableHosts = Self.discoverLocalIPv4Hosts()
        if gatewayReachableHosts.isEmpty {
            gatewayReachableHosts = ["127.0.0.1"]
        }
    }

    private static func discoverLocalIPv4Hosts() -> [String] {
        var addresses: [String] = []
        var pointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&pointer) == 0, let first = pointer else {
            return []
        }
        defer { freeifaddrs(pointer) }

        // Only advertise physical or cellular-style interfaces.
        // Tunnel/virtual adapters (for example utun) produce IPs that Vision Pro
        // usually cannot reach directly, so they should not be suggested here.
        let preferredPrefixes = ["en", "pdp_ip"]
        for interface in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let flags = Int32(interface.pointee.ifa_flags)
            let isUp = (flags & IFF_UP) != 0
            let isLoopback = (flags & IFF_LOOPBACK) != 0
            guard isUp, !isLoopback,
                  let address = interface.pointee.ifa_addr,
                  address.pointee.sa_family == UInt8(AF_INET) else {
                continue
            }

            let name = String(cString: interface.pointee.ifa_name)
            guard preferredPrefixes.contains(where: { name.hasPrefix($0) }) else {
                continue
            }

            var hostBuffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let result = getnameinfo(
                address,
                socklen_t(address.pointee.sa_len),
                &hostBuffer,
                socklen_t(hostBuffer.count),
                nil,
                0,
                NI_NUMERICHOST
            )
            guard result == 0 else { continue }
            let host = String(cString: hostBuffer)
            if !addresses.contains(host) {
                addresses.append(host)
            }
        }
        return addresses
    }

    init() {
        loadContentSources()
        wireServices()
        refreshGatewayReachableHosts()
        ensurePanoramaLibraryReady()
        ensureMediaServerRunning()
        autoImportSuggestedPanoramaDirectoryIfNeeded()
        startContentSourceHealthCheck()
        Task {
            await refreshCameras()
            await refreshSnapshot(reason: "初始加载")
        }
    }

    func refreshCameras() async {
        do {
            let cameras = try await cameraService.refreshDevices()
            availableCameras = cameras
            if selectedCameraID == nil {
                selectedCameraID = cameras.first?.id
            }
            selectedCameraName = cameras.first(where: { $0.id == selectedCameraID })?.name ?? "未选择"
            refreshSupportedFormats()
        } catch {
            log("摄像头枚举失败: \(error.localizedDescription)")
        }
    }

    func startGateway() {
        guard !isGatewayRunning else { return }
        Task {
            do {
                refreshGatewayReachableHosts()
                ensureMediaServerRunning()
                try await refreshAndSelectDefaultCamera()
                try await cameraService.start(deviceID: selectedCameraID)
                try videoServer.start(port: TSJYNetwork.videoPort)
                try controlServer.start(port: TSJYNetwork.controlPort)
                
                let trimmedRelay = relayServerHost.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmedRelay.isEmpty,
                   let videoURL = makeSocketURL(host: trimmedRelay, port: 8800, path: "/provider"),
                   let controlURL = makeSocketURL(host: trimmedRelay, port: 8801, path: "/provider") {
                    videoRelay.start(url: videoURL)
                    controlRelay.start(url: controlURL)
                }
                
                discoveryPublisher.start(
                    name: gatewayName,
                    serviceType: TSJYNetwork.bonjourType,
                    controlPort: TSJYNetwork.controlPort,
                    videoPort: TSJYNetwork.videoPort
                )
                isGatewayRunning = true
                gatewayStatus = "网关已启动"
                log("网关启动成功，视频端口 \(TSJYNetwork.videoPort)，控制端口 \(TSJYNetwork.controlPort)")
                await refreshSnapshot(reason: "网关启动")
            } catch {
                let failure = "网关启动失败: \(error.localizedDescription)"
                gatewayStatus = failure
                log(failure)
                cameraService.stop(notify: false)
                videoServer.stop()
                controlServer.stop()
                videoRelay.stop()
                controlRelay.stop()
                discoveryPublisher.stop()
                isGatewayRunning = false
                connectedVideoClients = 0
                connectedControlClients = 0
                lastFrameInfo = "暂无视频帧"
                safetyManager.reset()
                await refreshSnapshot(reason: failure)
            }
        }
    }

    func stopGateway() {
        cameraService.stop()
        videoServer.stop()
        controlServer.stop()
        videoRelay.stop()
        controlRelay.stop()
        discoveryPublisher.stop()
        mediaServer.stop()
        isGatewayRunning = false
        connectedVideoClients = 0
        connectedControlClients = 0
        gatewayStatus = "已停止"
        lastFrameInfo = "暂无视频帧"
        safetyManager.reset()
        ensureMediaServerRunning()
        Task { await refreshSnapshot(reason: "网关停止") }
    }

    var preferredPublishedGatewayHost: String {
        let trimmed = manualGatewayHost.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed
        }
        return gatewayReachableHosts.first ?? "127.0.0.1"
    }

    var publishedVideoSocketURL: String {
        makeSocketURL(host: preferredPublishedGatewayHost, port: Int(TSJYNetwork.videoPort))?.absoluteString
            ?? "ws://127.0.0.1:\(TSJYNetwork.videoPort)"
    }

    var publishedControlSocketURL: String {
        makeSocketURL(host: preferredPublishedGatewayHost, port: Int(TSJYNetwork.controlPort))?.absoluteString
            ?? "ws://127.0.0.1:\(TSJYNetwork.controlPort)"
    }

    var publishedMediaBaseURL: String {
        makeHTTPURL(host: preferredPublishedGatewayHost, port: Int(TSJYNetwork.mediaPort))?.absoluteString
            ?? "http://127.0.0.1:\(TSJYNetwork.mediaPort)"
    }

    var panoramaLibraryDirectory: String {
        panoramaLibraryRootURL.path
    }

    var suggestedPanoramaImportPath: String? {
        FileManager.default.fileExists(atPath: suggestedPanoramaImportURL.path)
            ? suggestedPanoramaImportURL.path
            : nil
    }

    func publishedVideoSocketURL(host: String) -> String {
        makeSocketURL(host: host, port: Int(TSJYNetwork.videoPort))?.absoluteString
            ?? "ws://127.0.0.1:\(TSJYNetwork.videoPort)"
    }

    func publishedControlSocketURL(host: String) -> String {
        makeSocketURL(host: host, port: Int(TSJYNetwork.controlPort))?.absoluteString
            ?? "ws://127.0.0.1:\(TSJYNetwork.controlPort)"
    }

    func publishedMediaFileURL(relativePath: String, host: String? = nil) -> String {
        let targetHost = (host?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? preferredPublishedGatewayHost
        guard var components = makeHTTPComponents(host: targetHost, port: Int(TSJYNetwork.mediaPort)) else {
            return "http://127.0.0.1:\(TSJYNetwork.mediaPort)/media"
        }
        let encodedPath = relativePath
            .split(separator: "/", omittingEmptySubsequences: true)
            .map(String.init)
        components.percentEncodedPath = "/media/" + encodedPath.map {
            $0.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? $0
        }.joined(separator: "/")
        return components.url?.absoluteString ?? "http://127.0.0.1:\(TSJYNetwork.mediaPort)/media"
    }

    private func makeSocketURL(host: String, port: Int, path: String = "") -> URL? {
        var components = URLComponents()
        components.scheme = "ws"
        components.host = normalizedURLHost(host)
        components.port = port
        components.path = path
        return components.url
    }

    private func makeHTTPURL(host: String, port: Int, path: String = "") -> URL? {
        var components = makeHTTPComponents(host: host, port: port)
        components?.path = path
        return components?.url
    }

    private func makeHTTPComponents(host: String, port: Int) -> URLComponents? {
        var components = URLComponents()
        components.scheme = "http"
        components.host = normalizedURLHost(host)
        components.port = port
        return components.host == nil ? nil : components
    }

    private func normalizedURLHost(_ host: String) -> String {
        let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return trimmed }
        if trimmed.hasPrefix("[") && trimmed.hasSuffix("]") {
            return String(trimmed.dropFirst().dropLast())
        }
        return trimmed
    }

    func importSuggestedPanoramaDirectory() {
        guard let path = suggestedPanoramaImportPath else {
            log("默认 360 素材目录不存在")
            return
        }
        importPanoramaDirectory(url: URL(fileURLWithPath: path, isDirectory: true))
    }

    func importPanoramaDirectory(url: URL) {
        ensurePanoramaLibraryReady()
        do {
            let sources = try buildPanoramaSources(fromDirectory: url)
            applyImportedPanoramaSources(
                sources,
                reason: "已导入目录 \(url.lastPathComponent)"
            )
        } catch {
            log("导入全景目录失败: \(error.localizedDescription)")
        }
    }

    func importPanoramaFiles(urls: [URL]) {
        ensurePanoramaLibraryReady()
        do {
            let sources = try buildPanoramaSources(fromFiles: urls)
            applyImportedPanoramaSources(
                sources,
                reason: "已导入 \(sources.count) 个全景文件"
            )
        } catch {
            log("导入全景文件失败: \(error.localizedDescription)")
        }
    }

    func connectSite() {
        Task {
            do {
                try await siteBridge.connect(to: siteEndpointText)
            } catch {
                log("连接现场接口失败，将继续使用模拟设备: \(error.localizedDescription)")
            }
            await refreshSnapshot(reason: "现场连接变化")
        }
    }

    func disconnectSite() {
        Task {
            await siteBridge.disconnect()
            await refreshSnapshot(reason: "现场断开")
        }
    }

    func sendMockEmergencyStop() {
        Task {
            _ = await siteBridge.emergencyStop(reason: "来自 Mac 控制台")
            safetyManager.forceEmergencyStop(reason: "Mac 本地急停")
            await refreshSnapshot(reason: "Mac 急停")
            broadcastSnapshot(type: "alarm", message: "已触发急停")
        }
    }

    func updateSourceLayout(_ layout: PanoramaSourceLayout) {
        panoramaSettings.sourceLayout = layout
        log("输入布局切换为 \(layout.displayName)")
    }

    func selectCamera(id: String) {
        selectedCameraID = id
        selectedCameraName = availableCameras.first(where: { $0.id == id })?.name ?? "未选择"
        refreshSupportedFormats()
    }

    func selectContentSource(id: String?) {
        selectedContentSourceID = id
    }

    func addContentSource(type: ContentSourceType) {
        let nextOrder = (contentSources.map(\.sortOrder).max() ?? 0) + 1
        let source: ContentSourceItem
        switch type {
        case .url:
            source = .makeURL(
                id: "source-\(UUID().uuidString.lowercased())",
                name: "新建URL源",
                url: "https://",
                sortOrder: nextOrder,
                group: "默认"
            )
        case .video:
            source = .makeVideo(
                id: "source-\(UUID().uuidString.lowercased())",
                name: "新建VIDEO源",
                streamUrl: "https://",
                sortOrder: nextOrder,
                group: "默认"
            )
        case .panoramaPhoto:
            source = .makePanoramaPhoto(
                id: "source-\(UUID().uuidString.lowercased())",
                name: "新建全景照片",
                mediaURL: "http://",
                localFilePath: "",
                mediaRelativePath: "",
                mediaMimeType: "image/jpeg",
                sortOrder: nextOrder,
                group: "全景素材"
            )
        case .panoramaVideo:
            source = .makePanoramaVideo(
                id: "source-\(UUID().uuidString.lowercased())",
                name: "新建全景视频",
                mediaURL: "http://",
                localFilePath: "",
                mediaRelativePath: "",
                mediaMimeType: "video/mp4",
                sortOrder: nextOrder,
                group: "全景素材"
            )
        }
        upsertContentSource(source)
        selectedContentSourceID = source.id
    }

    func upsertContentSource(_ source: ContentSourceItem) {
        if let index = contentSources.firstIndex(where: { $0.id == source.id }) {
            var updated = source
            updated.updatedAt = ContentSourceItem.nowISO()
            if updated.createdAt.isEmpty {
                updated.createdAt = contentSources[index].createdAt
            }
            contentSources[index] = updated
        } else {
            var inserted = source
            let ts = ContentSourceItem.nowISO()
            if inserted.createdAt.isEmpty { inserted.createdAt = ts }
            inserted.updatedAt = ts
            contentSources.append(inserted)
        }
        sortContentSources()
        saveContentSources()
        selectedContentSourceID = source.id
        syncContentSourcesToClients(reason: "内容源已保存：\(source.name)")
    }

    func removeSelectedContentSource() {
        guard let id = selectedContentSourceID else { return }
        contentSources.removeAll { $0.id == id }
        sortContentSources()
        saveContentSources()
        selectedContentSourceID = contentSources.first?.id
        syncContentSourcesToClients(reason: "内容源已删除")
    }

    func moveSelectedContentSourceUp() {
        guard let id = selectedContentSourceID,
              let index = contentSources.firstIndex(where: { $0.id == id }),
              index > 0 else { return }
        contentSources.swapAt(index, index - 1)
        normalizeContentSourceOrder()
        saveContentSources()
        syncContentSourcesToClients(reason: "内容源排序已更新")
    }

    func moveSelectedContentSourceDown() {
        guard let id = selectedContentSourceID,
              let index = contentSources.firstIndex(where: { $0.id == id }),
              index < contentSources.count - 1 else { return }
        contentSources.swapAt(index, index + 1)
        normalizeContentSourceOrder()
        saveContentSources()
        syncContentSourcesToClients(reason: "内容源排序已更新")
    }

    func refreshContentSourceStatus() {
        Task {
            var updated = contentSources
            for index in updated.indices {
                let source = updated[index]
                let target = distributedURLString(for: source)
                guard let target, let url = URL(string: target) else {
                    updated[index].lastStatus = "invalid-url"
                    updated[index].lastCheckedAt = ContentSourceItem.nowISO()
                    continue
                }
                var request = URLRequest(url: url)
                request.httpMethod = "HEAD"
                request.timeoutInterval = 3
                do {
                    let (_, response) = try await URLSession.shared.data(for: request)
                    if let http = response as? HTTPURLResponse, (200...399).contains(http.statusCode) {
                        updated[index].lastStatus = "ok"
                    } else {
                        updated[index].lastStatus = "http-error"
                    }
                } catch {
                    updated[index].lastStatus = "unreachable"
                }
                updated[index].lastCheckedAt = ContentSourceItem.nowISO()
            }
            contentSources = updated
            saveContentSources()
            syncContentSourcesToClients(reason: "内容源状态已刷新")
        }
    }

    func syncContentSourcesToVision() {
        saveContentSources()
        syncContentSourcesToClients(reason: "已同步内容源到 Vision Pro")
    }

    private func wireServices() {
        cameraService.onStatus = { [weak self] status in
            Task { @MainActor in
                self?.gatewayStatus = status
                self?.log(status)
            }
        }
        cameraService.onDevicesChanged = { [weak self] devices in
            Task { @MainActor in
                self?.availableCameras = devices
                if self?.selectedCameraID == nil {
                    self?.selectedCameraID = devices.first?.id
                }
                self?.selectedCameraName = devices.first(where: { $0.id == self?.selectedCameraID })?.name ?? "未选择"
                self?.refreshSupportedFormats()
            }
        }
        cameraService.onPreviewFrames = { [weak self] raw, processed in
            Task { @MainActor in
                self?.rawPreviewImage = raw
                self?.processedPreviewImage = processed
                self?.updateRawFrameMetadata(using: raw)
            }
        }
        cameraService.onEncodedFrame = { [weak self] frame in
            guard let self else { return }
            videoServer.broadcast(frame: frame)
            videoRelay.broadcast(frame: frame)
            Task { @MainActor in
                self.lastFrameInfo = "已发送 H.264 帧 #\(frame.sequence)  \(frame.width)x\(frame.height)  \(frame.payload.count / 1024) KB"
            }
        }
        cameraService.onVideoConfiguration = { [weak self] configuration in
            Task { @MainActor in
                self?.currentVideoConfiguration = configuration
                self?.videoServer.update(configuration: configuration)
                self?.videoRelay.update(configuration: configuration)
            }
        }

        videoServer.onClientCountChanged = { [weak self] count in
            Task { @MainActor in
                self?.connectedVideoClients = count
                self?.broadcastSnapshot(type: "status", message: "视频客户端数变化")
            }
        }
        videoServer.update(configuration: currentVideoConfiguration)
        videoServer.onLog = { [weak self] text in
            Task { @MainActor in self?.log(text) }
        }

        controlServer.onClientCountChanged = { [weak self] count in
            Task { @MainActor in
                self?.connectedControlClients = count
                self?.broadcastSnapshot(type: "status", message: "控制客户端数变化")
            }
        }
        controlServer.onMessage = { [weak self] text, peer in
            guard let self else { return }
            Task {
                await self.handleControlMessage(text, from: peer)
            }
        }
        controlServer.onLog = { [weak self] text in
            Task { @MainActor in self?.log(text) }
        }
        
        videoRelay.onLog = { [weak self] text in
            Task { @MainActor in self?.log(text) }
        }
        controlRelay.onMessage = { [weak self] text in
            guard let self else { return }
            Task {
                await self.handleRelayControlMessage(text)
            }
        }
        controlRelay.onLog = { [weak self] text in
            Task { @MainActor in self?.log(text) }
        }
        
        mediaServer.onLog = { [weak self] text in
            Task { @MainActor in self?.log(text) }
        }

        siteBridge.onStateChanged = { [weak self] state in
            Task { @MainActor in
                self?.siteStatus = state
                await self?.refreshSnapshot(reason: "现场状态更新")
                self?.broadcastSnapshot(type: "status", message: state)
            }
        }
        siteBridge.onLog = { [weak self] text in
            Task { @MainActor in self?.log(text) }
        }
    }

    private func refreshAndSelectDefaultCamera() async throws {
        let cameras = try await cameraService.refreshDevices()
        availableCameras = cameras
        if selectedCameraID == nil || !cameras.contains(where: { $0.id == selectedCameraID }) {
            selectedCameraID = cameras.first?.id
        }
        selectedCameraName = cameras.first(where: { $0.id == selectedCameraID })?.name ?? "未选择"
        refreshSupportedFormats()
    }

    private func refreshSupportedFormats() {
        supportedFormats = cameraService.supportedFormats(deviceID: selectedCameraID)
    }

    private func ensurePanoramaLibraryReady() {
        do {
            try FileManager.default.createDirectory(at: panoramaLibraryRootURL, withIntermediateDirectories: true)
        } catch {
            log("创建全景素材库目录失败: \(error.localizedDescription)")
        }
    }

    private func ensureMediaServerRunning() {
        ensurePanoramaLibraryReady()
        do {
            try mediaServer.start(port: TSJYNetwork.mediaPort, rootDirectory: panoramaLibraryRootURL)
        } catch {
            log("启动素材 HTTP 服务失败: \(error.localizedDescription)")
        }
    }

    private func autoImportSuggestedPanoramaDirectoryIfNeeded() {
        guard contentSources.allSatisfy({ !$0.type.isPanoramaScene }),
              FileManager.default.fileExists(atPath: suggestedPanoramaImportURL.path) else {
            return
        }
        importPanoramaDirectory(url: suggestedPanoramaImportURL)
    }

    private func distributedURLString(for source: ContentSourceItem) -> String? {
        switch source.type {
        case .url:
            return source.url
        case .video, .panoramaPhoto, .panoramaVideo:
            if let relativePath = source.mediaRelativePath, !relativePath.isEmpty {
                return publishedMediaFileURL(relativePath: relativePath)
            }
            return source.streamUrl
        }
    }

    private func resolvedContentSourceForDistribution(_ source: ContentSourceItem) -> ContentSourceItem {
        var resolved = source
        if let distributed = distributedURLString(for: source) {
            resolved.streamUrl = distributed
        }
        if source.type == .url {
            resolved.streamUrl = nil
        }
        return resolved
    }

    private func applyImportedPanoramaSources(_ sources: [ContentSourceItem], reason: String) {
        guard !sources.isEmpty else {
            log("未发现可导入的全景素材")
            return
        }

        var merged = contentSources
        for source in sources {
            if let index = merged.firstIndex(where: { $0.id == source.id || ($0.localFilePath == source.localFilePath && source.localFilePath != nil) }) {
                var updated = source
                updated.createdAt = merged[index].createdAt
                updated.updatedAt = ContentSourceItem.nowISO()
                merged[index] = updated
            } else {
                merged.append(source)
            }
        }

        contentSources = merged
        sortContentSources()
        saveContentSources()
        selectedContentSourceID = sources.last?.id
        syncContentSourcesToClients(reason: reason)
    }

    private func buildPanoramaSources(fromDirectory directoryURL: URL) throws -> [ContentSourceItem] {
        let fileManager = FileManager.default
        var importedSources: [ContentSourceItem] = []
        let importRootName = sanitizedImportFolderName(directoryURL.lastPathComponent, fallback: "360素材")
        guard let enumerator = fileManager.enumerator(
            at: directoryURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        for case let fileURL as URL in enumerator {
            let values = try fileURL.resourceValues(forKeys: [.isRegularFileKey])
            guard values.isRegularFile == true else { continue }
            guard isSupportedPanoramaFile(fileURL) else { continue }

            let relativeInputPath = fileURL.path.replacingOccurrences(of: directoryURL.path + "/", with: "")
            let relativeLibraryPath = importRootName + "/" + relativeInputPath
            if let source = try buildPanoramaSource(
                fromFile: fileURL,
                relativeLibraryPath: relativeLibraryPath,
                group: directoryURL.lastPathComponent
            ) {
                importedSources.append(source)
            }
        }
        return importedSources.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func buildPanoramaSources(fromFiles urls: [URL]) throws -> [ContentSourceItem] {
        var importedSources: [ContentSourceItem] = []
        let importRootName = "手动导入"
        for fileURL in urls {
            guard isSupportedPanoramaFile(fileURL) else { continue }
            let relativeLibraryPath = importRootName + "/" + fileURL.lastPathComponent
            if let source = try buildPanoramaSource(
                fromFile: fileURL,
                relativeLibraryPath: relativeLibraryPath,
                group: "全景素材"
            ) {
                importedSources.append(source)
            }
        }
        return importedSources.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func buildPanoramaSource(
        fromFile fileURL: URL,
        relativeLibraryPath: String,
        group: String
    ) throws -> ContentSourceItem? {
        guard let kind = panoramaKind(for: fileURL) else {
            return nil
        }

        let destinationURL = panoramaLibraryRootURL.appendingPathComponent(relativeLibraryPath)
        try FileManager.default.createDirectory(
            at: destinationURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        if FileManager.default.fileExists(atPath: destinationURL.path) {
            try FileManager.default.removeItem(at: destinationURL)
        }
        try FileManager.default.copyItem(at: fileURL, to: destinationURL)

        let mediaRelativePath = relativeLibraryPath
            .split(separator: "/", omittingEmptySubsequences: true)
            .joined(separator: "/")
        let existing = contentSources.first { $0.localFilePath == destinationURL.path }
        let sourceID = existing?.id ?? makePanoramaSourceID(relativePath: mediaRelativePath)
        let nextOrder = existing?.sortOrder ?? ((contentSources.map(\.sortOrder).max() ?? 0) + 1 + max(0, contentSources.count / 1000))
        let mediaURL = publishedMediaFileURL(relativePath: mediaRelativePath)
        let mimeType = Self.mediaMimeType(for: fileURL)
        let description = "来自 Mac 本地导入的 360 \(kind == .photo ? "照片" : "视频")"

        switch kind {
        case .photo:
            return ContentSourceItem.makePanoramaPhoto(
                id: sourceID,
                name: fileURL.deletingPathExtension().lastPathComponent,
                mediaURL: mediaURL,
                localFilePath: destinationURL.path,
                mediaRelativePath: mediaRelativePath,
                mediaMimeType: mimeType,
                sortOrder: nextOrder,
                group: group,
                description: description
            )
        case .video:
            return ContentSourceItem.makePanoramaVideo(
                id: sourceID,
                name: fileURL.deletingPathExtension().lastPathComponent,
                mediaURL: mediaURL,
                localFilePath: destinationURL.path,
                mediaRelativePath: mediaRelativePath,
                mediaMimeType: mimeType,
                sortOrder: nextOrder,
                group: group,
                description: description
            )
        }
    }

    private func panoramaKind(for fileURL: URL) -> PanoramaAssetKind? {
        switch fileURL.pathExtension.lowercased() {
        case "jpg", "jpeg", "png", "heic", "webp":
            return .photo
        case "mp4", "mov", "m4v":
            return .video
        default:
            return nil
        }
    }

    private func isSupportedPanoramaFile(_ fileURL: URL) -> Bool {
        panoramaKind(for: fileURL) != nil
    }

    private func makePanoramaSourceID(relativePath: String) -> String {
        let slug = relativePath.lowercased().map { character -> Character in
            if character.isLetter || character.isNumber {
                return character
            }
            return "-"
        }
        return "panorama-" + String(slug).replacingOccurrences(of: "--", with: "-")
    }

    private func sanitizedImportFolderName(_ value: String, fallback: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? fallback : trimmed
    }

    private static func mediaMimeType(for fileURL: URL) -> String {
        switch fileURL.pathExtension.lowercased() {
        case "jpg", "jpeg":
            return "image/jpeg"
        case "png":
            return "image/png"
        case "heic":
            return "image/heic"
        case "webp":
            return "image/webp"
        case "mp4":
            return "video/mp4"
        case "mov":
            return "video/quicktime"
        case "m4v":
            return "video/x-m4v"
        default:
            return "application/octet-stream"
        }
    }

    private func loadContentSources() {
        do {
            let directory = sourceStoreURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            guard FileManager.default.fileExists(atPath: sourceStoreURL.path) else {
                contentSources = AppModel.defaultContentSources
                normalizeContentSourceOrder()
                saveContentSources()
                selectedContentSourceID = contentSources.first?.id
                return
            }
            let data = try Data(contentsOf: sourceStoreURL)
            let file = try JSONDecoder().decode(ContentSourceStoreFile.self, from: data)
            contentSources = file.sources
            if contentSources.isEmpty {
                contentSources = AppModel.defaultContentSources
            }
            sortContentSources()
            selectedContentSourceID = contentSources.first?.id
        } catch {
            log("内容源读取失败，回退默认配置: \(error.localizedDescription)")
            contentSources = AppModel.defaultContentSources
            normalizeContentSourceOrder()
            selectedContentSourceID = contentSources.first?.id
        }
    }

    private func saveContentSources() {
        do {
            let directory = sourceStoreURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let file = ContentSourceStoreFile(version: 1, lastUpdated: ContentSourceItem.nowISO(), sources: contentSources)
            let data = try JSONEncoder().encode(file)
            try data.write(to: sourceStoreURL, options: .atomic)
        } catch {
            log("内容源保存失败: \(error.localizedDescription)")
        }
    }

    private func sortContentSources() {
        contentSources.sort {
            if $0.sortOrder == $1.sortOrder {
                return $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
            return $0.sortOrder < $1.sortOrder
        }
        normalizeContentSourceOrder()
    }

    private func normalizeContentSourceOrder() {
        for index in contentSources.indices {
            contentSources[index].sortOrder = index + 1
        }
    }

    private func startContentSourceHealthCheck() {
        contentSourceHealthTimer?.invalidate()
        contentSourceHealthTimer = Timer.scheduledTimer(withTimeInterval: 12, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshContentSourceStatus()
            }
        }
    }

    private func syncContentSourcesToClients(reason: String) {
        Task {
            await refreshSnapshot(reason: reason)
            broadcastSnapshot(type: "status", message: reason)
        }
    }

    private func updateRawFrameMetadata(using image: CGImage?) {
        guard let image else {
            rawFrameWidth = 0
            rawFrameHeight = 0
            rawFrameAspectRatio = 0
            rawFrameType = "未知"
            projectionMode = "Raw"
            isSpherePreviewEnabled = false
            return
        }

        rawFrameWidth = image.width
        rawFrameHeight = image.height
        rawFrameAspectRatio = rawFrameHeight > 0 ? Double(rawFrameWidth) / Double(rawFrameHeight) : 0

        if abs(rawFrameAspectRatio - 2.0) < 0.05 {
            rawFrameType = "2:1 全景候选"
            projectionMode = "Equirectangular"
            isSpherePreviewEnabled = true
        } else if abs(rawFrameAspectRatio - (16.0 / 9.0)) < 0.05 {
            rawFrameType = "普通 16:9 / 非360"
            projectionMode = "Raw"
            isSpherePreviewEnabled = false
        } else {
            rawFrameType = "未识别输入"
            projectionMode = "Raw"
            isSpherePreviewEnabled = false
        }
    }

    private func handleControlMessage(_ text: String, from peer: ControlPeer) async {
        guard let message = text.data(using: .utf8) else { return }
        do {
            let envelope = try JSONDecoder.tsjy.decode(ControlClientMessage.self, from: message)
            switch envelope.type {
            case "hello":
                let response = safetyManager.register(clientID: envelope.clientID ?? peer.id.uuidString)
                let snapshot = await currentSnapshot()
                try controlServer.send(
                    ControlServerMessage(type: "helloAck", accepted: true, message: "控制会话已建立", sessionID: response.sessionID, snapshot: snapshot, commandID: nil),
                    to: peer
                )
            case "heartbeat":
                let snapshot = await heartbeat(for: envelope.sessionID)
                try controlServer.send(
                    ControlServerMessage(type: "status", accepted: true, message: "heartbeat", sessionID: envelope.sessionID, snapshot: snapshot, commandID: nil),
                    to: peer
                )
            case "arm":
                let result = safetyManager.arm(sessionID: envelope.sessionID)
                let snapshot = await currentSnapshot()
                try controlServer.send(
                    ControlServerMessage(type: "status", accepted: result.accepted, message: result.message, sessionID: envelope.sessionID, snapshot: snapshot, commandID: envelope.commandID),
                    to: peer
                )
            case "command":
                let commandResult = try await executeCommand(envelope)
                try controlServer.send(commandResult, to: peer)
                broadcastSnapshot(type: "status", message: commandResult.message)
            case "emergencyStop":
                safetyManager.forceEmergencyStop(reason: envelope.reason ?? "远程触发")
                _ = await siteBridge.emergencyStop(reason: envelope.reason ?? "远程触发")
                let snapshot = await currentSnapshot()
                try controlServer.send(
                    ControlServerMessage(type: "alarm", accepted: true, message: "已执行急停", sessionID: envelope.sessionID, snapshot: snapshot, commandID: envelope.commandID),
                    to: peer
                )
                broadcastSnapshot(type: "alarm", message: "远程急停已触发")
            default:
                try controlServer.send(
                    ControlServerMessage(type: "error", accepted: false, message: "未知消息类型: \(envelope.type)", sessionID: envelope.sessionID, snapshot: await currentSnapshot(), commandID: envelope.commandID),
                    to: peer
                )
            }
        } catch {
            log("控制消息解析失败: \(error.localizedDescription)")
            try? controlServer.send(
                ControlServerMessage(type: "error", accepted: false, message: "控制消息解析失败", sessionID: nil, snapshot: await currentSnapshot(), commandID: nil),
                to: peer
            )
        }
    }

    private func handleRelayControlMessage(_ text: String) async {
        guard let message = text.data(using: .utf8) else { return }
        do {
            let envelope = try JSONDecoder.tsjy.decode(ControlClientMessage.self, from: message)
            switch envelope.type {
            case "hello":
                let response = safetyManager.register(clientID: envelope.clientID ?? "relay-\(UUID().uuidString)")
                let snapshot = await currentSnapshot()
                try controlRelay.send(
                    ControlServerMessage(type: "helloAck", accepted: true, message: "控制会话已建立 (中继)", sessionID: response.sessionID, snapshot: snapshot, commandID: nil)
                )
            case "heartbeat":
                let snapshot = await heartbeat(for: envelope.sessionID)
                try controlRelay.send(
                    ControlServerMessage(type: "status", accepted: true, message: "heartbeat", sessionID: envelope.sessionID, snapshot: snapshot, commandID: nil)
                )
            case "arm":
                let result = safetyManager.arm(sessionID: envelope.sessionID)
                let snapshot = await currentSnapshot()
                try controlRelay.send(
                    ControlServerMessage(type: "status", accepted: result.accepted, message: result.message, sessionID: envelope.sessionID, snapshot: snapshot, commandID: envelope.commandID)
                )
            case "command":
                let commandResult = try await executeCommand(envelope)
                try controlRelay.send(commandResult)
                broadcastSnapshot(type: "status", message: commandResult.message)
            case "emergencyStop":
                safetyManager.forceEmergencyStop(reason: envelope.reason ?? "远程触发(中继)")
                _ = await siteBridge.emergencyStop(reason: envelope.reason ?? "远程触发(中继)")
                let snapshot = await currentSnapshot()
                try controlRelay.send(
                    ControlServerMessage(type: "alarm", accepted: true, message: "已执行急停", sessionID: envelope.sessionID, snapshot: snapshot, commandID: envelope.commandID)
                )
                broadcastSnapshot(type: "alarm", message: "远程急停已触发(中继)")
            default:
                try controlRelay.send(
                    ControlServerMessage(type: "error", accepted: false, message: "未知消息类型: \(envelope.type)", sessionID: envelope.sessionID, snapshot: await currentSnapshot(), commandID: envelope.commandID)
                )
            }
        } catch {
            log("控制中继消息解析失败: \(error.localizedDescription)")
            try? controlRelay.send(
                ControlServerMessage(type: "error", accepted: false, message: "控制消息解析失败", sessionID: nil, snapshot: await currentSnapshot(), commandID: nil)
            )
        }
    }
    
    private func heartbeat(for sessionID: String?) async -> GatewaySnapshot {
        if let sessionID {
            safetyManager.heartbeat(sessionID: sessionID)
        }
        return await currentSnapshot()
    }

    private func executeCommand(_ envelope: ControlClientMessage) async throws -> ControlServerMessage {
        let validation = safetyManager.validateCommand(sessionID: envelope.sessionID, message: envelope)
        guard validation.accepted else {
            return ControlServerMessage(
                type: "commandResult",
                accepted: false,
                message: validation.message,
                sessionID: envelope.sessionID,
                snapshot: await currentSnapshot(),
                commandID: envelope.commandID
            )
        }

        let result = await siteBridge.execute(
            deviceID: envelope.deviceID ?? "",
            action: envelope.action ?? "",
            parameters: envelope.parameters ?? [:],
            commandID: envelope.commandID ?? UUID().uuidString
        )
        if result.accepted {
            safetyManager.touch(sessionID: envelope.sessionID)
        }
        await refreshSnapshot(reason: result.message)
        return ControlServerMessage(
            type: "commandResult",
            accepted: result.accepted,
            message: result.message,
            sessionID: envelope.sessionID,
            snapshot: await currentSnapshot(),
            commandID: envelope.commandID
        )
    }

    private func currentSnapshot() async -> GatewaySnapshot {
        var snapshot = await siteBridge.snapshot()
        snapshot.gatewayName = gatewayName
        snapshot.videoPort = Int(TSJYNetwork.videoPort)
        snapshot.controlPort = Int(TSJYNetwork.controlPort)
        snapshot.videoClientCount = connectedVideoClients
        snapshot.controlClientCount = connectedControlClients
        snapshot.videoStatus = lastFrameInfo
        snapshot.gatewayStatus = gatewayStatus
        snapshot.siteStatus = siteStatus
        snapshot.lockState = safetyManager.lockStateDescription
        snapshot.contentSources = contentSources.map(resolvedContentSourceForDistribution)
        snapshot.defaultSourceIDs = snapshot.contentSources.filter { $0.defaultVisible == true }.map(\.id)
        return snapshot
    }

    private func refreshSnapshot(reason: String) async {
        latestSnapshot = await currentSnapshot()
        log(reason)
    }

    private func broadcastSnapshot(type: String, message: String) {
        Task {
            let snapshot = await currentSnapshot()
            let serverMessage = ControlServerMessage(type: type, accepted: true, message: message, sessionID: safetyManager.activeSessionID, snapshot: snapshot, commandID: nil)
            controlServer.broadcast(serverMessage)
            try? controlRelay.send(serverMessage)
        }
    }

    private func log(_ message: String) {
        let entry = LogEntry(timestamp: DateFormatter.logTimestamp.string(from: .now), message: message)
        logEntries.insert(entry, at: 0)
        if logEntries.count > 200 {
            logEntries.removeLast(logEntries.count - 200)
        }
    }
}
