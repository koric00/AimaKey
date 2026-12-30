import AimaKit
import AppIntents

/// App 进程内的执行：复用界面上的蓝牙会话。
enum VehicleIntentRunner {
    @MainActor
    static func run(_ action: VehicleAction) async throws -> String {
        let model = AppModel.shared
        guard let key = model.selectedKey else {
            throw AimaError.invalidKey("还没有车辆钥匙，请先打开 App 登录或导入钥匙")
        }
        let controller = model.controller(for: key)
        let succeeded = await controller.perform(action)
        let text = controller.activity.first?.text ?? "\(action.title)完成"
        // 执行完后断开，避免一直占用车辆连接（App 在前台时界面会重新连接）。
        controller.disconnect()
        guard succeeded else { throw AimaError.bluetooth(text) }
        return text
    }
}

struct AimaKeyShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: VehicleActionIntent(operation: .unlock),
                    phrases: ["用\(.applicationName)解锁电动车", "\(.applicationName)解锁"],
                    shortTitle: "解锁电动车", systemImageName: "lock.open.fill")
        AppShortcut(intent: VehicleActionIntent(operation: .powerOn),
                    phrases: ["用\(.applicationName)给电动车上电", "\(.applicationName)上电"],
                    shortTitle: "电动车上电", systemImageName: "bolt.fill")
        AppShortcut(intent: VehicleActionIntent(operation: .openSeat),
                    phrases: ["用\(.applicationName)打开座桶", "\(.applicationName)开座桶"],
                    shortTitle: "开座桶", systemImageName: "moped.fill")
        AppShortcut(intent: VehicleActionIntent(operation: .lock),
                    phrases: ["用\(.applicationName)锁电动车", "\(.applicationName)锁车"],
                    shortTitle: "锁车", systemImageName: "lock.fill")
        AppShortcut(intent: VehicleActionIntent(operation: .find),
                    phrases: ["用\(.applicationName)找电动车", "\(.applicationName)寻车"],
                    shortTitle: "寻车", systemImageName: "speaker.wave.3.fill")
    }
}
