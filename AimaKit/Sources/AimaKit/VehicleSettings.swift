import Foundation

// 车辆设置、NFC 钥匙、提示音。
// 命令号与参数格式移植自 OpenRide `VehicleFeature` / `AimaSettingsCodec`（Apache-2.0，来源为官方 5.9.6 SDK 的 AimaVehicleControl）。

public enum VehicleFeatureGroup: String, CaseIterable, Sendable {
    case security, lights, riding, convenience

    public var title: String {
        switch self {
        case .security: "防盗与电源"
        case .lights: "灯光"
        case .riding: "骑行辅助"
        case .convenience: "便捷功能"
        }
    }
}

/// Standard 协议可设置的车辆功能。是否真的支持以车辆应答为准。
public enum VehicleFeature: String, CaseIterable, Sendable, Identifiable {
    case mute, alarm, alarmSensitivity, autoDefense, autoPowerOff, dedicatedMode, parkingPowerOff
    case guideHome, projectionLight, autoHeadlight
    case pushAssist, energyRecovery, hillAssist, tractionControl, descentAssist, preciseBattery,
         driverHabit, headBack, electronicParking
    case seatPowerOn, seatSensor, sideStandPowerOn, sideStandSensor, bluetoothAudio, loudspeaker

    public var id: String { rawValue }

    public var group: VehicleFeatureGroup {
        switch self {
        case .mute, .alarm, .alarmSensitivity, .autoDefense, .autoPowerOff, .dedicatedMode, .parkingPowerOff: .security
        case .guideHome, .projectionLight, .autoHeadlight: .lights
        case .pushAssist, .energyRecovery, .hillAssist, .tractionControl, .descentAssist, .preciseBattery,
             .driverHabit, .headBack, .electronicParking: .riding
        case .seatPowerOn, .seatSensor, .sideStandPowerOn, .sideStandSensor, .bluetoothAudio, .loudspeaker: .convenience
        }
    }

    public var title: String {
        switch self {
        case .mute: "静音模式"
        case .alarm: "震动报警"
        case .alarmSensitivity: "报警灵敏度"
        case .autoDefense: "自动设防"
        case .autoPowerOff: "自动关机"
        case .dedicatedMode: "专属模式"
        case .parkingPowerOff: "停车自动断电"
        case .guideHome: "伴我回家"
        case .projectionLight: "投影灯"
        case .autoHeadlight: "自动大灯"
        case .pushAssist: "推行辅助"
        case .energyRecovery: "能量回收"
        case .hillAssist: "坡道辅助"
        case .tractionControl: "牵引力控制"
        case .descentAssist: "陡坡缓降"
        case .preciseBattery: "精准电量"
        case .driverHabit: "驾驶习惯学习"
        case .headBack: "倒车辅助"
        case .electronicParking: "电子驻车"
        case .seatPowerOn: "落座上电"
        case .seatSensor: "座垫感应"
        case .sideStandPowerOn: "收起侧撑上电"
        case .sideStandSensor: "侧撑感应"
        case .bluetoothAudio: "车载蓝牙"
        case .loudspeaker: "扬声器"
        }
    }

    public var systemImage: String {
        switch self {
        case .mute: "speaker.slash.fill"
        case .alarm: "bell.badge.fill"
        case .alarmSensitivity: "waveform.path.ecg"
        case .autoDefense: "lock.shield.fill"
        case .autoPowerOff: "timer"
        case .dedicatedMode: "person.badge.key.fill"
        case .parkingPowerOff: "parkingsign.circle.fill"
        case .guideHome: "house.fill"
        case .projectionLight: "light.beacon.max.fill"
        case .autoHeadlight: "headlight.high.beam.fill"
        case .pushAssist: "figure.walk"
        case .energyRecovery: "arrow.triangle.2.circlepath"
        case .hillAssist: "mountain.2.fill"
        case .tractionControl: "road.lanes"
        case .descentAssist: "arrow.down.right.circle.fill"
        case .preciseBattery: "battery.75percent"
        case .driverHabit: "brain.head.profile"
        case .headBack: "arrow.uturn.backward.circle.fill"
        case .electronicParking: "p.circle.fill"
        case .seatPowerOn: "chair.fill"
        case .seatSensor: "sensor.fill"
        case .sideStandPowerOn: "bolt.circle.fill"
        case .sideStandSensor: "sensor.tag.radiowaves.forward.fill"
        case .bluetoothAudio: "music.note"
        case .loudspeaker: "speaker.wave.3.fill"
        }
    }

    /// 控制通道（7801）上的设置命令。
    public var command: UInt8 {
        switch self {
        case .mute: 3
        case .alarm: 17
        case .alarmSensitivity: 29
        case .autoDefense: 9
        case .autoPowerOff: 10
        case .dedicatedMode: 8
        case .parkingPowerOff: 26
        case .guideHome: 12
        case .projectionLight: 28
        case .autoHeadlight: 27
        case .pushAssist: 23
        case .energyRecovery: 22
        case .hillAssist: 20
        case .tractionControl: 18
        case .descentAssist: 30
        case .preciseBattery: 35
        case .driverHabit: 34
        case .headBack: 32
        case .electronicParking: 31
        case .seatPowerOn: 19
        case .seatSensor: 41
        case .sideStandPowerOn: 52
        case .sideStandSensor: 21
        case .bluetoothAudio: 48
        case .loudspeaker: 71
        }
    }

    /// 查询通道（7802）上的读取命令；nil 表示车辆不提供单独读取。
    public var queryCommand: UInt8? {
        switch self {
        case .alarmSensitivity: 29
        case .autoDefense: 14
        case .autoPowerOff: 15
        case .dedicatedMode: 9
        case .parkingPowerOff: 26
        case .guideHome: 20
        case .projectionLight: 28
        case .energyRecovery: 41
        default: nil
        }
    }

    /// 参数后需补一个 0 字节的功能（这些功能多数需要车辆上电）。
    var trailingZero: Bool {
        switch self {
        case .dedicatedMode, .parkingPowerOff, .pushAssist, .energyRecovery, .hillAssist, .tractionControl,
             .descentAssist, .preciseBattery, .driverHabit, .headBack, .electronicParking, .seatSensor, .sideStandSensor: true
        default: false
        }
    }

    public var requiresPower: Bool { trailingZero && self != .parkingPowerOff }

    public var isToggle: Bool { choices == [0, 1] }

    public var choices: [Int] {
        switch self {
        case .alarmSensitivity: Array(0...4)
        case .energyRecovery: Array(0...3)
        case .autoPowerOff: [0, 180, 300, 600]
        default: [0, 1]
        }
    }

    public func valueTitle(_ value: Int) -> String {
        switch self {
        case .alarmSensitivity: return "\(value + 1) 级"
        case .energyRecovery: return ["关闭", "弱", "中", "强"][min(max(value, 0), 3)]
        case .autoPowerOff:
            if value == 0 { return "关闭" }
            return value % 60 == 0 ? "\(value / 60) 分钟" : "\(value) 秒"
        default: return value == 1 ? "开启" : "关闭"
        }
    }

    public func payload(_ value: Int) throws -> [UInt8] {
        guard choices.contains(value) || (self == .autoPowerOff && (0...65535).contains(value)) else {
            throw AimaError.invalidFrame("无效的设置值")
        }
        if self == .autoPowerOff { return [UInt8(value & 0xFF), UInt8(value >> 8)] }
        return trailingZero ? [UInt8(value), 0] : [UInt8(value)]
    }

    public func decode(_ data: [UInt8]) throws -> Int {
        guard let first = data.first else { throw AimaError.invalidFrame("设置应答为空") }
        let value: Int
        if self == .autoPowerOff {
            guard data.count >= 2 else { throw AimaError.invalidFrame("定时应答不完整") }
            value = Int(data[0]) | Int(data[1]) << 8
            return value
        }
        value = Int(first)
        guard choices.contains(value) else { throw AimaError.invalidFrame("未知设置值 \(value)") }
        return value
    }
}

public struct NFCKeyList: Sendable, Equatable {
    /// 已登记的卡片 ID（8 位十六进制）。
    public var ids: [String]
    /// 车辆返回的 NFC 开关：0 = 已启用，1 = 已关闭。
    public var availability: Int
    public var isEnabled: Bool { availability == 0 }

    public static func parseIDs(_ data: [UInt8]) throws -> [String] {
        guard data.count >= 12 else { throw AimaError.invalidFrame("NFC 钥匙列表不完整") }
        return (0..<3).compactMap { slot in
            let id = Array(data[(slot * 4)..<(slot * 4 + 4)].reversed())
            if id.allSatisfy({ $0 == 0 }) || id.allSatisfy({ $0 == 0xFF }) { return nil }
            return id.hex
        }
    }
}

public enum NFCLearningResult: Sendable, Equatable {
    case succeeded, failed, notFound, duplicatePrimary, duplicateSecondary, needPower, cancelled, timeout, unknown

    init(code: UInt8) {
        switch code {
        case 1: self = .succeeded
        case 2: self = .failed
        case 3: self = .notFound
        case 4: self = .duplicatePrimary
        case 5: self = .duplicateSecondary
        case 6: self = .needPower
        default: self = .unknown
        }
    }

    public var title: String {
        switch self {
        case .succeeded: "NFC 卡片已添加"
        case .failed: "车辆未能添加这张卡片"
        case .notFound: "车辆没有检测到卡片"
        case .duplicatePrimary: "这张卡片已登记为主钥匙"
        case .duplicateSecondary: "这张卡片已登记为副钥匙"
        case .needPower: "请先给车辆上电，再添加卡片"
        case .cancelled: "已停止添加卡片"
        case .timeout: "添加卡片超时"
        case .unknown: "车辆返回了未知结果"
        }
    }
}

public struct VehicleSoundSettings: Sendable, Equatable {
    public var effectId: Int
    /// 0...4 对应 1～5 级；nil 表示车辆不支持音量。
    public var volume: Int?
    public var eggEnabled: Bool
    public var supportedEvents: Int
    public var enabledEvents: Int

    public init(effectId: Int, volume: Int?, eggEnabled: Bool, supportedEvents: Int = 0, enabledEvents: Int = 0) {
        self.effectId = effectId
        self.volume = volume
        self.eggEnabled = eggEnabled
        self.supportedEvents = supportedEvents
        self.enabledEvents = enabledEvents
    }

    public static func parse(_ data: [UInt8]) throws -> VehicleSoundSettings {
        guard let first = data.first else { throw AimaError.invalidFrame("提示音设置为空") }
        if data.count < 5 { return VehicleSoundSettings(effectId: Int(first), volume: nil, eggEnabled: false) }
        return VehicleSoundSettings(effectId: Int(data[0]), volume: Int(data[1]), eggEnabled: data[2] == 1,
                                    supportedEvents: Int(data[3] & 15), enabledEvents: Int(data[4] & 15))
    }

    public func payload() throws -> [UInt8] {
        guard let volume, (0...255).contains(volume), (0...255).contains(effectId) else {
            throw AimaError.invalidFrame("请先读取车辆提示音设置")
        }
        return [UInt8(effectId), UInt8(volume), eggEnabled ? 1 : 0, UInt8(enabledEvents & 15)]
    }
}

public extension StandardVehicleDriver {
    // MARK: 功能设置

    func readFeature(_ feature: VehicleFeature) async throws -> Int {
        let key = try requireSession()
        guard let command = feature.queryCommand else { throw AimaError.invalidFrame("该功能不支持读取") }
        return try feature.decode(try await exchange(.query, command: command, data: [], key: key).data)
    }

    func setFeature(_ feature: VehicleFeature, value: Int) async throws {
        try await accepted(feature.command, feature.payload(value))
    }

    // MARK: NFC

    func readNFC() async throws -> NFCKeyList {
        let key = try requireSession()
        let ids = try NFCKeyList.parseIDs(try await exchange(.query, command: 36, data: [], key: key).data)
        guard let availability = try await exchange(.query, command: 37, data: [], key: key).data.first else {
            throw AimaError.invalidFrame("NFC 开关状态为空")
        }
        return NFCKeyList(ids: ids, availability: Int(availability))
    }

    func setNFCEnabled(_ enabled: Bool) async throws -> NFCKeyList {
        try await accepted(39, [enabled ? 0 : 1])
        return try await readNFC()
    }

    func deleteNFC(id: String) async throws -> NFCKeyList {
        guard id.count == 8, let bytes = [UInt8](hex: id) else { throw AimaError.invalidFrame("卡片 ID 无效") }
        try await accepted(37, bytes)
        return try await readNFC()
    }

    /// 让车辆进入学卡模式，最多等待 20 秒。期间把卡片贴近车辆感应区。
    func learnNFC(slot: Int, isCancelled: @MainActor () -> Bool = { false }) async throws -> NFCLearningResult {
        let key = try requireSession()
        guard (1...3).contains(slot) else { throw AimaError.invalidFrame("卡槽只能是 1～3") }
        transport.discardResponses(channel: .control)
        try await transport.write(StandardCodec.encode(command: 36, data: [UInt8(slot)], key: key), channel: .control)
        var assembler = StandardFrameAssembler()
        let deadline = ContinuousClock.now + .seconds(20)
        var stopping = false
        while true {
            if isCancelled() && !stopping {
                try await transport.write(StandardCodec.encode(command: 38, data: [], key: key), channel: .control)
                stopping = true
            }
            let remaining = deadline - .now
            if remaining <= .zero {
                let reply = try await exchange(.control, command: 38, data: [], key: key).data
                guard reply.first == 0 else { throw AimaError.invalidFrame("无法停止学卡") }
                return stopping ? .cancelled : .timeout
            }
            let fragment: [UInt8]
            do { fragment = try await transport.read(channel: .control, timeout: min(remaining, .milliseconds(250))) }
            catch AimaError.timeout { continue }
            guard let frames = try? assembler.append(fragment) else { continue }
            for frame in frames {
                guard let reply = try? StandardCodec.decode(frame, key: key) else { continue }
                if reply.command == 0xA6, stopping {
                    if let code = reply.data.first, code != 0 { throw AimaError.rejected(code: Int(code)) }
                    return .cancelled
                }
                if reply.command == 0xA4, let code = reply.data.first, code != 0 {
                    return NFCLearningResult(code: code)
                }
            }
        }
    }

    // MARK: 提示音

    func readSound() async throws -> VehicleSoundSettings {
        let key = try requireSession()
        return try VehicleSoundSettings.parse(try await exchange(.query, command: 25, data: [], key: key).data)
    }

    func writeSound(_ settings: VehicleSoundSettings) async throws -> VehicleSoundSettings {
        try await accepted(25, settings.payload())
        return try await readSound()
    }

    func playSound(effectId: Int) async throws {
        guard (0...255).contains(effectId) else { throw AimaError.invalidFrame("音效编号无效") }
        try await accepted(16, [0, UInt8(effectId)])
    }

    // MARK: 内部

    private func accepted(_ command: UInt8, _ data: [UInt8]) async throws {
        let key = try requireSession()
        let reply = try await exchange(.control, command: command, data: data, key: key).data
        guard let code = reply.first else { throw AimaError.invalidFrame("设置应答为空") }
        guard code == 0 else { throw AimaError.rejected(code: Int(code)) }
    }
}
