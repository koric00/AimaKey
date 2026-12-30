import SwiftUI
import SceneKit
import simd

struct A7Pose {
    var yaw: Float = -0.555
    var pitch: Float = 0.158
    var zoom: Float = 1
    var shift = SIMD2<Float>.zero
    static let rear = A7Pose(yaw: 0.74, pitch: 0.205)
    var facesRear: Bool { sin(yaw) > 0 }
    var isHome: Bool {
        abs(sin(yaw - Self().yaw)) < 0.003 && cos(yaw - Self().yaw) > 0 &&
        abs(pitch - Self().pitch) < 0.003 && abs(zoom-1) < 0.003 && simd_length(shift) < 0.003
    }
    var showsPins: Bool {
        zoom < 1.12 && abs(cos(yaw)) > 0.64 && pitch < 0.47 && simd_length(shift) < 0.065
    }
}

/// 车身标注和渲染器共用这一套相机变换。视口尺寸以 point 计。
struct StudioProjection {
    typealias V = SIMD3<Float>
    let size: CGSize
    let viewDirection, right, up, target: V
    let focal: Float
    let distance: Float = 6.35
    /// fill > 1 时车按比例放大，可以溢出到视口两侧（首页竖屏铺满屏宽）。
    init(_ pose: A7Pose, size: CGSize, fill: Float = 1) {
        self.size = size
        let dx = sin(pose.yaw), dz = cos(pose.yaw)
        viewDirection = V(dx * cos(pose.pitch), sin(pose.pitch), dz * cos(pose.pitch))
        right = V(dz,0,-dx)
        up = simd_cross(viewDirection,right)
        // 正面和俯视的投影高度更长，绕到这里时给轮胎留出空间。
        let heightScale = 0.56 - 0.032 * abs(dx) - 0.07 * abs(dx * sin(pose.pitch))
        let scale = max(1,min(Float(size.height)*heightScale, Float(size.width)*0.52)) * pose.zoom * fill
        focal = distance * scale
        target = V(0,0.671,0) + right * (dx * dz * 0.08 - pose.shift.x * Float(size.width)/scale)
            + up * (pose.shift.y * Float(size.height)/scale)
    }
    func project(_ world: V) -> CGPoint {
        let v = world - target
        let k = focal / max(0.01, distance - simd_dot(viewDirection, v))
        return CGPoint(x: size.width/2 + CGFloat(simd_dot(right, v) * k),
                       y: size.height/2 - CGFloat(simd_dot(up, v) * k))
    }
}

@MainActor @Observable
final class A7Orbit {
    private(set) var pose = A7Pose()
    private(set) var moving = false
    var expanded = false
    @ObservationIgnored private var animation: Task<Void, Never>?
    @ObservationIgnored var preview = A7Pose()
    @ObservationIgnored weak var surface: OrbitSurface?

    func begin() {
        animation?.cancel()
        moving = true
    }

    func show(_ next: A7Pose) {
        preview = next
        surface?.redraw()
    }

    /// 回到前台或被系统打断时，结束卡住的动画和拖动状态。
    func settle() {
        animation?.cancel()
        animation = nil
        if moving { finish() }
    }

    func finish() {
        var result = preview
        result.yaw = atan2(sin(result.yaw), cos(result.yaw))
        preview = result
        pose = result
        moving = false
    }

    func go(to destination: A7Pose, duration: Double = 0.66, coasting: Bool = false) {
        let start = preview
        begin()
        guard !UIAccessibility.isReduceMotionEnabled, duration > 0 else {
            show(destination); finish()
            return
        }
        let delta = destination.yaw - start.yaw
        let sweep = atan2(sin(delta),cos(delta))
        animation = Task { [weak self] in
            let clock = CACurrentMediaTime()
            while !Task.isCancelled {
                let progress = min(1, Float((CACurrentMediaTime() - clock)/duration))
                let t = coasting ? 1 - pow(1 - progress, 3) : progress * progress * (3 - 2 * progress)
                guard let self else { return }
                self.show(A7Pose(yaw: start.yaw + sweep*t, pitch: start.pitch + (destination.pitch-start.pitch)*t,
                                 zoom: start.zoom + (destination.zoom-start.zoom)*t,
                                 shift: start.shift + (destination.shift-start.shift)*t))
                if progress >= 1 { self.finish(); return }
                do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
            }
        }
    }
}

struct A7Viewport: UIViewRepresentable {
    let orbit: A7Orbit
    let powered: Bool
    let scrollable: Bool
    var reflectionSpace: CGFloat = 0
    var fill: Float = 1
    var charge: ChargeDisplay?
    let openControls: () -> Void

    func makeUIView(context: Context) -> OrbitSurface { OrbitSurface(orbit: orbit) }
    func updateUIView(_ view: OrbitSurface, context: Context) {
        view.configure(powered: powered, scrollable: scrollable, reflectionSpace: reflectionSpace,
                       fill: fill, openControls: openControls)
        view.setCharge(charge)
    }
}

@MainActor
final class OrbitSurface: UIView, UIGestureRecognizerDelegate {
    private let studio = A7Studio()
    private var sceneView = SCNView()
    private let orbit: A7Orbit
    private let drag = UIPanGestureRecognizer()
    private let magnify = UIPinchGestureRecognizer()
    private let shift = UIPanGestureRecognizer()
    private var openControls: (() -> Void)?
    private var scrollable = true
    private var reflectionSpace: CGFloat = 0
    private var fill: Float = 1
    private var charge: ChargeDisplay?
    /// 特效的当前亮度，向目标值渐变，用来淡入淡出。
    private var chargeStrength: Float = 0
    private var ticker: FrameTicker?
    private var lastTick: CFTimeInterval = 0
    private var viewport: CGRect { bounds.insetBy(dx: 0, dy: reflectionSpace) }

    init(orbit: A7Orbit) {
        self.orbit = orbit
        super.init(frame: .zero)
        isMultipleTouchEnabled = true
        setUpSceneView()
        orbit.surface = self
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(recover), name: UIApplication.willEnterForegroundNotification, object: nil)
        center.addObserver(self, selector: #selector(pause), name: UIApplication.didEnterBackgroundNotification, object: nil)
        drag.maximumNumberOfTouches = 1
        shift.minimumNumberOfTouches = 2
        shift.maximumNumberOfTouches = 2
        for g in [drag as UIGestureRecognizer, magnify, shift] {
            g.delegate = self
            g.addTarget(self, action: #selector(interact(_:)))
            addGestureRecognizer(g)
        }
        let reset = UITapGestureRecognizer(target: self, action: #selector(home))
        reset.numberOfTapsRequired = 2
        let open = UITapGestureRecognizer(target: self, action: #selector(topView))
        open.require(toFail: reset)
        addGestureRecognizer(reset)
        addGestureRecognizer(open)
        isAccessibilityElement = true
        accessibilityLabel = "爱玛 A7 Pro 三维车模"
        accessibilityHint = "左右滑动旋转，上下拖动调整高度，双指缩放或移动，双击复位"
        accessibilityTraits = [.adjustable, .button]
        accessibilityIdentifier = "A7.Orbit"
    }
    required init?(coder: NSCoder) { nil }

    private func setUpSceneView() {
        sceneView.backgroundColor = .clear
        sceneView.isOpaque = false
        sceneView.isUserInteractionEnabled = false
        sceneView.autoenablesDefaultLighting = false
        sceneView.antialiasingMode = .multisampling4X
        sceneView.preferredFramesPerSecond = 60
        sceneView.scene = studio.scene
        sceneView.pointOfView = studio.camera
        insertSubview(sceneView, at: 0)
    }

    /// 退到后台时结束进行中的拖动和动画，避免回来后状态卡在“正在移动”。
    @objc private func pause() {
        for g in gestureRecognizers ?? [] { g.isEnabled = false; g.isEnabled = true }
        orbit.settle()
    }

    /// 回到前台时重建渲染视图：App 被小组件或控制中心在后台唤起时，Metal 渲染可能停在失效状态。
    @objc private func recover() {
        pause()
        if window != nil { orbit.surface = self }
        sceneView.removeFromSuperview()
        sceneView = SCNView()
        setUpSceneView()
        setNeedsLayout()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        // 从其他页面返回或重新显示时，重新认领相机并刷新一次画面。
        if window != nil {
            orbit.surface = self
            redraw()
        }
        updateTicker()
    }

    func setCharge(_ next: ChargeDisplay?) {
        guard next != charge else { return }
        // 淡出期间保留最后的电量。
        if let next { studioLevel = next.level }
        charge = next
        updateTicker()
    }
    private var studioLevel: Float = 0.6

    /// 只在充电或淡出时逐帧刷新，其余时间保持按需绘制。
    private func updateTicker() {
        let active = window != nil && (charge != nil || chargeStrength > 0)
        guard active else {
            ticker?.stop()
            ticker = nil
            return
        }
        guard ticker == nil else { return }
        lastTick = 0
        ticker = FrameTicker { [weak self] time in self?.step(time) }
    }

    private func step(_ time: CFTimeInterval) {
        let elapsed = lastTick == 0 ? 0 : Float(min(0.1, time - lastTick))
        lastTick = time
        let goal: Float = charge == nil ? 0 : 1
        let change = elapsed / 1.3
        chargeStrength = goal > chargeStrength ? min(goal, chargeStrength + change) : max(goal, chargeStrength - change)
        let still = UIAccessibility.isReduceMotionEnabled
        let ease = chargeStrength * chargeStrength * (3 - 2 * chargeStrength)
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0
        SCNTransaction.disableActions = true
        studio.charge.update(level: studioLevel, strength: ease, flow: still || charge?.full == true ? 0 : 1,
                             time: still ? 0 : time)
        SCNTransaction.commit()
        sceneView.setNeedsDisplay()
        if charge == nil && chargeStrength == 0 { updateTicker() }
    }

    func configure(powered: Bool, scrollable: Bool, reflectionSpace: CGFloat, fill: Float,
                   openControls: @escaping () -> Void) {
        self.openControls = openControls
        self.scrollable = scrollable
        if self.fill != fill {
            self.fill = fill
            redraw()
        }
        if self.reflectionSpace != reflectionSpace {
            self.reflectionSpace = reflectionSpace
            setNeedsLayout()
        }
        studio.setPowered(powered)
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        // 首页两侧留出滚动区，不让双指识别器延迟列表的单指滚动。
        let inset = scrollable ? min(36, viewport.width * 0.09) : 0
        return viewport.insetBy(dx: inset, dy: 0).contains(point)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        sceneView.frame = bounds
        redraw()
    }

    func redraw() {
        guard viewport.width > 1 && viewport.height > 1 else { return }
        let p = StudioProjection(orbit.preview, size: viewport.size, fill: fill)
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0
        SCNTransaction.disableActions = true
        studio.camera.simdPosition = p.target + p.viewDirection * p.distance
        // 用世界坐标的竖直方向固定地平线，避免绕到背面或俯视时翻滚。
        studio.camera.simdOrientation = simd_quatf(simd_float3x3(columns: (p.right,p.up,p.viewDirection)))
        studio.camera.camera?.fieldOfView = 2 * atan(bounds.height / (2 * CGFloat(p.focal))) * 180 / .pi
        SCNTransaction.commit()
        sceneView.setNeedsDisplay()
    }

    @objc private func home() { orbit.go(to: A7Pose()) }
    @objc private func topView() { if !orbit.moving { openControls?() } }

    override func accessibilityIncrement() { turn(by: 0.6) }
    override func accessibilityDecrement() { turn(by: -0.6) }
    override func accessibilityActivate() -> Bool { home(); return true }

    private func turn(by amount: Float) {
        var p = orbit.preview
        p.yaw += amount
        orbit.go(to: p)
    }

    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        if gesture === drag, scrollable {
            // 车体外侧的纵向滑动保留给首页滚动。
            let location = drag.location(in: self)
            let v = drag.velocity(in: self)
            if abs(v.y) > abs(v.x), !viewport.insetBy(dx: viewport.width*0.12, dy: viewport.height*0.18).contains(location) {
                return false
            }
        }
        return true
    }

    func gestureRecognizer(_ gesture: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        (gesture === shift && other === magnify) || (gesture === magnify && other === shift)
    }

    func gestureRecognizer(_ gesture: UIGestureRecognizer,
                           shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        gesture === drag && other.view is UIScrollView
    }

    @objc private func interact(_ gesture: UIGestureRecognizer) {
        if gesture.state == .began { orbit.begin() }
        if gesture.state == .began || gesture.state == .changed {
            var pose = orbit.preview
            if let recognizer = gesture as? UIPanGestureRecognizer {
                let delta = recognizer.translation(in: self)
                recognizer.setTranslation(.zero, in: self)
                let dx = Float(delta.x / max(1, bounds.width))
                let dy = Float(delta.y / max(1, viewport.height))
                if recognizer === drag {
                    pose.yaw -= dx * 4.6
                    pose.pitch = min(1.30,max(0.025,pose.pitch + dy * 1.78))
                } else {
                    pose.shift += SIMD2<Float>(dx,dy)
                }
            } else {
                pose.zoom = max(0.76,min(2.65,pose.zoom * Float(magnify.scale)))
                magnify.scale = 1
            }
            let limit = min(0.55, 0.13 + max(0,pose.zoom-1) * 0.38)
            pose.shift = simd_clamp(pose.shift, .init(repeating: -limit), .init(repeating: limit))
            orbit.show(pose)
        } else if orbit.moving {
            if [drag as UIGestureRecognizer, magnify, shift].contains(where: { $0.state == .began || $0.state == .changed }) {
                return
            }
            let velocity = Float(drag.velocity(in: self).x / max(1,bounds.width))
            if gesture === drag, gesture.state == .ended, abs(velocity) > 0.38, !UIAccessibility.isReduceMotionEnabled {
                var target = orbit.preview
                target.yaw -= min(0.48, max(-0.48, velocity * 0.22))
                orbit.go(to: target, duration: 0.20, coasting: true)
            } else { orbit.finish() }
        }
    }
}
