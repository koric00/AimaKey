import Foundation

/// 车辆 4G 模块上报的定位点。坐标与官方 App（高德地图）一致，为 GCJ-02。
public struct VehicleGPSPoint: Sendable, Hashable {
    public let latitude: Double
    public let longitude: Double
    /// 定位时间；云端没给时为 nil。
    public let time: Date?
    /// 云端标记为无效（例如长时间没有卫星信号，只能给出上次位置）。
    public let isInvalid: Bool
}

/// `/veh/vehicle/getRealTimeGPS` 的结果：车辆本身的定位，以及电池自带的定位（如果有）。
public struct VehicleLocation: Sendable, Equatable {
    public let vehicle: VehicleGPSPoint?
    public let batteries: [VehicleGPSPoint]

    /// 解析 `data`：`{"vehicleGps": {lat, lng, timestamp, isInvalid}, "batteryGpsList": [...]}`。
    public static func parse(_ data: Any?) -> VehicleLocation {
        guard let object = data as? [String: Any] else { return VehicleLocation(vehicle: nil, batteries: []) }
        let batteries = (object["batteryGpsList"] as? [Any] ?? []).compactMap(point)
        return VehicleLocation(vehicle: point(object["vehicleGps"]), batteries: batteries)
    }

    static func point(_ value: Any?) -> VehicleGPSPoint? {
        guard let object = value as? [String: Any],
              let lat = double(object["lat"]), let lng = double(object["lng"]),
              (-90...90).contains(lat), (-180...180).contains(lng),
              !(lat == 0 && lng == 0) else { return nil }
        return VehicleGPSPoint(latitude: lat, longitude: lng, time: date(object["timestamp"]),
                               isInvalid: bool(object["isInvalid"]) ?? false)
    }

    static func double(_ value: Any?) -> Double? {
        if let number = value as? NSNumber { return number.doubleValue }
        return (value as? String).flatMap { Double($0.trimmingCharacters(in: .whitespaces)) }
    }

    static func bool(_ value: Any?) -> Bool? {
        if let number = value as? NSNumber { return number.boolValue }
        guard let text = (value as? String)?.lowercased() else { return nil }
        return ["true", "1", "yes"].contains(text) ? true : ["false", "0", "no"].contains(text) ? false : nil
    }

    /// 兼容毫秒、秒时间戳和 "yyyy-MM-dd HH:mm:ss" 文本。
    static func date(_ value: Any?) -> Date? {
        if let raw = double(value), raw > 0 {
            return Date(timeIntervalSince1970: raw > 1e11 ? raw / 1000 : raw)
        }
        guard let text = value as? String else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "Asia/Shanghai")
        for format in ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy/MM/dd HH:mm:ss"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: text) { return date }
        }
        return nil
    }
}

public extension AimaCloudClient {
    /// 查询车辆 4G 模块最近一次上报的位置。只有带 4G 模块（并开通服务）的车型才有数据。
    func vehicleLocation(vinCode: String) async throws -> VehicleLocation {
        guard session != nil else { throw AimaError.cloud("请先登录", requiresLogin: true) }
        let vin = vinCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !vin.isEmpty else { throw AimaError.cloud("缺少车架号，请先同步车辆列表") }
        // 与官方 App 一致：车架号同时放在请求体和请求头里。
        let data = try await request("/veh/vehicle/getRealTimeGPS", fields: ["vinCode": .string(vin)],
                                     extraHeaders: ["vinCode": vin])
        return VehicleLocation.parse(data)
    }
}
