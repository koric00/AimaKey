import SwiftUI
import WidgetKit

@main
struct AimaKeyApp: App {
    @State private var model = AppModel.shared
    @AppStorage("controls.lastRefreshBuild") private var lastRefreshBuild = ""
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            // 同一版本只在首次前台启动时更新已添加的模板，不执行任何车控指令。
            if phase == .active,
               let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
               lastRefreshBuild != build {
                ControlCenter.shared.reloadAllControls()
                lastRefreshBuild = build
            }
            if phase == .active { Task { await model.refreshLogin() } }
            // 退到后台时释放车辆连接，避免占用车辆导致官方 App 或钥匙卡无法连接。
            if phase == .background { model.disconnectAll() }
        }
    }
}
