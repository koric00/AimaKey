import AimaKit
import MapKit
import SwiftUI
import WidgetKit

// 桌面 / 锁屏“车辆状态”小组件：电量、续航、锁车状态和 4G 位置。
// 数据由小组件扩展直接向爱玛云端查询，登录信息从共享的 Keychain 读取。

struct VehicleStatusEntry: TimelineEntry {
    let date: Date
    var name = "爱玛A7pro"
    var soc: Int?
    var leftMileage: Double?
    var locked: Bool?
    var powered: Bool?
    var reportedAt: Date?
    var locationTime: Date?
    var map: UIImage?
    var message: String?

    static let placeholder = VehicleStatusEntry(date: .now, name: "我的电动车", soc: 76, leftMileage: 48, locked: true,
                                                powered: false, reportedAt: .now)
}

struct VehicleStatusProvider: TimelineProvider {
    func placeholder(in context: Context) -> VehicleStatusEntry { .placeholder }

    func getSnapshot(in context: Context, completion: @escaping (VehicleStatusEntry) -> Void) {
        if context.isPreview { completion(.placeholder); return }
        let (size, family) = (context.displaySize, context.family)
        // WidgetKit 的回调可以在任意线程调用。
        nonisolated(unsafe) let done = completion
        Task { @MainActor in done(await Self.load(size: size, family: family)) }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<VehicleStatusEntry>) -> Void) {
        let (size, family) = (context.displaySize, context.family)
        nonisolated(unsafe) let done = completion
        Task { @MainActor in
            let entry = await Self.load(size: size, family: family)
            // 云端数据本身几分钟才更新一次；半小时刷新一次足够，也省电。
            done(Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(30 * 60))))
        }
    }

    @MainActor
    static func load(size: CGSize, family: WidgetFamily) async -> VehicleStatusEntry {
        var entry = VehicleStatusEntry(date: .now)
        let keys = SecureStore.load([VehicleKey].self, account: StoreAccount.keys) ?? []
        let selected = SecureStore.load(String.self, account: StoreAccount.selected)
        guard let session = SecureStore.load(CloudSession.self, account: StoreAccount.session) else {
            #if DEBUG
            // 仅调试：模拟器里看不到 App 的登录信息时，用演示数据检查布局。
            var demo = VehicleStatusEntry.placeholder
            demo.locationTime = .now.addingTimeInterval(-180)
            if family == .systemMedium {
                let point = VehicleLocation.parse(["vehicleGps": ["lat": 39.9087, "lng": 116.3975]]).vehicle!
                demo.map = await snapshot(point, size: CGSize(width: size.width * 0.52, height: size.height))
            }
            return demo
            #endif
            entry.message = "打开 App 登录爱玛账号"
            return entry
        }
        guard let key = keys.first(where: { $0.bluetoothMac == selected }) ?? keys.first else {
            entry.message = "打开 App 添加车辆"
            return entry
        }
        entry.name = key.name
        guard let vin = key.vinCode else {
            entry.message = "打开 App 同步车辆"
            return entry
        }
        let client = AimaCloudClient(session: session)
        client.onSessionChange = { SecureStore.save($0, account: StoreAccount.session) }
        do {
            let status = try await client.realtimeStatus(vinCode: vin)
            entry.soc = status.soc
            entry.leftMileage = status.leftMileage
            entry.locked = status.guardLocked
            entry.powered = status.powered
            entry.reportedAt = status.reportedAt
        } catch let error as AimaError where error.requiresLogin {
            entry.message = "登录已过期，请打开 App"
            return entry
        } catch {
            entry.message = "暂时无法获取车况"
        }
        if family == .systemMedium || family == .systemLarge,
           let point = try? await client.vehicleLocation(vinCode: vin).vehicle {
            entry.locationTime = point.time
            entry.map = await snapshot(point, size: CGSize(width: size.width * 0.52, height: size.height))
        }
        return entry
    }

    /// 地图截图（中号小组件右半边）。车辆标记直接画在图上。
    static func snapshot(_ point: VehicleGPSPoint, size: CGSize) async -> UIImage? {
        guard size.width > 10, size.height > 10 else { return nil }
        let coordinate = CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude)
        let options = MKMapSnapshotter.Options()
        options.region = MKCoordinateRegion(center: coordinate, latitudinalMeters: 700, longitudinalMeters: 700)
        options.size = size
        options.traitCollection = UITraitCollection(userInterfaceStyle: .dark)
        options.pointOfInterestFilter = .excludingAll
        guard let shot = try? await MKMapSnapshotter(options: options).start() else { return nil }
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in
            shot.image.draw(at: .zero)
            let center = shot.point(for: coordinate)
            let rect = CGRect(x: center.x - 9, y: center.y - 9, width: 18, height: 18)
            UIColor.white.setFill()
            UIBezierPath(ovalIn: rect.insetBy(dx: -2.5, dy: -2.5)).fill()
            (point.isInvalid ? UIColor.systemOrange : UIColor.systemBlue).setFill()
            UIBezierPath(ovalIn: rect).fill()
        }
    }
}

struct VehicleStatusWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "com.example.AimaKey.status", provider: VehicleStatusProvider()) { entry in
            VehicleStatusView(entry: entry)
                .containerBackground(for: .widget) { Color(red: 0.090, green: 0.094, blue: 0.102) }
        }
        .configurationDisplayName("车辆状态")
        .description("电量、续航、锁车状态和 4G 位置（需要登录爱玛账号）。")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular])
        .contentMarginsDisabled()
    }
}

struct VehicleStatusView: View {
    @Environment(\.widgetFamily) private var family
    let entry: VehicleStatusEntry

    var body: some View {
        switch family {
        case .accessoryCircular:
            Gauge(value: Double(entry.soc ?? 0), in: 0...100) {
                Image(systemName: "bolt.fill")
            } currentValueLabel: {
                Text(entry.soc.map { "\($0)" } ?? "--")
            }
            .gaugeStyle(.accessoryCircularCapacity)
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.name).font(.headline).widgetAccentable()
                Text(entry.message ?? socLine)
                Text(stateLine).foregroundStyle(.secondary)
            }
            .lineLimit(1)
        case .systemMedium:
            HStack(spacing: 0) {
                info.padding(14)
                if let map = entry.map {
                    Image(uiImage: map)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipped()
                        .overlay(alignment: .bottomTrailing) {
                            if let time = entry.locationTime {
                                Text("定位 \(time.formatted(date: Calendar.current.isDateInToday(time) ? .omitted : .numeric, time: .shortened))")
                                    .font(.caption2)
                                    .padding(.horizontal, 6).padding(.vertical, 3)
                                    .background(.black.opacity(0.55), in: Capsule())
                                    .padding(6)
                            }
                        }
                }
            }
            .foregroundStyle(.white)
        default:
            info.padding(14).foregroundStyle(.white)
        }
    }

    private var info: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(entry.name).font(.caption.weight(.semibold)).lineLimit(1)
            if let message = entry.message, entry.soc == nil {
                Spacer(minLength: 0)
                Text(message).font(.footnote).foregroundStyle(.secondary)
                Spacer(minLength: 0)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(entry.soc.map { "\($0)" } ?? "--").font(.system(size: 38, weight: .semibold, design: .rounded))
                    Text("%").font(.headline).foregroundStyle(.secondary)
                }
                .foregroundStyle((entry.soc ?? 100) <= 20 ? Color.orange : Color.white)
                Text(entry.leftMileage.map { "续航 \(Int($0.rounded())) km" } ?? "续航未知")
                    .font(.footnote)
                Spacer(minLength: 0)
                Label(stateLine, systemImage: entry.locked == false ? "lock.open.fill" : "lock.fill")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var socLine: String {
        [entry.soc.map { "电量 \($0)%" }, entry.leftMileage.map { "续航 \(Int($0.rounded()))km" }]
            .compactMap { $0 }.joined(separator: " · ")
    }

    private var stateLine: String {
        let lock = entry.locked.map { $0 ? "已锁车" : "未锁车" }
        let power = entry.powered.map { $0 ? "已上电" : nil } ?? nil
        let time = entry.reportedAt.map { $0.formatted(date: .omitted, time: .shortened) }
        return [lock, power, time].compactMap { $0 }.joined(separator: " · ")
    }
}
