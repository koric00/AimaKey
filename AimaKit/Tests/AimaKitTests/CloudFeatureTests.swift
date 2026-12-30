import Foundation
import Testing
@testable import AimaKit

private final class OneShotHTTP: CloudHTTP, @unchecked Sendable {
    let response: [String: Any]
    private(set) var path: String?
    private(set) var headers: [String: String] = [:]
    private(set) var body: [String: Any] = [:]

    init(data: Any) { response = ["code": 200, "data": data] }

    func post(url: URL, headers: [String: String], body: Data) async throws -> (status: Int, body: Data) {
        path = url.path
        self.headers = headers
        self.body = (try? JSONSerialization.jsonObject(with: body) as? [String: Any]) ?? [:]
        return (200, try JSONSerialization.data(withJSONObject: response))
    }
}

@MainActor
struct CloudFeatureTests {
    private func client(_ http: OneShotHTTP) -> AimaCloudClient {
        AimaCloudClient(session: CloudSession(accessToken: "t"), http: http)
    }

    @Test func realtimeStatusParsesMixedTypes() async throws {
        let http = OneShotHTTP(data: ["soc": "86", "leftMileage": 52.5, "totalMileage": "1234.6", "GuardLock": "1",
                                      "Power": 0, "gpsSign": "4", "batteryTemp": "-3", "stboxSoc": 140,
                                      "collectTime": "2026-12-14 10:00:00"])
        let status = try await client(http).realtimeStatus(vinCode: "V1")
        #expect(http.path == "/veh/vehicle/getRealTimeData")
        #expect(http.body["vinCode"] as? String == "V1")
        #expect(http.headers["vinCode"] == "V1")
        #expect(status.soc == 86)
        #expect(status.leftMileage == 52.5)
        #expect(status.totalMileage == 1234.6)
        #expect(status.guardLocked == true)
        #expect(status.powered == false)
        #expect(status.gpsSignal == 4)
        #expect(status.batteryTemperature == -3)
        #expect(status.boxSoc == nil) // 超出 0–100 的值丢弃
        #expect(status.reportedAt != nil)
        #expect(VehicleRealtimeStatus.parse(nil).isEmpty)
    }

    /// 官方 App：batteryWorkMode 等于 1 为充电中，其他值不是；没有这个字段时不下结论。
    @Test func chargingFollowsBatteryWorkMode() {
        func charging(_ value: Any?) -> Bool? {
            VehicleRealtimeStatus.parse(["soc": 60, "batteryWorkMode": value ?? NSNull()]).isCharging
        }
        #expect(charging(1) == true)
        #expect(charging("1") == true)
        #expect(charging(0) == false)
        #expect(charging(2) == false)
        #expect(charging(nil) == nil)
        #expect(VehicleRealtimeStatus.parse(["soc": 60]).isCharging == nil)
    }

    @Test func detailAndSwitches() async throws {
        let http = OneShotHTTP(data: ["isLockPushMsg": 1, "isPath": false, "remaining4GServiceDays": "300"])
        let detail = try await client(http).vehicleDetail(vinCode: "V1", cdKey: "CD")
        #expect(http.body["cdKey"] as? String == "CD")
        #expect(detail.lockAlarmPush == true)
        #expect(detail.tripRecording == false)
        #expect(detail.remaining4GServiceDays == 300)

        try await client(http).setLockAlarmPush(vinCode: "V1", enabled: false)
        #expect(http.path == "/veh/vehicleTrace/setLockPushMsg")
        #expect(http.body["state"] as? Int == 0)
        try await client(http).setTripRecording(vinCode: "V1", enabled: true)
        #expect(http.path == "/veh/vehicleTrace/setTraceState")
        #expect(http.body["state"] as? Int == 1)
    }

    @Test func tripsByDayUseCompactDates() async throws {
        let http = OneShotHTTP(data: [
            ["tripId": 11, "iccid": "898600", "beginTime": "2026-12-13 08:00:00", "endTime": "2026-12-13 08:20:00",
             "mileage": "5.2", "startLat": 39.91, "startLng": 116.39, "endLat": 0, "endLng": 0],
            ["tripId": "12", "beginTime": "2026-12-14 09:00:00", "diffSeconds": 600],
            ["noId": true],
        ])
        let day = Date(timeIntervalSince1970: 1797177600) // 2026-12-13 16:00 UTC = 12-14 00:00 上海
        let trips = try await client(http).trips(vinCode: "V1", from: day, to: day.addingTimeInterval(-86400))
        #expect(http.path == "/veh/vehicle/findTrackByTimeArea")
        #expect(http.body["startDay"] as? String == "20261213")
        #expect(http.body["endDay"] as? String == "20261214")
        #expect(trips.map(\.id) == ["12", "11"])
        #expect(trips[1].durationSeconds == 1200)
        #expect(trips[1].mileage == 5.2)
        #expect(trips[1].start != nil)
        #expect(trips[1].end == nil)
    }

    @Test func tripPointsSendTripIdAndSort() async throws {
        let http = OneShotHTTP(data: ["gpsList": [["lat": 39.2, "lng": 116.9, "timestamp": 2000],
                                                  ["lat": 39.1, "lng": 108.8, "timestamp": 1000]]])
        let trip = VehicleTrip.parseList([["tripId": "T9", "iccid": "IC"]]).first!
        let points = try await client(http).tripPoints(vinCode: "V1", trip: trip)
        #expect(http.path == "/veh/vehicle/statPathDetail")
        #expect(http.body["tripId"] as? String == "T9")
        #expect(http.body["iccid"] as? String == "IC")
        #expect(http.headers["vinCode"] == "V1")
        #expect(points.map(\.latitude) == [39.1, 39.2])
    }

    @Test func batteryInfoIsJSONText() {
        let report = VehicleBatteryReport.parse(["batteryInfo": #"{"power":76,"voltage":"53.1","temperature":18}"#,
                                                 "batteryUpdateTime": 1797261336000])
        #expect(report.power == 76)
        #expect(report.voltage == 53.1)
        #expect(report.temperature == 18)
        #expect(report.updatedAt != nil)
        #expect(VehicleBatteryReport.parse(["batteryInfo": "{}"]).isEmpty)
    }

    @Test func grantListMergesGroups() {
        let grants = VehicleGrant.parseList(["familyList": [["id": 1, "userName": "妈妈", "userMobile": "13800000000",
                                                             "permission": "1,2,3,4"]],
                                             "defulatList": [["id": 2, "permission": "1,2,4",
                                                              "shareTerminationTime": "2026-12-31 23:59"]]])
        #expect(grants.map(\.id) == ["1", "2"])
        #expect(grants[0].canViewTrips)
        #expect(!grants[1].canViewTrips)
        #expect(grants[1].endTime != nil)
    }

    @Test func grantAndRenameValidateInput() async throws {
        let http = OneShotHTTP(data: NSNull())
        try await client(http).grant(vinCode: "V1", mobile: "13800000000", name: " 小王 ", days: 7, canViewTrips: false)
        #expect(http.path == "/veh/userVehicleRelation/grant")
        #expect(http.body["userName"] as? String == "小王")
        #expect(http.body["permissions"] as? String == "1,2,4")
        #expect(http.body["shareDay"] as? Int == 7)
        await #expect(throws: AimaError.self) {
            try await client(http).grant(vinCode: "V1", mobile: "123", name: "a", days: nil, canViewTrips: true)
        }
        await #expect(throws: AimaError.cloud("车辆名称备注为 1~8 位")) {
            try await client(http).updateVehicleNick(vinCode: "V1", nick: "一二三四五六七八九")
        }
        await #expect(throws: AimaError.cloud("车辆名称备注不能包含表情符号")) {
            try await client(http).updateVehicleNick(vinCode: "V1", nick: "小黄🛵")
        }
        try await client(http).updateVehicleNick(vinCode: "V1", nick: "小黄")
        #expect(http.body["vehicleNick"] as? String == "小黄")
    }

    @Test func vehicleListKeepsCdKeyAndBox() {
        let vehicle = AimaCloudClient.parseVehicle(["id": 1, "bluetoothMac": "a1b2c3d4e5f6", "cdKey": "CD1", "hasBox": 1,
                                                    "vinCode": "V"], index: 0)
        #expect(vehicle.cdKey == "CD1")
        #expect(vehicle.hasBox == true)
        #expect(vehicle.vinCode == "V")
    }
}
