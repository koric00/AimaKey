import AimaKit
import MapKit
import SwiftUI

/// 车辆 4G 定位：显示车辆模块最近一次上报的位置。数据来自爱玛云端，与蓝牙是否连接无关。
struct VehicleLocationPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let key = model.selectedKey ?? Self.demoKey {
            if model.session != nil, Self.demoKey == nil, model.knownVinCode(for: key) == nil, !model.isSyncing {
                VinEntryView(key: key).navigationTitle("车辆位置")
            } else {
                LocationContent(key: key).id(key)
            }
        } else {
            ContentUnavailableView {
                Label("尚未添加车辆", systemImage: "key.horizontal")
            } description: {
                Text("登录爱玛账号并同步车辆后即可查看位置。")
            } actions: {
                NavigationLink("登录或导入钥匙", value: Route.account)
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
                    .foregroundStyle(.black)
            }
        }
    }
}

#if DEBUG
/// 仅调试：用 `-demoLocation` 启动参数在模拟器里查看地图页布局，不访问云端。
private let demoLocationEnabled = ProcessInfo.processInfo.arguments.contains("-demoLocation")
extension VehicleLocationPage {
    static var demoKey: VehicleKey? {
        demoLocationEnabled ? VehicleKey(protocol: .standard, bluetoothMac: "A1:B2:C3:D4:E5:F6", name: "AIMA-D4E5F6") : nil
    }
}
#else
private let demoLocationEnabled = false
extension VehicleLocationPage {
    static var demoKey: VehicleKey? { nil }
}
#endif

private struct LocationContent: View {
    @Environment(AppModel.self) private var model
    let key: VehicleKey

    @State private var location: VehicleLocation?
    @State private var loading = false
    @State private var errorText: String?
    @State private var address: String?
    @State private var camera: MapCameraPosition = .automatic
    @State private var remoteAction: VehicleAction?
    @State private var remoteResult: (text: String, isError: Bool)?
    @State private var confirming: VehicleAction?

    private var point: VehicleGPSPoint? { location?.vehicle }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Map(position: $camera) {
                if let point {
                    Annotation(key.name, coordinate: point.coordinate, anchor: .bottom) {
                        VehiclePin(stale: point.isInvalid)
                    }
                }
                ForEach(Array((location?.batteries ?? []).enumerated()), id: \.offset) { index, battery in
                    Annotation("电池\(index + 1)", coordinate: battery.coordinate) {
                        Image(systemName: "battery.75percent")
                            .font(.caption.weight(.bold))
                            .padding(6)
                            .background(.orange, in: Circle())
                            .foregroundStyle(.black)
                    }
                }
            }
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
            .mapControls { MapCompass(); MapScaleView() }
            .ignoresSafeArea(edges: .bottom)

            // 卡片限制宽度，宽屏时靠左下角，尽量多露出地图。
            infoCard
                .frame(maxWidth: 460)
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
        }
        .navigationTitle("车辆位置")
        .task { await load() }
    }

    // MARK: 信息卡片

    private var infoCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(key.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                    statusLine
                    if let address {
                        Label(address, systemImage: "mappin.and.ellipse")
                            .font(.caption)
                            .foregroundStyle(Theme.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                HStack(spacing: 6) {
                    if let point {
                        Button {
                            camera = .region(MKCoordinateRegion(center: point.coordinate,
                                                                latitudinalMeters: 600, longitudinalMeters: 600))
                        } label: {
                            Image(systemName: "scope").font(.callout.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                        .accessibilityLabel("回到车辆")
                    }
                    Button {
                        Task { await load() }
                    } label: {
                        if loading {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: "arrow.clockwise").font(.callout.weight(.semibold))
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(loading)
                    .accessibilityLabel("刷新位置")
                    if let point {
                        Button {
                            navigate(to: point)
                        } label: {
                            Image(systemName: "arrow.triangle.turn.up.right.diamond.fill").font(.callout.weight(.semibold))
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.accent)
                        .foregroundStyle(.black)
                        .accessibilityLabel("导航")
                    }
                }
                .buttonBorderShape(.circle)
                .controlSize(.regular)
            }

            remoteControls
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    // MARK: 4G 远程控车

    private static let remoteActions: [VehicleAction] = [.find, .lock, .unlock, .openSeat, .powerOn, .powerOff]

    private var remoteControls: some View {
        VStack(alignment: .leading, spacing: 6) {
            Divider()
            HStack {
                Text("4G 远程控车").font(.caption.weight(.semibold)).foregroundStyle(Theme.secondary)
                Spacer()
                if let remoteAction {
                    ProgressView().controlSize(.mini)
                    Text("正在\(remoteAction.title)…").font(.caption).foregroundStyle(Theme.secondary)
                } else if let remoteResult {
                    Text(remoteResult.text)
                        .font(.caption)
                        .foregroundStyle(remoteResult.isError ? .orange : Theme.signal)
                        .lineLimit(2)
                        .multilineTextAlignment(.trailing)
                }
            }
            HStack(spacing: 6) {
                ForEach(Self.remoteActions, id: \.self) { action in
                    Button {
                        if Self.needsConfirmation(action) { confirming = action } else { send(action) }
                    } label: {
                        VStack(spacing: 2) {
                            Self.icon(action).font(.callout.weight(.semibold)).frame(height: 18)
                            Text(action.title).font(.caption2).lineLimit(1).minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 1)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(remoteAction != nil)
                }
            }
        }
        .confirmationDialog(confirming.map { "通过 4G 远程\($0.title)？" } ?? "", isPresented: Binding(
            get: { confirming != nil }, set: { if !$0 { confirming = nil } }
        ), titleVisibility: .visible, presenting: confirming) { action in
            Button("远程\(action.title)") { send(action) }
            Button("取消", role: .cancel) {}
        } message: { _ in
            Text("车辆可能不在你身边，确认周围安全后再操作。")
        }
    }

    private static func needsConfirmation(_ action: VehicleAction) -> Bool {
        [.unlock, .openSeat, .powerOn].contains(action)
    }

    private static func icon(_ action: VehicleAction) -> Image {
        switch action {
        case .find: Image(systemName: "speaker.wave.3.fill")
        case .lock: Image(systemName: "lock.fill")
        case .unlock: Image(systemName: "lock.open.fill")
        case .openSeat: Image.openSeatIcon
        case .powerOn: Image(systemName: "bolt.fill")
        case .powerOff: Image(systemName: "bolt.slash.fill")
        }
    }

    private func send(_ action: VehicleAction) {
        guard remoteAction == nil else { return }
        remoteAction = action
        remoteResult = nil
        Task {
            defer { remoteAction = nil }
            if demoLocationEnabled {
                try? await Task.sleep(for: .seconds(1))
                remoteResult = ("\(action.title)成功（演示）", false)
                return
            }
            let controller = model.controller(for: key)
            guard !controller.busy else {
                remoteResult = ("车辆正在执行其他操作，请稍后再试", true)
                return
            }
            let ok = await controller.performRemote(action)
            let text = controller.activity.first?.text ?? (ok ? "\(action.title)成功" : "\(action.title)失败")
            remoteResult = (text, !ok)
        }
    }

    @ViewBuilder private var statusLine: some View {
        if let errorText {
            Label(errorText, systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.orange)
        } else if loading && location == nil {
            Text("正在获取 4G 定位…").font(.caption).foregroundStyle(Theme.secondary)
        } else if let point {
            HStack(spacing: 6) {
                Image(systemName: point.isInvalid ? "location.slash.fill" : "location.fill")
                    .foregroundStyle(point.isInvalid ? .orange : Theme.signal)
                Text(timeText(point))
            }
            .font(.caption)
            .foregroundStyle(Theme.secondary)
        } else if location != nil {
            Text("云端暂无这辆车的定位。车辆可能没有 4G 模块，或服务未开通。")
                .font(.caption)
                .foregroundStyle(Theme.secondary)
        }
    }

    private func timeText(_ point: VehicleGPSPoint) -> String {
        let prefix = point.isInvalid ? "定位信号弱，显示的是最后位置" : "4G 定位"
        guard let time = point.time else { return prefix }
        let relative = time.formatted(.relative(presentation: .named))
        let today = Calendar.current.isDateInToday(time)
        return "\(prefix) · \(relative)（\(time.formatted(date: today ? .omitted : .abbreviated, time: .shortened))）"
    }

    // MARK: 数据

    private func load() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        do {
            let result = demoLocationEnabled
                ? VehicleLocation.parse(["vehicleGps": ["lat": 39.9087, "lng": 116.3975,
                                                        "timestamp": Date().timeIntervalSince1970 - 180]])
                : try await model.vehicleLocation(for: key)
            location = result
            errorText = nil
            if let point = result.vehicle {
                camera = .region(MKCoordinateRegion(center: point.coordinate, latitudinalMeters: 600, longitudinalMeters: 600))
                address = await Self.address(for: point)
            } else {
                address = nil
            }
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func navigate(to point: VehicleGPSPoint) {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: point.coordinate))
        item.name = key.name
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
    }

    /// 反查地址。地理编码使用 WGS-84，所以先把 GCJ-02 换回去。
    private static func address(for point: VehicleGPSPoint) async -> String? {
        let wgs = ChinaCoordinate.gcjToWGS(point.coordinate)
        let location = CLLocation(latitude: wgs.latitude, longitude: wgs.longitude)
        let placemark = try? await CLGeocoder().reverseGeocodeLocation(location, preferredLocale: Locale(identifier: "zh_CN")).first
        guard let placemark else { return nil }
        // name 通常已经是"街道+门牌"或地点名，有它就不再拼街道，避免重复。
        let street = placemark.name ?? [placemark.thoroughfare, placemark.subThoroughfare].compactMap { $0 }.joined()
        let text = [placemark.subLocality, street.isEmpty ? nil : street].compactMap { $0 }.joined(separator: " ")
        return text.isEmpty ? placemark.locality : text
    }
}

/// 地图上的车辆标记。
private struct VehiclePin: View {
    let stale: Bool

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: "scooter")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.black)
                .frame(width: 40, height: 40)
                .background(stale ? Color.orange : Theme.accent, in: Circle())
                .overlay(Circle().stroke(.white, lineWidth: 2.5))
            Image(systemName: "triangle.fill")
                .font(.system(size: 10))
                .rotationEffect(.degrees(180))
                .foregroundStyle(.white)
                .offset(y: -3)
        }
        .shadow(radius: 4, y: 2)
        .accessibilityLabel(stale ? "车辆最后位置" : "车辆位置")
    }
}

extension VehicleGPSPoint {
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}

/// GCJ-02（国内地图坐标）与 WGS-84 的换算。中国大陆以外原样返回。
enum ChinaCoordinate {
    private static let a = 6378245.0
    private static let ee = 0.00669342162296594323

    static func gcjToWGS(_ c: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        guard isInChina(c) else { return c }
        let d = delta(c)
        return CLLocationCoordinate2D(latitude: c.latitude - d.lat, longitude: c.longitude - d.lng)
    }

    private static func isInChina(_ c: CLLocationCoordinate2D) -> Bool {
        (72.004...137.8347).contains(c.longitude) && (0.8293...55.8271).contains(c.latitude)
    }

    private static func delta(_ c: CLLocationCoordinate2D) -> (lat: Double, lng: Double) {
        let x = c.longitude - 105, y = c.latitude - 35
        var lat = -100 + 2 * x + 3 * y + 0.2 * y * y + 0.1 * x * y + 0.2 * sqrt(abs(x))
        lat += (20 * sin(6 * x * .pi) + 20 * sin(2 * x * .pi)) * 2 / 3
        lat += (20 * sin(y * .pi) + 40 * sin(y / 3 * .pi)) * 2 / 3
        lat += (160 * sin(y / 12 * .pi) + 320 * sin(y * .pi / 30)) * 2 / 3
        var lng = 300 + x + 2 * y + 0.1 * x * x + 0.1 * x * y + 0.1 * sqrt(abs(x))
        lng += (20 * sin(6 * x * .pi) + 20 * sin(2 * x * .pi)) * 2 / 3
        lng += (20 * sin(x * .pi) + 40 * sin(x / 3 * .pi)) * 2 / 3
        lng += (150 * sin(x / 12 * .pi) + 300 * sin(x / 30 * .pi)) * 2 / 3
        let radLat = c.latitude / 180 * .pi
        var magic = sin(radLat)
        magic = 1 - ee * magic * magic
        let sqrtMagic = sqrt(magic)
        let dLat = (lat * 180) / ((a * (1 - ee)) / (magic * sqrtMagic) * .pi)
        let dLng = (lng * 180) / (a / sqrtMagic * cos(radLat) * .pi)
        return (dLat, dLng)
    }
}
