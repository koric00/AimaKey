import Foundation

/// 备用的充电判断：只在车辆不上报 `batteryWorkMode`（见 `VehicleRealtimeStatus.isCharging`）时使用。
///
/// 看车没有上电、电量却在持续上涨，所以要等十几分钟才有结果。
public struct ChargeTracker: Codable, Sendable, Equatable {
    /// 上涨多少（百分点）才认定为充电，避免把电量估算的抖动当成充电。
    static let threshold = 2
    /// 两次上报间隔超过这个时间，中间发生过什么无从得知，重新开始观察。
    static let maxGap: TimeInterval = 45 * 60
    /// 观察窗口：很多小时里缓慢漂移的一两个百分点不算充电。
    static let window: TimeInterval = 40 * 60
    /// 刚下电时电压会回升，电量跟着虚涨，先等它稳定。
    static let settle: TimeInterval = 5 * 60
    /// 多久没有继续上涨就认为充电已停止。
    static let timeout: TimeInterval = 25 * 60

    public private(set) var soc: Int?
    private var reportedAt: Date?
    private var baseSoc = 0
    private var baseAt = Date.distantPast
    private var lastPoweredAt: Date?
    private var lastRise: Date?

    public init() {}

    public mutating func add(soc new: Int?, powered: Bool?, reportedAt date: Date?) {
        guard let new, let date else { return }
        // 车辆没有新的上报时，云端会一直返回同一条。
        if let reportedAt, date <= reportedAt { return }
        let previous = soc, gap = reportedAt.map { date.timeIntervalSince($0) }
        soc = new
        reportedAt = date
        if powered == true { lastPoweredAt = date }
        let settling = lastPoweredAt.map { date.timeIntervalSince($0) < Self.settle } ?? false
        guard powered != true, !settling, let previous, let gap, gap <= Self.maxGap,
              new >= previous - (lastRise == nil ? 0 : 1) else {
            restart(new, date)
            return
        }
        if lastRise != nil {
            if new > previous { lastRise = date }
            else if date.timeIntervalSince(lastRise!) >= Self.timeout { restart(new, date) }
        } else if new - baseSoc >= Self.threshold {
            lastRise = date
        } else if date.timeIntervalSince(baseAt) > Self.window {
            restart(new, date)
        }
    }

    public func isCharging(at now: Date = Date()) -> Bool {
        lastRise.map { now.timeIntervalSince($0) < Self.timeout } ?? false
    }

    private mutating func restart(_ soc: Int, _ date: Date) {
        baseSoc = soc
        baseAt = date
        lastRise = nil
    }
}
