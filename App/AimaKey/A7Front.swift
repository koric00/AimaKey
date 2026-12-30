import SceneKit
import UIKit
import simd

@MainActor
extension A7Model {
    func buildFront() {
        buildCowl()
        buildVisor()
        buildCockpit()
    }

    // Each horizontal station sweeps around the beak, across the side
    // fairing and back into the knee shield. The light band climbs aft.
    private struct CowlRing {
        let y, nose, back, width, rise: Float

        init(_ y: Float, _ nose: Float, _ back: Float, _ width: Float, _ rise: Float) {
            self.y = y
            self.nose = nose
            self.back = back
            self.width = width
            self.rise = rise
        }

        func at(_ t: Float, _ w: Float) -> V {
            V(nose + (back - nose) * t, y + t * rise, w * width)
        }

        var section: [V] {
            let half = [
                at(0, 0), at(0, 0.385), at(0.004, 0.444),
                at(0.016, 0.5), at(0.045, 0.575), at(0.081, 0.652),
                at(0.148, 0.775), at(0.216, 0.886), at(0.247, 0.933),
                at(0.283, 0.976), at(0.325, 0.998), at(0.36, 1),
                at(0.78, 1), at(0.850, 0.997), at(0.901, 0.976), at(0.95, 0.914),
                at(0.988, 0.77), at(0.998, 0.64), at(1, 0.56), at(1, 0)
            ]
            return half + half.dropFirst().dropLast().reversed().map { V($0.x, $0.y, -$0.z) }
        }
    }

    private func cowlShell(_ rows: [CowlRing], _ mat: SCNMaterial) {
        let sections = rows.map(\.section)
        let count = sections[0].count
        var indices: [Int] = []
        var vertices = sections.flatMap { $0 }
        for line in 1..<rows.count {
            for j in 0..<count {
                let a = (line - 1) * count + j
                let b = (line - 1) * count + (j + 1) % count
                indices += [a, b, b + count, a, b + count, a + count]
            }
        }
        // Duplicated end points keep the edge crisp where the shell closes.
        for i in [0, rows.count - 1] {
            let base = vertices.count
            vertices += sections[i]
            vertices.append(rows[i].at(0.5, 0))
            for j in 0..<count {
                let a = base + j
                let b = base + (j + 1) % count
                let c = base + count
                indices += i == 0 ? [c, b, a] : [c, a, b]
            }
        }
        mesh(vertices, indices, mat)
    }

    private func buildCowl() {
        cowlShell([
            .init(0.563, -0.635, -0.319, 0.177, 0.008),
            .init(0.573, -0.659, -0.315, 0.186, 0.010),
            .init(0.596, -0.680, -0.305, 0.194, 0.022),
            .init(0.606, -0.687, -0.302, 0.196, 0.031),
            .init(0.614, -0.688, -0.301, 0.196, 0.039),
            .init(0.620, -0.677, -0.300, 0.194, 0.045)
        ], graphite)
        cowlShell([
            .init(0.617, -0.668, -0.302, 0.191, 0.045),
            .init(0.624, -0.666, -0.301, 0.191, 0.046),
            .init(0.633, -0.672, -0.296, 0.195, 0.049),
            .init(0.684, -0.691, -0.283, 0.195, 0.054),
            .init(0.695, -0.692, -0.282, 0.192, 0.054)
        ], black)
        cowlShell([
            .init(0.692, -0.689, -0.284, 0.194, 0.053),
            .init(0.698, -0.691, -0.283, 0.196, 0.053),
            .init(0.703, -0.689, -0.282, 0.197, 0.053),
            .init(0.755, -0.652, -0.269, 0.197, 0.053),
            .init(0.818, -0.604, -0.252, 0.197, 0.053),
            .init(0.873, -0.552, -0.239, 0.197, 0.053),
            .init(0.891, -0.531, -0.237, 0.194, 0.050),
            .init(0.907, -0.506, -0.239, 0.184, 0.043),
            .init(0.921, -0.482, -0.247, 0.167, 0.033),
            .init(0.936, -0.453, -0.263, 0.135, 0.016),
            .init(0.946, -0.428, -0.282, 0.108, 0.009)
        ], yellow)

        // Continuous inner leg shield and the recessed access hatch.
        hull([
            (0.587, -0.411, -0.308, 0.166), (0.646, -0.410, -0.289, 0.177),
            (0.771, -0.360, -0.255, 0.177), (0.913, -0.345, -0.214, 0.162),
            (0.933, -0.318, -0.217, 0.142), (0.937, -0.301, -0.234, 0.124)
        ], graphite, power: 0.41)
        box(V(-0.241, 0.826, 0), V(0.012, 0.082, 0.112), 0.006, black).eulerAngles.z = -0.28
        box(V(-0.235, 0.825, 0), V(0.006, 0.074, 0.104), 0.003, graphite).eulerAngles.z = -0.28

        box(V(-0.683, 0.656, 0), V(0.026, 0.065, 0.176), 0.011, glass)
        for z: Float in [-0.055, 0, 0.055] { buildProjector(z) }
        let badge = fairingDecal(front: true)
        decal(badge, [
            V(-0.617, 0.811, -0.078), V(-0.617, 0.811, 0.078),
            V(-0.694, 0.704, 0.067), V(-0.694, 0.704, -0.067)
        ]).geometry?.firstMaterial?.writesToDepthBuffer = true

        let stripe = fairingDecal(front: false)
        for s: Float in [-1, 1] {
            buildRunningLight(side: s)
            buildCheek(side: s)
            let z = 0.1985 * s
            let corners = [
                V(-0.437, 0.884, z), V(-0.297, 0.904, z),
                V(-0.348, 0.767, z), V(-0.525, 0.740, z)
            ]
            decal(stripe, s > 0 ? corners : [corners[1], corners[0], corners[3], corners[2]])
        }
    }

    // The polished rim, reflector, dark lens rim and diffuser share an axis.
    // The profile is in millimeters from the bezel plane, from outside to inside.
    private func buildProjector(_ z: Float) {
        func lathe(_ rings: [(Float, Float)], _ finish: SCNMaterial) {
            var points = [V](), faces = [Int]()
            let n = 28
            for (i, r) in rings.enumerated() {
                for j in 0..<n {
                    let a = Float(j) * 2 * .pi / Float(n)
                    points.append(V(-0.696 - r.0/1000, 0.657 + r.1*sin(a)/1000, z + r.1*cos(a)/1000))
                    if i > 0 {
                        let v = (i-1)*n+j, w = (i-1)*n+(j+1)%n
                        faces += [v,w,w+n, v,w+n,v+n]
                    }
                }
            }
            mesh(points, faces, finish)
        }
        lathe([(-3,26),(3,26),(5.5,25.4),(6.2,24),(6.2,22.4)], black)
        lathe([(6.2,24),(6.9,23.3),(6.9,21.7),(3,19.3),(0.2,14.6)], chrome)
        lathe([(0.2,18.4),(2,18.2),(4.5,16.5),(6.4,12.3),(6.7,10.8)], glass)
        lathe([(6.7,10.8),(7.2,8.5),(7.4,0)], lamp)
        // Small upper crescent cut into the reflective bowl.
        let ridge: [V] = (0...9).map { j in
            let a = Float(j) * 0.21 + 0.58
            return V(-0.701, 0.657 + 0.016*sin(a), z + 0.016*cos(a))
        }
        tube(ridge, 0.001, silver)
    }

    private func buildRunningLight(side s: Float) {
        // Tapered wraparound optics with a recessed lens and a swept end.
        let spine: [V] = [
            V(-0.687, 0.660, 0.086), V(-0.683, 0.661, 0.099),
            V(-0.674, 0.662, 0.114), V(-0.659, 0.664, 0.130),
            V(-0.630, 0.669, 0.154), V(-0.605, 0.673, 0.174),
            V(-0.587, 0.675, 0.186), V(-0.574, 0.677, 0.192),
            V(-0.557, 0.680, 0.196), V(-0.538, 0.683, 0.196),
            V(-0.487, 0.691, 0.196), V(-0.463, 0.696, 0.196)
        ]
        func ribbon(_ profile: [(Float, Float)], _ mat: SCNMaterial, endTrim: Float) {
            let n = profile.count
            var points = [V](), faces = [Int]()
            for i in spine.indices {
                let tangent = spine[min(i+1,spine.count-1)] - spine[max(i-1,0)]
                let normal = simd_normalize(V(-tangent.z,0,tangent.x))
                for (j, pair) in profile.enumerated() {
                    var p = spine[i] + normal * (pair.0 * 0.001)
                    p.y += pair.1 * 0.001 * (i == 0 ? 0.65 : 1)
                    if i == spine.count-1 { p.x += 0.00049*pair.1 - endTrim }
                    if i == 0 { p.z += endTrim }
                    p.z *= s
                    points.append(p)
                    if i > 0, j > 0 {
                        let a = i*n + j, b = a-n
                        faces += s > 0 ? [b-1,a-1,a,b-1,a,b] : [b-1,a,a-1,b-1,b,a]
                    }
                }
            }
            mesh(points, faces, mat)
        }
        ribbon([(-5,-21),(3,-21),(5,-19),(6,-15),(6,15),(5,19),(3,21),(-5,21)], glass, endTrim: 0)
        ribbon([(6.1,-14),(7.2,-13),(7.2,13),(6.1,14)], chrome, endTrim: 0.003)
        ribbon([(7.3,-12),(8.1,-10),(8.1,10),(7.3,12)], black, endTrim: 0.0045)
        ribbon([(8.2,-9),(9.2,-7),(9.8,1),(9.2,7),(8.2,9)], lamp, endTrim: 0.008)
    }

    private func buildCheek(side s: Float) {
        // A stamped recess with a raised yellow lip. Rounded corners along the perimeter.
        let outline = [V(-0.583,0.627,0), V(-0.422,0.647,0), V(-0.392,0.616,0),
                       V(-0.420,0.578,0), V(-0.561,0.588,0)]
        let center = V(-0.469,0.611,0)
        var loop = [V]()
        for i in outline.indices {
            let p = outline[i]
            let a = p + simd_normalize(outline[(i+4)%5] - p) * 0.011
            let b = p + simd_normalize(outline[(i+1)%5] - p) * 0.011
            for k in 0...4 {
                let t = Float(k)/4
                let q = a*(1-t) + p*t
                loop.append(q*(1-t) + (p*(1-t) + b*t)*t)
            }
        }
        let courses: [(Float, Float, Float)] = [
            (1,1,0.172),(1,1,0.198),(0.98,0.95,0.202),(0.95,0.90,0.204),
            (0.85,0.73,0.204),(0.82,0.68,0.202),(0.74,0.56,0.198),
            (0.65,0.46,0.197),(0,0,0.197)
        ]
        var points = [V](), faces = [Int]()
        let n = loop.count
        for (i,c) in courses.enumerated() {
            for (j,v) in loop.enumerated() {
                let d = v - center
                points.append(center + V(d.x*c.0,d.y*c.1,c.2*s))
                if i > 0 {
                    let a = (i-1)*n+j, b = (i-1)*n+(j+1)%n
                    faces += s > 0 ? [a,a+n,b,a+n,b+n,b] : [a,b,a+n,a+n,b,b+n]
                }
            }
        }
        mesh(points, faces, yellow)
    }

    private func fairingDecal(front: Bool) -> UIImage {
        let size = CGSize(width: 512, height: 384)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).image { render in
            let ctx = render.cgContext
            func line(_ text: String, _ y: CGFloat, _ size: CGFloat, _ color: UIColor, _ width: CGFloat) {
                let font = UIFont.systemFont(ofSize: size, weight: .black)
                let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
                let string = text as NSString
                let bounds = string.size(withAttributes: attributes)
                ctx.saveGState()
                ctx.translateBy(x: 256, y: y)
                ctx.concatenate(CGAffineTransform(a: width / bounds.width, b: 0, c: -0.18, d: 1, tx: 0, ty: 0))
                string.draw(at: CGPoint(x: -bounds.width/2, y: -bounds.height/2), withAttributes: attributes)
                ctx.restoreGState()
            }
            if front {
                ctx.setFillColor(UIColor.white.cgColor)
                ctx.fill(CGRect(origin: .zero, size: size))
                line("A7", 151, 240, .black, 419)
                line("AIMA", 295, 84, .black, 338)
            } else {
                ctx.setFillColor(UIColor.white.cgColor)
                ctx.fill(CGRect(x: 14, y: 126, width: 484, height: 110))
                ctx.setFillColor(UIColor.black.cgColor)
                ctx.fill(CGRect(x: 0, y: 245, width: 512, height: 136))
                ctx.setFillColor(UIColor.black.cgColor)
                ctx.addPath(UIBezierPath(roundedRect: CGRect(x: 308, y: 21, width: 157, height: 77),
                                         cornerRadius: 14).cgPath)
                ctx.fillPath()
                ctx.translateBy(x: -89, y: 0)
                line("RIDE", 59, 107, .black, 234)
                ctx.translateBy(x: 219, y: 0)
                line("PRO", 58, 67, .white, 124)
                ctx.translateBy(x: -130, y: 0)
                line("Speed///", 179, 104, .black, 408)
                line("RIDING", 310, 126, .white, 414)
            }
        }
    }

    private func buildVisor() {
        // A shallow double-curved shield. Both skins share a narrow return at the edge.
        let stations: [(Float, Float, Float, Float)] = [
            (0.803,-0.624,0.053,0.006), (0.808,-0.629,0.065,0.009),
            (0.820,-0.627,0.073,0.014), (0.851,-0.615,0.085,0.021),
            (0.882,-0.600,0.098,0.031), (0.912,-0.583,0.110,0.043),
            (0.942,-0.565,0.120,0.052), (0.960,-0.555,0.124,0.057),
            (0.984,-0.540,0.125,0.059), (1.025,-0.514,0.123,0.057),
            (1.060,-0.488,0.118,0.052), (1.087,-0.465,0.113,0.044),
            (1.103,-0.451,0.106,0.038), (1.113,-0.442,0.096,0.032),
            (1.121,-0.434,0.078,0.022), (1.126,-0.429,0.053,0.013),
            (1.128,-0.426,0.025,0.004)
        ]
        let n = 24
        var vertices = [V](), faces = [Int]()
        for (i,row) in stations.enumerated() {
            for j in 0...n {
                let u = 2*Float(j)/Float(n) - 1
                let q = u*u
                let bend = q * (0.54 + 0.46*q)
                vertices.append(V(row.1 + row.3*bend, row.0, u*row.2))
                if i > 0, j > 0 {
                    let a = i*(n+1)+j, b = a-n-1
                    faces += [b-1,b,a,b-1,a,a-1]
                }
            }
        }
        let inset = vertices.map { $0 + V(0.007,-0.003,0) }
        mesh(vertices, faces, black)
        mesh(inset, Array(faces.reversed()), rubber)
        let end = vertices.count-1
        let left = stations.indices.map { $0*(n+1) }
        let right = left.map { $0+n }
        let rim = left + Array((end-n+1)...end) + right.dropLast().reversed() + (0..<n).reversed()
        tube(rim.map { vertices[$0] + V(0.0035,-0.0015,0) }, 0.0041, black)
        for s: Float in [-1,1] {
            // Support struts are visible behind the thin screen from the rider side.
            tube([V(-0.535,0.911,0.070*s), V(-0.510,0.975,0.061*s),
                  V(-0.469,0.996,0.055*s), V(-0.380,1.001,0.055*s)], 0.009, rubber)
            let pad = V(-0.534,0.975,s*0.052)
            let axis = simd_normalize(V(-1,0.61,0.31*s))
            rod(pad - axis*0.015, pad, 0.014, rubber)
            rod(pad, pad + axis*0.010, 0.009, graphite)
            rod(pad + axis*0.010, pad + axis*0.011, 0.006, black)
        }
        hull([
            (0.811,-0.636,-0.610,0.041), (0.816,-0.637,-0.605,0.047),
            (0.834,-0.631,-0.596,0.049), (0.884,-0.607,-0.573,0.057),
            (0.891,-0.603,-0.571,0.053), (0.895,-0.600,-0.573,0.039)
        ], graphite, power: 0.62)
        box(V(-0.635, 0.821, 0), V(0.006, 0.012, 0.084), 0.003, silver).eulerAngles.z = -0.416
        for s: Float in [-1,1] {
            let p = V(-0.613,0.876,0.030*s)
            let axis = simd_normalize(V(-1,0.48,0))
            rod(p-axis*0.008,p,0.009,black)
            rod(p,p+axis*0.001,0.0055,glass)
        }
    }

    private func buildCockpit() {
        rod(V(-0.351, 0.921, 0), V(-0.305, 1.017, 0), 0.036, black)
        hull([
            (0.949, -0.382, -0.253, 0.079), (0.972, -0.401, -0.225, 0.093),
            (1.033, -0.399, -0.199, 0.106), (1.042, -0.393, -0.209, 0.097),
            (1.059, -0.386, -0.275, 0.090), (1.080, -0.368, -0.340, 0.078)
        ], black, power: 0.48)
        let tilt: Float = -0.32
        box(V(-0.291, 1.064, 0), V(0.153, 0.022, 0.181), 0.011, graphite).eulerAngles.z = tilt
        box(V(-0.287, 1.074, 0), V(0.139, 0.009, 0.167), 0.004, glass).eulerAngles.z = tilt
        for s: Float in [-1, 1] {
            let bar = [
                V(-0.314, 1.003, 0.076*s), V(-0.329, 1.007, 0.124*s),
                V(-0.330, 1.024, 0.160*s), V(-0.319, 1.025, 0.218*s),
                V(-0.295, 1.023, 0.348*s)
            ]
            tube(bar, 0.014, black)
            let base = bar[3]
            let axis = simd_normalize(bar[4] - base)
            func grip(_ a: Float, _ b: Float, _ r: Float, _ mat: SCNMaterial) {
                rod(base + a*axis, base + b*axis, r, mat)
            }
            grip(-0.044, -0.008, 0.031, black)
            grip(-0.008, -0.004, 0.027, graphite)
            grip(-0.004, 0.003, 0.028, rubber)
            grip(0.003, 0.122, 0.020, rubber)
            grip(0.120, 0.125, 0.021, black)
            grip(0.125, 0.138, 0.0195, chrome)
            grip(0.138, 0.140, 0.015, silver)
            grip(0.140, 0.141, 0.006, black)
            for t: Float in [0.008, 0.012, 0.112, 0.116] {
                grip(t, t + 0.0017, 0.0206, black)
            }
            for j in 0..<9 {
                let a = Float(j) * 2 * .pi / 9
                let d = V(cos(a), sin(a), 0)
                let radial = simd_normalize(d - axis*simd_dot(d, axis)) * 0.0194
                rod(base + radial + axis*0.017, base + radial + axis*0.108, 0.0012, rubber)
            }

            box(V(-0.296, 1.025, 0.192*s), V(0.025, 0.052, 0.042), 0.009, black)
            for y: Float in [1.013, 1.034] {
                box(V(-0.282, y, 0.192*s), V(0.009, 0.014, 0.025), 0.004, graphite)
            }
            box(V(-0.342, 1.052, 0.151*s), V(0.065, 0.043, 0.058), 0.008, black)
            box(V(-0.342, 1.074, 0.151*s), V(0.068, 0.007, 0.061), 0.003, graphite)
            rod(V(-0.309, 1.052, 0.151*s), V(-0.306, 1.052, 0.151*s), 0.006, silver)
            for dz: Float in [-0.017, 0.017] {
                let screw = V(-0.330, 1.078, 0.151*s + dz)
                rod(screw - V(0,0.002,0), screw + V(0,0.001,0), 0.0035, silver)
                rod(screw, screw + V(0,0.0014,0), 0.0017, black)
            }
            let lever = [
                V(-0.339, 1.030, 0.176*s), V(-0.370, 1.029, 0.190*s),
                V(-0.393, 1.026, 0.213*s), V(-0.396, 1.024, 0.240*s),
                V(-0.388, 1.020, 0.287*s), V(-0.382, 1.015, 0.330*s),
                V(-0.387, 1.014, 0.344*s)
            ]
            tube(lever, 0.006, black)
            oval(lever[6], V(repeating: 0.018), black)
            rod(V(-0.361, 1.021, 0.185*s), V(-0.361, 1.041, 0.185*s), 0.008, graphite)
            let pivot = V(-0.361, 1.041, 0.185*s)
            rod(pivot, pivot + V(0,0.003,0),0.005, silver)
            rod(pivot + V(0,0.002,0), pivot + V(0,0.0036,0),0.0026, black)
            let hose = [
                V(-0.368,1.043,0.145*s), V(-0.394,1.042,0.145*s), V(-0.407,1.034,0.142*s),
                V(-0.416,1.023,0.136*s), V(-0.422,1.001,0.118*s), V(-0.423,0.989,0.102*s),
                V(-0.419,0.972,0.078*s), V(-0.403,0.943,0.055*s), V(-0.391,0.925,0.051*s)
            ]
            rod(hose[0], hose[1], 0.0068, graphite)
            tube(hose, 0.0044, rubber)
            tube([base, V(-0.304,1.001,0.193*s), V(-0.300,0.990,0.181*s),
                  V(-0.298,0.981,0.165*s), V(-0.300,0.975,0.140*s),
                  V(-0.316,0.970,0.105*s), V(-0.355,0.959,0.077*s),
                  V(-0.384,0.935,0.053*s)], 0.0036, black)

            let stem = [
                V(-0.355, 1.070, 0.162*s), V(-0.355, 1.116, 0.162*s),
                V(-0.357, 1.127, 0.167*s), V(-0.376, 1.198, 0.276*s)
            ]
            rod(stem[0], stem[0] + V(0,0.011,0), 0.013, black)
            rod(stem[0] + V(0,0.011,0), stem[0] + V(0,0.014,0), 0.011, silver)
            rod(stem[0] + V(0,0.014,0), stem[0] + V(0,0.027,0), 0.009, graphite)
            tube(stem, 0.005, black)
            oval(stem[3], V(repeating: 0.022), black)
            buildMirror(side: s)
        }
    }

    // Rounded rectangular shells, rolled edge and inset reflective surface.
    private func buildMirror(side: Float) {
        let count = 40
        let center = V(-0.375, 1.218, 0.327*side)
        func part(_ rows: [(Float, Float, Float)], _ mat: SCNMaterial) {
            var points: [V] = []
            var indices: [Int] = []
            for (i, row) in rows.enumerated() {
                for j in 0..<count {
                    let angle = 2 * Float.pi * Float(j) / Float(count)
                    let c = cos(angle), s = sin(angle)
                    let z = row.1 * copysign(sqrt(abs(c)), c)
                    let y = row.2 * copysign(sqrt(abs(s)), s)
                    let p = V(row.0 - 0.27 * side * z + 0.08 * y, y + 0.095 * side * z, z)
                    points.append(center + p)
                    if i > 0 {
                        let a = (i-1) * count + j
                        let b = (i-1) * count + (j+1) % count
                        indices += [a, a + count, b + count, a, b + count, b]
                    }
                }
            }
            mesh(points, indices, mat)
        }
        part([
            (-0.025, 0, 0), (-0.025, 0.026, 0.014), (-0.022, 0.049, 0.026),
            (-0.018, 0.063, 0.036), (-0.014, 0.069, 0.040), (-0.009, 0.073, 0.043),
            (-0.003, 0.075, 0.045), (0.002, 0.075, 0.045), (0.003, 0.073, 0.043)
        ], rubber)
        part([(0.002,0.074,0.044), (0.004,0.074,0.044), (0.005,0.075,0.045),
              (0.010,0.075,0.045), (0.014,0.073,0.043), (0.015,0.070,0.041),
              (0.014,0.068,0.039), (0.010,0.068,0.039)], black)
        // 镜片用共享中心点和同一平面法线，避免高光在每个扇区断开。
        let c = center + V(0.011,0,0)
        var disk = [c], fan = [Int]()
        for i in 0..<count {
            let angle = 2 * Float.pi * Float(i) / Float(count)
            let z = 0.069 * copysign(sqrt(abs(cos(angle))), cos(angle))
            let y = 0.040 * copysign(sqrt(abs(sin(angle))), sin(angle))
            disk.append(c + V(-0.27 * side * z + 0.08 * y, y + 0.095 * side * z, z))
            fan += [0,(i+1)%count+1,i+1]
        }
        let mirror = chrome.copy() as! SCNMaterial
        mirror.roughness.contents = 0.16
        mirror.metalness.contents = 0.82
        mesh(disk, fan, mirror)
    }
}
