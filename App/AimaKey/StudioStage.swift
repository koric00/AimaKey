import SwiftUI
import Metal

struct StudioStage: View {
    let controller: VehicleController?
    let orbit: A7Orbit
    let landscape: Bool
    /// 横屏时右侧工具按钮是否放在舞台里；放到屏幕右侧状态栏一侧时为 false，舞台用满宽度。
    var toolColumn = true
    var openRoute: (Route) -> Void = { _ in }
    var charge: ChargeDisplay?
    let openControls: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let supports3D = MTLCreateSystemDefaultDevice() != nil

    var body: some View {
        GeometryReader { bounds in
            let compact = !landscape || bounds.size.height < 520
            let bottom: CGFloat = compact ? 3 : min(54, bounds.size.height * 0.074)
            let barHeight: CGFloat = compact ? 102 : 130
            let width = max(1, bounds.size.width - (landscape && toolColumn ? (compact ? 54 : 72) : 0))
            let room = max(1, bounds.size.height - bottom - barHeight)
            let reflection = min(room * 0.22, barHeight * 0.78)
            // 拖动时不收紧底部渐隐，否则倒影会在拖动中被裁掉、停下后又出现。
            let fade: CGFloat = orbit.pose.zoom > 1.08 || orbit.pose.shift.y > 0.03 ? 0.85 : 1
            let size = CGSize(width: width, height: room)
            // 竖屏首页把车放大到溢出屏幕两侧，由屏幕边缘自然裁切（类似特斯拉 App）。
            let fill = Self.fill(landscape: landscape)
            let edge: CGFloat = 0.054
            ZStack(alignment: .topLeading) {
                // 背景和地面光由外层绘制，不受舞台裁切：横屏铺满整屏（包括左侧菜单后面），
                // 竖屏铺到标题、下方菜单和右侧状态栏后面（见 VehiclePanel）。
                if Self.supports3D {
                    A7Viewport(orbit: orbit, powered: controller?.isPowered == true,
                               scrollable: !landscape, reflectionSpace: reflection, fill: fill, charge: charge,
                               openControls: openControls)
                        .frame(width: width, height: room + 2 * reflection)
                        .mask(LinearGradient(stops: [
                            .init(color: .clear, location: 0.15),
                            .init(color: .white, location: 0.235),
                            .init(color: .white, location: 0.78),
                            .init(color: .clear, location: fade)
                        ],startPoint: .top,endPoint: .bottom))
                        .mask(LinearGradient(stops: [
                            .init(color: .clear, location: 0), .init(color: .white, location: edge),
                            .init(color: .white, location: 1 - edge), .init(color: .clear, location: 1)
                        ],startPoint: .leading,endPoint: .trailing))
                        .position(x: width/2, y: room/2)
                } else {
                    NavigationLink(value: Route.controls) {
                        Image(orbit.pose.facesRear ? "A7Rear" : "A7Hero").resizable().scaledToFit()
                            .frame(width: width, height: room * 0.75)
                    }
                    .position(x: width/2, y: room*0.55)
                    .accessibilityLabel("查看俯视控制")
                }
                if !orbit.moving && orbit.pose.showsPins {
                    VehicleMarkers(projection: StudioProjection(orbit.pose, size: size, fill: fill),
                                   compact: compact, controller: controller, charging: charge != nil)
                        .id(controller?.key)
                        .frame(width: width, height: room, alignment: .topLeading)
                        .transition(.opacity)
                }
                if Self.supports3D {
                    Button { orbit.expanded = true } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(Color(white: 0.65))
                            .frame(width: 44,height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .position(x: width - 31, y: 25)
                    .accessibilityLabel("全屏查看车模")
                }
                if let charge {
                    ChargeBadge(charge: charge)
                        .padding(.leading, landscape ? 14 : Theme.inset)
                        .frame(height: compact ? 50 : 82)
                        .transition(.opacity)
                }
                StudioQuickControls(controller: controller, compact: compact, orbit: orbit)
                    .id(controller?.key)
                    .frame(width: min(510, width * 0.96), height: barHeight)
                    .position(x: width/2, y: room + barHeight/2)

                if landscape && toolColumn {
                    StudioTools(controller: controller, open: openRoute)
                        .position(x: bounds.size.width - (compact ? 27 : 48),
                                  y: max(64, bounds.size.height * 0.26))
                }
            }
            .clipped()
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: orbit.moving)
            .animation(.easeInOut(duration: 0.5), value: charge)
        }
        .anchorPreference(key: StageBoundsKey.self, value: .bounds) { $0 }
    }

    /// 首页车底中心在舞台里的位置，和 body 的布局一致。横屏时外层据此绘制地面光。
    /// 车底中心的位置，以及 1 米（模型单位）在屏幕上的长度，用来画地面光。
    static func floor(in size: CGSize, landscape: Bool, toolColumn: Bool = true) -> (point: CGPoint, unit: CGFloat) {
        let compact = !landscape || size.height < 520
        let bottom: CGFloat = compact ? 3 : min(54, size.height * 0.074)
        let barHeight: CGFloat = compact ? 102 : 130
        let width = max(1, size.width - (landscape && toolColumn ? (compact ? 54 : 72) : 0))
        let room = max(1, size.height - bottom - barHeight)
        let projection = StudioProjection(A7Pose(), size: CGSize(width: width, height: room), fill: fill(landscape: landscape))
        return (projection.project(.zero), CGFloat(projection.focal / projection.distance))
    }

    /// 横屏舞台更宽，车模放大一些。
    static func fill(landscape: Bool) -> Float { landscape ? 1.18 : 1 }
}

/// 舞台在外层坐标里的位置，外层据此在舞台后面绘制不被裁切的地面光。
struct StageBoundsKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

/// 横屏首页的展台灯光：车底一圈地面光和车后的弱光晕，向四周（包括左侧菜单后面）渐隐。
struct StageLight: View {
    let floor: CGPoint
    /// 1 米在屏幕上的长度，车下亮斑按车的大小缩放。
    let unit: CGFloat
    let size: CGSize
    var charging = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let halo = size.height * 2.1
        ZStack {
            // 车后的大光晕，一直延伸到左侧菜单后面。
            Circle()
                .fill(RadialGradient(stops: [
                    .init(color: .white.opacity(0.075), location: 0),
                    .init(color: .white.opacity(0.04), location: 0.45),
                    .init(color: .white.opacity(0.02), location: 0.8),
                    .init(color: .clear, location: 1),
                ], center: .center, startRadius: 0, endRadius: halo / 2))
                .frame(width: halo, height: halo)
                .position(x: floor.x, y: floor.y - size.height * 0.22)
            // 地面上的椭圆光圈。
            Ellipse()
                .fill(EllipticalGradient(stops: [
                    .init(color: .white.opacity(0.10), location: 0),
                    .init(color: .white.opacity(0.07), location: 0.3),
                    .init(color: .white.opacity(0.045), location: 0.6),
                    .init(color: .white.opacity(0.018), location: 0.85),
                    .init(color: .clear, location: 1),
                ], center: .center))
                .frame(width: size.width * 1.6, height: size.height * 0.62)
                .position(x: floor.x, y: floor.y + size.height * 0.02)
            // 车下最亮的一块地面（原来由 3D 场景绘制，会在舞台边缘被截断）。
            Ellipse()
                .fill(EllipticalGradient(stops: [
                    .init(color: .white.opacity(0.15), location: 0),
                    .init(color: .white.opacity(0.10), location: 0.35),
                    .init(color: .white.opacity(0.04), location: 0.7),
                    .init(color: .clear, location: 1),
                ], center: .center))
                .frame(width: unit * 4.4, height: unit * 1.7)
                .position(x: floor.x + unit * 0.1, y: floor.y)
            if charging {
                // 充电时地面映出的绿光，和舞台里的光圈同一节奏明暗。
                Ellipse()
                    .fill(EllipticalGradient(stops: [
                        .init(color: Theme.signal.opacity(0.20), location: 0),
                        .init(color: Theme.signal.opacity(0.10), location: 0.4),
                        .init(color: Theme.signal.opacity(0.03), location: 0.75),
                        .init(color: .clear, location: 1),
                    ], center: .center))
                    .frame(width: unit * 5.2, height: unit * 2.3)
                    .phaseAnimator([1.0, reduceMotion ? 1.0 : 0.55]) { view, value in
                        view.opacity(value)
                    } animation: { _ in .easeInOut(duration: 1.4) }
                    .position(x: floor.x, y: floor.y)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.7), value: charging)
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 展台左上角的充电提示。
struct ChargeBadge: View {
    let charge: ChargeDisplay

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "bolt.fill").font(.system(size: 12, weight: .bold))
            Text(charge.preview ? "充电预览" : charge.full ? "已充满" : "充电中")
                .font(.system(size: 14, weight: .semibold))
            if let soc = charge.soc, !charge.full {
                Text("\(soc)%")
                    .font(.system(size: 14, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .contentTransition(.numericText(value: Double(soc)))
            }
        }
        .foregroundStyle(Theme.signal)
        .padding(.horizontal, 12)
        .frame(height: 30)
        .background(Theme.signal.opacity(0.13), in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.signal.opacity(0.28), lineWidth: 1))
        .fixedSize()
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
    }
}

struct ModelInspector: View {
    let initial: A7Pose
    let powered: Bool
    var charge: ChargeDisplay?
    @State private var orbit = A7Orbit()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            GeometryReader { bounds in
                let projection = StudioProjection(A7Pose(), size: bounds.size)
                StageLight(floor: projection.project(.zero), unit: CGFloat(projection.focal / projection.distance),
                           size: bounds.size, charging: charge != nil)
            }
            .ignoresSafeArea()
            A7Viewport(orbit: orbit, powered: powered, scrollable: false, charge: charge, openControls: {})
                .ignoresSafeArea()
            GeometryReader { bounds in
                let wide = bounds.size.width > bounds.size.height && bounds.size.width > 480
                VStack(spacing: 0) {
                    HStack {
                        Text("爱玛 A7 Pro").font(.headline)
                        Spacer()
                        Button { dismiss() } label: {
                            Image(systemName: "xmark").frame(width:44,height:44)
                                .background(.white.opacity(0.085),in:Circle())
                        }.accessibilityLabel("关闭车模")
                    }
                    if wide {
                        HStack(alignment: .top) {
                            Text("单指旋转\n双指缩放或平移\n双击复位")
                                .font(.caption).lineSpacing(5).foregroundStyle(Theme.secondary)
                            Spacer()
                            presets(vertical: true)
                        }
                        .padding(.top, 12)
                        Spacer(minLength: 0)
                    } else {
                        Spacer()
                        Text("单指旋转  ·  双指缩放或平移  ·  双击复位")
                            .font(.caption).foregroundStyle(Theme.secondary)
                            .padding(.bottom,14)
                        presets(vertical: false)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
        }
        .onAppear { orbit.go(to: initial, duration: 0) }
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
    }

    private func presets(vertical: Bool) -> some View {
        let layout = vertical ? AnyLayout(VStackLayout(spacing: 2)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            preset("车头", A7Pose())
            preset("侧面", A7Pose(yaw: 0, pitch: 0.08))
            preset("车尾", .rear)
            preset("俯视", A7Pose(yaw: 0, pitch: 1.30))
        }
        .font(.subheadline.weight(.medium))
        .padding(.horizontal, vertical ? 3 : 16)
        .padding(.vertical, vertical ? 12 : 2)
        .background(.ultraThinMaterial, in: Capsule())
    }

    private func preset(_ title: String, _ pose: A7Pose) -> some View {
        Button { orbit.go(to: pose) } label: {
            Text(title).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
    }
}

private struct VehicleMarkers: View {
    let projection: StudioProjection
    let compact: Bool
    let controller: VehicleController?
    var charging = false
    private var muted: Color { Color(white: 0.62) }
    private var line: Color { Color.white.opacity(0.28) }

    var body: some View {
        let width = projection.size.width, height = projection.size.height
        let lockY = max(22, height * 0.092)
        let lockX = width * 0.5 + (projection.right.x > 0 ? 1 : -1) * min(width * 0.072, 34)
        let unlocked = controller?.isLocked == false
        let powered = controller?.isPowered == true
        let direction: CGFloat = projection.right.x > 0 ? 1 : -1
        let tail = projection.project(.init(0.81,0.60,0))
        let gap: CGFloat = compact ? 46 : 60
        // 车尾贴近屏幕边缘时，侧面放不下，改放到车尾上方。
        let beside = direction > 0 ? width - tail.x : tail.x
        let above = beside < gap + 23
        let boltX = above ? min(width-23, max(23, tail.x - direction * 6)) : min(width-23, max(23, tail.x + direction * gap))
        let boltY = above ? tail.y - (compact ? 62 : 74) : tail.y
        ZStack(alignment: .topLeading) {
            verticalLine(x: lockX, top: lockY + 22, bottom: height*0.28)
            VehicleCommand(controller: controller, action: unlocked ? .lock : .unlock,
                           title: unlocked ? "锁车" : "解锁") {
                Image(systemName: controller?.isLocked == nil ? "lock.slash" : unlocked ? "lock.open.fill" : "lock.fill")
                    .font(.system(size: compact ? 21 : 25))
                    .foregroundStyle(unlocked ? Theme.accent : muted)
                    .frame(width: 46, height: 44)
                    .contentShape(Rectangle())
            }
            .position(x: lockX, y: lockY)

            callout(front: true, side: -direction)
            callout(front: false, side: direction)

            let length = abs(boltX - tail.x)
            if above {
                verticalLine(x: boltX, top: boltY + 20, bottom: tail.y - 8)
            } else if length > 16 {
                Rectangle().fill(line)
                    .frame(width: length - 13, height: 1)
                    .position(x: (boltX + tail.x - direction * 13)/2, y: tail.y)
                    .allowsHitTesting(false)
            }
            VehicleCommand(controller: controller, action: powered ? .powerOff : .powerOn,
                           title: powered ? "下电" : "上电") {
                Image(systemName: "power")
                    .font(.system(size: compact ? 19 : 22, weight: .medium))
                    .foregroundStyle(powered ? Theme.signal : muted)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .position(x: boltX, y: boltY)

            // 充电口在座桶正面，从车头一侧才看得到；充电时这里显示充电枪。
            if !charging && projection.viewDirection.x < -0.2 {
                let port = projection.project(A7ChargeEffect.port + .init(-0.115, 0.012, 0))
                NavigationLink(value: Route.status) {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: compact ? 15 : 18))
                        .foregroundStyle(muted)
                        .frame(width: 40, height: 40)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .position(port)
                .accessibilityLabel("充电口，查看电池")
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private func callout(front: Bool, side: CGFloat) -> some View {
        let anchor = projection.project(front ? .init(-0.64,0.70,0) : .init(0.54,0.865,0))
        let mirror = projection.project(.init(-0.377,1.218,0.377)).x
        let opposite = projection.project(.init(-0.377,1.218,-0.377)).x
        let limit = side < 0 ? min(anchor.x, mirror-7, opposite-7) : max(anchor.x, mirror+7, opposite+7)
        let x = min(projection.size.width - 54, max(54, front ? limit : anchor.x))
        let top = projection.size.height * (front ? 0.234 : 0.177)
        let bend = max(top + 38, anchor.y - abs(anchor.x - x) * 0.7)
        return Group {
            Path { path in
                path.move(to: CGPoint(x: x,y: top))
                path.addLine(to: CGPoint(x: x,y: bend))
                path.addLine(to: anchor)
            }.stroke(line, lineWidth: 1).allowsHitTesting(false)
            VehicleCommand(controller: controller, action: front ? .find : .openSeat,
                           title: front ? "鸣笛寻车" : "打开座桶") {
                VStack(alignment: side < 0 ? .trailing : .leading, spacing: 2) {
                    Text(front ? "鸣笛" : "打开").foregroundStyle(muted)
                    Text(front ? "寻车" : "座桶").fontWeight(.semibold).foregroundStyle(.white)
                }
                .font(compact ? .subheadline : .body)
                .frame(width: 52, height: 46)
                .contentShape(Rectangle())
            }
            .position(x: x + side * 26, y: top + 17)
        }
    }

    private func verticalLine(x: CGFloat, top: CGFloat, bottom: CGFloat) -> some View {
        Rectangle().fill(line).frame(width: 1, height: max(0, bottom - top))
            .position(x: x, y: (top + bottom)/2).allowsHitTesting(false)
    }
}

struct StudioTools: View {
    let controller: VehicleController?
    let open: (Route) -> Void

    var body: some View {
        VStack(spacing: 2) {
            Button { open(.activity) } label: {
                Image(systemName: "ellipsis.bubble")
                    .frame(width: 48, height: 48)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("操作记录")
            Menu {
                Button("俯视控制", systemImage: "motorcycle.fill") { open(.controls) }
                Button("账号与钥匙", systemImage: "key.horizontal") { open(.account) }
                Button("充电特效", systemImage: "bolt.fill") { AppModel.shared.previewCharge() }
                if let controller {
                    Button("刷新状态", systemImage: "arrow.clockwise") {
                        Task { await controller.refresh() }
                    }
                    .disabled(controller.busy)
                }
            } label: {
                Image(systemName: "line.3.horizontal")
                    .frame(width: 48, height: 48)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("更多功能")
        }
        .font(.system(size: 18, weight: .medium))
        .foregroundStyle(.white)
        .buttonStyle(.plain)
        .background(Color(white: 0.115).opacity(0.94), in: Capsule())
        .overlay(Capsule().strokeBorder(
            LinearGradient(colors: [.white.opacity(0.16), .black.opacity(0.85), .white.opacity(0.13)],
                           startPoint: .top, endPoint: .bottom), lineWidth: 1))
        .shadow(color: .black.opacity(0.3), radius: 6, y: 3)
    }
}

/// 读取系统状态栏是否显示。折叠屏展开等布局下状态栏是右侧竖着的一列（占用右侧安全区），
/// 工具按钮要放到它下面；普通 iPhone 横屏时状态栏隐藏，右侧安全区里是灵动岛。
/// 读取系统状态栏的情况。折叠屏展开时状态栏是右侧竖着的一列，
/// slot 是系统给这一列里控件留的位置（窗口坐标）：灵动岛、实时活动、状态图标占住的部分已经让出，
/// 它们出现、消失或变长时跟着变化。
struct SystemBarProbe: UIViewRepresentable {
    struct Reading: Equatable {
        var statusBarVisible = false
        var slot: CGRect?
    }
    @Binding var reading: Reading

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.isUserInteractionEnabled = false
        view.report = { value in if reading != value { reading = value } }
        return view
    }
    func updateUIView(_ view: ProbeView, context: Context) { view.setNeedsLayout() }

    final class ProbeView: UIView {
        var report: ((Reading) -> Void)?
        private let marker = UIView()
        private var markerEdge: UIRectEdge?

        override func didMoveToWindow() { super.didMoveToWindow(); update() }
        override init(frame: CGRect) {
            super.init(frame: frame)
            if #available(iOS 27.1, *) {
                registerForTraitChanges(UITraitCollection.systemTraitsAffectingVerticalBarEdge) { (view: ProbeView, _) in
                    view.setNeedsLayout()
                }
            }
        }
        required init?(coder: NSCoder) { nil }
        override func layoutSubviews() { super.layoutSubviews(); update() }

        private func update() {
            guard let window, let manager = window.windowScene?.statusBarManager else { return }
            var value = Reading(statusBarVisible: !manager.isStatusBarHidden)
            if #available(iOS 27.1, *), let edge = barEdge() {
                track(edge)
                if marker.bounds.height >= 44 {
                    value.slot = marker.convert(marker.bounds, to: window)
                }
            } else {
                untrack()
            }
            DispatchQueue.main.async { [report] in report?(value) }
        }

        /// 竖着的状态栏在哪一侧；普通 iPhone 没有这一列。
        @available(iOS 27.1, *)
        private func barEdge() -> UIRectEdge? {
            let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
            switch traitCollection.verticalBarEdge {
            case .leading: return rtl ? .right : .left
            case .trailing: return rtl ? .left : .right
            default: return nil
            }
        }

        @available(iOS 27.1, *)
        private func track(_ edge: UIRectEdge) {
            guard markerEdge != edge else { return }
            untrack()
            markerEdge = edge
            let region: UIView.LayoutRegion
            if #available(iOS 27.2, *) {
                region = .bar(onEdge: edge)
            } else {
                region = .bar(onEdge: edge, extent: 48)
            }
            let guide = layoutGuide(for: region)
            marker.isUserInteractionEnabled = false
            marker.translatesAutoresizingMaskIntoConstraints = false
            addSubview(marker)
            NSLayoutConstraint.activate([
                marker.topAnchor.constraint(equalTo: guide.topAnchor),
                marker.bottomAnchor.constraint(equalTo: guide.bottomAnchor),
                marker.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
                marker.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
            ])
        }

        private func untrack() {
            markerEdge = nil
            marker.removeFromSuperview()
        }
    }
}
