import AimaKit

/// 扩展进程内的执行。iOS 27 起 intent 声明了 `allowedExecutionTargets = .main`，由系统转到 App 主进程执行，
/// 不会走到这里；更早的系统在扩展里拿不到钥匙和蓝牙会话，只能提示用户。
enum VehicleIntentRunner {
    static func run(_ action: VehicleAction) async throws -> String {
        throw AimaError.bluetooth("\(action.title)需要在 App 或快捷指令中执行（锁屏/桌面按钮需 iOS 27 及以上）")
    }
}
