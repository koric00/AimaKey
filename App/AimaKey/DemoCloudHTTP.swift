#if DEBUG
import AimaKit
import Foundation

/// 仅调试：用 `-demoCloud` 启动参数在模拟器里查看云端功能页面，不访问爱玛服务器。
/// 返回的是虚构数据，走与真实接口相同的解析代码。
final class DemoCloudHTTP: CloudHTTP, @unchecked Sendable {
    static let enabled = ProcessInfo.processInfo.arguments.contains("-demoCloud")
    /// `-demoCharging`：第 3 到 20 次查询返回充电中，每次电量涨 1%，用来走一遍充电的开始和结束。
    static let charging = ProcessInfo.processInfo.arguments.contains("-demoCharging")
    private var chargeReports = 0

    private let lock = NSLock()
    private var lockAlarm = true
    private var recording = true
    private var grants: [[String: Any]] = [
        ["id": 101, "userName": "妈妈", "userMobile": "13800001111", "permission": "1,2,3,4"],
        ["id": 102, "userName": "小李", "userMobile": "13900002222", "permission": "1,2,4",
         "shareTerminationTime": "2026-12-31 23:59:00"],
    ]

    func post(url: URL, headers: [String: String], body: Data) async throws -> (status: Int, body: Data) {
        try await Task.sleep(for: .milliseconds(350))
        let fields = (try? JSONSerialization.jsonObject(with: body) as? [String: Any]) ?? [:]
        let data = lock.withLock { response(url.path, fields) }
        let object: [String: Any] = ["code": 200, "result": true, "data": data ?? NSNull()]
        return (200, try JSONSerialization.data(withJSONObject: object))
    }

    private func response(_ path: String, _ fields: [String: Any]) -> Any? {
        let now = Date().timeIntervalSince1970 * 1000
        switch path {
        case "/veh/userVehicleRelation/myVehicleList":
            var vehicle: [String: Any] = ["id": 1, "vehicleNick": "小黄", "bluetoothMac": "a1b2c3d4e5f6",
                                          "bluetoothKey": "00112233445566778899AABBCCDDEEFF", "cdKey": "DEMOCD",
                                          "hasBox": 1, "evcuType": 30]
            // `-demoNoVin`：模拟云端列表不返回车架号。
            if !ProcessInfo.processInfo.arguments.contains("-demoNoVin") { vehicle["vinCode"] = "DEMO0000000000001" }
            return [vehicle]
        case "/veh/vehicle/getRealTimeGPS":
            return ["vehicleGps": ["lat": 39.9087, "lng": 116.3975, "timestamp": now - 180_000]]
        case "/veh/vehicle/getRealTimeData":
            if Self.charging { chargeReports += 1 }
            let soc = min(100, 70 + chargeReports)
            return ["soc": Self.charging ? soc : 76, "batteryWorkMode": (3...20).contains(chargeReports) ? 1 : 0, "leftMileage": 48.5, "totalMileage": 1286.4, "dayMileage": 6.3, "speed": 0,
                    "GuardLock": "1", "Power": "0", "gpsSign": 4, "gprsSign": 26, "batteryTemp": 17,
                    "ctrlVoltage": 53.2, "soh": 96, "stboxSoc": 88, "collectTime": now - 60_000 + Double(chargeReports) * 60_000]
        case "/veh/vehicle/getVehicleDetail":
            return ["isLockPushMsg": lockAlarm ? 1 : 0, "isPath": recording ? 1 : 0, "remaining4GServiceDays": 612,
                    "vehicleNick": "小黄", "vehicleType": "A7 Pro", "saleDate": "2025-05-01", "dealerName": "演示门店"]
        case "/veh/vehicleTrace/setLockPushMsg":
            lockAlarm = (fields["state"] as? Int) == 1
            return nil
        case "/veh/vehicleTrace/setTraceState":
            recording = (fields["state"] as? Int) == 1
            return nil
        case "/veh/mileageStat/statVinTotal":
            return ["totalMileage": 1286.4, "tripMileage": 1102.8, "totalRunMinutes": 4210, "totalAvgSpeed": 18.6,
                    "totalMaxSpeed": 41, "tripDays": 143]
        case "/veh/vehicle/drvingTrack", "/veh/vehicle/findTrackByTimeArea":
            return (0..<4).map { index -> [String: Any] in
                let begin = now - Double(index) * 9 * 3_600_000 - 1_800_000
                return ["tripId": "T\(index)", "iccid": "8986", "beginTime": begin, "endTime": begin + Double(14 + index * 5) * 60_000,
                        "mileage": 3.2 + Double(index) * 1.7, "avgSpeed": 17.5, "maxSpeed": 32,
                        "startAddress": "东城区 东长安街", "endAddress": index.isMultiple(of: 2) ? "东城区 前门" : "东城区 王府井",
                        "startLat": 39.9087, "startLng": 116.3975, "endLat": 39.9016, "endLng": 116.4035]
            }
        case "/veh/vehicle/statPathDetail":
            let points = (0..<40).map { i -> [String: Any] in
                let t = Double(i) / 39
                return ["lat": 39.9087 - 0.0071 * t + 0.0012 * sin(t * 6), "lng": 116.3975 + 0.006 * t,
                        "timestamp": now - 1_800_000 + t * 840_000]
            }
            return ["gpsList": points]
        case "/veh/userVehicleRelation/checkUserBatteryStatus":
            return ["batteryInfo": #"{"power":76,"voltage":"53.1","temperature":17}"#, "batteryUpdateTime": now - 120_000]
        case "/veh/userVehicleRelation/getGrantListByVinCodeV2":
            return ["familyList": grants]
        case "/veh/userVehicleRelation/grant":
            grants.append(["id": Int.random(in: 200...999), "userName": fields["userName"] ?? "", "userMobile": fields["userMobile"] ?? "",
                           "permission": fields["permissions"] ?? "1,2,4"])
            return nil
        case "/veh/userVehicleRelation/cancelGrant":
            grants.removeAll { "\($0["id"] ?? "")" == "\(fields["id"] ?? "")" }
            return nil
        case "/veh/vehicleControl/doSend":
            return ["serialNo": "DEMO", "sendTime": now]
        case "/veh/vehicleControl/getResult":
            return ["result": 1]
        default:
            return nil
        }
    }
}
#endif
