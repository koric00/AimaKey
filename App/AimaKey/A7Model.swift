import SceneKit
import UIKit
import simd

/// 米制坐标。X 轴从前轮指向后轮，Y 轴竖直，地面为 y = 0。
@MainActor
final class A7Model {
    typealias V = SIMD3<Float>
    private let root = SCNNode()
    let yellow = finish(0xFFBE00, 0.285, 0.09)
    let black = finish(0x1B1B1D, 0.48, 0.06)
    let rubber = finish(0x202021, 0.83, 0.0)
    let graphite = finish(0x303033, 0.55, 0.12)
    let silver = finish(0xD6D4CE, 0.38, 0.75)
    let chrome = finish(0xF2F3F5, 0.225, 0.92)
    let glass = finish(0x121517, 0.185, 0.40)
    let white = finish(0xEAE9E6, 0.44, 0.05)
    let red = finish(0xCC1110, 0.33, 0.18)
    let amber = finish(0xDF7306, 0.32, 0.09)
    let lamp = finish(0xBCBFC2, 0.16, 0.65)
    let tailLamp = finish(0x950709, 0.19, 0.34)
    let leather = finish(0x302F31, 0.76, 0.0)

    private static func finish(_ color: Int, _ roughness: CGFloat, _ metal: CGFloat) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = UIColor(red: CGFloat(color >> 16)/255,
                                     green: CGFloat((color >> 8) & 255)/255,
                                     blue: CGFloat(color & 255)/255, alpha: 1)
        m.roughness.contents = roughness
        m.metalness.contents = metal
        m.shaderModifiers = [.fragment: studioFinish]
        return m
    }

    func assemble() -> SCNNode {
        yellow.clearCoat.contents = 0.34
        yellow.clearCoatRoughness.contents = 0.20
        finishSaddle()
        buildWheels()
        buildChassis()
        buildFront()
        buildTail()
        // 合并共用材质的静态零件，避免逐个提交螺栓、胎纹和辐条。
        lamp.name = "frontLamp"
        tailLamp.name = "rearLamp"
        return root.flattenedClone()
    }

    @discardableResult
    func add(_ geometry: SCNGeometry, _ mat: SCNMaterial) -> SCNNode {
        geometry.firstMaterial = mat
        let node = SCNNode(geometry: geometry)
        root.addChildNode(node)
        return node
    }

    @discardableResult
    func box(_ center: V, _ size: V, _ radius: Float, _ mat: SCNMaterial) -> SCNNode {
        let b = SCNBox(width: CGFloat(size.x), height: CGFloat(size.y), length: CGFloat(size.z),
                       chamferRadius: CGFloat(min(radius, size.min() * 0.499)))
        b.chamferSegmentCount = 3
        let node = add(b, mat)
        node.simdPosition = center
        return node
    }

    @discardableResult
    func oval(_ center: V, _ size: V, _ mat: SCNMaterial) -> SCNNode {
        let sphere = SCNSphere(radius: 0.5)
        sphere.segmentCount = 20
        let node = add(sphere, mat)
        node.simdScale = size
        node.simdPosition = center
        return node
    }

    @discardableResult
    func rod(_ a: V, _ b: V, _ radius: Float, _ mat: SCNMaterial) -> SCNNode {
        let height = max(1e-6, simd_distance(a, b))
        let cylinder = SCNCylinder(radius: CGFloat(radius), height: CGFloat(height))
        cylinder.radialSegmentCount = radius < 0.008 ? 10 : (radius < 0.04 ? 18 : 44)
        let node = add(cylinder, mat)
        node.simdPosition = (a + b) / 2
        if height > 1e-6 { node.simdOrientation = simd_quatf(from: V(0, 1, 0), to: (b - a) / height) }
        return node
    }

    @discardableResult
    func tube(_ points: [V], _ radius: Float, _ mat: SCNMaterial) -> SCNNode {
        guard points.count > 1 else { return SCNNode() }
        let count = radius > 0.006 ? 12 : 7
        var vertices = [V](), indices = [Int]()
        var normal = V(0, 0, 1)
        for i in points.indices {
            let dir = points[min(points.count - 1, i + 1)] - points[max(0, i - 1)]
            let tangent = simd_length_squared(dir) > 1e-12 ? simd_normalize(dir) : V(1, 0, 0)
            if abs(simd_dot(normal, tangent)) > 0.98 {
                normal = abs(tangent.y) < 0.8 ? V(0, 1, 0) : V(1, 0, 0)
            }
            let side = simd_normalize(simd_cross(tangent, normal))
            normal = simd_cross(side, tangent)
            for j in 0..<count {
                let a = Float(j) * 2 * .pi / Float(count)
                vertices.append(points[i] + radius * (normal * cos(a) + side * sin(a)))
                if i > 0 {
                    let n = i * count + j, m = i * count + (j + 1) % count
                    indices += [n - count, m - count, n, n, m - count, m]
                }
            }
        }
        return mesh(vertices, indices, mat)
    }

    /// 一组水平超椭圆断面 (高度、前缘、后缘、半宽) 构成连续外壳。
    @discardableResult
    func hull(_ sections: [(Float,Float,Float,Float)], _ mat: SCNMaterial,
              power: Float = 0.55) -> SCNNode {
        let count = 40
        var vertices = [V](), indices = [Int]()
        func curve(_ f: Float) -> Float {
            abs(f) < 0.00001 ? 0 : copysign(pow(abs(f), power), f)
        }
        for (i, section) in sections.enumerated() {
            let (y, x0, x1, w) = section
            for j in 0..<count {
                let angle = Float(j) * 2 * .pi / Float(count)
                let x = 0.5 * (x0 + x1 + (x1 - x0) * curve(cos(angle)))
                vertices.append(V(x, y, w * curve(sin(angle))))
                if i > 0 {
                    let n = i * count + j, m = i * count + (j + 1) % count
                    indices += [n - count, n, m - count, n, m, m - count]
                }
            }
        }
        for offset in [0, vertices.count - count] where offset >= 0 {
            let base = vertices.count
            vertices += Array(vertices[offset..<(offset+count)])
            for j in 1..<(count-1) {
                indices += offset == 0 ? [base, base+j, base+j+1] : [base, base+j+1, base+j]
            }
        }
        return mesh(vertices, indices, mat)
    }

    @discardableResult
    func mesh(_ vertices: [V], _ indices: [Int], _ mat: SCNMaterial,
              uv: [SIMD2<Float>] = []) -> SCNNode {
        var normals = [V](repeating: .zero, count: vertices.count)
        for i in stride(from: 0, to: indices.count, by: 3) {
            let a = indices[i], b = indices[i+1], c = indices[i+2]
            let n = simd_cross(vertices[b]-vertices[a], vertices[c]-vertices[a])
            if simd_length_squared(n) > 1e-22 {
                let unit = simd_normalize(n)
                normals[a] += unit
                normals[b] += unit
                normals[c] += unit
            }
        }
        let v = SCNGeometrySource(vertices: vertices.map { SCNVector3($0) })
        let n = SCNGeometrySource(normals: normals.map {
            SCNVector3(simd_length_squared($0) > 1e-12 ? simd_normalize($0) : V(0, 1, 0))
        })
        var sources = [v, n]
        if uv.count == vertices.count {
            sources.append(SCNGeometrySource(textureCoordinates: uv.map {
                CGPoint(x: CGFloat($0.x), y: CGFloat($0.y))
            }))
        }
        let faces = SCNGeometryElement(indices: indices.map { UInt32($0) }, primitiveType: .triangles)
        return add(SCNGeometry(sources: sources, elements: [faces]), mat)
    }

    @discardableResult
    func panel(_ points: [V], _ thickness: Float, _ bevel: Float, _ mat: SCNMaterial) -> SCNNode {
        guard let p = points.first else { return SCNNode() }
        let path = UIBezierPath()
        // 使用毫米构造路径，保留小倒角和折线的精度。
        for (i, point) in points.enumerated() {
            let end = CGPoint(x: CGFloat(point.x * 1000), y: CGFloat(point.y * 1000))
            if i == 0 { path.move(to: end) } else { path.addLine(to: end) }
        }
        path.close()
        let shape = SCNShape(path: path, extrusionDepth: CGFloat(thickness * 1000))
        shape.chamferRadius = CGFloat(min(bevel, thickness * 0.49) * 1000)
        let node = add(shape, mat)
        node.simdScale = V(repeating: 0.001)
        node.simdPosition.z = p.z
        return node
    }

    @discardableResult
    func decal(_ image: UIImage, _ corners: [V]) -> SCNNode {
        let m = Self.finish(0xFFFFFF, 0.44, 0.05)
        m.diffuse.contents = image
        m.diffuse.mipFilter = .linear
        m.diffuse.maxAnisotropy = 8
        m.isDoubleSided = true
        m.writesToDepthBuffer = false
        m.transparencyMode = .aOne
        m.blendMode = .alpha
        let result = mesh(corners, [0, 2, 1, 0, 3, 2], m,
                          uv: [.init(0,0), .init(1,0), .init(1,1), .init(0,1)])
        result.renderingOrder = 3
        return result
    }
}
