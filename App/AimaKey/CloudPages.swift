import AimaKit
import MapKit
import SwiftUI

// 依赖爱玛云端（车上 4G 模块）的页面：车况、骑行轨迹、防盗与名称、钥匙分享。

/// 需要登录并选中车辆的云端页面统一入口。
private struct CloudVehicleContainer<Content: View>: View {
    @Environment(AppModel.self) private var model
    @ViewBuilder let content: (VehicleKey) -> Content

    var body: some View {
        if model.session == nil {
            ContentUnavailableView {
                Label("需要登录爱玛账号", systemImage: "person.crop.circle.badge.exclamationmark")
            } description: {
                Text("这些数据来自爱玛云端和车上的 4G 模块。")
            } actions: {
                NavigationLink("去登录", value: Route.account)
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
                    .foregroundStyle(.black)
            }
        } else if let key = model.selectedKey {
            if model.knownVinCode(for: key) == nil && !model.isSyncing {
                VinEntryView(key: key)
            } else {
                content(key).id(key)
            }
        } else {
            ContentUnavailableView("尚未添加车辆", systemImage: "key.horizontal",
                                   description: Text("同步车辆列表后即可查看。"))
        }
    }
}

/// 云端车辆列表没有车架号时，让用户手动填写（爱玛出行 App 的车辆信息里可以看到）。
struct VinEntryView: View {
    @Environment(AppModel.self) private var model
    let key: VehicleKey
    @State private var text = ""
    @State private var errorText: String?

    var body: some View {
        ContentUnavailableView {
            Label("需要车架号", systemImage: "number.square")
        } description: {
            Text("云端没有返回这辆车的车架号。可以在爱玛出行 App 的车辆信息里找到，或看车架上的钢印。")
        } actions: {
            VStack(spacing: 12) {
                TextField("车架号", text: $text)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .keyboardType(.asciiCapable)
                    .multilineTextAlignment(.center)
                    .font(.body.monospacedDigit())
                    .padding(12)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
                    .frame(width: 260)
                    .onSubmit(save)
                if let errorText {
                    Text(errorText).font(.footnote).foregroundStyle(.orange)
                }
                Button("保存", action: save)
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
                    .foregroundStyle(.black)
                    .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private func save() {
        do { try model.setVinCode(text, for: key) } catch { errorText = error.localizedDescription }
    }
}

/// 加载失败时显示在列表顶部的提示。
private struct ErrorRow: View {
    let text: String
    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .font(.footnote)
            .foregroundStyle(.orange)
    }
}

private func km(_ value: Double?) -> String? {
    value.map { $0.formatted(.number.precision(.fractionLength(0...1))) + " km" }
}

private func duration(_ seconds: Int?) -> String? {
    guard let seconds, seconds > 0 else { return nil }
    let minutes = Int((Double(seconds) / 60).rounded())
    return minutes >= 60 ? "\(minutes / 60) 小时 \(minutes % 60) 分" : "\(max(minutes, 1)) 分钟"
}

private func timeText(_ date: Date?) -> String? {
    guard let date else { return nil }
    let today = Calendar.current.isDateInToday(date)
    return date.formatted(date: today ? .omitted : .abbreviated, time: .shortened)
}

// MARK: - 车况

struct VehicleStatusPage: View {
    var body: some View {
        CloudVehicleContainer { StatusContent(key: $0) }.navigationTitle("车况")
    }
}

private struct StatusContent: View {
    @Environment(AppModel.self) private var model
    let key: VehicleKey

    @State private var status: VehicleRealtimeStatus?
    @State private var detail: VehicleCloudDetail?
    @State private var summary: VehicleTripSummary?
    @State private var battery: VehicleBatteryReport?
    @State private var errorText: String?
    @State private var loading = false

    var body: some View {
        List {
            if let errorText { ErrorRow(text: errorText) }
            Section { header }
            if let status {
                Section("车辆状态") {
                    row("锁车", status.guardLocked.map { $0 ? "已设防" : "已撤防" })
                    row("电源", status.powered.map { $0 ? "已上电" : "未上电" })
                    row("4G 信号", status.gprsSignal.map { "\($0)" })
                    row("GPS 卫星", status.gpsSignal.map { "\($0) 颗" })
                    row("4G 模块电量", status.boxSoc.map { "\($0)%" })
                    row("上报时间", timeText(status.reportedAt))
                }
            }
            Section("里程") {
                row("今日", km(status?.dayMileage))
                row("总里程", km(status?.totalMileage ?? summary?.totalMileage))
                row("累计骑行", km(summary?.tripMileage))
                row("骑行时长", summary?.totalRunMinutes.map { duration($0 * 60) ?? "0 分钟" } ?? nil)
                row("平均速度", summary?.averageSpeed.map { "\(Int($0.rounded())) km/h" })
                row("最高速度", summary?.maxSpeed.map { "\(Int($0.rounded())) km/h" })
                row("骑行天数", summary?.tripDays.map { "\($0) 天" })
            }
            Section("电池") {
                row("电量", battery?.power.map { "\($0)%" } ?? status?.soc.map { "\($0)%" })
                row("电压", battery?.voltage.map { String(format: "%.1f V", $0) })
                row("温度", (battery?.temperature ?? status?.batteryTemperature).map { "\(Int($0.rounded())) °C" })
                row("健康度", status?.soh.map { "\($0)%" })
                row("控制器电压", status?.controllerVoltage.map { String(format: "%.1f V", $0) })
                row("电池上报", timeText(battery?.updatedAt))
                row("充电状态", status?.batteryWorkMode.map { $0 == 1 ? "充电中" : "未充电（\($0)）" } ?? (status == nil ? nil : "车辆未上报"))
                row("电池状态（原始值）", status?.batteryState)
                Button("查看充电特效", systemImage: "bolt.fill") { model.previewCharge() }
            }
            if let detail {
                Section("车辆与服务") {
                    row("4G 服务剩余", detail.remaining4GServiceDays.map { "\($0) 天" })
                    row("服务到期", detail.serviceEndTime.map { $0.formatted(date: .abbreviated, time: .omitted) })
                    row("车型", detail.vehicleType)
                    row("购车日期", detail.saleDate)
                    row("经销商", detail.dealerName)
                }
            }
        }
        .overlay { if loading && status == nil && errorText == nil { ProgressView() } }
        .refreshable { await load() }
        .task { await load() }
    }

    private var header: some View {
        HStack(spacing: 18) {
            Gauge(value: Double(status?.soc ?? 0), in: 0...100) {
                Text("电量")
            } currentValueLabel: {
                Text(status?.soc.map { "\($0)" } ?? "--")
            }
            .gaugeStyle(.accessoryCircularCapacity)
            .tint((status?.soc ?? 100) <= 20 ? .orange : Theme.signal)
            .scaleEffect(1.25)
            .frame(width: 70, height: 70)
            VStack(alignment: .leading, spacing: 4) {
                Text(key.name).font(.headline)
                Text(km(status?.leftMileage).map { "预计续航 \($0)" } ?? "续航未知")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
                if let status, status.isEmpty {
                    Text("云端暂无车况。车辆可能没有 4G 模块，或服务未开通。")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondary)
                }
            }
        }
        .padding(.vertical, 6)
    }

    @ViewBuilder private func row(_ title: String, _ value: String?) -> some View {
        if let value { LabeledContent(title, value: value) }
    }

    private func load() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        let cdKey = model.cloudVehicle(for: key)?.cdKey
        var firstError: Error?
        do { status = try await model.realtimeStatus(for: key) }
        catch { firstError = error }
        // 其余数据是补充信息，失败不影响主体显示。
        detail = try? await model.withCloud(key, purpose: "查询车辆详情") { try await $0.vehicleDetail(vinCode: $1, cdKey: cdKey) }
        summary = try? await model.withCloud(key, purpose: "查询里程") { try await $0.tripSummary(vinCode: $1) }
        battery = try? await model.withCloud(key, purpose: "查询电池") { try await $0.batteryReport(vinCode: $1) }
        errorText = firstError?.localizedDescription
    }
}

// MARK: - 骑行轨迹

struct TripsPage: View {
    var body: some View {
        CloudVehicleContainer { TripsContent(key: $0) }.navigationTitle("骑行轨迹")
    }
}

private struct TripsContent: View {
    @Environment(AppModel.self) private var model
    let key: VehicleKey

    @State private var byDate = false
    @State private var day = Date()
    @State private var trips: [VehicleTrip] = []
    @State private var loaded = false
    @State private var errorText: String?
    @State private var selected: VehicleTrip?

    var body: some View {
        List {
            Section {
                Picker("范围", selection: $byDate) {
                    Text("最近").tag(false)
                    Text("按日期").tag(true)
                }
                .pickerStyle(.segmented)
                if byDate {
                    DatePicker("日期", selection: $day, in: ...Date(), displayedComponents: .date)
                }
            }
            if let errorText { ErrorRow(text: errorText) }
            if loaded && trips.isEmpty && errorText == nil {
                Text(byDate ? "这一天没有骑行记录" : "暂无骑行记录。确认“防盗与名称”里的骑行记录已开启。")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondary)
            }
            ForEach(groups, id: \.title) { group in
                Section(group.title) {
                    ForEach(group.trips) { trip in
                        Button { selected = trip } label: { TripRow(trip: trip) }
                            .buttonStyle(.plain)
                    }
                }
            }
        }
        .overlay { if !loaded { ProgressView() } }
        .refreshable { await load() }
        .task(id: byDate ? day.formatted(date: .numeric, time: .omitted) : "recent") { await load() }
        .navigationDestination(item: $selected) { trip in
            TripMapPage(key: key, trip: trip)
                .navigationBarTitleDisplayMode(.inline)
                .toolbarBackground(Theme.background, for: .navigationBar)
                .background(Theme.background.ignoresSafeArea())
        }
    }

    private var groups: [(title: String, trips: [VehicleTrip])] {
        let calendar = Calendar.current
        var result: [(title: String, trips: [VehicleTrip])] = []
        for trip in trips {
            let date = trip.beginTime.map { calendar.startOfDay(for: $0) }
            let title = date.map { calendar.isDateInToday($0) ? "今天" : calendar.isDateInYesterday($0) ? "昨天"
                : $0.formatted(.dateTime.month().day().weekday()) } ?? "时间未知"
            if result.last?.title == title { result[result.count - 1].trips.append(trip) } else { result.append((title, [trip])) }
        }
        return result
    }

    private func load() async {
        do {
            let range = byDate
            let date = day
            let loaded = try await model.withCloud(key, purpose: "查询骑行轨迹") { client, vin in
                range ? try await client.trips(vinCode: vin, from: date, to: date) : try await client.recentTrips(vinCode: vin)
            }
            // 按日期查询时只保留这一天开始的行程（时间未知的保留）。
            trips = range ? loaded.filter { $0.beginTime.map { Calendar.current.isDate($0, inSameDayAs: date) } ?? true } : loaded
            errorText = nil
        } catch is CancellationError {
            return
        } catch {
            trips = []
            errorText = error.localizedDescription
        }
        loaded = true
    }
}

private struct TripRow: View {
    let trip: VehicleTrip
    var showsChevron = true

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "point.topleft.down.to.point.bottomright.curvepath.fill")
                .font(.title3)
                .foregroundStyle(Theme.accent)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(range).font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(km(trip.mileage) ?? "").font(.subheadline.weight(.semibold).monospacedDigit())
                }
                if let route {
                    Text(route).font(.footnote).foregroundStyle(Theme.secondary).lineLimit(1)
                }
                if let detail {
                    Text(detail).font(.caption).foregroundStyle(Theme.secondary)
                }
            }
            if showsChevron {
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color(white: 0.42))
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    private var range: String {
        let start = trip.beginTime?.formatted(date: .omitted, time: .shortened) ?? "--"
        let end = trip.endTime?.formatted(date: .omitted, time: .shortened) ?? "--"
        return "\(start) – \(end)"
    }

    private var route: String? {
        switch (trip.startAddress, trip.endAddress) {
        case let (start?, end?): "\(start) → \(end)"
        case let (start?, nil): start
        case let (nil, end?): "→ \(end)"
        default: nil
        }
    }

    private var detail: String? {
        let parts = [duration(trip.durationSeconds), trip.averageSpeed.map { "均速 \(Int($0.rounded())) km/h" },
                     trip.maxSpeed.map { "最高 \(Int($0.rounded())) km/h" }].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

private struct TripMapPage: View {
    @Environment(AppModel.self) private var model
    let key: VehicleKey
    let trip: VehicleTrip

    @State private var points: [VehicleGPSPoint] = []
    @State private var loading = true
    @State private var errorText: String?
    @State private var camera: MapCameraPosition = .automatic

    private var line: [CLLocationCoordinate2D] {
        let coordinates = points.map(\.coordinate)
        if !coordinates.isEmpty { return coordinates }
        return [trip.start, trip.end].compactMap { $0?.coordinate }
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            Map(position: $camera) {
                if line.count > 1 {
                    MapPolyline(coordinates: line).stroke(Theme.accent, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                }
                if let first = line.first {
                    Annotation("起点", coordinate: first) { marker("circle.fill", .green) }
                }
                if line.count > 1, let last = line.last {
                    Annotation("终点", coordinate: last) { marker("flag.checkered", .red) }
                }
            }
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
            .ignoresSafeArea(edges: .bottom)

            VStack(alignment: .leading, spacing: 10) {
                TripRow(trip: trip, showsChevron: false)
                if loading {
                    Label("正在加载轨迹…", systemImage: "hourglass").font(.footnote).foregroundStyle(Theme.secondary)
                } else if let errorText {
                    ErrorRow(text: errorText)
                } else if points.isEmpty {
                    Text("云端没有这次骑行的详细轨迹，只显示起点和终点。").font(.footnote).foregroundStyle(Theme.secondary)
                }
            }
            .padding(16)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .padding(14)
        }
        .navigationTitle(trip.beginTime?.formatted(date: .abbreviated, time: .omitted) ?? "骑行轨迹")
        .task { await load() }
    }

    private func marker(_ symbol: String, _ color: Color) -> some View {
        Image(systemName: symbol)
            .font(.caption.weight(.bold))
            .foregroundStyle(.white)
            .frame(width: 26, height: 26)
            .background(color, in: Circle())
            .overlay(Circle().stroke(.white, lineWidth: 2))
    }

    private func load() async {
        defer { loading = false }
        do {
            points = try await model.withCloud(key, purpose: "查询轨迹") { try await $0.tripPoints(vinCode: $1, trip: trip) }
        } catch {
            errorText = error.localizedDescription
        }
        if line.count > 1 {
            let lats = line.map(\.latitude), lngs = line.map(\.longitude)
            let center = CLLocationCoordinate2D(latitude: (lats.min()! + lats.max()!) / 2, longitude: (lngs.min()! + lngs.max()!) / 2)
            let span = MKCoordinateSpan(latitudeDelta: max((lats.max()! - lats.min()!) * 1.8, 0.004),
                                        longitudeDelta: max((lngs.max()! - lngs.min()!) * 1.6, 0.004))
            camera = .region(MKCoordinateRegion(center: center, span: span))
        } else if let only = line.first {
            camera = .region(MKCoordinateRegion(center: only, latitudinalMeters: 800, longitudinalMeters: 800))
        }
    }
}

// MARK: - 防盗与名称

struct CloudSettingsPage: View {
    var body: some View {
        CloudVehicleContainer { CloudSettingsContent(key: $0) }.navigationTitle("防盗与名称")
    }
}

private struct CloudSettingsContent: View {
    @Environment(AppModel.self) private var model
    let key: VehicleKey

    @State private var detail: VehicleCloudDetail?
    @State private var nick = ""
    @State private var vin = ""
    @State private var working = false
    @State private var message: (text: String, isError: Bool)?

    var body: some View {
        List {
            if let message {
                Label(message.text, systemImage: message.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .font(.footnote)
                    .foregroundStyle(message.isError ? .orange : Theme.signal)
            }
            Section {
                Toggle("锁车后移动报警", isOn: binding(\.lockAlarmPush, title: "锁车后移动报警") { client, vin, on in
                    try await client.setLockAlarmPush(vinCode: vin, enabled: on)
                })
                Toggle("骑行记录", isOn: binding(\.tripRecording, title: "骑行记录") { client, vin, on in
                    try await client.setTripRecording(vinCode: vin, enabled: on)
                })
            } header: {
                Text("云端开关")
            } footer: {
                Text("移动报警的推送由爱玛出行 App 接收，本 App 暂时收不到推送。关闭骑行记录后，云端不再保存轨迹。")
            }
            .disabled(detail == nil || working)

            Section {
                TextField("1~8 个字", text: $nick)
                    .submitLabel(.done)
                    .onSubmit(rename)
                Button("保存车辆名称", action: rename)
                    .disabled(working || nick.trimmingCharacters(in: .whitespaces).isEmpty
                              || nick.trimmingCharacters(in: .whitespaces) == (detail?.vehicleNick ?? key.name))
            } header: {
                Text("车辆名称")
            } footer: {
                Text("与爱玛出行 App 里的车辆备注名同步。")
            }

            Section {
                TextField("车架号", text: $vin)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .keyboardType(.asciiCapable)
                    .font(.body.monospacedDigit())
                Button("保存车架号") {
                    do {
                        try model.setVinCode(vin, for: key)
                        message = ("车架号已保存", false)
                    } catch {
                        message = (error.localizedDescription, true)
                    }
                }
                .disabled(vin.filter { !$0.isWhitespace }.uppercased() == (model.knownVinCode(for: key) ?? ""))
            } header: {
                Text("车架号")
            } footer: {
                Text("4G 定位、车况、轨迹等云端功能用它识别车辆，只保存在本机。")
            }
        }
        .overlay { if detail == nil && message == nil { ProgressView() } }
        .refreshable { await load() }
        .task { await load() }
    }

    private func binding(_ path: WritableKeyPath<VehicleCloudDetail, Bool?>, title: String,
                         set: @escaping (AimaCloudClient, String, Bool) async throws -> Void) -> Binding<Bool> {
        Binding {
            detail?[keyPath: path] ?? false
        } set: { on in
            let old = detail?[keyPath: path]
            detail?[keyPath: path] = on
            working = true
            Task {
                defer { working = false }
                do {
                    try await model.withCloud(key, purpose: "修改设置") { try await set($0, $1, on) }
                    message = ("\(title)已\(on ? "开启" : "关闭")", false)
                } catch {
                    detail?[keyPath: path] = old
                    message = (error.localizedDescription, true)
                }
            }
        }
    }

    private func load() async {
        if vin.isEmpty { vin = model.knownVinCode(for: key) ?? "" }
        let cdKey = model.cloudVehicle(for: key)?.cdKey
        do {
            let loaded = try await model.withCloud(key, purpose: "查询车辆设置") { try await $0.vehicleDetail(vinCode: $1, cdKey: cdKey) }
            detail = loaded
            if nick.isEmpty { nick = loaded.vehicleNick ?? key.name }
        } catch {
            message = (error.localizedDescription, true)
        }
    }

    private func rename() {
        let name = nick
        guard !working else { return }
        working = true
        Task {
            defer { working = false }
            do {
                try await model.withCloud(key, purpose: "修改车辆名称") { try await $0.updateVehicleNick(vinCode: $1, nick: name) }
                detail?.vehicleNick = name.trimmingCharacters(in: .whitespacesAndNewlines)
                message = ("车辆名称已改为“\(detail?.vehicleNick ?? name)”", false)
                await model.sync()
            } catch {
                message = (error.localizedDescription, true)
            }
        }
    }
}

// MARK: - 钥匙分享

struct SharingPage: View {
    var body: some View {
        CloudVehicleContainer { SharingContent(key: $0) }.navigationTitle("钥匙分享")
    }
}

private struct SharingContent: View {
    @Environment(AppModel.self) private var model
    let key: VehicleKey

    @State private var grants: [VehicleGrant] = []
    @State private var loaded = false
    @State private var message: (text: String, isError: Bool)?
    @State private var working = false
    @State private var revoking: VehicleGrant?
    @State private var confirmingAdd = false

    @State private var mobile = ""
    @State private var name = ""
    @State private var days: Int = 0
    @State private var canViewTrips = false

    private static let dayOptions = [0, 1, 7, 30, 90, 365]

    var body: some View {
        List {
            if let message {
                Label(message.text, systemImage: message.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .font(.footnote)
                    .foregroundStyle(message.isError ? .orange : Theme.signal)
            }
            Section {
                if loaded && grants.isEmpty {
                    Text("还没有分享给别人").foregroundStyle(Theme.secondary)
                }
                ForEach(grants) { grant in
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(grant.name ?? grant.mobile ?? "共享人").font(.body.weight(.semibold))
                            Text([grant.mobile, grant.canViewTrips ? "可看骑行记录" : nil,
                                  grant.endTime.map { "至 \($0.formatted(date: .abbreviated, time: .shortened))" } ?? grant.endText.map { "至 \($0)" } ?? "永久"]
                                .compactMap { $0 }.joined(separator: " · "))
                                .font(.footnote)
                                .foregroundStyle(Theme.secondary)
                        }
                        Spacer()
                        Button("删除", role: .destructive) { revoking = grant }
                            .buttonStyle(.borderless)
                            .disabled(working)
                    }
                }
            } header: {
                Text("已分享")
            }

            Section {
                TextField("对方手机号", text: $mobile).keyboardType(.numberPad).textContentType(.telephoneNumber)
                TextField("对方姓名（可在仪表显示）", text: $name)
                Picker("有效期", selection: $days) {
                    ForEach(Self.dayOptions, id: \.self) { value in
                        Text(value == 0 ? "永久" : "\(value) 天").tag(value)
                    }
                }
                Toggle("允许查看骑行记录", isOn: $canViewTrips)
                Button("分享给 TA") { confirmingAdd = true }
                    .disabled(working || mobile.count != 11 || name.trimmingCharacters(in: .whitespaces).isEmpty)
            } header: {
                Text("添加共享人")
            } footer: {
                Text("对方需要用这个手机号注册爱玛出行。分享后对方可以控车，随时可以在这里删除。")
            }
        }
        .overlay { if !loaded { ProgressView() } }
        .refreshable { await load() }
        .task { await load() }
        .confirmationDialog("删除共享人？", isPresented: Binding(get: { revoking != nil }, set: { if !$0 { revoking = nil } }),
                            titleVisibility: .visible, presenting: revoking) { grant in
            Button("删除 \(grant.name ?? grant.mobile ?? "")", role: .destructive) { revoke(grant) }
        } message: { _ in
            Text("删除后，对方将无法再操控你的车辆。")
        }
        .confirmationDialog("确定共享吗？", isPresented: $confirmingAdd, titleVisibility: .visible) {
            Button("分享给 \(name.trimmingCharacters(in: .whitespaces))（\(days == 0 ? "永久" : "\(days) 天")）", action: add)
        } message: {
            Text("对方（\(mobile)）将可以用自己的账号控制这辆车。")
        }
    }

    private func load() async {
        do {
            grants = try await model.withCloud(key, purpose: "查询共享人") { try await $0.grants(vinCode: $1) }
        } catch is CancellationError {
            return
        } catch {
            message = (error.localizedDescription, true)
        }
        loaded = true
    }

    private func add() {
        let (phone, person, period, trips) = (mobile, name, days == 0 ? nil : days, canViewTrips)
        run("已分享给 \(person.trimmingCharacters(in: .whitespaces))") {
            try await model.withCloud(key, purpose: "分享钥匙") {
                try await $0.grant(vinCode: $1, mobile: phone, name: person, days: period, canViewTrips: trips)
            }
            mobile = ""
            name = ""
        }
    }

    private func revoke(_ grant: VehicleGrant) {
        run("已删除 \(grant.name ?? grant.mobile ?? "共享人")") {
            try await model.withCloud(key, purpose: "删除共享人") { try await $0.cancelGrant(vinCode: $1, id: grant.id) }
        }
    }

    private func run(_ success: String, _ body: @escaping () async throws -> Void) {
        guard !working else { return }
        working = true
        Task {
            defer { working = false }
            do {
                try await body()
                message = (success, false)
                await load()
            } catch {
                message = (error.localizedDescription, true)
            }
        }
    }
}
