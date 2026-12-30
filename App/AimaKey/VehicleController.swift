import AimaKit
import Foundation
import Observation

struct FeatureState: Equatable {
    let value: Int
    let readBack: Bool
}

struct ActivityEntry: Identifiable {
    let id = UUID()
    let date = Date()
    let text: String
    let isError: Bool
}

/// 一辆车的蓝牙会话：连接、认证、执行动作，并记录结果。
@MainActor
@Observable
final class VehicleController {
    enum Phase: Equatable {
        case idle
        case working(String)
        case ready
        case failed(String)
    }

    let key: VehicleKey
    private(set) var phase: Phase = .idle
    private(set) var isLocked: Bool?
    private(set) var isPowered: Bool?
    private(set) var activity: [ActivityEntry] = []
    private(set) var busy = false
    /// 已确认的功能设置值（readBack = 车辆返回，否则为车辆确认写入）。
    private(set) var features: [VehicleFeature: FeatureState] = [:]
    private(set) var nfc: NFCKeyList?
    private(set) var nfcLearning = false
    private(set) var nfcMessage: String?
    private(set) var sound: VehicleSoundSettings?
    @ObservationIgnored private var nfcCancelRequested = false

    @ObservationIgnored private var transport: BLEVehicleTransport?
    @ObservationIgnored private var driver: StandardVehicleDriver?
    /// 4G 远程控车（由 AppModel 提供）。蓝牙控车失败时与官方 App 一样改走远程。
    @ObservationIgnored var remote: ((VehicleAction) async throws -> Void)?
    @ObservationIgnored var canUseRemote: () -> Bool = { false }

    init(key: VehicleKey) {
        self.key = key
    }

    var isReady: Bool { phase == .ready && driver?.isAuthorized == true }

    func connect() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do { try await ensureSession() } catch { fail(error) }
    }

    func refresh() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            try await ensureSession()
            try await driver?.queryState()
            syncState()
        } catch { fail(error) }
    }

    @discardableResult
    func perform(_ action: VehicleAction) async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        do {
            try await ensureSession()
            guard let driver else { throw AimaError.notAuthorized }
            phase = .working("正在\(action.title)…")
            let result = try await driver.perform(action)
            syncState()
            phase = .ready
            switch result {
            case .confirmed:
                let extra = action == .powerOn && driver.powerOnAlreadyPowered ? "（车辆本来已上电）" : ""
                log("\(action.title)成功\(extra)")
            case .sent:
                log("\(action.title)指令已发送，车辆状态待确认")
            }
            return true
        } catch {
            guard canUseRemote(), remote != nil else {
                fail(error, action: action)
                return false
            }
            log("蓝牙\(action.title)失败（\(error.localizedDescription)），改用 4G 远程控车", isError: true)
            return await sendRemote(action)
        }
    }

    /// 直接通过 4G 远程控车，不尝试蓝牙。
    @discardableResult
    func performRemote(_ action: VehicleAction) async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        return await sendRemote(action)
    }

    private func sendRemote(_ action: VehicleAction) async -> Bool {
        guard let remote else {
            fail(AimaError.cloud("远程控车不可用"), action: action)
            return false
        }
        phase = .working("正在通过 4G \(action.title)…")
        do {
            try await remote(action)
            switch action {
            case .lock: isLocked = true
            case .unlock: isLocked = false
            case .powerOn: isPowered = true
            case .powerOff: isPowered = false
            case .find, .openSeat: break
            }
            phase = isReady ? .ready : .idle
            log("\(action.title)成功（4G 远程）")
            return true
        } catch {
            fail(error, action: action, via: "4G 远程")
            return false
        }
    }

    // MARK: 车辆设置

    /// 读取一组里所有可读的设置。读不到的项保持“未读取”，不算失败。
    func readFeatures(in group: VehicleFeatureGroup) async {
        await run("读取\(group.title)") { driver in
            var failures = 0
            for feature in VehicleFeature.allCases where feature.group == group && feature.queryCommand != nil {
                do { features[feature] = FeatureState(value: try await driver.readFeature(feature), readBack: true) }
                catch { failures += 1 }
            }
            return failures == 0 ? "\(group.title)已读取" : "\(group.title)已读取（\(failures) 项车辆未返回）"
        }
    }

    func setFeature(_ feature: VehicleFeature, value: Int) async {
        await run("设置\(feature.title)") { driver in
            try await driver.setFeature(feature, value: value)
            features[feature] = FeatureState(value: value, readBack: false)
            if feature.queryCommand != nil, let confirmed = try? await driver.readFeature(feature) {
                features[feature] = FeatureState(value: confirmed, readBack: true)
            }
            return "\(feature.title)：\(feature.valueTitle(features[feature]?.value ?? value))"
        }
    }

    // MARK: NFC 卡片

    func readNFC() async {
        await run("读取 NFC 卡片") { driver in
            nfc = try await driver.readNFC()
            return "NFC 卡片已读取"
        }
    }

    func setNFCEnabled(_ enabled: Bool) async {
        await run(enabled ? "启用 NFC" : "关闭 NFC") { driver in
            nfc = try await driver.setNFCEnabled(enabled)
            return enabled ? "NFC 已启用" : "NFC 已关闭"
        }
    }

    func deleteNFC(_ id: String) async {
        await run("删除卡片") { driver in
            nfc = try await driver.deleteNFC(id: id)
            return "卡片 \(id) 已删除"
        }
    }

    func learnNFC() async {
        let slot = (nfc?.ids.count ?? 0) + 1
        guard slot <= 3 else { nfcMessage = "最多登记 3 张卡片"; return }
        nfcCancelRequested = false
        nfcMessage = "请把卡片贴近车辆的 NFC 感应区（20 秒内）"
        nfcLearning = true
        defer { nfcLearning = false }
        await run("添加卡片") { driver in
            let result = try await driver.learnNFC(slot: slot) { [weak self] in self?.nfcCancelRequested ?? true }
            nfcMessage = result.title
            nfc = try? await driver.readNFC()
            return result.title
        }
        if case .failed(let text) = phase { nfcMessage = text }
    }

    func cancelNFCLearning() { nfcCancelRequested = true }

    // MARK: 提示音

    func readSound() async {
        await run("读取提示音") { driver in
            sound = try await driver.readSound()
            return "提示音设置已读取"
        }
    }

    func writeSound(_ settings: VehicleSoundSettings) async {
        await run("保存提示音") { driver in
            sound = try await driver.writeSound(settings)
            return "提示音设置已保存"
        }
    }

    func playSound(_ effectId: Int) async {
        await run("试听") { driver in
            try await driver.playSound(effectId: effectId)
            return "车辆已播放音效 \(effectId)"
        }
    }

    /// 通用执行：保持连接、显示进度、记录结果。
    private func run(_ title: String, _ body: (StandardVehicleDriver) async throws -> String) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            try await ensureSession()
            guard let driver else { throw AimaError.notAuthorized }
            phase = .working("正在\(title)…")
            let message = try await body(driver)
            phase = .ready
            log(message)
        } catch {
            fail(error)
        }
    }

    func disconnect() {
        driver?.close()
        driver = nil
        transport = nil
        phase = .idle
        isLocked = nil
        isPowered = nil
    }

    // MARK: 私有

    private func ensureSession() async throws {
        #if DEBUG
        // 演示模式没有真车，直接显示为已连接、已设防、未上电。
        if DemoCloudHTTP.enabled {
            if phase != .ready { (phase, isLocked, isPowered) = (.ready, isLocked ?? true, isPowered ?? false) }
            return
        }
        #endif
        if isReady, transport?.isConnected == true { return }
        guard key.protocol.isSupported, let k1 = key.k1 else {
            throw AimaError.invalidKey("此车辆使用旧款蓝牙模块（\(key.protocol.rawValue)），本版本暂不支持")
        }
        let transport = transport ?? BLEVehicleTransport(mac: key.bluetoothMac)
        transport.onStatus = { [weak self] status in self?.phase = .working(status) }
        transport.onDisconnect = { [weak self] in
            guard let self, self.phase == .ready else { return }
            self.phase = .idle
            self.isLocked = nil
            self.isPowered = nil
        }
        self.transport = transport
        let driver = try StandardVehicleDriver(k1: k1, transport: transport)
        self.driver = driver
        phase = .working("正在认证…")
        try await driver.authenticate()
        syncState()
        phase = .ready
        log("已连接并通过认证")
    }

    private func syncState() {
        isLocked = driver?.isLocked
        isPowered = driver?.isPowered
    }

    private func fail(_ error: Error, action: VehicleAction? = nil, via: String? = nil) {
        let message = error.localizedDescription
        phase = .failed(message)
        let channel = via.map { "（\($0)）" } ?? ""
        log(action.map { "\($0.title)失败\(channel)：\(message)" } ?? message, isError: true)
    }

    private func log(_ text: String, isError: Bool = false) {
        activity.insert(ActivityEntry(text: text, isError: isError), at: 0)
        if activity.count > 50 { activity.removeLast() }
    }
}
