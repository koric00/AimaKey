import Foundation
import Testing
@testable import AimaKit

struct ChargeTrackerTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private func at(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }

    /// 依次输入 (分钟, 电量, 是否上电)。
    private func tracker(_ reports: [(Double, Int, Bool?)]) -> ChargeTracker {
        var t = ChargeTracker()
        for r in reports { t.add(soc: r.1, powered: r.2, reportedAt: at(r.0)) }
        return t
    }

    @Test func risingWhileOffIsCharging() {
        #expect(!tracker([(0, 50, false), (5, 51, false)]).isCharging(at: at(5)))
        #expect(tracker([(0, 50, false), (5, 51, false), (10, 52, false)]).isCharging(at: at(10)))
        #expect(tracker([(0, 50, nil), (10, 52, nil)]).isCharging(at: at(11)))
    }

    @Test func steadyOrFallingIsNotCharging() {
        #expect(!tracker([(0, 50, false), (10, 50, false), (20, 50, false)]).isCharging(at: at(20)))
        #expect(!tracker([(0, 52, false), (10, 50, false), (20, 51, false)]).isCharging(at: at(20)))
    }

    @Test func poweredVehicleIsNotCharging() {
        // 骑行时能量回收、下电后电压回升都不算。
        #expect(!tracker([(0, 50, true), (3, 53, true)]).isCharging(at: at(3)))
        #expect(!tracker([(0, 50, true), (2, 53, false), (6, 54, false)]).isCharging(at: at(6)))
        #expect(tracker([(0, 50, true), (6, 53, false), (16, 55, false)]).isCharging(at: at(16)))
    }

    @Test func poweringOnStopsCharging() {
        #expect(!tracker([(0, 50, false), (10, 53, false), (12, 53, true)]).isCharging(at: at(12)))
    }

    @Test func stopsWhenNoLongerRising() {
        let t = tracker([(0, 50, false), (10, 53, false)])
        #expect(t.isCharging(at: at(34)))
        #expect(!t.isCharging(at: at(36)))
        #expect(!tracker([(0, 50, false), (10, 53, false), (40, 53, false)]).isCharging(at: at(40)))
    }

    @Test func smallJitterKeepsCharging() {
        #expect(tracker([(0, 50, false), (10, 53, false), (12, 52, false), (15, 53, false)]).isCharging(at: at(15)))
    }

    @Test func longGapOrSlowDriftIsNotCharging() {
        #expect(!tracker([(0, 50, false), (300, 90, false)]).isCharging(at: at(300)))
        #expect(!tracker([(0, 50, false), (41, 51, false), (82, 52, false)]).isCharging(at: at(82)))
    }

    @Test func repeatedReportIsIgnored() {
        #expect(!tracker([(0, 50, false), (0, 60, false)]).isCharging(at: at(0)))
    }

    @Test func survivesEncoding() throws {
        let t = tracker([(0, 50, false), (10, 53, false)])
        let copy = try JSONDecoder().decode(ChargeTracker.self, from: JSONEncoder().encode(t))
        #expect(copy.isCharging(at: at(12)))
        #expect(copy.soc == 53)
    }
}
