import Foundation
import Testing
@testable import AimaKit

/// 按路径返回预设响应（同一路径按顺序取），并记录请求。
private final class RoutedHTTP: CloudHTTP, @unchecked Sendable {
    private var routes: [String: [[String: Any]]]
    private(set) var calls: [(path: String, auth: String?, body: [String: Any])] = []

    init(_ routes: [String: [[String: Any]]]) { self.routes = routes }

    func post(url: URL, headers: [String: String], body: Data) async throws -> (status: Int, body: Data) {
        let fields = (try? JSONSerialization.jsonObject(with: body) as? [String: Any]) ?? [:]
        calls.append((url.path, headers["Authorization"], fields))
        // 让出执行权，模拟网络延迟，便于测试并发请求。
        await Task.yield()
        let response = routes[url.path]?.isEmpty == false ? routes[url.path]!.removeFirst() : ["code": 200, "data": NSNull()]
        return (200, try JSONSerialization.data(withJSONObject: response))
    }
}

@MainActor
struct TokenRefreshTests {
    private let expired: [String: Any] = ["code": 3, "message": "token失效", "result": false]
    private let refreshed: [String: Any] = ["code": 200, "data": ["accessToken": "new", "refreshToken": "r2"]]

    private func client(_ http: RoutedHTTP, saved: Box<CloudSession?>? = nil) -> AimaCloudClient {
        let client = AimaCloudClient(session: CloudSession(accessToken: "old", refreshToken: "r1"), http: http)
        client.onSessionChange = { saved?.value = $0 }
        return client
    }

    @Test func code3RefreshesThenRetries() async throws {
        let http = RoutedHTTP([
            "/veh/userVehicleRelation/myVehicleList": [expired, ["code": 200, "data": []]],
            "/user/appUser/refreshToken": [refreshed],
        ])
        let saved = Box<CloudSession?>(nil)
        let cloud = client(http, saved: saved)
        _ = try await cloud.vehicles()
        #expect(http.calls.map(\.path) == ["/veh/userVehicleRelation/myVehicleList", "/user/appUser/refreshToken",
                                           "/veh/userVehicleRelation/myVehicleList"])
        #expect(http.calls[1].body["refreshToken"] as? String == "r1")
        #expect(http.calls[1].auth == "Bearer old")
        #expect(http.calls[2].auth == "Bearer new")
        #expect(saved.value?.accessToken == "new")
        #expect(saved.value?.refreshToken == "r2")
    }

    @Test func expiredRefreshTokenRequiresLogin() async {
        let http = RoutedHTTP([
            "/veh/userVehicleRelation/myVehicleList": [expired],
            "/user/appUser/refreshToken": [expired],
        ])
        let cloud = client(http)
        await #expect(throws: AimaError.cloud("登录已过期，请重新登录", requiresLogin: true)) {
            _ = try await cloud.vehicles()
        }
    }

    @Test func stillExpiredAfterRefreshRequiresLogin() async {
        let http = RoutedHTTP([
            "/veh/userVehicleRelation/myVehicleList": [expired, expired],
            "/user/appUser/refreshToken": [refreshed],
        ])
        let cloud = client(http)
        await #expect(throws: AimaError.cloud("登录已过期，请重新登录", requiresLogin: true)) {
            _ = try await cloud.vehicles()
        }
        #expect(http.calls.count == 3)
    }

    @Test func concurrentRequestsShareOneRefresh() async throws {
        let http = RoutedHTTP([
            "/veh/userVehicleRelation/myVehicleList": [expired, expired, ["code": 200, "data": []], ["code": 200, "data": []]],
            "/user/appUser/refreshToken": [refreshed],
        ])
        let cloud = client(http)
        async let first = cloud.vehicles()
        async let second = cloud.vehicles()
        _ = try await (first, second)
        #expect(http.calls.filter { $0.path == "/user/appUser/refreshToken" }.count == 1)
    }

    @Test func proactiveRefreshUpdatesSession() async throws {
        let http = RoutedHTTP(["/user/appUser/refreshToken": [refreshed]])
        let cloud = client(http)
        try await cloud.refreshSession()
        #expect(cloud.session?.accessToken == "new")
    }

    @Test func otherErrorsKeepServerMessage() async {
        let http = RoutedHTTP(["/veh/userVehicleRelation/myVehicleList": [["code": 500, "message": "服务繁忙", "result": false]]])
        let cloud = client(http)
        await #expect(throws: AimaError.cloud("服务繁忙", requiresLogin: false)) {
            _ = try await cloud.vehicles()
        }
    }
}

@MainActor
final class Box<T> {
    var value: T
    init(_ value: T) { self.value = value }
}
