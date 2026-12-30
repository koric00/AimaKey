import AimaKit
import Foundation
import Observation

/// 账号、车辆列表与本机钥匙。
@MainActor
@Observable
final class AppModel {
    static let shared = AppModel()

    private(set) var session: CloudSession?
    private(set) var cloudVehicles: [CloudVehicle] = []
    private(set) var keys: [VehicleKey] = []
    private(set) var selectedMAC: String?
    var isSyncing = false
    var message: String?

    @ObservationIgnored private lazy var cloud: AimaCloudClient = {
        let client = AimaCloudClient(session: session, http: Self.makeHTTP())
        client.onSessionChange = { [weak self] session in
            self?.session = session
            SecureStore.save(session, account: StoreAccount.session)
        }
        return client
    }()

    init() {
        session = SecureStore.load(CloudSession.self, account: StoreAccount.session)
        keys = SecureStore.load([VehicleKey].self, account: StoreAccount.keys) ?? []
        selectedMAC = SecureStore.load(String.self, account: StoreAccount.selected) ?? keys.first?.bluetoothMac
        #if DEBUG
        if DemoCloudHTTP.enabled, session == nil { session = CloudSession(accessToken: "demo") }
        #endif
    }

    private static func makeHTTP() -> CloudHTTP {
        #if DEBUG
        if DemoCloudHTTP.enabled { return DemoCloudHTTP() }
        #endif
        return URLSessionCloudHTTP()
    }

    var selectedKey: VehicleKey? { keys.first { $0.bluetoothMac == selectedMAC } ?? keys.first }

    /// 界面与快捷指令共用同一个蓝牙会话，避免重复连接。
    @ObservationIgnored private var controllers: [String: VehicleController] = [:]

    func controller(for key: VehicleKey) -> VehicleController {
        if let existing = controllers[key.bluetoothMac], existing.key == key { return existing }
        controllers[key.bluetoothMac]?.disconnect()
        let controller = VehicleController(key: key)
        controller.canUseRemote = { [weak self] in self?.session != nil }
        controller.remote = { [weak self] action in
            guard let self else { throw AimaError.cloud("App 未就绪") }
            try await self.remoteControl(action, for: key)
        }
        controllers[key.bluetoothMac] = controller
        return controller
    }

    func disconnectAll() {
        controllers.values.forEach { $0.disconnect() }
    }

    // MARK: 账号

    func sendCode(phone: String) async throws -> Int {
        try await cloud.sendLoginCode(phone: phone)
    }

    func login(phone: String, code: String) async throws {
        try await cloud.login(phone: phone, code: code)
        await sync()
    }

    func logout() {
        cloud.logout()
        cloudVehicles = []
    }

    @ObservationIgnored private var lastTokenRefresh: Date?

    /// 和官方 App 一样，启动或回到前台时主动刷新 token（至少间隔 30 分钟），避免放久了失效。
    func refreshLogin() async {
        // 小组件可能已经刷新过 token，先换成钥匙串里最新的。
        guard let stored = SecureStore.load(CloudSession.self, account: StoreAccount.session) else { return }
        if stored != session {
            session = stored
            cloud.restore(stored)
        }
        if let lastTokenRefresh, Date().timeIntervalSince(lastTokenRefresh) < 30 * 60 { return }
        do {
            try await cloud.refreshSession()
            lastTokenRefresh = Date()
        } catch let error as AimaError where error.requiresLogin {
            logout()
            message = "登录已过期，请重新登录"
        } catch {
            // 网络问题：下次回到前台再试，接口遇到失效时也会自动刷新。
        }
    }

    /// 拉取车辆列表并保存可用的钥匙；已保存的钥匙不会因同步失败而丢失。
    func sync() async {
        guard session != nil else { return }
        isSyncing = true
        defer { isSyncing = false }
        do {
            cloudVehicles = try await cloud.vehicles()
            for key in cloudVehicles.compactMap(\.key) { upsert(key) }
            message = cloudVehicles.isEmpty ? "账号下没有车辆" : nil
        } catch let error as AimaError where error.requiresLogin {
            logout()
            message = "登录已过期，请重新登录"
        } catch {
            message = error.localizedDescription
        }
    }

    // MARK: 4G 定位

    /// 查询车辆 4G 定位。
    func vehicleLocation(for key: VehicleKey) async throws -> VehicleLocation {
        let vin = try await vinCode(for: key, purpose: "查询 4G 定位")
        return try await cloudCall { try await $0.vehicleLocation(vinCode: vin) }
    }

    // MARK: 4G 远程控车

    /// 通过车上 4G 模块远程执行动作，等车辆回执后返回。
    func remoteControl(_ action: VehicleAction, for key: VehicleKey) async throws {
        let vin = try await vinCode(for: key, purpose: "远程控车")
        try await cloudCall { try await $0.remoteControl(vinCode: vin, command: RemoteCommand(action)) }
    }

    // MARK: 云端车况、轨迹、分享等

    /// 云端车辆记录（车辆详情需要其中的 cdKey）。
    func cloudVehicle(for key: VehicleKey) -> CloudVehicle? {
        cloudVehicles.first { $0.mac == key.bluetoothMac }
    }

    /// 取得车架号后调用云端接口；登录失效时自动退出登录。
    func withCloud<T>(_ key: VehicleKey, purpose: String,
                      _ body: (AimaCloudClient, String) async throws -> T) async throws -> T {
        let vin = try await vinCode(for: key, purpose: purpose)
        return try await cloudCall { try await body($0, vin) }
    }

    // MARK: 充电

    /// 展台上的充电特效；预览优先于实际状态。
    var charge: ChargeDisplay? {
        if previewing { return ChargeDisplay(soc: selectedSoc, preview: true) }
        guard let selectedKey, chargingMACs.contains(selectedKey.bluetoothMac) else { return nil }
        return ChargeDisplay(soc: selectedSoc)
    }
    private var selectedSoc: Int? { selectedKey.flatMap { socs[$0.bluetoothMac] } }
    private var socs: [String: Int] = [:]
    private var chargingMACs: Set<String> = []
    private var previewing = false
    /// 每点一次“充电特效”加一，首页据此回到展台。
    private(set) var previewCount = 0
    @ObservationIgnored private var previewTask: Task<Void, Never>?
    @ObservationIgnored private var trackers: [String: ChargeTracker] = {
        guard let data = UserDefaults.standard.data(forKey: "charge.trackers") else { return [:] }
        return (try? JSONDecoder().decode([String: ChargeTracker].self, from: data)) ?? [:]
    }()

    static var chargeInterval: Duration {
        #if DEBUG
        if DemoCloudHTTP.charging { return .seconds(3) }
        #endif
        // 官方 App 没连蓝牙时也是每 10 秒查一次。
        return .seconds(10)
    }

    /// 查询车况，同时更新充电判断。
    func realtimeStatus(for key: VehicleKey) async throws -> VehicleRealtimeStatus {
        let status = try await withCloud(key, purpose: "查询车况") { try await $0.realtimeStatus(vinCode: $1) }
        let mac = key.bluetoothMac
        if let soc = status.soc, socs[mac] != soc { socs[mac] = soc }
        if let charging = status.isCharging {
            if trackers.removeValue(forKey: mac) != nil { saveTrackers() }
            setCharging(charging, mac)
        } else {
            // 车辆不上报充电状态时，退回到按电量上涨推断。
            var tracker = trackers[mac] ?? ChargeTracker()
            tracker.add(soc: status.soc, powered: status.powered, reportedAt: status.reportedAt)
            if trackers[mac] != tracker {
                trackers[mac] = tracker
                saveTrackers()
            }
            setCharging(tracker.isCharging(), mac)
        }
        return status
    }

    /// 首页定时调用。没登录或没有车架号时不查询，失败不打扰用户。
    func checkCharge() async {
        guard let key = selectedKey else { return }
        if session != nil, knownVinCode(for: key) != nil { _ = try? await realtimeStatus(for: key) }
        // 靠推断得出的充电状态有时限，查询失败时也要让它结束。
        if let tracker = trackers[key.bluetoothMac] { setCharging(tracker.isCharging(), key.bluetoothMac) }
    }

    private func saveTrackers() {
        UserDefaults.standard.set(try? JSONEncoder().encode(trackers), forKey: "charge.trackers")
    }

    private func setCharging(_ charging: Bool, _ mac: String) {
        guard charging != chargingMACs.contains(mac) else { return }
        if charging { chargingMACs.insert(mac) } else { chargingMACs.remove(mac) }
    }

    /// 播放一段充电特效预览。
    func previewCharge() {
        previewCount += 1
        previewing = true
        previewTask?.cancel()
        previewTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(20)) } catch { return }
            self?.previewing = false
        }
    }

    /// 车架号优先取钥匙里保存的，旧钥匙没有时先同步车辆列表补上。
    private func vinCode(for key: VehicleKey, purpose: String) async throws -> String {
        guard session != nil else { throw AimaError.cloud("请先在“账号与钥匙”中登录爱玛账号", requiresLogin: true) }
        var vin = knownVinCode(for: key)
        if vin == nil {
            await sync()
            vin = keys.first { $0.bluetoothMac == key.bluetoothMac }?.vinCode
                ?? cloudVehicles.first { $0.mac == key.bluetoothMac }?.vinCode
        }
        guard let vin else { throw AimaError.cloud("云端没有这辆车的车架号，请先填写车架号再\(purpose)") }
        return vin
    }

    /// 已知的车架号（钥匙里保存的或云端车辆列表里的）。
    func knownVinCode(for key: VehicleKey) -> String? {
        keys.first { $0.bluetoothMac == key.bluetoothMac }?.vinCode ?? key.vinCode ?? cloudVehicle(for: key)?.vinCode
    }

    /// 手动填写车架号（云端车辆列表没有返回时使用）。保存在钥匙里，同步时不会被清掉。
    func setVinCode(_ text: String, for key: VehicleKey) throws {
        let vin = text.filter { !$0.isWhitespace }.uppercased()
        guard (8...20).contains(vin.count), vin.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else {
            throw AimaError.cloud("车架号应为 8~20 位字母或数字")
        }
        var updated = keys.first { $0.bluetoothMac == key.bluetoothMac } ?? key
        updated.vinCode = vin
        if let index = keys.firstIndex(where: { $0.bluetoothMac == key.bluetoothMac }) {
            keys[index] = updated
        } else {
            keys.append(updated)
        }
        SecureStore.save(keys, account: StoreAccount.keys)
    }

    private func cloudCall<T>(_ body: (AimaCloudClient) async throws -> T) async throws -> T {
        do {
            return try await body(cloud)
        } catch let error as AimaError where error.requiresLogin {
            logout()
            throw error
        }
    }

    // MARK: 钥匙

    func upsert(_ key: VehicleKey) {
        if let index = keys.firstIndex(where: { $0.bluetoothMac == key.bluetoothMac }) {
            var key = key
            // 云端没给车架号时，保留之前同步到的或手动填写的。
            if key.vinCode == nil { key.vinCode = keys[index].vinCode }
            keys[index] = key
        } else {
            keys.append(key)
        }
        SecureStore.save(keys, account: StoreAccount.keys)
        if selectedMAC == nil { select(key.bluetoothMac) }
    }

    func importKey(json: String) throws {
        // 手动输入时 iOS 会把直引号自动换成弯引号，这里还原。
        let normalized = json
            .replacingOccurrences(of: "\u{201C}", with: "\"").replacingOccurrences(of: "\u{201D}", with: "\"")
            .replacingOccurrences(of: "\u{2018}", with: "'").replacingOccurrences(of: "\u{2019}", with: "'")
        let key = try VehicleKey.importJSON(Data(normalized.utf8))
        upsert(key)
        select(key.bluetoothMac)
    }

    func select(_ mac: String) {
        selectedMAC = mac
        SecureStore.save(mac, account: StoreAccount.selected)
    }

    func remove(_ key: VehicleKey) {
        keys.removeAll { $0.bluetoothMac == key.bluetoothMac }
        SecureStore.save(keys, account: StoreAccount.keys)
        if selectedMAC == key.bluetoothMac {
            selectedMAC = keys.first?.bluetoothMac
            SecureStore.save(selectedMAC, account: StoreAccount.selected)
        }
    }

    /// 导出 OpenRide 兼容的钥匙 JSON（含控车凭据，请妥善保存）。
    func exportJSON(_ key: VehicleKey) -> String {
        var object: [String: String] = ["protocol": key.protocol.rawValue, "bluetoothMac": key.bluetoothMac, "name": key.name]
        if let k1 = key.k1 { object["k1"] = k1 }
        if let userId = key.userId { object["userId"] = userId }
        if let bluetoothKey = key.bluetoothKey { object["bluetoothKey"] = bluetoothKey }
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }
}
