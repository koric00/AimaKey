import Foundation
import Testing
@testable import AimaKit

/// 记录请求并返回固定响应的云端 HTTP。
private final class RecordingHTTP: CloudHTTP, @unchecked Sendable {
    let response: [String: Any]
    private(set) var path: String?
    private(set) var headers: [String: String] = [:]
    private(set) var body: [String: Any] = [:]

    init(response: [String: Any]) { self.response = response }

    func post(url: URL, headers: [String: String], body: Data) async throws -> (status: Int, body: Data) {
        path = url.path
        self.headers = headers
        self.body = (try? JSONSerialization.jsonObject(with: body) as? [String: Any]) ?? [:]
        return (200, try JSONSerialization.data(withJSONObject: response))
    }
}

struct LocationTests {
    @Test func parsesVehicleAndBatteryPoints() {
        let location = VehicleLocation.parse([
            "vehicleGps": ["lat": 39.9115, "lng": "116.3928", "timestamp": 1700000000000, "isInvalid": false],
            "batteryGpsList": [["lat": 39.91, "lng": 116.39, "timestamp": "2026-01-01 08:00:00"], ["lat": 0, "lng": 0]],
        ])
        #expect(location.vehicle?.latitude == 39.9115)
        #expect(location.vehicle?.longitude == 116.3928)
        #expect(location.vehicle?.time == Date(timeIntervalSince1970: 1700000000))
        #expect(location.vehicle?.isInvalid == false)
        // (0, 0) 是"没有定位"，应丢弃。
        #expect(location.batteries.count == 1)
        #expect(location.batteries.first?.time != nil)
    }

    @Test func missingOrBadDataGivesNoPoint() {
        #expect(VehicleLocation.parse(nil).vehicle == nil)
        #expect(VehicleLocation.parse(["vehicleGps": NSNull()]).vehicle == nil)
        #expect(VehicleLocation.parse(["vehicleGps": ["lat": 120.0, "lng": 30.0]]).vehicle == nil)
        #expect(VehicleLocation.parse(["vehicleGps": ["lat": 30, "lng": 120, "timestamp": 1_700_000_000, "isInvalid": 1]])
            .vehicle?.isInvalid == true)
    }

    @Test @MainActor func requestSendsVinInBodyAndHeader() async throws {
        let http = RecordingHTTP(response: ["code": 200, "data": ["vehicleGps": ["lat": 30.5, "lng": 114.3]]])
        let client = AimaCloudClient(session: CloudSession(accessToken: "token"), http: http)
        let location = try await client.vehicleLocation(vinCode: " LAIMA123 ")
        #expect(location.vehicle?.latitude == 30.5)
        #expect(http.path == "/veh/vehicle/getRealTimeGPS")
        #expect(http.headers["vinCode"] == "LAIMA123")
        #expect(http.headers["Authorization"] == "Bearer token")
        #expect(http.body["vinCode"] as? String == "LAIMA123")
        #expect(http.body["url"] as? String == "/vehicle/getRealTimeGPS")
        #expect(http.body["sign"] is String)
    }

    @Test func vehicleListKeepsVinOnKey() {
        let vehicle = AimaCloudClient.parseVehicle(
            ["id": 7, "bluetoothMac": "a1b2c3d4e5f6", "bluetoothKey": "00112233445566778899aabbccddeeff",
             "vinCode": "LAIMA123"], index: 0)
        #expect(vehicle.vinCode == "LAIMA123")
        #expect(vehicle.key?.vinCode == "LAIMA123")
        // 旧版本保存的钥匙 JSON 没有 vinCode，仍能解码。
        let old = try? JSONDecoder().decode(VehicleKey.self, from: Data(#"{"protocol":"STANDARD","bluetoothMac":"AA:BB:CC:DD:EE:FF","name":"x"}"#.utf8))
        #expect(old?.vinCode == nil)
        #expect(old != nil)
    }
}
