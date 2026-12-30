import Foundation

/// 通过车上 4G 模块远程控车（不需要在蓝牙范围内）。
///
/// 协议来自爱玛出行 6.0.0 的 `AdbVehicleRemoteCmdSender`，为互操作性分析所得：
/// 1. `POST /veh/vehicleControl/doSend` `{cmdType, cmdValue, vinCode}`，返回 `{serialNo, sendTime}`；
/// 2. 每隔 1 秒 `POST /veh/vehicleControl/getResult` `{sendTime, serialNo, cmdType, cmdValue, vinCode}`，
///    最多 5 次；`result == 1` 为成功，带 `message`（及 `errno`）为失败。
public enum RemoteCommand: Sendable, Equatable {
    case find
    /// true = 设防（锁车），false = 撤防（解锁）。
    case guardLock(Bool)
    /// true = 上电，false = 下电。
    case power(Bool)
    case openSeat

    public init(_ action: VehicleAction) {
        switch action {
        case .unlock: self = .guardLock(false)
        case .lock: self = .guardLock(true)
        case .powerOn: self = .power(true)
        case .powerOff: self = .power(false)
        case .find: self = .find
        case .openSeat: self = .openSeat
        }
    }

    var cmdType: String {
        switch self {
        case .find: "Find"
        case .guardLock: "GuardLock"
        case .power: "Power"
        case .openSeat: "SaddleLock"
        }
    }

    var cmdValue: String {
        switch self {
        case .find, .openSeat: "1"
        case .guardLock(let on), .power(let on): on ? "1" : "0"
        }
    }
}

public extension AimaCloudClient {
    /// 下发远程控车指令并等待车辆回执。成功时正常返回，失败抛出 `AimaError.cloud`。
    func remoteControl(vinCode: String, command: RemoteCommand,
                       pollInterval: Duration = .seconds(1), attempts: Int = 5) async throws {
        guard session != nil else { throw AimaError.cloud("请先登录", requiresLogin: true) }
        let vin = vinCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !vin.isEmpty else { throw AimaError.cloud("缺少车架号，请先同步车辆列表") }
        let headers = ["vinCode": vin]
        let base: [String: CloudValue] = [
            "cmdType": .string(command.cmdType), "cmdValue": .string(command.cmdValue), "vinCode": .string(vin),
        ]
        let sent = try await request("/veh/vehicleControl/doSend", fields: base, extraHeaders: headers)
        guard let receipt = sent as? [String: Any], let serial = Self.cloudValue(receipt["serialNo"]) else {
            throw AimaError.cloud("车辆没有返回控车流水号，请稍后再试")
        }
        var query = base
        query["serialNo"] = serial
        query["sendTime"] = Self.cloudValue(receipt["sendTime"]) ?? .null

        var lastError: Error?
        for _ in 0..<max(1, attempts) {
            try await Task.sleep(for: pollInterval)
            let data: Any?
            do {
                data = try await request("/veh/vehicleControl/getResult", fields: query, extraHeaders: headers)
            } catch let error as AimaError {
                // 登录失效不必再查；其余网络/服务错误与官方 App 一样继续重试。
                if case .cloud(_, requiresLogin: true) = error { throw error }
                lastError = error
                continue
            }
            let result = data as? [String: Any] ?? [:]
            if Self.int(result["result"]) == 1 { return }
            if let message = Self.string(result["message"]), (Self.int(result["errno"]) ?? -1) != -1 {
                throw AimaError.cloud(message)
            }
        }
        throw lastError ?? AimaError.cloud("车辆通讯异常，请稍后再试")
    }

    private static func cloudValue(_ value: Any?) -> CloudValue? {
        if let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() {
            return .int(number.intValue)
        }
        return string(value).map(CloudValue.string)
    }
}
