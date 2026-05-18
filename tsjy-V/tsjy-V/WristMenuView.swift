import SwiftUI

struct WristMenuView: View {
    @Environment(AppModel.self) private var appModel

    var onSelectSource: (ContentSourceItem) -> Void
    var onOpenControl: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            actionRail
            sourceList
        }
        .padding(14)
        .frame(width: 360)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(.white.opacity(0.12), lineWidth: 1)
        )
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("tsjy Wrist")
                    .font(.headline)
                Text(appModel.connectionStatus)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Button(appModel.isUIFixed ? "取消固定" : "固定腕盘") {
                appModel.isUIFixed.toggle()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    private var actionRail: some View {
        HStack(spacing: 8) {
            Button("现场全景") {
                appModel.useLivePanoramaFeed()
            }
                .buttonStyle(.borderedProminent)
            Button("设备控制") {
                onOpenControl()
            }
            .buttonStyle(.bordered)
        }
    }

    private var sourceList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("内容流")
                .font(.subheadline.weight(.semibold))
            if appModel.sources.isEmpty {
                Text("等待网关下发内容源")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(appModel.sources) { source in
                    Button {
                        onSelectSource(source)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: source.type.symbolName)
                                .frame(width: 18)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(source.name)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)
                                Text(source.group)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                if let cacheStatus = appModel.cacheStatusText(for: source.id), source.type.isPanoramaScene {
                                    Text(cacheStatus)
                                        .font(.caption2)
                                        .foregroundStyle(cacheStatus == "本地已缓存" ? .green : .secondary)
                                }
                            }
                            Spacer()
                            if source.defaultVisible == true {
                                Image(systemName: "star.fill")
                                    .font(.caption)
                                    .foregroundStyle(.yellow)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Color.white.opacity(0.06))
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

#Preview {
    WristMenuView(onSelectSource: { _ in }, onOpenControl: {})
        .environment(AppModel())
}
