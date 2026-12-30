import SceneKit
import UIKit

/// 车和棚灯不动，仅相机绕车。静止时不持续刷新 Metal 画面。
@MainActor
final class A7Studio {
    let scene = SCNScene()
    let camera = SCNNode()
    private var lights = [SCNMaterial]()
    private var powered: Bool?
    private(set) lazy var charge = A7ChargeEffect(in: scene)

    init() {
        let lens = SCNCamera()
        lens.zNear = 0.75
        lens.zFar = 17
        lens.screenSpaceAmbientOcclusionIntensity = 1.48
        lens.screenSpaceAmbientOcclusionRadius = 0.136
        lens.screenSpaceAmbientOcclusionBias = 0.0014
        lens.screenSpaceAmbientOcclusionDepthThreshold = 0.032
        lens.screenSpaceAmbientOcclusionNormalThreshold = 0.32
        lens.projectionDirection = .vertical
        camera.camera = lens
        scene.rootNode.addChildNode(camera)
        let vehicle = A7Model().assemble()
        scene.rootNode.addChildNode(vehicle)
        for n in [vehicle] + vehicle.childNodes {
            for m in n.geometry?.materials ?? [] where m.name == "frontLamp" || m.name == "rearLamp" {
                lights.append(m)
            }
        }
        mirrorReflection(of: vehicle)
        setPowered(false)

        scene.lightingEnvironment.contents = Self.softboxes
        scene.lightingEnvironment.intensity = 1.61
        studioLight(-3.3, 5.5, 3.8, 940, UIColor(red: 1, green: 0.98, blue: 0.95, alpha: 1), key: true)
        studioLight(1.5, 3.85, -4, 510, UIColor(red: 0.94, green: 0.97, blue: 1, alpha: 1))
        studioLight(4.5, 0.8, 3.6, 220, .white)
        floor()
    }

    func setPowered(_ on: Bool) {
        guard on != powered else { return }
        powered = on
        for m in lights {
            m.emission.contents = m.name == "frontLamp" ? UIColor(white: on ? 1 : 0.65, alpha: 1) :
                UIColor(red: on ? 1 : 0.34, green: on ? 0.08 : 0.01, blue: 0.02, alpha: 1)
        }
    }

    private func studioLight(_ x: Float, _ y: Float, _ z: Float, _ power: CGFloat, _ color: UIColor, key: Bool = false) {
        let node = SCNNode()
        let lamp = SCNLight()
        lamp.type = .directional
        lamp.intensity = power
        lamp.color = color
        if key {
            lamp.castsShadow = true
            lamp.automaticallyAdjustsShadowProjection = false
            lamp.orthographicScale = 1.26
            lamp.zNear = 4
            lamp.zFar = 10
            lamp.shadowMapSize = CGSize(width: 1536, height: 1536)
            lamp.shadowSampleCount = 12
            lamp.shadowRadius = 9
            lamp.shadowBias = 1.6
            lamp.shadowColor = UIColor.black.withAlphaComponent(0.68)
        }
        node.light = lamp
        node.simdPosition = .init(x,y,z)
        node.look(at: SCNVector3(0, 0.57, 0))
        scene.rootNode.addChildNode(node)
    }

    /// 沿地面镜像一辆半透明的车当倒影。共用几何体和材质，开关灯时倒影一起变。
    private func mirrorReflection(of vehicle: SCNNode) {
        let mirror = vehicle.clone()
        mirror.simdScale = SIMD3(vehicle.simdScale.x, -vehicle.simdScale.y, vehicle.simdScale.z)
        mirror.simdPosition = SIMD3(vehicle.simdPosition.x, -vehicle.simdPosition.y, vehicle.simdPosition.z)
        mirror.opacity = 0.11
        mirror.enumerateHierarchy { node, _ in node.castsShadow = false }
        scene.rootNode.addChildNode(mirror)
    }

    private func floor() {
        let stage = SCNFloor()
        // 透明地面上 SCNFloor 的倒影不会显示，倒影改由 mirrorReflection 的镜像车绘制。
        stage.reflectivity = 0
        let m = SCNMaterial()
        m.lightingModel = .constant
        // 地面本身透明，只留倒影和阴影光斑，让外层的地面光（横屏延伸到菜单后面）透上来。
        m.diffuse.contents = UIColor.clear
        m.blendMode = .alpha
        stage.firstMaterial = m
        let ground = SCNNode(geometry: stage)
        ground.castsShadow = false
        ground.position.y = -0.004
        scene.rootNode.addChildNode(ground)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.preferredRange = .standard
        // 阴影的颜色和透明度直接绘制到同一张 sRGB 纹理，避免模板图被当成白色发光面。
        let shadow = UIGraphicsImageRenderer(size: CGSize(width: 768,height:512), format: format).image { ctx in
            let cg = ctx.cgContext
            func ellipse(_ x: CGFloat, _ width: CGFloat, _ depth: CGFloat, _ brightness: CGFloat, _ opacity: CGFloat) {
                let colors = [1.0,0.84,0.47,0.12,0.0].map {
                    UIColor(red: brightness, green: brightness, blue: brightness, alpha: opacity * $0).cgColor
                }
                guard let ramp = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                             colors: colors as CFArray, locations: [0,0.21,0.47,0.76,1]) else { return }
                cg.saveGState()
                cg.translateBy(x: 384 + x * 160, y: 256)
                cg.scaleBy(x: width * 80, y: depth * 80)
                cg.drawRadialGradient(ramp, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1, options: [])
                cg.restoreGState()
            }
            // 车下的亮地面由界面层的 StageLight 绘制（铺满整屏，没有舞台边界），这里只留接触阴影。
            ellipse(0.136, 2.24, 1.18, 0, 0.81)
            ellipse(0, 2.04, 0.60, 0, 0.86)
            for x in [-0.635, 0.635] {
                ellipse(x, 0.77, 0.46, 0, 0.92)
                ellipse(x, 0.35, 0.19, 0, 1)
            }
        }
        let g = SCNPlane(width: 4.8, height: 3.2)
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = shadow
        material.transparencyMode = .aOne
        material.writesToDepthBuffer = false
        g.firstMaterial = material
        let n = SCNNode(geometry: g)
        n.castsShadow = false
        n.eulerAngles.x = -.pi/2
        n.position.y = -0.001
        n.renderingOrder = 1
        scene.rootNode.addChildNode(n)
    }

    // 一张小型经纬度环境图，形成车漆、轮毂和后视镜上连续的灯箱反射。
    private static let softboxes: UIImage = {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: CGSize(width: 512, height: 256), format: format).image { ctx in
            let cg = ctx.cgContext
            cg.scaleBy(x: 2.0 / 3, y: 2.0 / 3)
            let palette = [0.82,0.4,0.17,0.07,0.27].map { UIColor(white: $0, alpha: 1).cgColor }
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceGray(), colors: palette as CFArray,
                                         locations: [0,0.19,0.44,0.54,1]) {
                cg.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0,y:384), options: [])
            }
            cg.setFillColor(UIColor.white.cgColor)
            for r in [CGRect(x: 21,y: 72,width: 150,height: 42), CGRect(x: 183,y: 20,width: 310,height: 26),
                      CGRect(x: 280,y: 92,width: 24,height: 109), CGRect(x: 411,y: 119,width: 152,height: 22),
                      CGRect(x: 592,y: 79,width: 115,height: 36), CGRect(x: 733,y: 109,width: 18,height: 79)] {
                cg.fill(r)
            }
        }
    }()
}
