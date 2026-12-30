import Foundation
import Testing
@testable import AimaKit

/// 按协议行为模拟一辆车：校验 cmd 5 证明、下发挑战、派生会话密钥，处理控制与查询。
@MainActor
final class FakeStandardVehicle: VehicleTransport {
    let ownerKey: [UInt8]
    var guardState: UInt8 = 1
    var power: UInt8 = 0
    var applyStateChanges = true
    var rejectControlCode: UInt8?
    var silent = false
    private(set) var log: [(StandardChannel, UInt8)] = []
    private(set) var disconnected = false
    private(set) var lastControlData: [UInt8] = []
    /// 额外的查询应答（查询命令 → 数据）。
    var queryReplies: [UInt8: [UInt8]] = [:]
    /// 学卡结果码（先回 0 表示等待，再回此值）。
    var nfcLearnCode: UInt8 = 1

    private let challenge: [UInt8] = (0x10...0x1F).map(UInt8.init)
    private var proofOK = false
    private var sessionKey: [UInt8]?
    private var queues: [StandardChannel: FragmentQueue] = [:]

    init(ownerKey: [UInt8]) {
        self.ownerKey = ownerKey
        StandardChannel.allCases.forEach { queues[$0] = FragmentQueue() }
    }

    func connect() async throws { disconnected = false }
    func disconnect() { disconnected = true }
    func discardResponses(channel: StandardChannel) { queues[channel]!.clear() }
    func read(channel: StandardChannel, timeout: Duration) async throws -> [UInt8] {
        try await queues[channel]!.next(timeout: timeout)
    }

    func write(_ packet: [UInt8], channel: StandardChannel) async throws {
        let encrypted = packet[0] & 0x80 != 0
        let key: [UInt8]? = encrypted ? (channel == .auth ? ownerKey : sessionKey) : nil
        let message = try StandardCodec.decode(packet, key: key, requireEncryption: false)
        log.append((channel, message.command))
        if silent { return }
        switch (channel, message.command) {
        case (.auth, 5):
            let random = Array(message.data.prefix(16))
            proofOK = Array(message.data.dropFirst(16)) == AimaCrypto.sha256(random + ownerKey)
        case (.auth, 3):
            guard proofOK, encrypted else { return }
            sessionKey = Array(AimaCrypto.sha256(ownerKey + challenge).prefix(16))
            try reply(channel, 0x83, challenge, key: ownerKey, split: true)
        case (.query, 8): try reply(channel, 0x88, [guardState])
        case (.query, 2): try reply(channel, 0x82, [power])
        case (.query, let command):
            if let data = queryReplies[command] { try reply(channel, command | 0x80, data) }
        case (.control, 36):
            lastControlData = message.data
            try reply(channel, 0xA4, [0])
            try reply(channel, 0xA4, [nfcLearnCode])
        case (.control, let command):
            lastControlData = message.data
            if let code = rejectControlCode { try reply(channel, command | 0x80, [code]); return }
            let value = message.data.first ?? 0
            var code: UInt8 = 0
            if command == 2, value == 1 { code = power > 0 ? 1 : 0 }
            if applyStateChanges {
                if command == 1 { guardState = value }
                if command == 2 { power = value; if value == 1 { guardState = 0 } }
            }
            try reply(channel, command | 0x80, [code])
        default: break
        }
    }

    private func reply(_ channel: StandardChannel, _ command: UInt8, _ data: [UInt8],
                       key: [UInt8]? = nil, split: Bool = false) throws {
        let frame = try StandardCodec.encode(command: command, data: data, key: key ?? sessionKey)
        let queue = queues[channel]!
        if split {
            queue.push(Array(frame.prefix(5)))
            queue.push(Array(frame.dropFirst(5)))
        } else {
            queue.push(frame)
        }
    }
}

@MainActor
struct DriverTests {
    let k1 = "00112233445566778899AABBCCDDEEFF"

    @Test func authenticatesAndReadsState() async throws {
        let vehicle = FakeStandardVehicle(ownerKey: [UInt8](hex: k1)!)
        let driver = try StandardVehicleDriver(k1: k1, transport: vehicle, timeout: .milliseconds(600))
        try await driver.authenticate()
        #expect(driver.isAuthorized)
        #expect(driver.isLocked == true)
        #expect(driver.isPowered == false)
        #expect(vehicle.log.prefix(2).map(\.1) == [5, 3])
    }

    @Test func wrongKeyFailsAuthentication() async throws {
        let vehicle = FakeStandardVehicle(ownerKey: [UInt8](hex: "FFEEDDCCBBAA99887766554433221100")!)
        let driver = try StandardVehicleDriver(k1: k1, transport: vehicle, timeout: .milliseconds(300))
        await #expect(throws: AimaError.self) { try await driver.authenticate() }
        #expect(!driver.isAuthorized)
        #expect(vehicle.disconnected)
    }

    @Test func unlockLockAndPowerAreConfirmedByStateQuery() async throws {
        let vehicle = FakeStandardVehicle(ownerKey: [UInt8](hex: k1)!)
        let driver = try StandardVehicleDriver(k1: k1, transport: vehicle, timeout: .milliseconds(600))
        try await driver.authenticate()

        #expect(try await driver.perform(.unlock) == .confirmed)
        #expect(driver.isLocked == false)
        #expect(try await driver.perform(.lock) == .confirmed)
        #expect(driver.isLocked == true)
        #expect(try await driver.perform(.powerOn) == .confirmed)
        #expect(driver.isPowered == true && driver.isLocked == false && !driver.powerOnAlreadyPowered)
        #expect(try await driver.perform(.powerOn) == .confirmed)
        #expect(driver.powerOnAlreadyPowered)
        #expect(try await driver.perform(.powerOff) == .confirmed)
        #expect(driver.isPowered == false)
        #expect(try await driver.perform(.find) == .confirmed)
    }

    @Test func openSeatSendsControlCommand11() async throws {
        let vehicle = FakeStandardVehicle(ownerKey: [UInt8](hex: k1)!)
        let driver = try StandardVehicleDriver(k1: k1, transport: vehicle, timeout: .milliseconds(600))
        try await driver.authenticate()
        #expect(try await driver.perform(.openSeat) == .confirmed)
        let last = try #require(vehicle.log.last)
        #expect(last.0 == .control && last.1 == 11)
        #expect(vehicle.lastControlData == [1])
        vehicle.rejectControlCode = 2
        await #expect(throws: AimaError.rejected(code: 2)) { try await driver.perform(.openSeat) }
    }

    @Test func unchangedStateReportsSent() async throws {
        let vehicle = FakeStandardVehicle(ownerKey: [UInt8](hex: k1)!)
        let driver = try StandardVehicleDriver(k1: k1, transport: vehicle, timeout: .milliseconds(600))
        try await driver.authenticate()
        vehicle.applyStateChanges = false
        #expect(try await driver.perform(.unlock) == .sent)
    }

    @Test func rejectionSurfacesStatusCode() async throws {
        let vehicle = FakeStandardVehicle(ownerKey: [UInt8](hex: k1)!)
        let driver = try StandardVehicleDriver(k1: k1, transport: vehicle, timeout: .milliseconds(600))
        try await driver.authenticate()
        vehicle.rejectControlCode = 3
        await #expect(throws: AimaError.rejected(code: 3)) { try await driver.perform(.unlock) }
    }

    @Test func controlRequiresAuthentication() async throws {
        let vehicle = FakeStandardVehicle(ownerKey: [UInt8](hex: k1)!)
        let driver = try StandardVehicleDriver(k1: k1, transport: vehicle)
        await #expect(throws: AimaError.notAuthorized) { try await driver.perform(.unlock) }
        #expect(vehicle.log.isEmpty)
    }
}
