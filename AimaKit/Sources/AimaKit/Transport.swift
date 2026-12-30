import Foundation

/// Standard 协议的通道：0 = 7800 认证，1 = 7801 控制，2 = 7802 查询。
public enum StandardChannel: Int, CaseIterable, Sendable {
    case auth = 0, control = 1, query = 2

    /// 完整 UUID 为 `0000780x-0000-1000-8000-00805f9b34fb`。
    public var shortUUID: String { "780\(rawValue)" }
}

/// 车辆通信抽象，便于用模拟车辆测试协议。全部在主线程上运行（CoreBluetooth 回调也在主队列）。
@MainActor
public protocol VehicleTransport: AnyObject {
    func connect() async throws
    func write(_ packet: [UInt8], channel: StandardChannel) async throws
    /// 读取该通道的下一个通知分片。
    func read(channel: StandardChannel, timeout: Duration) async throws -> [UInt8]
    func discardResponses(channel: StandardChannel)
    func disconnect()
}

/// 单通道的通知分片队列，带超时等待。
@MainActor
public final class FragmentQueue {
    private var items: [[UInt8]] = []
    private var waiter: (token: Int, continuation: CheckedContinuation<[UInt8], Error>)?
    private var token = 0

    public init() {}

    public func push(_ fragment: [UInt8]) {
        if let waiter {
            self.waiter = nil
            waiter.continuation.resume(returning: fragment)
            return
        }
        if items.count >= 64 { items.removeAll() }
        items.append(fragment)
    }

    public func fail(_ error: Error) {
        guard let waiter else { return }
        self.waiter = nil
        waiter.continuation.resume(throwing: error)
    }

    public func clear() { items.removeAll() }

    public func next(timeout: Duration) async throws -> [UInt8] {
        if !items.isEmpty { return items.removeFirst() }
        fail(AimaError.cancelled)
        token += 1
        let current = token
        return try await withCheckedThrowingContinuation { continuation in
            waiter = (current, continuation)
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: timeout)
                guard let self, let waiter = self.waiter, waiter.token == current else { return }
                self.waiter = nil
                waiter.continuation.resume(throwing: AimaError.timeout)
            }
        }
    }
}

/// 一次性的异步等待点（连接、服务发现、写入确认等），带超时。
@MainActor
public final class PendingOperation {
    private var continuation: CheckedContinuation<Void, Error>?
    private var token = 0

    public init() {}

    public var isWaiting: Bool { continuation != nil }

    public func wait(timeout: Duration, start: () throws -> Void) async throws {
        fail(AimaError.cancelled)
        token += 1
        let current = token
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            self.continuation = continuation
            do {
                try start()
            } catch {
                self.continuation = nil
                continuation.resume(throwing: error)
                return
            }
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: timeout)
                guard let self, self.token == current, let pending = self.continuation else { return }
                self.continuation = nil
                pending.resume(throwing: AimaError.timeout)
            }
        }
    }

    public func succeed() {
        guard let continuation else { return }
        self.continuation = nil
        continuation.resume()
    }

    public func fail(_ error: Error) {
        guard let continuation else { return }
        self.continuation = nil
        continuation.resume(throwing: error)
    }
}
