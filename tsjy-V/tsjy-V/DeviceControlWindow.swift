import SwiftUI

struct DeviceControlWindow: View {
    @Environment(AppModel.self) private var appModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("远程设备控制")
                    .font(.title2.bold())

                HStack(spacing: 12) {
                    Button(appModel.isSessionArmed ? "已授权" : "解锁控制") {
                        appModel.armControl()
                    }
                    .buttonStyle(.borderedProminent)

                    Button("急停", role: .destructive) {
                        appModel.emergencyStop()
                    }
                    .buttonStyle(.borderedProminent)
                }

                GroupBox("辅助泵") {
                    HStack(spacing: 12) {
                        Button("启动辅助泵") {
                            appModel.startPump()
                        }
                        .buttonStyle(.borderedProminent)

                        Button("停止辅助泵") {
                            appModel.stopPump()
                        }
                        .buttonStyle(.bordered)
                    }
                }

                GroupBox("刀盘转速") {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("\(appModel.requestedRPM, specifier: "%.2f") rpm")
                            .font(.headline)
                        Slider(value: Binding(
                            get: { appModel.requestedRPM },
                            set: { appModel.requestedRPM = $0 }
                        ), in: 0...6, step: 0.1)
                        Button("下发刀盘转速") {
                            appModel.applyRequestedRPM()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }

                GroupBox("系统状态") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(appModel.connectionStatus)
                        Text(appModel.controlStatus)
                        Text(appModel.lastServerMessage)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(20)
        }
        .frame(minWidth: 700, minHeight: 520)
    }
}
