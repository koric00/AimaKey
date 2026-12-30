import Foundation

public enum ControlResult: Sendable, Equatable {
    /// 车辆已确认目标状态（或命令应答）。
    case confirmed
    /// 指令已发出，但未能读到目标状态。
    case sent
}

public enum VehicleAction: String, CaseIterable, Sendable {
    case unlock, lock, powerOn, powerOff, find, openSeat

    public var title: String {
        switch self {
        case .unlock: "解锁"
        case .lock: "锁车"
        case .powerOn: "上电"
        case .powerOff: "下电"
        case .find: "寻车"
        case .openSeat: "开座桶"
        }
    }
}

/// 爱玛 Standard 协议车主会话：用 K1 认证后控车。
/// 移植自 OpenRide `AimaStandardVehicleDriver`（Apache-2.0），仅保留 K1 会话恢复与常用控车。
@MainActor
public final class StandardVehicleDriver {
    let transport: VehicleTransport
    private let ownerKey: [UInt8]
    private let timeout: Duration
    private var sessionKey: [UInt8]?

    public private(set) var isAuthorized = false
    /// nil 表示尚未取得确认状态。
    public private(set) var isLocked: Bool?
    public private(set) var isPowered: Bool?
    /// 上电时车辆返回“本来就已上电”。
    public private(set) var powerOnAlreadyPowered = false

    public init(k1: String, transport: VehicleTransport, timeout: Duration = .seconds(4)) throws {
        guard let key = [UInt8](hex: k1), key.count == 16 else { throw AimaError.invalidKey("K1 必须是 32 位十六进制") }
        self.ownerKey = key
        self.transport = transport
        self.timeout = timeout
    }

    // MARK: 认证

    public func authenticate() async throws {
        reset()
        do {
            try await transport.connect()
        } catch {
            close()
            throw error
        }
        do {
            let random = AimaCrypto.random(16)
            transport.discardResponses(channel: .auth)
            try await transport.write(StandardCodec.encode(command: 5, data: random + AimaCrypto.sha256(random + ownerKey)),
                                      channel: .auth)
            try await Task.sleep(for: .milliseconds(200))
            let reply = try await exchange(.auth, command: 3, data: [0], key: ownerKey)
            guard reply.data.count >= 16 else { throw AimaError.authenticationFailed("挑战值不完整") }
            sessionKey = Array(AimaCrypto.sha256(ownerKey + reply.data.prefix(16)).prefix(16))
            isAuthorized = true
        } catch AimaError.timeout {
            close()
            throw AimaError.authenticationFailed("车辆没有应答，请确认钥匙正确且官方 App 未占用车辆")
        } catch {
            close()
            throw error
        }
        try? await queryState()
    }

    // MARK: 状态

    public func queryState() async throws {
        let key = try requireSession()
        isLocked = nil
        isPowered = nil
        var firstError: Error?
        do {
            let guardState = try await exchange(.query, command: 8, data: [], key: key).data
            guard let value = guardState.first, value <= 3 else { throw AimaError.invalidFrame("未知设防状态") }
            isLocked = value != 0
        } catch { firstError = firstError ?? error }
        do {
            let power = try await exchange(.query, command: 2, data: [], key: key).data
            guard let value = power.first else { throw AimaError.invalidFrame("电源状态为空") }
            isPowered = value > 0
        } catch { firstError = firstError ?? error }
        if isPowered == true { isLocked = false }
        if let firstError { throw firstError }
    }

    // MARK: 控车

    public func perform(_ action: VehicleAction) async throws -> ControlResult {
        switch action {
        case .unlock: try await control(command: 1, value: 0)
        case .lock: try await control(command: 1, value: 1)
        case .powerOn: try await control(command: 2, value: 1)
        case .powerOff: try await control(command: 2, value: 0)
        case .find: try await control(command: 4, value: 1)
        // 座桶锁：控制命令 11，参数 [1]（OpenRide SEAT_LOCK / aima-mini 协议 10 一致）
        case .openSeat: try await control(command: 11, value: 1)
        }
    }

    private func control(command: UInt8, value: UInt8) async throws -> ControlResult {
        let key = try requireSession()
        powerOnAlreadyPowered = false
        let deadline = ContinuousClock.now + timeout
        let attemptTimeout = timeout / 3
        let payload: [UInt8] = command == 4 ? [1, 3] : [value]
        var written = false

        let reply: StandardReply?
        do {
            reply = try await exchange(.control, command: command, data: payload, key: key,
                                       timeout: attemptTimeout, onWritten: { written = true })
        } catch AimaError.timeout {
            reply = nil
        } catch {
            if written { return .sent }
            close()
            throw error
        }

        if let reply {
            guard let code = reply.data.first else { throw AimaError.invalidFrame("控车应答为空") }
            if command == 2, value == 1, code <= 1 {
                powerOnAlreadyPowered = code == 1
                isPowered = true
                isLocked = false
                return .confirmed
            }
            guard code == 0 else { throw AimaError.rejected(code: Int(code)) }
        }
        // 寻车、开座桶是瞬时动作，没有可查询的状态，以命令应答为准。
        if command == 4 || command == 11 { return reply == nil ? .sent : .confirmed }

        // 指令发出后重新查询状态，状态一致才算成功。
        if command == 1 { isLocked = nil; isPowered = nil } else { isPowered = nil }
        for attempt in 0..<3 {
            let remaining = deadline - .now
            if remaining <= .zero { break }
            do {
                let data = try await exchange(.query, command: command == 1 ? 8 : 2, data: [], key: key,
                                              timeout: min(remaining, attemptTimeout)).data
                guard let state = data.first, command != 1 || state <= 3 else { throw AimaError.invalidFrame("未知车辆状态") }
                if command == 1 {
                    isLocked = state != 0
                    if isLocked == (value != 0) { return .confirmed }
                } else {
                    isPowered = state > 0
                    if isPowered == true { isLocked = false }
                    if isPowered == (value != 0) { return .confirmed }
                }
            } catch AimaError.timeout {
                // 继续重试
            }
            if attempt < 2 { try? await Task.sleep(for: .milliseconds(500)) }
        }
        return .sent
    }

    public func close() {
        reset()
        transport.disconnect()
    }

    private func reset() {
        isAuthorized = false
        isLocked = nil
        isPowered = nil
        if sessionKey != nil { sessionKey = [UInt8](repeating: 0, count: 16) }
        sessionKey = nil
    }

    func requireSession() throws -> [UInt8] {
        guard isAuthorized, let sessionKey else { throw AimaError.notAuthorized }
        return sessionKey
    }

    // MARK: 收发

    func exchange(_ channel: StandardChannel, command: UInt8, data: [UInt8], key: [UInt8]?,
                          timeout: Duration? = nil, onWritten: () -> Void = {}) async throws -> StandardReply {
        transport.discardResponses(channel: channel)
        try await transport.write(StandardCodec.encode(command: command, data: data, key: key), channel: channel)
        onWritten()
        var assembler = StandardFrameAssembler()
        let deadline = ContinuousClock.now + (timeout ?? self.timeout)
        while true {
            let remaining = deadline - .now
            if remaining <= .zero { throw AimaError.timeout }
            let fragment = try await transport.read(channel: channel, timeout: remaining)
            let frames: [[UInt8]]
            do { frames = try assembler.append(fragment) } catch { continue }
            for frame in frames {
                // 同一通道上无关或无法解密的帧直接忽略，靠超时兜底。
                guard let reply = try? StandardCodec.decode(frame, key: key) else { continue }
                if reply.command == command | 0x80 { return reply }
            }
        }
    }
}
