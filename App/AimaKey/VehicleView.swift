import AimaKit
import SwiftUI

enum Theme {
    static let background = Color(red: 0.082, green: 0.086, blue: 0.090)
    static let card = Color(red: 0.135, green: 0.14, blue: 0.15)
    static let secondary = Color(white: 0.64)
    static let signal = Color(red: 0.38, green: 0.82, blue: 0.53)
    static let accent = Color.accentColor
    static let inset: CGFloat = 25
}

enum Route: Hashable {
    case controls, location, status, trips, cloudSettings, sharing, group(VehicleFeatureGroup), nfc, sound, activity, account
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @State private var path: [Route] = []
    @State private var orbit = A7Orbit()
    @State private var systemBar = SystemBarProbe.Reading()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let controller = model.currentController
        GeometryReader { bounds in
            // 保持同一条导航路径，旋转时继续显示正在看的设置。
            let split = bounds.size.width >= 600 && bounds.size.width > bounds.size.height
            let sidebarWidth = min(350, max(218, bounds.size.width * 0.347))
            // 右侧安全区够宽时把工具按钮放进去，舞台用满宽度：
            // 折叠屏展开时这一列是竖着的状态栏，按钮放在状态栏胶囊下方（和特斯拉 App 一样）；
            // 普通 iPhone 横屏时状态栏隐藏，这一列中间是灵动岛，按钮放在顶部。
            let margin = bounds.safeAreaInsets.trailing
            let toolsInMargin = split && margin >= 52
            let tools = Self.toolsCenter(in: bounds, systemBar: systemBar)
            ZStack(alignment: .topLeading) {
                if split {
                    // 展台灯光铺满整屏，延伸到左侧菜单后面；打开其他页面时淡出。
                    let floor = StudioStage.floor(in: CGSize(width: bounds.size.width - sidebarWidth,
                                                             height: bounds.size.height),
                                                  landscape: true, toolColumn: !toolsInMargin)
                    StageLight(floor: CGPoint(x: sidebarWidth + floor.point.x, y: floor.point.y), unit: floor.unit,
                               size: bounds.size, charging: model.charge != nil)
                        .opacity(path.isEmpty ? 1 : 0)
                        .animation(.easeInOut(duration: 0.35), value: path.isEmpty)
                }
                HStack(spacing: 0) {
                    if split {
                        StudioSidebar(controller: controller, path: $path, compact: bounds.size.height < 520)
                            .frame(width: sidebarWidth)
                    }
                    NavigationStack(path: $path) {
                        Group {
                            if split {
                                StudioStage(controller: controller, orbit: orbit, landscape: true,
                                            toolColumn: !toolsInMargin, openRoute: { path = [$0] }, charge: model.charge) {
                                    path.append(.controls)
                                }
                                .containerBackground(.clear, for: .navigation)
                            } else {
                                VehiclePanel(controller: controller, orbit: orbit) { path.append(.controls) }
                            }
                        }
                        .toolbar(.hidden, for: .navigationBar)
                        .withRoutes()
                    }
                }
                if toolsInMargin {
                    // 和特斯拉 App 一样放在右侧状态栏一列的顶部；灵动岛或实时活动占住这一段时自动往下让开。
                    StudioTools(controller: controller) { path = [$0] }
                        .position(tools)
                        .animation(.spring(duration: 0.35), value: tools)
                        // 其他页面的返回按钮也在这一列，只在首页显示工具按钮。
                        .opacity(path.isEmpty ? 1 : 0)
                        .allowsHitTesting(path.isEmpty)
                        .animation(.easeInOut(duration: 0.25), value: path.isEmpty)
                }
            }
        }
        .background(Theme.background.ignoresSafeArea())
        .background(SystemBarProbe(reading: $systemBar).ignoresSafeArea())
        .preferredColorScheme(.dark)
        .fullScreenCover(isPresented: $orbit.expanded) {
            ModelInspector(initial: orbit.preview, powered: model.currentController?.isPowered == true,
                           charge: model.charge)
        }
        .tint(Theme.accent)
        .task { await model.sync() }
        // 在前台时定时查车况，用来判断是否在充电。
        .task(id: ChargeWatch(mac: controller?.key.bluetoothMac, active: scenePhase == .active)) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                await model.checkCharge()
                try? await Task.sleep(for: AppModel.chargeInterval)
            }
        }
        // 点“充电特效”后回到展台。
        .onChange(of: model.previewCount) { path = [] }
        .task(id: controller?.key) {
            if let controller, controller.phase == .idle { await controller.connect() }
        }
    }
}

private struct ChargeWatch: Hashable {
    let mac: String?
    let active: Bool
}

private extension View {
    func withRoutes() -> some View {
        navigationDestination(for: Route.self) { route in
            Group {
                switch route {
                case .controls: ControlsPage()
                case .location: VehicleLocationPage()
                case .status: VehicleStatusPage()
                case .trips: TripsPage()
                case .cloudSettings: CloudSettingsPage()
                case .sharing: SharingPage()
                case .group(let group): FeatureGroupPage(group: group)
                case .nfc: NFCPage()
                case .sound: SoundPage()
                case .activity: ActivityPage()
                case .account: AccountView()
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.background, for: .navigationBar)
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
        }
    }
}

extension AppModel {
    var currentController: VehicleController? { selectedKey.map { controller(for: $0) } }
}

// MARK: - 车辆主页

private struct VehiclePanel: View {
    @Environment(AppModel.self) private var model
    let controller: VehicleController?
    let orbit: A7Orbit
    let openControls: () -> Void

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            ScrollView {
                VStack(spacing: 0) {
                    DashboardHeader(controller: controller)
                    StudioStage(controller: controller, orbit: orbit, landscape: false, charge: model.charge,
                                openControls: openControls)
                        .frame(height: min(610, size.width * 0.885 + 108))
                    MenuRows().padding(.top, 12)
                }
                // 地面光画在整列内容后面，延伸到标题、下方菜单和右侧状态栏，随页面一起滚动。
                .backgroundPreferenceValue(StageBoundsKey.self) { anchor in
                    GeometryReader { proxy in
                        if let anchor {
                            let stage = proxy[anchor]
                            let floor = StudioStage.floor(in: stage.size, landscape: false)
                            StageLight(floor: CGPoint(x: stage.minX + floor.point.x, y: stage.minY + floor.point.y),
                                       unit: floor.unit, size: stage.size, charging: model.charge != nil)
                        }
                    }
                }
            }
            .scrollIndicators(.hidden)
            .refreshable { await controller?.refresh() }
        }
        .background(Theme.background.ignoresSafeArea())
    }
}

private struct DashboardHeader: View {
    @Environment(AppModel.self) private var model
    let controller: VehicleController?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 2) {
                if model.keys.count > 1 {
                    Menu {
                        Picker("车辆", selection: Binding(get: { model.selectedMAC ?? "" }, set: { model.select($0) })) {
                            ForEach(model.keys) { key in Text(key.name).tag(key.bluetoothMac) }
                        }
                    } label: {
                        HStack(spacing: 7) {
                            title
                            Image(systemName: "chevron.down").font(.subheadline.weight(.bold))
                        }
                    }
                    .accessibilityHint("切换车辆")
                } else {
                    title
                }
                Spacer(minLength: 0)
                if let controller {
                    Button {
                        Task { await controller.refresh() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 19, weight: .medium))
                            .frame(width: 44, height: 44)
                    }
                    .disabled(controller.busy)
                    .accessibilityLabel("刷新车辆状态")
                }
                NavigationLink(value: Route.account) {
                    Image(systemName: "person.crop.circle.fill")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(Color(white: 0.72), Color(white: 0.27))
                        .font(.system(size: 33))
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("账号与钥匙")
            }
            .foregroundStyle(.white)
            .padding(.trailing, -6)
            if let controller {
                HStack(spacing: 14) {
                    Label(controller.isLocked.map { $0 ? "已锁车" : "已解锁" } ?? "车锁未知",
                          systemImage: controller.isLocked == nil ? "lock.slash" : (controller.isLocked == false ? "lock.open.fill" : "lock.fill"))
                    Label(controller.isPowered.map { $0 ? "已上电" : "未上电" } ?? "电源未知",
                          systemImage: controller.isPowered == true ? "bolt.fill" : "power")
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color(white: 0.82))
                PhaseFooter(controller: controller, subtle: true)
                    .padding(.top, 3)
            } else {
                NavigationLink(value: Route.account) {
                    HStack(spacing: 7) {
                        Image(systemName: "key.horizontal.fill")
                        Text("登录或导入钥匙")
                        Image(systemName: "chevron.right").font(.caption2.weight(.bold))
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.secondary)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.vertical, -8)
            }
        }
        .padding(.horizontal, Theme.inset)
        .padding(.top, 6)
    }

    private var title: some View {
        Text(model.selectedKey?.name ?? "爱玛 A7 Pro")
            .font(.title2.weight(.bold))
            .lineLimit(1)
            .minimumScaleFactor(0.65)
    }
}

// MARK: - 快捷操作

/// 车身标注和快捷栏共用同一个动作入口。未绑定时只打开账号，不缓存指令。
struct VehicleCommand<Label: View>: View {
    let controller: VehicleController?
    let action: VehicleAction
    let title: String
    @ViewBuilder let label: () -> Label
    @State private var confirmPowerOff = false
    @State private var response: Bool?

    var body: some View {
        Group {
            if let controller {
                Button {
                    if action == .powerOff { confirmPowerOff = true }
                    else { execute(action, using: controller) }
                } label: {
                    label()
                }
                .disabled(controller.busy)
                .confirmationDialog("确认下电？", isPresented: $confirmPowerOff, titleVisibility: .visible) {
                    Button("下电", role: .destructive) {
                        guard !controller.busy else { return }
                        execute(.powerOff, using: controller)
                    }
                } message: {
                    Text("App 无法读取车速，请确认车辆已经停稳。")
                }
            } else {
                NavigationLink(value: Route.account) { label() }
                    .accessibilityHint("请先登录或导入钥匙")
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .sensoryFeedback(trigger: response) { _, result in
            guard let result else { return nil }
            return result ? .impact(weight: .light) : .error
        }
    }

    private func execute(_ command: VehicleAction, using controller: VehicleController) {
        response = nil
        Task { response = await controller.perform(command) }
    }
}

struct VehicleButton: View {
    let controller: VehicleController?
    let action: VehicleAction
    let icon: Image
    let title: String
    var active = false
    var onVehicle = false

    var body: some View {
        VehicleCommand(controller: controller, action: action, title: title) {
            label
        }
    }

    private var label: some View {
        VStack(spacing: onVehicle ? 4 : 8) {
            icon
                .font(.system(size: onVehicle ? 22 : 21, weight: .medium))
                .frame(height: 28)
            Text(title)
                .font(.caption.weight(.medium))
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(active ? Theme.accent : onVehicle ? .white : Color(white: 0.65))
        .frame(maxWidth: .infinity, minHeight: 58)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 功能菜单

struct MenuItem: Identifiable, Sendable {
    let route: Route
    let title: String
    let systemImage: String
    var subtitle: String? = nil
    var id: Route { route }
}

let menuItems: [MenuItem] = [
    MenuItem(route: .controls, title: "控制", systemImage: "motorcycle.fill"),
    MenuItem(route: .location, title: "车辆位置", systemImage: "location.fill", subtitle: "4G 定位与远程控车"),
    MenuItem(route: .status, title: "车况", systemImage: "gauge.with.needle.fill", subtitle: "电量、续航与里程"),
    MenuItem(route: .trips, title: "骑行轨迹", systemImage: "point.topleft.down.to.point.bottomright.curvepath.fill"),
    MenuItem(route: .group(.security), title: "安全", systemImage: "checkmark.shield.fill", subtitle: "报警与自动设防"),
    MenuItem(route: .group(.lights), title: "灯光", systemImage: "headlight.high.beam.fill"),
    MenuItem(route: .group(.riding), title: "骑行辅助", systemImage: "gauge.with.dots.needle.67percent", subtitle: "能量回收与坡道辅助"),
    MenuItem(route: .group(.convenience), title: "便捷功能", systemImage: "slider.horizontal.3"),
    MenuItem(route: .nfc, title: "NFC 卡片", systemImage: "wave.3.right.circle.fill"),
    MenuItem(route: .sound, title: "提示音", systemImage: "speaker.wave.3.fill"),
    MenuItem(route: .cloudSettings, title: "防盗与名称", systemImage: "bell.badge.fill", subtitle: "移动报警、骑行记录、车辆名称"),
    MenuItem(route: .sharing, title: "钥匙分享", systemImage: "person.2.fill", subtitle: "让家人用自己的账号控车"),
    MenuItem(route: .activity, title: "操作记录", systemImage: "clock.arrow.circlepath"),
    MenuItem(route: .account, title: "账号与钥匙", systemImage: "key.horizontal.fill")
]

struct MenuRows: View {
    var body: some View {
        VStack(spacing: 0) {
            ForEach(menuItems) { item in
                NavigationLink(value: item.route) {
                    HStack(spacing: 16) {
                        Image(systemName: item.systemImage)
                            .font(.system(size: item.route == .controls ? 16 : 20, weight: .medium))
                            .frame(width: 24)
                            .foregroundStyle(Theme.secondary)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.title).font(.body.weight(.semibold))
                            if let subtitle = item.subtitle {
                                Text(subtitle).font(.footnote).foregroundStyle(Theme.secondary)
                            }
                        }
                        Spacer(minLength: 6)
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Color(white: 0.42))
                    }
                    .padding(.horizontal, Theme.inset)
                    .padding(.vertical, 10)
                    .frame(minHeight: 68)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.bottom, 20)
    }
}

extension RootView {
    static let toolsHeight: CGFloat = 100

    /// 右侧一列里工具按钮的中心点（GeometryReader 的坐标）。
    /// 折叠屏的竖向状态栏：放在系统给这一列控件留的位置顶端，灵动岛、实时活动变化时自动上下浮动。
    /// 普通 iPhone 横屏：状态栏隐藏，放在这一列顶部，避开中间的灵动岛。
    static func toolsCenter(in bounds: GeometryProxy, systemBar: SystemBarProbe.Reading) -> CGPoint {
        let origin = bounds.frame(in: .global).origin
        let x = bounds.size.width + bounds.safeAreaInsets.trailing / 2
        let lowest = bounds.size.height + bounds.safeAreaInsets.bottom - toolsHeight / 2
        if let slot = systemBar.slot {
            let slotX = slot.midX - origin.x
            let useSlot = slotX > bounds.size.width
            return CGPoint(x: useSlot ? slotX : x, y: min(lowest, slot.minY - origin.y + toolsHeight / 2))
        }
        let top: CGFloat = systemBar.statusBarVisible ? 128 : 14
        return CGPoint(x: x, y: bounds.safeAreaInsets.top + top + toolsHeight / 2)
    }
}
