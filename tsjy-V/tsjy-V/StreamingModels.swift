import CoreGraphics
import Foundation

enum TSJYNetwork {
    static let bonjourType = "_tsjy._tcp"
    static let videoPort = 8800
    static let controlPort = 8801
    static let mediaPort = 8802
}

struct VideoConfiguration: Codable, Sendable {
    var codec: String
    var width: Int
    var height: Int
    var targetFPS: Int
    var bitrate: Int
    var nalUnitHeaderLength: Int
    var parameterSets: [String]
    var streamName: String
}

struct VideoFrameHeader: Codable {
    var type: String
    var sequence: UInt64
    var timestamp: TimeInterval
    var width: Int
    var height: Int
    var codec: String
    var isKeyframe: Bool
}

struct SiteDeviceState: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var summary: String
    var isRunning: Bool
    var rpm: Double?
    var minRPM: Double?
    var maxRPM: Double?
}

enum ContentSourceType: String, Codable, CaseIterable, Hashable, Sendable {
    case url
    case video
    case panoramaPhoto
    case panoramaVideo

    var displayName: String {
        switch self {
        case .url:
            return "URL"
        case .video:
            return "VIDEO"
        case .panoramaPhoto:
            return "全景照片"
        case .panoramaVideo:
            return "全景视频"
        }
    }

    var symbolName: String {
        switch self {
        case .url:
            return "globe"
        case .video:
            return "video.fill"
        case .panoramaPhoto:
            return "photo.on.rectangle.angled"
        case .panoramaVideo:
            return "visionpro.fill"
        }
    }

    var isPanoramaScene: Bool {
        self == .panoramaPhoto || self == .panoramaVideo
    }
}

struct ContentSourceItem: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var type: ContentSourceType
    var enabled: Bool
    var showOnVisionPro: Bool
    var sortOrder: Int
    var group: String
    var icon: String
    var description: String
    var displayMode: String
    var createdAt: String
    var updatedAt: String
    var url: String?
    var openMode: String?
    var streamUrl: String?
    var streamProtocol: String?
    var width: Int?
    var height: Int?
    var allowRefresh: Bool?
    var requiresAuth: Bool?
    var proxyThroughMac: Bool?
    var defaultVisible: Bool?
    var username: String?
    var password: String?
    var muted: Bool?
    var lastStatus: String?
    var lastCheckedAt: String?
    var localFilePath: String?
    var mediaRelativePath: String?
    var mediaMimeType: String?
}

struct GatewaySnapshot: Codable, Hashable {
    var gatewayName: String
    var gatewayStatus: String
    var siteStatus: String
    var videoStatus: String
    var lockState: String
    var videoPort: Int
    var controlPort: Int
    var videoClientCount: Int
    var controlClientCount: Int
    var devices: [SiteDeviceState]
    var contentSources: [ContentSourceItem]
    var defaultSourceIDs: [String]
}

struct ControlClientMessage: Codable {
    var type: String
    var clientID: String?
    var sessionID: String?
    var commandID: String?
    var deviceID: String?
    var action: String?
    var parameters: [String: Double]?
    var reason: String?
}

struct ControlServerMessage: Codable {
    var type: String
    var accepted: Bool
    var message: String
    var sessionID: String?
    var snapshot: GatewaySnapshot?
    var commandID: String?
}

struct DiscoveredGateway: Identifiable, Hashable {
    let id = UUID()
    let name: String
    let host: String
    let controlPort: Int
    let videoPort: Int

    var controlURL: URL? { socketURL(port: controlPort) }
    var videoURL: URL? { socketURL(port: videoPort) }

    private func socketURL(port: Int) -> URL? {
        var components = URLComponents()
        components.scheme = "ws"
        components.host = host
        components.port = port
        return components.url
    }
}

struct FrameSnapshot {
    var sequence: UInt64
    var timestamp: TimeInterval
    var size: CGSize
    var codec: String
    var isKeyframe: Bool
    var payload: Data
}

extension JSONEncoder {
    static let tsjy: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        return encoder
    }()
}

extension JSONDecoder {
    static let tsjy = JSONDecoder()
}
