import Foundation

// 爱玛云端的车况、骑行轨迹、电池、钥匙分享等接口。
// 参数来自爱玛出行 6.0.0，为互操作性分析所得，返回字段按官方数据模型解析，缺失的字段保持 nil。

// MARK: - 数据

/// `/veh/vehicle/getRealTimeData`：4G 模块最近一次上报的车况。
public struct VehicleRealtimeStatus: Sendable, Equatable {
    /// 剩余电量，0–100。
    public var soc: Int?
    /// 预计续航，公里。
    public var leftMileage: Double?
    public var totalMileage: Double?
    public var dayMileage: Double?
    public var speed: Double?
    /// 设防（锁车）状态。
    public var guardLocked: Bool?
    /// 上电状态。
    public var powered: Bool?
    public var gpsSignal: Int?
    public var gprsSignal: Int?
    public var batteryTemperature: Double?
    public var controllerVoltage: Double?
    /// 电池健康度，0–100。
    public var soh: Int?
    /// 4G 盒子自身电量，0–100。
    public var boxSoc: Int?
    /// 官方字段 `batteryWorkMode`。官方 App 把它当作 chargingMode，等于 1 就显示充电中。
    public var batteryWorkMode: Int?
    /// 官方字段 `vehicleBatteryState` 的原始值，取值含义未确认，只用于显示。
    public var batteryState: String?
    /// 上报时间。
    public var reportedAt: Date?

    /// 是否正在充电，判断方法与官方 App 相同；车辆没有上报这个字段时为 nil。
    public var isCharging: Bool? { batteryWorkMode.map { $0 == 1 } }

    public var isEmpty: Bool { self == VehicleRealtimeStatus() }

    public init() {}

    public static func parse(_ data: Any?) -> VehicleRealtimeStatus {
        var status = VehicleRealtimeStatus()
        guard let o = data as? [String: Any] else { return status }
        status.soc = CloudField.percent(o["soc"])
        status.leftMileage = CloudField.nonNegative(o["leftMileage"])
        status.totalMileage = CloudField.nonNegative(o["totalMileage"])
        status.dayMileage = CloudField.nonNegative(o["dayMileage"])
        status.speed = CloudField.nonNegative(o["speed"])
        status.guardLocked = VehicleLocation.bool(o["GuardLock"])
        status.powered = VehicleLocation.bool(o["Power"])
        status.gpsSignal = AimaCloudClient.int(o["gpsSign"])
        status.gprsSignal = AimaCloudClient.int(o["gprsSign"])
        status.batteryTemperature = VehicleLocation.double(o["batteryTemp"])
        status.controllerVoltage = CloudField.nonNegative(o["ctrlVoltage"])
        status.soh = CloudField.percent(o["soh"])
        status.boxSoc = CloudField.percent(o["stboxSoc"])
        status.batteryWorkMode = AimaCloudClient.int(o["batteryWorkMode"])
        status.batteryState = CloudField.raw(o["vehicleBatteryState"])
        status.reportedAt = VehicleLocation.date(o["collectTime"]) ?? VehicleLocation.date(o["timestamp"])
        return status
    }
}

/// `/veh/vehicle/getVehicleDetail` 里本 App 用到的部分。
public struct VehicleCloudDetail: Sendable, Equatable {
    /// 锁车后移动报警推送。
    public var lockAlarmPush: Bool?
    /// 骑行记录（轨迹）开关。
    public var tripRecording: Bool?
    public var remaining4GServiceDays: Int?
    public var serviceEndTime: Date?
    public var saleDate: String?
    public var dealerName: String?
    public var vehicleNick: String?
    public var vehicleType: String?
    public var grantCount: Int?

    public init() {}

    public static func parse(_ data: Any?) -> VehicleCloudDetail {
        var detail = VehicleCloudDetail()
        guard let o = data as? [String: Any] else { return detail }
        detail.lockAlarmPush = VehicleLocation.bool(o["isLockPushMsg"])
        detail.tripRecording = VehicleLocation.bool(o["isPath"])
        detail.remaining4GServiceDays = AimaCloudClient.int(o["remaining4GServiceDays"])
        detail.serviceEndTime = VehicleLocation.date(o["trialEndTime"])
        detail.saleDate = AimaCloudClient.string(o["saleDate"])
        detail.dealerName = AimaCloudClient.string(o["dealerName"])
        detail.vehicleNick = AimaCloudClient.string(o["vehicleNick"])
        detail.vehicleType = AimaCloudClient.string(o["vehicleType"])
        detail.grantCount = AimaCloudClient.int(o["grantCount"])
        return detail
    }
}

/// `/veh/mileageStat/statVinTotal`：累计骑行统计。
public struct VehicleTripSummary: Sendable, Equatable {
    public var totalMileage: Double?
    public var tripMileage: Double?
    public var totalRunMinutes: Int?
    public var averageSpeed: Double?
    public var maxSpeed: Double?
    public var tripDays: Int?

    public static func parse(_ data: Any?) -> VehicleTripSummary {
        let o = data as? [String: Any] ?? [:]
        return VehicleTripSummary(
            totalMileage: CloudField.nonNegative(o["totalMileage"]), tripMileage: CloudField.nonNegative(o["tripMileage"]),
            totalRunMinutes: AimaCloudClient.int(o["totalRunMinutes"]),
            averageSpeed: CloudField.nonNegative(o["totalAvgSpeed"]), maxSpeed: CloudField.nonNegative(o["totalMaxSpeed"]),
            tripDays: AimaCloudClient.int(o["tripDays"]) ?? AimaCloudClient.int(o["tripTotalDays"]))
    }
}

/// 一次骑行（官方 `TrackInfoBean`）。
public struct VehicleTrip: Sendable, Hashable, Identifiable {
    public let id: String
    public let iccid: String?
    public let beginTime: Date?
    public let endTime: Date?
    /// 骑行距离，公里。
    public let mileage: Double?
    public let averageSpeed: Double?
    public let maxSpeed: Double?
    public let durationSeconds: Int?
    public let startAddress: String?
    public let endAddress: String?
    public let start: VehicleGPSPoint?
    public let end: VehicleGPSPoint?

    static func parse(_ value: Any) -> VehicleTrip? {
        guard let o = value as? [String: Any], let id = AimaCloudClient.string(o["tripId"]) else { return nil }
        let begin = VehicleLocation.date(o["beginTime"])
        let end = VehicleLocation.date(o["endTime"])
        var duration = AimaCloudClient.int(o["diffSeconds"])
        if duration == nil, let begin, let end, end > begin { duration = Int(end.timeIntervalSince(begin)) }
        return VehicleTrip(
            id: id, iccid: AimaCloudClient.string(o["iccid"]), beginTime: begin, endTime: end,
            mileage: CloudField.nonNegative(o["mileage"]), averageSpeed: CloudField.nonNegative(o["avgSpeed"]),
            maxSpeed: CloudField.nonNegative(o["maxSpeed"]), durationSeconds: duration,
            startAddress: AimaCloudClient.string(o["startAddress"]), endAddress: AimaCloudClient.string(o["endAddress"]),
            start: VehicleLocation.point(["lat": o["startLat"] as Any, "lng": o["startLng"] as Any, "timestamp": o["beginTime"] as Any]),
            end: VehicleLocation.point(["lat": o["endLat"] as Any, "lng": o["endLng"] as Any, "timestamp": o["endTime"] as Any]))
    }

    /// 行程列表：兼容直接返回数组，或包在 list/records/rows 里。新的在前。
    public static func parseList(_ data: Any?) -> [VehicleTrip] {
        let trips = CloudField.list(data).compactMap(parse)
        return trips.sorted { ($0.beginTime ?? .distantPast) > ($1.beginTime ?? .distantPast) }
    }
}

/// `/veh/userVehicleRelation/checkUserBatteryStatus` 返回的电池信息。
public struct VehicleBatteryReport: Sendable, Equatable {
    public var power: Int?
    public var voltage: Double?
    public var temperature: Double?
    public var updatedAt: Date?

    public var isEmpty: Bool { power == nil && voltage == nil && temperature == nil }

    public static func parse(_ data: Any?) -> VehicleBatteryReport {
        var info: [String: Any] = [:]
        let outer = data as? [String: Any] ?? [:]
        // batteryInfo 是一段 JSON 文本（官方默认 "{}"），也兼容直接给对象。
        if let text = outer["batteryInfo"] as? String,
           let object = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] {
            info = object
        } else if let object = outer["batteryInfo"] as? [String: Any] {
            info = object
        }
        return VehicleBatteryReport(
            power: CloudField.percent(info["power"]), voltage: CloudField.nonNegative(info["voltage"]),
            temperature: VehicleLocation.double(info["temperature"]),
            updatedAt: VehicleLocation.date(outer["batteryUpdateTime"]) ?? VehicleLocation.date(info["batteryUpdateTime"]))
    }
}

/// 一条钥匙分享记录。
public struct VehicleGrant: Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String?
    public let mobile: String?
    /// 例如 "1,2,4"；含 3 表示可以查看骑行记录。
    public let permissions: String?
    /// 分享截止时间；nil 表示永久或云端没给。
    public let endTime: Date?
    public let endText: String?

    public var canViewTrips: Bool { permissions?.split(separator: ",").contains("3") ?? false }

    static func parse(_ value: Any) -> VehicleGrant? {
        guard let o = value as? [String: Any],
              let id = AimaCloudClient.string(o["id"]) ?? AimaCloudClient.string(o["authorizeId"]) else { return nil }
        return VehicleGrant(id: id, name: AimaCloudClient.string(o["userName"]), mobile: AimaCloudClient.string(o["userMobile"]),
                            permissions: AimaCloudClient.string(o["permission"]) ?? AimaCloudClient.string(o["permissions"]),
                            endTime: VehicleLocation.date(o["shareTerminationTime"]),
                            endText: AimaCloudClient.string(o["shareTerminationTime"]))
    }

    /// 官方 V2 接口把记录分在 familyList / defulatList（原文拼写）里，也兼容直接返回数组。
    public static func parseList(_ data: Any?) -> [VehicleGrant] {
        var items: [Any] = []
        if let o = data as? [String: Any] {
            for key in ["familyList", "defulatList", "defaultList", "list", "records"] {
                items += o[key] as? [Any] ?? []
            }
        } else {
            items = data as? [Any] ?? []
        }
        var seen = Set<String>()
        return items.compactMap(parse).filter { seen.insert($0.id).inserted }
    }
}

enum CloudField {
    static func nonNegative(_ value: Any?) -> Double? {
        VehicleLocation.double(value).flatMap { $0 >= 0 && $0.isFinite ? $0 : nil }
    }

    static func percent(_ value: Any?) -> Int? {
        VehicleLocation.double(value).flatMap { (0...100).contains($0) ? Int($0.rounded()) : nil }
    }

    /// 原样显示用的文本；空值和占位文本返回 nil。
    static func raw(_ value: Any?) -> String? {
        guard let value, !(value is NSNull) else { return nil }
        let text = "\(value)".trimmingCharacters(in: .whitespaces)
        return text.isEmpty || text == "null" ? nil : text
    }

    static func list(_ data: Any?) -> [Any] {
        if let array = data as? [Any] { return array }
        guard let o = data as? [String: Any] else { return [] }
        for key in ["list", "records", "rows", "data", "trackList"] {
            if let array = o[key] as? [Any] { return array }
        }
        return []
    }

    /// 轨迹接口的日期参数：上海时区的 yyyyMMdd。
    static func day(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d%02d%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}

// MARK: - 接口

public extension AimaCloudClient {
    private func vinRequest(_ path: String, vin vinCode: String, fields: [String: CloudValue] = [:]) async throws -> Any? {
        guard session != nil else { throw AimaError.cloud("请先登录", requiresLogin: true) }
        let vin = vinCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !vin.isEmpty else { throw AimaError.cloud("缺少车架号，请先同步车辆列表") }
        var body = fields
        body["vinCode"] = .string(vin)
        return try await request(path, fields: body, extraHeaders: ["vinCode": vin])
    }

    func realtimeStatus(vinCode: String) async throws -> VehicleRealtimeStatus {
        VehicleRealtimeStatus.parse(try await vinRequest("/veh/vehicle/getRealTimeData", vin: vinCode))
    }

    func vehicleDetail(vinCode: String, cdKey: String?) async throws -> VehicleCloudDetail {
        var fields: [String: CloudValue] = [:]
        if let cdKey { fields["cdKey"] = .string(cdKey) }
        return VehicleCloudDetail.parse(try await vinRequest("/veh/vehicle/getVehicleDetail", vin: vinCode, fields: fields))
    }

    /// 锁车后移动报警推送开关。
    func setLockAlarmPush(vinCode: String, enabled: Bool) async throws {
        _ = try await vinRequest("/veh/vehicleTrace/setLockPushMsg", vin: vinCode, fields: ["state": .int(enabled ? 1 : 0)])
    }

    /// 骑行记录开关；关闭后云端不再记录轨迹。
    func setTripRecording(vinCode: String, enabled: Bool) async throws {
        _ = try await vinRequest("/veh/vehicleTrace/setTraceState", vin: vinCode, fields: ["state": .int(enabled ? 1 : 0)])
    }

    func tripSummary(vinCode: String) async throws -> VehicleTripSummary {
        VehicleTripSummary.parse(try await vinRequest("/veh/mileageStat/statVinTotal", vin: vinCode))
    }

    /// 最近的骑行记录。
    func recentTrips(vinCode: String) async throws -> [VehicleTrip] {
        VehicleTrip.parseList(try await vinRequest("/veh/vehicle/drvingTrack", vin: vinCode))
    }

    /// 某几天的骑行记录（含首尾两天）。
    func trips(vinCode: String, from start: Date, to end: Date) async throws -> [VehicleTrip] {
        let data = try await vinRequest("/veh/vehicle/findTrackByTimeArea", vin: vinCode, fields: [
            "startDay": .string(CloudField.day(min(start, end))), "endDay": .string(CloudField.day(max(start, end))),
        ])
        return VehicleTrip.parseList(data)
    }

    /// 一次骑行的轨迹点（GCJ-02），按时间排序。
    func tripPoints(vinCode: String, trip: VehicleTrip) async throws -> [VehicleGPSPoint] {
        guard session != nil else { throw AimaError.cloud("请先登录", requiresLogin: true) }
        var fields: [String: CloudValue] = ["tripId": .string(trip.id)]
        if let iccid = trip.iccid { fields["iccid"] = .string(iccid) }
        let vin = vinCode.trimmingCharacters(in: .whitespacesAndNewlines)
        let data = try await request("/veh/vehicle/statPathDetail", fields: fields, extraHeaders: ["vinCode": vin])
        let raw: [Any]
        if let o = data as? [String: Any], let list = o["gpsList"] as? [Any] { raw = list } else { raw = CloudField.list(data) }
        let points = raw.compactMap(VehicleLocation.point)
        guard points.allSatisfy({ $0.time != nil }) else { return points }
        return points.sorted { $0.time! < $1.time! }
    }

    func batteryReport(vinCode: String) async throws -> VehicleBatteryReport {
        VehicleBatteryReport.parse(try await vinRequest("/veh/userVehicleRelation/checkUserBatteryStatus", vin: vinCode))
    }

    func grants(vinCode: String) async throws -> [VehicleGrant] {
        VehicleGrant.parseList(try await vinRequest("/veh/userVehicleRelation/getGrantListByVinCodeV2", vin: vinCode))
    }

    /// 把车分享给另一个已注册爱玛出行的手机号。days 为 nil 表示永久。
    func grant(vinCode: String, mobile: String, name: String, days: Int?, canViewTrips: Bool) async throws {
        try Self.validate(phone: mobile)
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 10 else { throw AimaError.cloud("请输入 1~10 个字的共享人姓名") }
        if let days, !(1...3650).contains(days) { throw AimaError.cloud("有效期天数不正确") }
        _ = try await vinRequest("/veh/userVehicleRelation/grant", vin: vinCode, fields: [
            "userMobile": .string(mobile), "userName": .string(trimmed),
            "permissions": .string(canViewTrips ? "1,2,3,4" : "1,2,4"),
            "shareDay": days.map(CloudValue.int) ?? .null,
        ])
    }

    func cancelGrant(vinCode: String, id: String) async throws {
        _ = try await vinRequest("/veh/userVehicleRelation/cancelGrant", vin: vinCode, fields: ["id": .string(id)])
    }

    /// 修改车辆备注名（官方限制 1~8 个字，不能有表情）。
    func updateVehicleNick(vinCode: String, nick: String) async throws {
        let trimmed = nick.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...8).contains(trimmed.count) else { throw AimaError.cloud("车辆名称备注为 1~8 位") }
        guard !trimmed.unicodeScalars.contains(where: { $0.properties.isEmojiPresentation }) else {
            throw AimaError.cloud("车辆名称备注不能包含表情符号")
        }
        _ = try await vinRequest("/veh/vehicle/updateVehicleNick", vin: vinCode, fields: ["vehicleNick": .string(trimmed)])
    }
}
