import QuartzCore
import SceneKit
import simd
import UIKit

/// 展台上显示的充电状态。
struct ChargeDisplay: Equatable {
    /// 电量，0–100；还没查到时为 nil。
    var soc: Int?
    var preview = false
    var full: Bool { (soc ?? 0) >= 100 }
    var level: Float { Float(min(100, max(6, soc ?? 60))) / 100 }
}

/// 充电特效：座桶正面充电口插着充电枪，电流沿充电线流进充电口，再沿踏板饰条的光带往前充
/// （亮的长度对应电量），车底有呼吸光和扩散光圈。
/// 时间由外部驱动，不充电时节点隐藏，不增加绘制开销。
@MainActor
final class A7ChargeEffect {
    private typealias V = SIMD3<Float>
    private let bands = SCNNode()
    private let mirror: SCNNode
    private let glow: SCNNode
    private let bandMaterial = SCNMaterial()
    private let glowMaterial = SCNMaterial()
    private let portMaterial = SCNMaterial()
    private let cableMaterial: SCNMaterial
    private let cableGlowMaterial = SCNMaterial()
    /// 充电枪、充电线和充电口的光晕。
    private let charger = SCNNode()
    private let chargerMirror: SCNNode
    /// 充电口中心，在座桶正面，朝向车头（-X）。
    static let port = SIMD3<Float>(0.034, 0.470, 0)

    init(in scene: SCNScene) {
        Self.prepare(bandMaterial, shader: Self.bandShader)
        bandMaterial.isDoubleSided = true
        for side: Float in [-1, 1] {
            let node = SCNNode(geometry: Self.ribbon(side: side))
            node.geometry?.firstMaterial = bandMaterial
            bands.addChildNode(node)
        }
        // 倒影里也有同样的光带。
        mirror = bands.clone()
        mirror.simdScale = V(1, -1, 1)
        mirror.opacity = 0.3

        Self.prepare(glowMaterial, shader: Self.glowShader)
        let plane = SCNPlane(width: 2.9, height: 1.9)
        plane.firstMaterial = glowMaterial
        glow = SCNNode(geometry: plane)
        glow.eulerAngles.x = -.pi / 2
        glow.position = SCNVector3(0, 0.001, 0)
        glow.renderingOrder = 2

        Self.prepare(portMaterial, shader: Self.portShader)
        Self.prepare(cableGlowMaterial, shader: Self.cableGlowShader)
        cableMaterial = Self.cableFinish()
        charger.addChildNode(Self.gun(led: Self.led))
        let halo = SCNPlane(width: 0.21, height: 0.21)
        halo.firstMaterial = portMaterial
        let haloNode = SCNNode(geometry: halo)
        haloNode.eulerAngles.y = -.pi / 2
        haloNode.simdPosition = Self.port + V(-0.002, 0, 0)
        haloNode.renderingOrder = 4
        haloNode.castsShadow = false
        charger.addChildNode(haloNode)
        let cable = SCNNode(geometry: Self.sweep(Self.cablePath, radii: [0.0078], sides: 14))
        cable.geometry?.firstMaterial = cableMaterial
        cable.renderingOrder = 3
        charger.addChildNode(cable)
        let cableHalo = SCNNode(geometry: Self.sweep(Self.cablePath, radii: [0.022], sides: 14))
        cableHalo.geometry?.firstMaterial = cableGlowMaterial
        cableHalo.renderingOrder = 5
        cableHalo.castsShadow = false
        charger.addChildNode(cableHalo)
        chargerMirror = charger.clone()
        chargerMirror.simdScale = V(1, -1, 1)
        chargerMirror.enumerateHierarchy { node, _ in node.castsShadow = false }
        for node in [charger, chargerMirror] {
            node.isHidden = true
            scene.rootNode.addChildNode(node)
        }

        for node in [bands, mirror, glow] {
            node.castsShadow = false
            node.enumerateChildNodes { child, _ in
                child.castsShadow = false
                child.renderingOrder = 4
            }
            node.isHidden = true
            scene.rootNode.addChildNode(node)
        }
    }

    /// strength：整体亮度 0–1，用于淡入淡出。flow：流动部分的强度，充满或减弱动态效果时为 0。
    func update(level: Float, strength: Float, flow: Float, time: Double) {
        for node in [bands, mirror, glow, charger, chargerMirror] { node.isHidden = strength <= 0.001 }
        // 充电枪先从车头方向插进充电口，接上以后光效才亮起来。
        let insert = min(1, strength / 0.55)
        let plugged = 1 - (1 - insert) * (1 - insert)
        charger.opacity = CGFloat(min(1, insert * 1.6))
        chargerMirror.opacity = charger.opacity * 0.13
        for node in [charger, chargerMirror] { node.simdPosition = V(-0.13 * (1 - plugged), 0, 0) }
        let strength = max(0, (strength - 0.45) / 0.55)
        Self.led.emission.contents = UIColor(red: 0.12, green: 0.95, blue: 0.5, alpha: 1)
        Self.led.emission.intensity = CGFloat(strength) * (flow > 0 ? 0.75 + 0.45 * CGFloat(Float(0.5 + 0.5 * sin(time * 2 * .pi / 2.8))) : 1.1)
        let wave = Float(0.5 + 0.5 * sin(time * 2 * .pi / 2.8))
        let values: [String: Float] = [
            "level": level, "strength": strength, "flow": flow, "wave": wave,
            "phase": Float((time / 1.9).truncatingRemainder(dividingBy: 1)),
            "ring": Float((time / 3.6).truncatingRemainder(dividingBy: 1)),
        ]
        for (key, value) in values {
            bandMaterial.setValue(value, forKey: key)
            glowMaterial.setValue(value, forKey: key)
            portMaterial.setValue(value, forKey: key)
            cableMaterial.setValue(value, forKey: key)
            cableGlowMaterial.setValue(value, forKey: key)
        }
    }

    // MARK: 充电枪

    private static let led: SCNMaterial = {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = UIColor(red: 0.03, green: 0.12, blue: 0.07, alpha: 1)
        return m
    }()

    private static func finish(_ white: CGFloat, _ roughness: CGFloat, _ metal: CGFloat) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = UIColor(white: white, alpha: 1)
        m.roughness.contents = roughness
        m.metalness.contents = metal
        m.shaderModifiers = [.fragment: A7Model.studioFinish]
        return m
    }

    /// 枪头插进充电口，枪身水平伸出后向下弯成握把，末端接充电线。
    private static func gun(led: SCNMaterial) -> SCNNode {
        let node = SCNNode()
        let shell = finish(0.80, 0.34, 0.05), dark = finish(0.10, 0.50, 0.08), metal = finish(0.80, 0.30, 0.85)
        func part(_ points: [V], _ radii: [Float], _ m: SCNMaterial, flat: Float = 1) {
            let child = SCNNode(geometry: sweep(smooth(points), radii: radii, sides: 28, flat: flat))
            child.geometry?.firstMaterial = m
            node.addChildNode(child)
        }
        let y = port.y
        node.simdPosition.x = 0.018
        // 金属插头、黑色枪口、发光环。
        part([V(0.036, y, 0), V(0.014, y, 0)], [0.0165, 0.0165], metal)
        part([V(0.020, y, 0), V(0.018, y, 0), V(-0.004, y, 0), V(-0.008, y, 0)], [0.002, 0.0245, 0.0265, 0.024], dark)
        part([V(-0.006, y, 0), V(-0.0075, y, 0), V(-0.0125, y, 0), V(-0.014, y, 0)], [0.020, 0.0275, 0.0275, 0.020], led)
        // 浅色枪身和斜向下的握把。
        part([V(-0.012, y, 0), V(-0.015, y, 0), V(-0.036, y + 0.002, 0), V(-0.060, y + 0.001, 0), V(-0.078, y - 0.013, 0),
              V(-0.091, y - 0.040, 0), V(-0.106, y - 0.080, 0), V(-0.111, y - 0.094, 0), V(-0.112, y - 0.097, 0)],
             [0.016, 0.0235, 0.0265, 0.0255, 0.0220, 0.0178, 0.0170, 0.0162, 0.008], shell, flat: 0.80)
        // 顶部锁扣按键、扳机和线缆护套。
        part([V(-0.026, y + 0.0265, 0), V(-0.030, y + 0.0295, 0), V(-0.050, y + 0.0285, 0), V(-0.057, y + 0.0235, 0)],
             [0.003, 0.0060, 0.0060, 0.003], dark)
        part([V(-0.052, y - 0.022, 0), V(-0.062, y - 0.034, 0), V(-0.074, y - 0.052, 0)], [0.004, 0.0070, 0.004], dark)
        part([V(-0.109, y - 0.089, 0), V(-0.117, y - 0.110, 0), V(-0.123, y - 0.130, 0.001)], [0.0135, 0.0108, 0.0085], dark)
        return node
    }

    /// 充电线：从握把垂到踏板，越过左侧边沿落到地面，沿车尾方向延伸并淡出。u 从远端到枪。
    private static let cablePath: [V] = smooth([
        V(1.02, 0.009, 0.60), V(0.80, 0.009, 0.53), V(0.55, 0.009, 0.50), V(0.30, 0.009, 0.46), V(0.10, 0.009, 0.40),
        V(-0.02, 0.012, 0.335), V(-0.075, 0.050, 0.280), V(-0.095, 0.150, 0.248), V(-0.104, 0.255, 0.234),
        V(-0.106, 0.306, 0.212), V(-0.109, 0.316, 0.170), V(-0.114, 0.314, 0.105), V(-0.119, 0.314, 0.050),
        V(-0.117, 0.321, 0.014), V(-0.108, 0.338, 0.002), V(-0.102, 0.358, 0),
    ])

    private static func smooth(_ points: [V]) -> [V] {
        guard points.count > 2 else { return points }
        var line = [V]()
        for i in 0..<(points.count - 1) {
            let a = points[max(0, i - 1)], b = points[i], c = points[i + 1], d = points[min(points.count - 1, i + 2)]
            for k in 0..<6 {
                let t = Float(k) / 6
                // 向心参数化的切线，长短段相接时不会鼓包。
                let ab = max(1e-5, sqrt(simd_distance(a, b))), bc = max(1e-5, sqrt(simd_distance(b, c)))
                let cd = max(1e-5, sqrt(simd_distance(c, d)))
                let m1 = i == 0 ? c - b : (c - b) + bc * ((b - a) / ab - (c - a) / (ab + bc))
                let m2 = i == points.count - 2 ? c - b : (c - b) + bc * ((d - c) / cd - (d - b) / (bc + cd))
                let t2 = t * t, t3 = t2 * t
                let head = (2 * t3 - 3 * t2 + 1) * b + (t3 - 2 * t2 + t) * m1
                let tail = (3 * t2 - 2 * t3) * c + (t3 - t2) * m2
                line.append(head + tail)
            }
        }
        line.append(points[points.count - 1])
        return line
    }

    /// 沿路径扫出一根粗细可变的圆管，带法线和纹理坐标。
    private static func sweep(_ points: [V], radii: [Float], sides: Int, flat: Float = 1) -> SCNGeometry {
        var lengths: [Float] = [0]
        for i in 1..<points.count { lengths.append(lengths[i - 1] + simd_distance(points[i], points[i - 1])) }
        let total = max(1e-5, lengths[lengths.count - 1])
        func radius(_ i: Int) -> Float {
            guard radii.count > 1 else { return radii[0] }
            let f = Float(i) / Float(points.count - 1) * Float(radii.count - 1)
            let k = min(radii.count - 2, Int(f))
            return radii[k] + (radii[k + 1] - radii[k]) * (f - Float(k))
        }
        var vertices = [SCNVector3](), normals = [SCNVector3](), uv = [CGPoint](), indices = [UInt32]()
        var normal = V(0, 0, 1)
        for i in points.indices {
            let before = max(0, i - 1), after = min(points.count - 1, i + 1)
            let step = simd_distance(points[after], points[before])
            let tangent = (points[after] - points[before]) / max(1e-6, step)
            // 平行移动法线，管子转弯时不扭转。
            normal = simd_normalize(normal - tangent * simd_dot(normal, tangent))
            let side = simd_cross(tangent, normal)
            let slope = (radius(after) - radius(before)) / max(1e-6, step)
            for j in 0...sides {
                let angle = Float(j) / Float(sides) * 2 * .pi
                let out = normal * cos(angle) * flat + side * sin(angle)
                vertices.append(SCNVector3(points[i] + out * radius(i)))
                normals.append(SCNVector3(simd_normalize(simd_normalize(out) - tangent * slope)))
                uv.append(CGPoint(x: CGFloat(lengths[i] / total), y: CGFloat(j) / CGFloat(sides)))
                if i > 0 && j > 0 {
                    let n = UInt32(i * (sides + 1) + j), m = n - UInt32(sides + 1)
                    indices += [m - 1, m, n - 1, n - 1, m, n]
                }
            }
        }
        return SCNGeometry(sources: [SCNGeometrySource(vertices: vertices), SCNGeometrySource(normals: normals),
                                     SCNGeometrySource(textureCoordinates: uv)],
                           elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
    }

    private static func cableFinish() -> SCNMaterial {
        let m = finish(0.03, 0.78, 0.0)
        m.diffuse.contents = UIGraphicsImageRenderer(size: CGSize(width: 2, height: 2)).image {
            UIColor(white: 0.13, alpha: 1).setFill()
            $0.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
        }
        m.transparencyMode = .aOne
        m.blendMode = .alpha
        m.shaderModifiers = [.fragment: arguments + A7Model.studioFinish.replacingOccurrences(of: "#pragma body", with: "") + cableShader]
        return m
    }

    private static func prepare(_ m: SCNMaterial, shader: String) {
        m.lightingModel = .constant
        // 有贴图时着色器里才有纹理坐标。
        m.diffuse.contents = UIGraphicsImageRenderer(size: CGSize(width: 2, height: 2)).image {
            UIColor.white.setFill()
            $0.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
        }
        m.transparencyMode = .aOne
        m.blendMode = .alpha
        m.writesToDepthBuffer = false
        m.shaderModifiers = [.fragment: shader]
    }

    /// 贴在车身侧面的一条平面光带，u 从充电口下方沿踏板到车头，v 横跨光带。
    private static func ribbon(side: Float) -> SCNGeometry {
        let corners: [SIMD2<Float>] = [
            .init(0.022, 0.279), .init(-0.020, 0.279), .init(-0.080, 0.279), .init(-0.150, 0.279), .init(-0.213, 0.284),
            .init(-0.250, 0.316), .init(-0.270, 0.364), .init(-0.290, 0.470), .init(-0.307, 0.529), .init(-0.352, 0.592),
        ]
        // 用 Catmull-Rom 把折线补成平滑曲线。
        var line = [SIMD2<Float>]()
        for i in 0..<(corners.count - 1) {
            let a = corners[max(0, i - 1)], b = corners[i], c = corners[i + 1], d = corners[min(corners.count - 1, i + 2)]
            for k in 0..<8 {
                let t = Float(k) / 8, t2 = t * t, t3 = t2 * t
                let linear = 2 * b + (c - a) * t
                let square = (2 * a - 5 * b + 4 * c - d) * t2
                let cubic = (3 * b - a - 3 * c + d) * t3
                line.append(0.5 * (linear + square + cubic))
            }
        }
        line.append(corners[corners.count - 1])
        var lengths: [Float] = [0]
        for i in 1..<line.count { lengths.append(lengths[i - 1] + simd_distance(line[i], line[i - 1])) }
        let total = lengths[lengths.count - 1], half: Float = 0.036
        var vertices = [SCNVector3](), uv = [CGPoint](), indices = [UInt32]()
        for i in line.indices {
            let tangent = simd_normalize(line[min(line.count - 1, i + 1)] - line[max(0, i - 1)])
            let across = SIMD2(-tangent.y, tangent.x) * half
            for s: Float in [-1, 1] {
                let p = line[i] + across * s
                vertices.append(SCNVector3(p.x, p.y, side * 0.2085))
                uv.append(CGPoint(x: CGFloat(lengths[i] / total), y: CGFloat(0.5 + s * 0.5)))
            }
            if i > 0 {
                let n = UInt32(i * 2)
                indices += [n - 2, n - 1, n, n, n - 1, n + 1]
            }
        }
        return SCNGeometry(sources: [SCNGeometrySource(vertices: vertices), SCNGeometrySource(textureCoordinates: uv)],
                           elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
    }

    private static let arguments = """
    #pragma arguments
    float level;
    float strength;
    float flow;
    float wave;
    float phase;
    float ring;
    #pragma transparent
    #pragma body

    """

    private static let bandShader = arguments + """
    {
        float u = _surface.diffuseTexcoord.x;
        float v = _surface.diffuseTexcoord.y * 2.0 - 1.0;
        float rim = 1.0 - v*v;
        float core = exp(-v*v*90.0);
        float halo = exp(-v*v*7.0) * rim;
        float ends = smoothstep(0.0,0.05,u) * (1.0 - smoothstep(0.96,1.0,u));
        float filled = 1.0 - smoothstep(level-0.012,level+0.012,u);
        // 光头从充电口一侧往前跑，后面拖着渐暗的尾巴。
        float d = fract(phase - u*1.3 + 2.0);
        float comet = exp(-d*6.0) * smoothstep(0.0,0.05,d) * flow;
        // 当前电量位置的亮点。
        float tip = exp(-pow((u-level)/0.018,2.0)) * exp(-v*v*22.0) * (0.45+0.55*wave) * flow;
        float a = core*(0.12 + filled*(0.58 + 0.12*wave)) + halo*(0.03 + filled*(0.20 + 0.10*wave))
                + comet*filled*(core*0.9 + halo*0.65) + tip;
        a = saturate(a) * ends * strength;
        float3 tint = mix(float3(0.10,0.92,0.46), float3(0.86,1.0,0.92), saturate(core*comet*1.3*filled + tip*0.8));
        _output.color = float4(tint*a, a);
    }
    """

    /// 充电线本体：远端淡出，绿色电流一段段流向枪。
    private static let cableShader = """

    {
        float u = _surface.diffuseTexcoord.x;
        float d = fract(phase - u*5.0 + 6.0);
        float pulse = exp(-d*9.0) * smoothstep(0.0,0.05,d) * flow * strength;
        float fade = smoothstep(0.0,0.34,u);
        float3 lit = _output.color.rgb*0.55 + float3(0.22,1.0,0.58) * pulse*1.1;
        _output.color = float4(lit*fade, fade);
    }
    """

    private static let cableGlowShader = arguments + """
    {
        float u = _surface.diffuseTexcoord.x;
        float facing = saturate(dot(normalize(_surface.normal), normalize(_surface.view)));
        float d = fract(phase - u*5.0 + 6.0);
        float pulse = exp(-d*8.0) * smoothstep(0.0,0.06,d) * flow;
        float a = pow(facing,2.6) * (0.015 + 0.50*pulse) * smoothstep(0.05,0.40,u) * strength;
        _output.color = float4(float3(0.12,0.92,0.48)*a, a);
    }
    """

    /// 充电口周围映在座桶上的光。
    private static let portShader = arguments + """
    {
        float2 p = _surface.diffuseTexcoord * 2.0 - 1.0;
        float r = length(p);
        float a = exp(-r*r*6.0) * (0.50 + 0.30*wave) * (1.0-smoothstep(0.65,1.0,r)) * strength;
        _output.color = float4(float3(0.14,0.94,0.50)*a, a);
    }
    """

    private static let glowShader = arguments + """
    {
        float2 p = _surface.diffuseTexcoord * 2.0 - 1.0;
        float r = length(p);
        float edge = 1.0 - smoothstep(0.62,1.0,r);
        float a = exp(-r*r*5.5) * (0.15 + 0.10*wave);
        for (int i = 0; i < 2; i++) {
            float t = fract(ring + float(i)*0.5);
            float w = (r - 0.24 - t*0.56) * (24.0 - 8.0*t);
            a += exp(-w*w) * 0.17 * smoothstep(0.0,0.2,t) * (1.0-t) * flow;
        }
        a = saturate(a) * edge * strength;
        _output.color = float4(float3(0.12,0.88,0.47)*a, a);
    }
    """
}

/// CADisplayLink 会强引用目标，用这个中间对象避免循环引用。
final class FrameTicker: NSObject {
    private var link: CADisplayLink?
    private let tick: @MainActor (CFTimeInterval) -> Void

    @MainActor
    init(tick: @escaping @MainActor (CFTimeInterval) -> Void) {
        self.tick = tick
        super.init()
        let link = CADisplayLink(target: self, selector: #selector(step))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 24, maximum: 60, preferred: 30)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @MainActor @objc private func step(_ link: CADisplayLink) { tick(link.targetTimestamp) }
    @MainActor func stop() { link?.invalidate(); link = nil }
}
