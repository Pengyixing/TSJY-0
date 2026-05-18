import ARKit
import Combine
import RealityKit
import SwiftUI

@MainActor
final class HandTrackingManager: ObservableObject {
    private let session = ARKitSession()
    private let handTracking = HandTrackingProvider()

    @Published var leftWristTransform: simd_float4x4?
    @Published var isWristVisible = false

    private var visibleTickCount = 0
    private var hiddenTickCount = 0
    private let showThreshold = 3
    private let hideThreshold = 8

    func start() async {
        guard HandTrackingProvider.isSupported else { return }
        do {
            try await session.run([handTracking])
            Task {
                await processHandUpdates()
            }
        } catch {
            print("手部追踪启动失败: \(error.localizedDescription)")
        }
    }

    func stop() {
        session.stop()
    }

    private func processHandUpdates() async {
        for await update in handTracking.anchorUpdates {
            let anchor = update.anchor
            guard anchor.chirality == .left else { continue }
            guard anchor.handSkeleton != nil else { continue }

            if anchor.isTracked {
                let transform = anchor.originFromAnchorTransform
                leftWristTransform = transform

                if isWristGestureVisible(transform: transform) {
                    visibleTickCount += 1
                    hiddenTickCount = 0
                    if visibleTickCount >= showThreshold {
                        isWristVisible = true
                    }
                } else {
                    hiddenTickCount += 1
                    visibleTickCount = 0
                    if hiddenTickCount >= hideThreshold {
                        isWristVisible = false
                    }
                }
            } else {
                hiddenTickCount += 1
                visibleTickCount = 0
                if hiddenTickCount >= hideThreshold {
                    isWristVisible = false
                }
            }
        }
    }

    private func isWristGestureVisible(transform: simd_float4x4) -> Bool {
        let position = transform.columns.3
        let isRaised = position.y > -0.4
        let isInFront = position.z < -0.2 && position.z > -0.8
        return isRaised && isInFront
    }
}
