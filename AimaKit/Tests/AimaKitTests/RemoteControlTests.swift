import Foundation
import Testing
@testable import AimaKit

/// 按顺序返回预设响应，并记录每次请求的路径与请求体。
private final class ScriptedHTTP: CloudHTTP, @unchecked Sendable {
    private var responses: [[String: Any]]
    private(set) var calls: [(path: String, headers: [String: String], body: [String: Any])] = []

    init(_ responses: [[String: Any]]) { self.responses = responses }

    func post(url: URL, headers: [String: String], body: Data) async throws -> (status: Int, body: Data) {
        let fields = (try? JSONSerialization.jsonObject(with: body) as? [String: Any]) ?? [:]
        calls.append((url.path, headers, fields))
        let response = responses.isEmpty ? ["code": 200, "data": ["result": 0]] : responses.removeFirst()
        return (200, try JSONSerialization.data(withJSONObject: response))
    }
}

@MainActor
struct RemoteControlTests {
    private func client(_ http: ScriptedHTTP) -> AimaCloudClient {
        AimaCloudClient(session: CloudSession(accessToken: "token"), http: http)
    }

    @Test func commandCodesMatchOfficialApp() {
        #expect(RemoteCommand(.find).cmdType == "Find")
        #expect(RemoteCommand(.find).cmdValue == "1")
        #expect(RemoteCommand(.lock) == .guardLock(true))
        #expect(RemoteCommand(.lock).cmdValue == "1")
        #expect(RemoteCommand(.unlock).cmdType == "GuardLock")
        #expect(RemoteCommand(.unlock).cmdValue == "0")
        #expect(RemoteCommand(.powerOn).cmdType == "Power")
        #expect(RemoteCommand(.powerOn).cmdValue == "1")
        #expect(RemoteCommand(.powerOff).cmdValue == "0")
        #expect(RemoteCommand(.openSeat).cmdType == "SaddleLock")
        #expect(RemoteCommand(.openSeat).cmdValue == "1")
    }

    @Test func sendsThenPollsUntilSuccess() async throws {
        let http = ScriptedHTTP([
            ["code": 200, "data": ["serialNo": "SN42", "sendTime": 1797261336000]],
            ["code": 200, "data": ["result": 0]],
            ["code": 200, "data": ["result": "1"]],
        ])
        try await client(http).remoteControl(vinCode: " LAIMA123 ", command: .guardLock(false), pollInterval: .zero)
        #expect(http.calls.map(\.path) == ["/veh/vehicleControl/doSend", "/veh/vehicleControl/getResult",
                                           "/veh/vehicleControl/getResult"])
        let send = http.calls[0]
        #expect(send.body["cmdType"] as? String == "GuardLock")
        #expect(send.body["cmdValue"] as? String == "0")
        #expect(send.body["vinCode"] as? String == "LAIMA123")
        #expect(send.body["url"] as? String == "/vehicleControl/doSend")
        #expect(send.body["sign"] is String)
        #expect(send.headers["vinCode"] == "LAIMA123")
        let poll = http.calls[1]
        #expect(poll.body["serialNo"] as? String == "SN42")
        #expect(poll.body["sendTime"] as? Int == 1797261336000)
        #expect(poll.body["cmdType"] as? String == "GuardLock")
        #expect(poll.body["url"] as? String == "/vehicleControl/getResult")
    }

    @Test func vehicleRejectionIsReported() async {
        let http = ScriptedHTTP([
            ["code": 200, "data": ["serialNo": 9, "sendTime": "2026-12-14 10:00:00"]],
            ["code": 200, "data": ["result": 2, "errno": 3, "message": "车辆骑行中，无法通过app开启座桶锁"]],
        ])
        await #expect(throws: AimaError.cloud("车辆骑行中，无法通过app开启座桶锁")) {
            try await client(http).remoteControl(vinCode: "V", command: .openSeat, pollInterval: .zero)
        }
        #expect(http.calls.count == 2)
    }

    @Test func givesUpAfterFiveQueries() async {
        let http = ScriptedHTTP([["code": 200, "data": ["serialNo": "S", "sendTime": "T"]]])
        await #expect(throws: AimaError.cloud("车辆通讯异常，请稍后再试")) {
            try await client(http).remoteControl(vinCode: "V", command: .find, pollInterval: .zero)
        }
        #expect(http.calls.count == 6)
    }

    @Test func sendFailureStopsImmediately() async {
        let http = ScriptedHTTP([["code": 500, "message": "车辆离线"]])
        await #expect(throws: AimaError.cloud("车辆离线")) {
            try await client(http).remoteControl(vinCode: "V", command: .power(true), pollInterval: .zero)
        }
        #expect(http.calls.count == 1)
    }

    @Test func requiresVinAndLogin() async {
        let http = ScriptedHTTP([])
        await #expect(throws: AimaError.self) {
            try await client(http).remoteControl(vinCode: "  ", command: .find, pollInterval: .zero)
        }
        await #expect(throws: AimaError.cloud("请先登录", requiresLogin: true)) {
            try await AimaCloudClient(session: nil, http: http).remoteControl(vinCode: "V", command: .find)
        }
        #expect(http.calls.isEmpty)
    }
}
