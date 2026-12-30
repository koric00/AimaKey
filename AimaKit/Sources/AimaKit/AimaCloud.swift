import Foundation

/// 请求体中参与签名的值。对象/数组不参与签名，本 App 用不到，因此不支持。
public enum CloudValue: Sendable, Equatable {
    case string(String)
    case int(Int)
    case bool(Bool)
    case null

    var signText: String {
        switch self {
        case .string(let value): value
        case .int(let value): String(value)
        case .bool(let value): value ? "true" : "false"
        case .null: "null"
        }
    }

    var jsonObject: Any {
        switch self {
        case .string(let value): value
        case .int(let value): value
        case .bool(let value): value
        case .null: NSNull()
        }
    }
}

/// 爱玛出行 App（5.9.6）的请求签名。移植自 OpenRide `AimaCloudSigning`（Apache-2.0）。
public enum AimaCloudSigning {
    static let secret = "doTVIzldF06eFQf0vBIinsZS3piuFEMJ"
    private static let alphabet = Array("1234567890qwertyuiopasdfghjklzxcvbnmQWERTYUIOPASDFGHJKLZXCVBNM")

    public static func nonce() -> String {
        String((0..<20).map { _ in alphabet[Int.random(in: 0..<alphabet.count)] })
    }

    public static func body(path: String, fields: [String: CloudValue] = [:],
                            now: Date = Date(), nonce: String = nonce()) -> [String: CloudValue] {
        precondition(path.hasPrefix("/") && nonce.count == 20)
        var values = fields
        values.removeValue(forKey: "sign")
        values["timestamp"] = .string(String(Int64((now.timeIntervalSince1970 * 1000).rounded(.down))))
        values["nonce"] = .string(nonce)
        let afterFirst = path.index(after: path.startIndex)
        let slash = path[afterFirst...].firstIndex(of: "/") ?? path.endIndex
        values["url"] = .string(String(path[slash...]))
        var input = secret
        for key in values.keys.sorted(by: { $0.utf16.lexicographicallyPrecedes($1.utf16) }) {
            input += key + values[key]!.signText
        }
        input += secret
        values["sign"] = .string(AimaCrypto.sha1Hex(input))
        return values
    }
}

// MARK: - HTTP

public protocol CloudHTTP: Sendable {
    func post(url: URL, headers: [String: String], body: Data) async throws -> (status: Int, body: Data)
}

public struct URLSessionCloudHTTP: CloudHTTP {
    public init() {}
    public func post(url: URL, headers: [String: String], body: Data) async throws -> (status: Int, body: Data) {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue("application/json; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        headers.forEach { request.setValue($0.value, forHTTPHeaderField: $0.key) }
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
        } catch let error as URLError where error.code == .timedOut {
            throw AimaError.cloud("连接超时，请稍后重试")
        } catch {
            throw AimaError.cloud("无法连接爱玛服务器，请检查网络")
        }
    }
}

// MARK: - 模型

public struct CloudSession: Codable, Sendable, Equatable {
    public var accessToken: String
    public var refreshToken: String?
    public var userId: String?
    public var uuid: String?
    public var phone: String?

    public init(accessToken: String, refreshToken: String? = nil, userId: String? = nil,
                uuid: String? = nil, phone: String? = nil) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.userId = userId
        self.uuid = uuid
        self.phone = phone
    }
}

public struct CloudVehicle: Sendable, Identifiable, Equatable {
    public let id: String
    public let name: String
    public let mac: String?
    public let evcuType: String?
    public let key: VehicleKey?
    /// 钥匙不可用时的原因（例如只有 K0、旧协议暂不支持）。
    public let note: String?
    /// 车架号，云端 4G 定位与轨迹接口需要。
    public var vinCode: String? = nil
    /// 车辆详情接口需要的出厂码。
    public var cdKey: String? = nil
    /// 是否带 4G 盒子（官方 `hasBox == 1`）。nil 表示云端没给。
    public var hasBox: Bool? = nil
}

// MARK: - 客户端

/// 爱玛出行云端：短信登录、刷新令牌、车辆列表（含蓝牙钥匙）。
@MainActor
public final class AimaCloudClient {
    public static let baseURL = URL(string: "https://app.aimaiot.cn")!

    private let http: CloudHTTP
    public private(set) var session: CloudSession?
    /// 令牌刷新或登录后回调，用于持久化。
    public var onSessionChange: ((CloudSession?) -> Void)?

    public init(session: CloudSession?, http: CloudHTTP = URLSessionCloudHTTP()) {
        self.session = session
        self.http = http
    }

    /// 发送登录验证码，返回可再次发送的等待秒数。
    @discardableResult
    public func sendLoginCode(phone: String) async throws -> Int {
        try Self.validate(phone: phone)
        let data = try await request("/user/appUser/sendSmsCode", fields: ["mobile": .string(phone), "type": .string("2")])
        guard let object = data as? [String: Any] else { return 60 }
        let delay = min(max(Self.int(object["buttonLockedRemainingSeconds"]) ?? 0, 0), 3600)
        if let result = object["result"] as? Bool, !result {
            throw AimaError.cloud(Self.string(object["message"]) ?? "无法发送验证码，请稍后重试")
        }
        return delay > 0 ? delay : 60
    }

    public func login(phone: String, code: String) async throws {
        try Self.validate(phone: phone)
        guard code.count >= 4, code.count <= 8, code.allSatisfy(\.isNumber) else { throw AimaError.cloud("验证码格式不正确") }
        let data = try await request("/user/appUser/ssoLoginBySms",
                                     fields: ["mobile": .string(phone), "smsCode": .string(code)], authorized: false)
        guard let object = data as? [String: Any], let token = Self.string(object["accessToken"]) else {
            throw AimaError.cloud("登录响应缺少授权信息")
        }
        session = CloudSession(accessToken: token, refreshToken: Self.string(object["refreshToken"]),
                               userId: Self.string(object["userId"]), uuid: Self.string(object["uuid"]), phone: phone)
        onSessionChange?(session)
    }

    public func logout() {
        session = nil
        onSessionChange?(nil)
    }

    public func vehicles() async throws -> [CloudVehicle] {
        guard session != nil else { throw AimaError.cloud("请先登录", requiresLogin: true) }
        let data = try await request("/veh/userVehicleRelation/myVehicleList")
        guard let list = data as? [[String: Any]] else {
            if data == nil { return [] }
            throw AimaError.cloud("车辆列表格式无效")
        }
        return list.prefix(200).enumerated().map { index, vehicle in Self.parseVehicle(vehicle, index: index) }
    }

    nonisolated static func parseVehicle(_ vehicle: [String: Any], index: Int) -> CloudVehicle {
        var parsed = parseVehicleKey(vehicle, index: index)
        let vin = string(vehicle["vinCode"])
        if var key = parsed.key {
            key.vinCode = vin
            parsed = CloudVehicle(id: parsed.id, name: parsed.name, mac: parsed.mac, evcuType: parsed.evcuType,
                                  key: key, note: parsed.note)
        }
        parsed.vinCode = vin
        parsed.cdKey = string(vehicle["cdKey"])
        parsed.hasBox = int(vehicle["hasBox"]).map { $0 == 1 }
        return parsed
    }

    nonisolated private static func parseVehicleKey(_ vehicle: [String: Any], index: Int) -> CloudVehicle {
        let mac = string(vehicle["bluetoothMac"]).flatMap(MACAddress.normalize)
        let id = string(vehicle["id"]) ?? mac ?? "vehicle-\(index)"
        let name = string(vehicle["vehicleNick"]) ?? string(vehicle["bluetoothName"]) ?? string(vehicle["vehicleType"]) ?? "爱玛车辆"
        let evcuType = string(vehicle["evcuType"])
        guard let mac else {
            return CloudVehicle(id: id, name: name, mac: nil, evcuType: evcuType, key: nil, note: "云端未提供有效的蓝牙地址")
        }
        guard let bluetoothKey = string(vehicle["bluetoothKey"]) else {
            let note = string(vehicle["cdKey"]) != nil
                ? "云端只提供了出厂密钥 K0，需要首次配对（本版本暂不支持）"
                : "云端尚未提供该车辆的蓝牙钥匙"
            return CloudVehicle(id: id, name: name, mac: mac, evcuType: evcuType, key: nil, note: note)
        }
        if [UInt8](hex: bluetoothKey)?.count == 16 {
            let kind: VehicleProtocolKind = .standard
            let key = VehicleKey(protocol: kind, bluetoothMac: mac, name: name, k1: bluetoothKey.uppercased(), evcuType: evcuType)
            return CloudVehicle(id: id, name: name, mac: mac, evcuType: evcuType, key: key, note: nil)
        }
        let uuid = (string(vehicle["uuid"]) ?? "").replacingOccurrences(of: "-", with: "")
        let key = VehicleKey(protocol: .v2, bluetoothMac: mac, name: name, userId: uuid,
                             bluetoothKey: bluetoothKey, evcuType: evcuType)
        return CloudVehicle(id: id, name: name, mac: mac, evcuType: evcuType, key: key,
                            note: "旧款蓝牙模块（V1/V2），本版本暂不支持控车")
    }

    // MARK: 请求

    func request(_ path: String, fields: [String: CloudValue] = [:], extraHeaders: [String: String] = [:],
                 authorized: Bool = true, allowRefresh: Bool = true) async throws -> Any? {
        var headers = [
            "brandType": "0", "deviceType": "ANDROID", "platformId": "android", "currentVersion": "5.9.6",
            "model": "iPhone", "manufacturer": "Apple",
            "sysVersion": ProcessInfo.processInfo.operatingSystemVersionString, "UUID": "",
            "User-Agent": "AimaKey-iOS/0.1",
        ]
        headers.merge(extraHeaders) { _, extra in extra }
        let usedToken = authorized ? session?.accessToken : nil
        if let usedToken { headers["Authorization"] = "Bearer \(usedToken)" }
        let signed = AimaCloudSigning.body(path: path, fields: fields)
        let body = try JSONSerialization.data(withJSONObject: signed.mapValues(\.jsonObject))
        let (status, raw) = try await http.post(url: Self.baseURL.appending(path: path), headers: headers, body: body)
        guard let object = try? JSONSerialization.jsonObject(with: raw) as? [String: Any] else {
            throw AimaError.cloud("爱玛服务暂时无法处理请求（HTTP \(status)）", requiresLogin: status == 401 || status == 403)
        }
        let code = Self.int(object["code"])
        // 官方 AuthInterceptor 以 code == 3 判定 token 失效；HTTP 401 也按失效处理。
        let tokenExpired = status == 401 || code.map(Self.tokenExpiredCodes.contains) == true
        if tokenExpired, allowRefresh, authorized, path != Self.refreshPath, session?.refreshToken != nil {
            // 其他请求已经换过 token 时直接用新 token 重试，否则先刷新。
            if session?.accessToken == usedToken { try await refresh() }
            return try await request(path, fields: fields, extraHeaders: extraHeaders, authorized: authorized,
                                     allowRefresh: false)
        }
        let success = (object["result"] as? Bool) ?? [0, 200].contains(code ?? -1)
        guard (200..<300).contains(status), success else {
            if tokenExpired && authorized { throw AimaError.cloud("登录已过期，请重新登录", requiresLogin: true) }
            let message = Self.string(object["message"]).map { String($0.prefix(200)) } ?? "爱玛服务暂时不可用（HTTP \(status)）"
            throw AimaError.cloud(message, requiresLogin: status == 403 || code == 403)
        }
        let data = object["data"]
        return data is NSNull ? nil : data
    }

    static let refreshPath = "/user/appUser/refreshToken"
    static let tokenExpiredCodes: Set<Int> = [3, 401]

    /// 主动刷新 token（官方 App 每次启动都会刷新一次）。没有 refreshToken 时不做任何事。
    public func refreshSession() async throws {
        guard session?.refreshToken != nil else { return }
        try await refresh()
    }

    /// 换成钥匙串里最新的登录信息（小组件可能已经刷新过 token），不触发回调。
    public func restore(_ stored: CloudSession?) {
        guard refreshTask == nil else { return }
        session = stored
    }

    private var refreshTask: Task<Void, Error>?

    /// 同一时间只发一个刷新请求：refreshToken 可能是一次性的，并发刷新会互相顶掉。
    private func refresh() async throws {
        if let refreshTask { return try await refreshTask.value }
        let task = Task { try await performRefresh() }
        refreshTask = task
        defer { refreshTask = nil }
        try await task.value
    }

    private func performRefresh() async throws {
        guard let refreshToken = session?.refreshToken else { throw AimaError.cloud("登录已过期，请重新登录", requiresLogin: true) }
        let data = try await request(Self.refreshPath, fields: ["refreshToken": .string(refreshToken)], allowRefresh: false)
        guard let object = data as? [String: Any], let token = Self.string(object["accessToken"]) else {
            throw AimaError.cloud("登录已过期，请重新登录", requiresLogin: true)
        }
        session?.accessToken = token
        if let value = Self.string(object["refreshToken"]) { session?.refreshToken = value }
        onSessionChange?(session)
    }

    // MARK: 工具

    nonisolated static func validate(phone: String) throws {
        guard phone.count == 11, phone.hasPrefix("1"), phone.allSatisfy(\.isNumber) else {
            throw AimaError.cloud("请输入 11 位手机号")
        }
    }

    nonisolated static func string(_ value: Any?) -> String? {
        guard let value, !(value is NSNull) else { return nil }
        let text = (value as? String) ?? "\(value)"
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || trimmed == "null" ? nil : trimmed
    }

    nonisolated static func int(_ value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        return string(value).flatMap(Int.init)
    }
}
