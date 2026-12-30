import AimaKit
import AppIntents

// 本文件同时编译进 App 与小组件扩展：控制组件、桌面小组件按钮引用的是同一个 intent 类型。
// 真正的蓝牙操作由 `VehicleIntentRunner` 执行，App 与扩展各有一份实现。

enum VehicleActionOption: String, AppEnum {
    // 原始值会被已保存的快捷指令引用，只能新增，不能改名或删除。
    case unlock, lock, powerOn, find, openSeat

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "车辆操作"
    static let caseDisplayRepresentations: [VehicleActionOption: DisplayRepresentation] = [
        .unlock: DisplayRepresentation(title: "解锁", image: .init(systemName: "lock.open.fill")),
        .lock: DisplayRepresentation(title: "锁车", image: .init(systemName: "lock.fill")),
        .powerOn: DisplayRepresentation(title: "上电", image: .init(systemName: "bolt.fill")),
        .find: DisplayRepresentation(title: "寻车", image: .init(systemName: "speaker.wave.3.fill")),
        .openSeat: DisplayRepresentation(title: "开座桶", image: .init(named: "seat.open", isTemplate: true)),
    ]

    var action: VehicleAction {
        switch self {
        case .unlock: .unlock
        case .lock: .lock
        case .powerOn: .powerOn
        case .find: .find
        case .openSeat: .openSeat
        }
    }
}

/// 快捷指令 / Siri / 控制中心 / 锁屏 / 桌面小组件：对当前选中的车辆执行一次蓝牙操作。
/// 有意不提供“下电”，避免在骑行中被误触发。
struct VehicleActionIntent: AppIntent {
    static let title: LocalizedStringResource = "控制电动车"
    static let description = IntentDescription("通过蓝牙对当前选中的爱玛电动车执行解锁、锁车、上电、开座桶或寻车。")

    /// 无界面，后台完成。
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .background }

    /// 钥匙与蓝牙会话都在 App 主进程，小组件触发时也必须在主进程执行。
    /// （已验证：真机控件崩溃与此项无关，去掉后同样崩溃。）
    @available(iOS 27.0, *)
    static var allowedExecutionTargets: IntentExecutionTargets { .main }

    @Parameter(title: "操作", default: .unlock)
    var operation: VehicleActionOption

    static var parameterSummary: some ParameterSummary {
        Summary("对电动车执行\(\.$operation)")
    }

    init() {}

    init(operation: VehicleActionOption) {
        self.operation = operation
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let text = try await VehicleIntentRunner.run(operation.action)
        return .result(dialog: "\(text)")
    }
}

// MARK: - 控件 / 桌面小组件专用的无参动作

// 诊断：真机 iOS 27.3 上，WidgetKit 把带 AppEnum 参数的 VehicleActionIntent 转成控件引用时崩溃。
// 控件和桌面小组件改用下面这些无参动作，绕开参数转换；快捷指令仍可用上面的 VehicleActionIntent。
// 类型名会被已添加的控件引用，不要改名。

struct UnlockVehicleIntent: AppIntent {
    static let title: LocalizedStringResource = "解锁电动车"
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .background }
    @available(iOS 27.0, *)
    static var allowedExecutionTargets: IntentExecutionTargets { .main }
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "\(try await VehicleIntentRunner.run(.unlock))")
    }
}

struct LockVehicleIntent: AppIntent {
    static let title: LocalizedStringResource = "锁电动车"
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .background }
    @available(iOS 27.0, *)
    static var allowedExecutionTargets: IntentExecutionTargets { .main }
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "\(try await VehicleIntentRunner.run(.lock))")
    }
}

struct PowerOnVehicleIntent: AppIntent {
    static let title: LocalizedStringResource = "电动车上电"
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .background }
    @available(iOS 27.0, *)
    static var allowedExecutionTargets: IntentExecutionTargets { .main }
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "\(try await VehicleIntentRunner.run(.powerOn))")
    }
}

struct FindVehicleIntent: AppIntent {
    static let title: LocalizedStringResource = "寻车"
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .background }
    @available(iOS 27.0, *)
    static var allowedExecutionTargets: IntentExecutionTargets { .main }
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "\(try await VehicleIntentRunner.run(.find))")
    }
}

struct OpenSeatVehicleIntent: AppIntent {
    static let title: LocalizedStringResource = "开座桶"
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .background }
    @available(iOS 27.0, *)
    static var allowedExecutionTargets: IntentExecutionTargets { .main }
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "\(try await VehicleIntentRunner.run(.openSeat))")
    }
}
