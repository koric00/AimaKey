import SceneKit
import UIKit
import simd

@MainActor
extension A7Model {
    // 按纵向切片造型。每片给出 x、下沿、上沿和半宽。
    private typealias Slice = (x: Float, low: Float, high: Float, width: Float)

    func buildTail() {
        tailLoft([
            (0.045, 0.298, 0.564, 0.079), (0.051, 0.296, 0.57, 0.108),
            (0.073, 0.294, 0.58, 0.14), (0.112, 0.294, 0.597, 0.15),
            (0.195, 0.294, 0.632, 0.163), (0.289, 0.294, 0.673, 0.167),
            (0.349, 0.301, 0.694, 0.165), (0.413, 0.369, 0.704, 0.162),
            (0.475, 0.462, 0.714, 0.159), (0.53, 0.507, 0.723, 0.155),
            (0.605, 0.516, 0.732, 0.156), (0.686, 0.518, 0.734, 0.152),
            (0.747, 0.524, 0.73, 0.142), (0.776, 0.538, 0.714, 0.13),
            (0.793, 0.565, 0.68, 0.116), (0.802, 0.591, 0.642, 0.091)
        ], black, exponent: 0.41)

        // 尾壳下部向挡泥板收束，在轮拱上方形成独立的后包围。
        hull([
            (0.508, 0.658, 0.753, 0.101), (0.521, 0.64, 0.778, 0.118),
            (0.553, 0.648, 0.804, 0.135), (0.574, 0.662, 0.817, 0.139),
            (0.587, 0.675, 0.818, 0.138), (0.605, 0.686, 0.811, 0.131),
            (0.628, 0.698, 0.79, 0.126), (0.642, 0.713, 0.783, 0.112)
        ], graphite, power: 0.48)

        // 坐桶前端的铰链和检修盖。
        box(V(0.048, 0.557, 0), V(0.028, 0.035, 0.138), 0.012, rubber)
        rod(V(0.04, 0.559, -0.05), V(0.04, 0.559, 0.05), 0.01, black)
        box(V(0.048, 0.47, 0), V(0.022, 0.048, 0.074), 0.01, rubber)
        box(V(0.041, 0.47, 0), V(0.015, 0.033, 0.061), 0.007, black)
        box(V(0.034, 0.465, 0), V(0.003, 0.004, 0.044), 0.001, graphite)

        tailLoft([
            (0.036, 0.573, 0.579, 0.071), (0.051, 0.566, 0.588, 0.119),
            (0.102, 0.58, 0.61, 0.151), (0.2, 0.621, 0.65, 0.162),
            (0.32, 0.67, 0.702, 0.168), (0.48, 0.694, 0.723, 0.173),
            (0.65, 0.709, 0.742, 0.167), (0.738, 0.71, 0.738, 0.143),
            (0.773, 0.713, 0.733, 0.119), (0.791, 0.714, 0.724, 0.086)
        ], black, exponent: 0.36)
        let saddle: [Slice] = [
            (0.025, 0.602, 0.617, 0.025), (0.03, 0.584, 0.652, 0.082),
            (0.044, 0.578, 0.697, 0.126), (0.077, 0.585, 0.75, 0.152),
            (0.122, 0.605, 0.781, 0.161), (0.188, 0.633, 0.791, 0.163),
            (0.29, 0.676, 0.795, 0.169), (0.369, 0.696, 0.799, 0.177),
            (0.481, 0.708, 0.809, 0.185), (0.59, 0.721, 0.823, 0.183),
            (0.675, 0.728, 0.831, 0.174), (0.717, 0.73, 0.828, 0.159),
            (0.753, 0.729, 0.812, 0.141), (0.777, 0.727, 0.783, 0.117),
            (0.791, 0.728, 0.756, 0.084), (0.795, 0.732, 0.742, 0.041)
        ]
        tailLoft(saddle, leather, exponent: 0.51, cushion: true)
        for side: Float in [-1, 1] {
            tailFairing(side)
            for y: Float in [0.363, 0.408, 0.453] {
                let x = 0.172 + (y - 0.363) * 0.36
                panel([V(x - 0.066, y - 0.006, side * 0.164),
                       V(x + 0.028, y + 0.008, side * 0.164),
                       V(x + 0.028, y - 0.003, side * 0.164)], 0.012, 0.002, rubber)
            }
        }
        tailOptics()
    }

    // 软包的横截面上窄下宽。沿着相同曲线走双线，避免缝线浮离表面。
    private func tailLoft(_ slices: [Slice], _ material: SCNMaterial, exponent: Float, cushion: Bool = false) {
        let n = cushion ? 48 : 32
        var vertices: [V] = [], triangles: [Int] = []
        var seams = [[V]](repeating: [], count: 4)
        func signedPower(_ x: Float) -> Float { abs(x) < 1e-5 ? 0 : copysign(pow(abs(x), exponent), x) }
        for i in 0...((slices.count - 1) * 4) {
            let section = i / 4
            func sample(_ index: Int) -> V {
                let s = slices[min(slices.count - 1, max(index, 0))]
                return V(s.low, s.high, s.width)
            }
            let t = Float(i % 4) / 4
            let a = sample(section), b = sample(section + 1)
            let m = (b - sample(section - 1)) * 0.5
            let p = (sample(section + 2) - a) * 0.5
            let x0 = slices[section].x
            let x1 = slices[min(section + 1, slices.count - 1)].x
            let dx0 = min(x1 - x0, (x1 - slices[max(section - 1, 0)].x) * 0.5)
            let dx1 = min(x1 - x0, (slices[min(section + 2, slices.count - 1)].x - x0) * 0.5)
            let ease = t * t * (3 - 2 * t)
            let base = a + (b - a) * ease
            let shape = base + (m * (1 - t) - p * t) * (t * (1 - t))
            let x = x0 + (x1 - x0) * ease + (dx0 * (1 - t) - dx1 * t) * (t * (1 - t))
            func vertex(_ angle: Float) -> V {
                let h = (signedPower(cos(angle)) + 1) / 2
                let taper: Float = cushion ? 1 - h * h * 0.15 : 1
                return V(x, shape.x + (shape.y - shape.x) * h, shape.z * signedPower(sin(angle)) * taper)
            }
            let offset = vertices.count
            for j in 0..<n {
                vertices.append(vertex(Float(j) * 2 * .pi / Float(n)))
                if i > 0 {
                    let k = offset + j, l = offset + (j + 1) % n
                    triangles += [k - n, l - n, k, k, l - n, l]
                }
            }
            if cushion && x >= 0.29 && x <= 0.753 {
                let fraction = max(0, min(1, (x - 0.29) / 0.165))
                let arc = 2.55 - 1.88 * sqrt(fraction * (2 - fraction))
                for j in 0..<4 {
                    let side: Float = j < 2 ? -1 : 1
                    let point = vertex((arc + Float(j % 2) * 0.085) * side)
                    seams[j].append(point + V(0, 0.00035, side * 0.00035))
                }
            }
        }
        let end = vertices.count - n
        for edge in [0, end] {
            let first = vertices.count
            vertices += Array(vertices[edge..<(edge + n)])
            for j in 1..<(n - 1) {
                triangles += edge == 0 ? [first, first + j + 1, first + j] : [first, first + j, first + j + 1]
            }
        }
        let uv: [SIMD2<Float>] = cushion ? vertices.indices.map {
            let j = $0 % n
            return SIMD2(vertices[$0].x / 0.8, Float(min(j, n - j)) * 2 / Float(n))
        } : []
        mesh(vertices, triangles, material, uv: uv)
        if cushion {
            for j in 0...1 {
                let left = seams[j], right = seams[j + 2]
                let tip = V(0.768 + Float(j) * 0.003, 0.794 - Float(j) * 0.002, 0)
                tube(left + [tip] + right.reversed(), 0.0013, j == 0 ? graphite : rubber)
            }
        }
    }

    private func tailFairing(_ side: Float) {
        // 由下沿、腰线、肩线、座垫下沿四条母线共同定义侧壳。
        let rails: [[V]] = [
            [V(0.165, 0.304, 0.178), V(0.224, 0.463, 0.186), V(0.103, 0.551, 0.165), V(0.091, 0.565, 0.153)],
            [V(0.174, 0.303, 0.184), V(0.234, 0.46, 0.196), V(0.133, 0.55, 0.179), V(0.108, 0.577, 0.155)],
            [V(0.245, 0.307, 0.187), V(0.29, 0.468, 0.207), V(0.241, 0.565, 0.202), V(0.212, 0.622, 0.165)],
            [V(0.321, 0.316, 0.186), V(0.36, 0.48, 0.214), V(0.341, 0.58, 0.216), V(0.317, 0.664, 0.171)],
            [V(0.379, 0.368, 0.184), V(0.428, 0.5, 0.217), V(0.439, 0.594, 0.221), V(0.425, 0.682, 0.174)],
            [V(0.535, 0.427, 0.175), V(0.556, 0.545, 0.213), V(0.55, 0.615, 0.218), V(0.566, 0.702, 0.171)],
            [V(0.604, 0.46, 0.166), V(0.603, 0.553, 0.207), V(0.598, 0.62, 0.213), V(0.602, 0.704, 0.17)],
            [V(0.638, 0.475, 0.159), V(0.633, 0.557, 0.201), V(0.631, 0.622, 0.208), V(0.621, 0.674, 0.169)],
            [V(0.69, 0.505, 0.154), V(0.696, 0.56, 0.188), V(0.686, 0.617, 0.19), V(0.68, 0.649, 0.162)],
            [V(0.742, 0.545, 0.149), V(0.751, 0.571, 0.166), V(0.74, 0.606, 0.168), V(0.725, 0.626, 0.146)],
            [V(0.761, 0.562, 0.142), V(0.767, 0.579, 0.152), V(0.757, 0.594, 0.151), V(0.748, 0.61, 0.14)],
            [V(0.765, 0.573, 0.134), V(0.77, 0.579, 0.141), V(0.767, 0.586, 0.142), V(0.754, 0.604, 0.133)]
        ]
        // 二次样条细分保持肩部棱线，抹去硬折点。两端点固定，方便接翻边。
        func rounded(_ line: [V]) -> [V] {
            var points = [line[0]]
            for i in 1..<line.count {
                let step = (line[i] - line[i - 1]) * 0.24
                points += [line[i - 1] + step, line[i] - step]
            }
            points.append(line[line.count - 1])
            return points
        }
        let guides = (0..<4).map { index in rounded(rails.map { $0[index] }) }
        var vertices: [V] = [], triangles: [Int] = [], uv: [SIMD2<Float>] = []
        var stride = 0
        for i in guides[0].indices {
            let r = guides.map { $0[i] }
            let lower = r[1] - r[0], mid = r[2] - r[1], upper = r[3] - r[2]
            let row = rounded([
                r[0] - V(0, 0, 0.058), r[0] - V(0, 0, 0.009), r[0], r[0] + lower * 0.065,
                r[1] - lower * 0.12, r[1], r[1] + mid * 0.12 + V(0,0,0.002),
                r[2] - mid * 0.17 + V(0,0,0.002), r[2], r[2] + upper * 0.24 + V(0,0.002,0.003),
                r[2] + upper * 0.56 + V(0,0.004,0.006),
                r[3] - upper * 0.18 + V(0,0.002,0.004), r[3], r[3] - V(0, 0, 0.014), r[3] - V(0, 0, 0.066)
            ])
            stride = row.count
            for (j, point) in row.enumerated() {
                let k = vertices.count, l = k - row.count
                vertices.append(point * V(1, 1, side))
                uv.append(SIMD2((point.x - 0.08) / 0.7, (0.74 - point.y) / 0.45))
                if i > 0 && j > 0 { triangles += [l - 1, k - 1, k, l - 1, k, l] }
            }
        }
        if side < 0 { triangles.reverse() }
        let paint = yellow.copy() as! SCNMaterial
        paint.diffuse.contents = racingLivery(mirrored: side < 0)
        paint.diffuse.mipFilter = .linear
        paint.diffuse.maxAnisotropy = 8
        mesh(vertices, triangles, paint, uv: uv)
        // 端面逐段向内翻边，保留前端的凹角。
        for i in [0, guides[0].count - 1] {
            let base = i * stride
            var contour: [V] = []
            var edge: [Int] = []
            for j in 1..<(stride - 1) {
                let point = vertices[base + j]
                let k = contour.count
                contour += [point, point - V(0, 0, 0.06 * side)]
                if j > 1 { edge += [k - 2, k - 1, k, k, k - 1, k + 1] }
            }
            if (i == 0) == (side > 0) { edge.reverse() }
            mesh(contour, edge, yellow)
        }
        let lip = guides[0].map { V($0.x, $0.y - 0.004, side * ($0.z - 0.006)) }
        tube(lip, 0.006, rubber)
        let edge = guides[3].map { V($0.x, $0.y + 0.002, side * ($0.z - 0.006)) }
        tube(edge, 0.004, rubber)
        panel([V(0.292, 0.284, 0.153 * side), V(0.39, 0.37, 0.153 * side),
               V(0.58, 0.455, 0.153 * side), V(0.68, 0.511, 0.153 * side),
               V(0.657, 0.476, 0.153 * side), V(0.399, 0.314, 0.153 * side),
               V(0.36, 0.269, 0.153 * side)], 0.029, 0.006, black)
    }

    private func racingLivery(mirrored: Bool) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: CGSize(width: 1120, height: 720), format: format).image { output in
            let c = output.cgContext
            ((yellow.diffuse.contents as? UIColor) ?? .systemYellow).setFill()
            c.fill(CGRect(x: 0, y: 0, width: 1120, height: 720))
            // y 方向的剪切与车身腰线一致。字标单独翻转，另一侧也能正常阅读。
            c.concatenate(CGAffineTransform(a: 1, b: -0.25, c: 0, d: 1, tx: 0, ty: 0))
            func stripe(_ points: [CGPoint], _ color: UIColor) {
                color.setFill()
                c.addLines(between: points)
                c.closePath()
                c.fillPath()
            }
            for x: CGFloat in [235, 304, 373] {
                stripe([CGPoint(x: x, y: 652), CGPoint(x: x + 71, y: 485),
                        CGPoint(x: x + 120, y: 485), CGPoint(x: x + 49, y: 652)], .black)
            }
            stripe([CGPoint(x: 443, y: 652), CGPoint(x: 514, y: 485), CGPoint(x: 1018, y: 485),
                    CGPoint(x: 867, y: 632), CGPoint(x: 832, y: 652)], .black)
            stripe([CGPoint(x: 212, y: 687), CGPoint(x: 224, y: 668), CGPoint(x: 810, y: 668)], .white)
            // 车标的 A 用平顶三角，7 的横梁与折角和下方黑色底板呼应。
            func graphic(_ frame: CGRect, drawing: () -> Void) {
                c.saveGState()
                c.translateBy(x: mirrored ? frame.maxX : frame.minX, y: frame.minY)
                c.scaleBy(x: mirrored ? -1 : 1, y: 1)
                drawing()
                c.restoreGState()
            }
            graphic(CGRect(x: 516, y: 506, width: 346, height: 122)) {
                c.setFillColor(UIColor.white.cgColor)
                c.addLines(between: [CGPoint(x: 0, y: 122), CGPoint(x: 108, y: 0),
                                     CGPoint(x: 154, y: 0), CGPoint(x: 188, y: 122),
                                     CGPoint(x: 142, y: 122), CGPoint(x: 137, y: 100),
                                     CGPoint(x: 72, y: 100), CGPoint(x: 53, y: 122)])
                c.closePath()
                c.addLines(between: [CGPoint(x: 96, y: 72), CGPoint(x: 124, y: 39),
                                     CGPoint(x: 132, y: 72)])
                c.closePath()
                c.fillPath(using: .evenOdd)
                stripe([CGPoint(x: 198, y: 0), CGPoint(x: 346, y: 0), CGPoint(x: 336, y: 28),
                        CGPoint(x: 251, y: 122), CGPoint(x: 202, y: 122), CGPoint(x: 278, y: 33),
                        CGPoint(x: 188, y: 33)], .white)
            }
            c.saveGState()
            c.concatenate(CGAffineTransform(a: 1, b: 0, c: -0.39, d: 1, tx: 171, ty: 0))
            c.setFillColor(UIColor.black.cgColor)
            c.addPath(UIBezierPath(roundedRect: CGRect(x: 720, y: 407, width: 180, height: 59),
                                   cornerRadius: 9).cgPath)
            c.fillPath()
            c.restoreGState()
            func lettering(_ text: String, rect: CGRect, outline: Bool) {
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 100, weight: outline ? .bold : .semibold),
                    .foregroundColor: UIColor.white, .strokeColor: UIColor.black,
                    .strokeWidth: outline ? -2.6 : 0
                ]
                let size = (text as NSString).size(withAttributes: attrs)
                graphic(rect) {
                    c.scaleBy(x: rect.width / size.width, y: rect.height / size.height)
                    c.concatenate(CGAffineTransform(a: 1, b: 0, c: -0.31, d: 1, tx: 18, ty: 0))
                    (text as NSString).draw(at: .zero, withAttributes: attrs)
                }
            }
            lettering("PRO", rect: CGRect(x: 745, y: 409, width: 129, height: 52), outline: false)
            lettering("RIDE", rect: CGRect(x: 398, y: 354, width: 294, height: 134), outline: true)
        }
    }

    private func tailOptics() {
        // 向两侧收尖的折面灯腔。外缘黑色密封框内依次为深红反光杯和导光条。
        let path: [V] = [
            V(0.819, 0.686, 0), V(0.817, 0.686, 0.07), V(0.81, 0.688, 0.103),
            V(0.801, 0.689, 0.12), V(0.79, 0.69, 0.134), V(0.771, 0.692, 0.144),
            V(0.745, 0.695, 0.15), V(0.708, 0.7, 0.156), V(0.688, 0.702, 0.158)
        ]
        let heights: [Float] = [1, 1, 0.99, 0.96, 0.88, 0.76, 0.61, 0.4, 0.09]
        let frame = tailLamp.copy() as! SCNMaterial
        frame.diffuse.contents = UIColor(red: 0.34, green: 0.006, blue: 0.023, alpha: 1)
        frame.roughness.contents = 0.13
        for side: Float in [-1, 1] {
            func surface(_ i: Int, _ depth: Float, _ elevation: Float) -> V {
                let delta = path[min(i + 1, path.count - 1)] - path[max(0, i - 1)]
                let normal = simd_normalize(V(delta.z, 0, -delta.x))
                let point = path[i] + normal * depth + V(0, heights[i] * elevation, 0)
                return point * V(1, 1, side)
            }
            func lens(_ profile: [(Float, Float)], _ mat: SCNMaterial) {
                var vertices = [V](), triangles = [Int]()
                for i in path.indices {
                    for (j, sample) in profile.enumerated() {
                        let k = vertices.count, m = k - profile.count
                        vertices.append(surface(i, sample.0, sample.1))
                        if i > 0 && j > 0 { triangles += [m - 1, k - 1, k, m - 1, k, m] }
                    }
                }
                if side < 0 { triangles.reverse() }
                mesh(vertices, triangles, mat)
            }
            lens([(-0.046, 0.03), (-0.006, 0.035), (0, 0.03), (0, -0.028),
                  (-0.008, -0.036), (-0.043, -0.038)], black)
            lens([(-0.002, 0.026), (0.006, 0.025), (0.01, 0.016), (0.011, 0.002),
                  (0.008, -0.017), (0.004, -0.023), (-0.002, -0.025)], frame)
            lens([(0.007, 0.021), (0.012, 0.016), (0.011, 0.011)], tailLamp)
            lens([(0.011, -0.008), (0.01, -0.016), (0.007, -0.019)], tailLamp)
            tube([surface(2, 0.012, -0.014), surface(3, 0.012, -0.006),
                  surface(5, 0.012, 0.015)], 0.0028, red)
            for i in 0..<7 {
                let z = Float(i) * 0.012 + 0.006
                let x = 0.831 - z * z * 0.58
                rod(V(x, 0.685, z * side), V(x, 0.693, z * side), 0.0015, red)
            }
        }
    }
}
