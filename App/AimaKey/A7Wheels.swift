import SceneKit
import UIKit
import simd

@MainActor
extension A7Model {
    func buildWheels() {
        for x: Float in [-0.635, 0.635] {
            buildRimAndTire(x)
            buildRotor(x)
        }
        buildFrontSuspension()
        buildRearSuspension()
    }

    // Samples are shared along both axes so that the specular reflection
    // follows the crown of the tire and the stamped curves of the fenders.
    private func wheelGrid(_ rows: Int, _ cols: Int, _ mat: SCNMaterial,
                           sample: (Int, Int) -> V) {
        var points = [V]()
        var indices = [Int]()
        points.reserveCapacity((rows + 1) * (cols + 1))
        indices.reserveCapacity(rows * cols * 6)
        for row in 0...rows {
            for col in 0...cols {
                let p = points.count
                points.append(sample(row, col))
                if row < rows && col < cols {
                    let q = p + cols + 1
                    indices += [p, q, p + 1, p + 1, q, q + 1]
                }
            }
        }
        mesh(points, indices, mat)
    }

    private func wheelPoint(_ x: Float, _ r: Float, _ angle: Float, _ z: Float) -> V {
        V(x + r * cos(angle), 0.235 + r * sin(angle), z)
    }

    private func latheWheel(_ x: Float, _ profile: [(Float, Float)], _ mat: SCNMaterial,
                            segments: Int = 48) {
        wheelGrid(segments, profile.count - 1, mat) { i, j in
            let (r, z) = profile[j]
            return wheelPoint(x, r, 2 * .pi * Float(i) / Float(segments), z)
        }
    }

    private func buildRimAndTire(_ x: Float) {
        // Restrict the change in surface normals to the lips of each sipe.
        // Separate shoulder moulds keep the tread from puckering across its crown.
        let shoulder: [(Float, Float, Float)] = [
            (0.235, 0.003, 0), (0.234, 0.013, 0.24), (0.231, 0.024, 0.44),
            (0.226, 0.036, 0.57), (0.219, 0.047, 0.65), (0.209, 0.055, 0.68),
            (0.201, 0.058, 0.69)
        ]
        let cuts: [Float] = [0, 0.031, 0.065, 0.119, 0.153, 0.184, 0.59]
        let period = Float.pi * 2 / 32
        latheWheel(x, [(0.235, -0.004), (0.235, 0.004)], rubber, segments: 96)
        for s: Float in [-1, 1] {
            wheelGrid(32 * cuts.count, shoulder.count - 1, rubber) { i, j in
                let k = s > 0 ? j : shoulder.count - 1 - j
                let (radius, z, sweep) = shoulder[k]
                let e = i % cuts.count
                let turn = Float(i / cuts.count) + cuts[e] + (s < 0 ? 0.38 : 0)
                let deep = k > 0 && k < shoulder.count - 1 && (e == 2 || e == 3)
                let depth: Float = deep ? 0.0019 : 0
                let pointZ = z - depth * (z / 0.060)
                return wheelPoint(x, radius - depth, period * (turn + sweep), s * pointZ)
            }
            let lip: [(Float, Float)] = [
                (0.202, 0.0578 * s), (0.198, 0.059 * s), (0.194, 0.0595 * s),
                (0.193, 0.0602 * s), (0.191, 0.0594 * s), (0.183, 0.0577 * s),
                (0.179, 0.0553 * s), (0.177, 0.0558 * s), (0.169, 0.0470 * s)
            ]
            latheWheel(x, s > 0 ? lip : Array(lip.reversed()), rubber, segments: 64)
        }
        latheWheel(x, [(0.164, -0.049), (0.172, -0.049), (0.175, -0.045),
                       (0.175, 0.045), (0.172, 0.049), (0.165, 0.049),
                       (0.158, 0.045), (0.158, 0.038), (0.155, 0.028),
                       (0.155, -0.028), (0.158, -0.038), (0.164, -0.049)], black)
        for sign: Float in [-1, 1] {
            let z = sign * 0.049
            let ring: [(Float, Float)] = [(0.171, z), (0.170, z + sign * 0.001), (0.169, z)]
            latheWheel(x, sign > 0 ? ring : Array(ring.reversed()), silver)
            let bead: [(Float, Float)] = [(0.165, z), (0.162, z + 0.0015 * sign), (0.158, z - 0.003 * sign)]
            latheWheel(x, sign > 0 ? bead : Array(bead.reversed()), black)
        }

        // Tapered cast spokes, each with a shallow tangential sweep.
        let isFront = x < 0
        let count = isFront ? 16 : 12
        for i in 0..<count {
            let a = 2 * Float.pi * Float(i) / Float(count)
            let r: Float = 0.034
            let footprint: [(Float, Float)] = [
                (r, a - 0.17), (0.085, a + 0.004), (0.141, a + 0.087), (0.159, a + 0.071),
                (0.159, a + 0.219), (0.143, a + 0.168), (0.085, a + 0.106), (r, a + 0.15)
            ]
            let points = footprint.map { wheelPoint(x, $0.0, $0.1, 0) }
            panel(points, 0.034, 0.0024, black)
        }
        let hub: Float = isFront ? 0.046 : 0.123
        latheWheel(x, [(0.001, -0.043), (hub - 0.008, -0.043), (hub, -0.034),
                       (hub, 0.034), (hub - 0.008, 0.043), (0.001, 0.043)], graphite, segments: 32)
        rod(V(x, 0.235, -0.055), V(x, 0.235, 0.055), 0.034, black)
        rod(V(x, 0.235, -0.106), V(x, 0.235, 0.106), 0.011, silver)
        for s: Float in [-1, 1] {
            let cap: [(Float, Float)] = [(hub, 0.032*s), (hub - 0.003, 0.043*s),
                                        (hub - 0.006, 0.046*s), (hub - 0.013, 0.043*s)]
            latheWheel(x, s > 0 ? cap : Array(cap.reversed()), black, segments: 32)
            if !isFront {
                for n in 0..<10 {
                    let p = wheelPoint(x, 0.110, Float(n) * .pi / 5, s * 0.043)
                    rod(p, p + V(0, 0, 0.004*s), 0.0045, black)
                }
            }
        }
    }

    private func buildRotor(_ x: Float) {
        let isFront = x < 0
        let r: Float = isFront ? 0.126 : 0.111
        let z: Float = 0.063
        // Each cell's outside edges meet the neighboring cells, leaving a
        // circular opening. Stagger the two tracks by half a pitch.
        var v = [V]()
        var t = [Int]()
        for row in 0..<2 {
            let pitch = 2 * Float.pi / 34
            let mid = r - Float(row) * 0.014 - 0.007
            let drill: Float = row == 0 ? 0.0031 : 0.0025
            for j in 0..<34 {
                let a = pitch * (Float(j) + 0.5 * Float(row))
                let base = v.count
                for k in 0..<8 {
                    let phi = Float(k) * .pi / 4
                    let u = cos(phi), w = sin(phi)
                    let m = max(abs(u), abs(w))
                    let rr = mid + 0.007 * u / m
                    let aa = a + pitch * 0.5 * w / m
                    v.append(wheelPoint(x, rr, aa, z))
                    let hole = wheelPoint(x, mid + drill * u, a + w * drill / mid, z)
                    v.append(hole)
                    let p = base + 2 * k, q = base + 2 * ((k + 1) % 8)
                    t += [p, q, p + 1, p + 1, q, q + 1]
                }
            }
        }
        mesh(v, t, silver)
        // Viewed through the opposite side of the rim, the same perforations
        // remain open in the back face of the 3 mm rotor.
        mesh(v.map { $0 - V(0, 0, 0.003) }, Array(t.reversed()), silver)
        latheWheel(x, [(r - 0.028, z), (r - 0.028, z - 0.003)], silver)
        latheWheel(x, [(r, z - 0.003), (r, z)], silver)
        latheWheel(x, [(r, z), (r - 0.0006, z + 0.0004), (r - 0.0015, z)], chrome, segments: 68)
        latheWheel(x, [(r - 0.028, z), (r - 0.029, z - 0.0004), (r - 0.031, z - 0.002)], graphite, segments: 68)
        // The rotor carrier sits clear of the spokes and is bolted to the hub.
        for i in 0..<6 {
            let a = Float(i) * .pi / 3
            let p = wheelPoint(x, 0.034, a, z - 0.004)
            let carrier: [(Float, Float)] = [
                (0.027, -0.30), (0.055, 0.055), (r - 0.034, 0.155), (r - 0.027, 0.118),
                (r - 0.027, 0.388), (r - 0.037, 0.298), (0.050, 0.241), (0.027, 0.38)
            ]
            panel(carrier.map { wheelPoint(x, $0.0, a + $0.1, z - 0.005) }, 0.006, 0.001, black)
            rod(p, p + V(0, 0, 0.005), 0.0075, graphite)
            rod(p, p + V(0, 0, 0.008), 0.0045, chrome)
        }
        rod(V(x, 0.235, 0.049), V(x, 0.235, z - 0.002), 0.041, black)
        latheWheel(x, [(0.027, z - 0.002), (0.026, z + 0.002), (0.022, z + 0.004),
                       (0.019, z + 0.002), (0.019, z - 0.002)], graphite, segments: 32)
    }

    private func buildFrontSuspension() {
        // A continuous rolled edge runs beneath the nose insert and side skirts.
        func skinPoint(_ angle: Float, _ t: Float, _ inset: Float) -> V {
            let u = abs(t)
            let theta = angle + max(0, -angle - 0.54) * u * u * 0.44
            let r: Float = 0.264 - 0.016 * u * u - 0.023 * pow(u, 6) - inset
            let width: Float = 0.081 - max(0, -angle - 0.55) * 0.036
            return V(-0.635 + r * sin(theta), 0.235 + r * cos(theta), t * width)
        }
        func frontSkin(_ a: Float, _ b: Float, _ steps: Int, _ material: SCNMaterial) {
            wheelGrid(12, steps, material) { j, i in
                let t = Float(j) / 6 - 1
                let angle = a + (b - a) * Float(i) / Float(steps)
                return skinPoint(angle, t, 0)
            }
        }
        frontSkin(-0.98, -0.56, 10, weave(graphite))
        frontSkin(-0.56, 1.28, 22, yellow)
        wheelGrid(12, 24, black) { j, i in
            skinPoint(-0.98 + 2.26 * Float(i) / 24, 1 - Float(j) / 6, 0.004)
        }
        tube((0...12).map { skinPoint(-0.98, Float($0) / 6 - 1, 0.002) }, 0.0021, yellow)
        for s: Float in [-1, 1] {
            // Return the sides of the curved shell onto the fork covers.
            wheelGrid(3, 12, yellow) { j, i in
                let u = s > 0 ? Float(j) / 3 : 1 - Float(j) / 3
                let theta = -0.54 + Float(i) * 0.070
                let lip = skinPoint(theta, 0.83 * s, 0.0003)
                let r: Float = 0.232 - 0.004 * u
                let edge = V(-0.635 + r * sin(theta), 0.235 + r * cos(theta), s * 0.108)
                return lip + (edge - lip) * u + V(0, 0.022 * u * (1 - u), 0)
            }
            let z = s * 0.087
            func fork(_ y: Float) -> V {
                V(-0.635 + (y - 0.235) * 0.343, y, z)
            }
            rod(fork(0.233), fork(0.452), 0.022, graphite)
            rod(fork(0.433), fork(0.459), 0.026, black)
            rod(fork(0.452), fork(0.457), 0.0265, graphite)
            rod(fork(0.457), fork(0.468), 0.023, rubber)
            rod(fork(0.468), fork(0.470), 0.020, black)
            rod(fork(0.460), fork(0.616), 0.0165, chrome)
            rod(fork(0.586), fork(0.622), 0.024, black)
            rod(V(-0.635, 0.235, z), V(-0.635, 0.235, s * 0.111), 0.021, black)
            rod(V(-0.635, 0.235, s * 0.110), V(-0.635, 0.235, s * 0.118), 0.012, chrome)
            rod(V(-0.635, 0.235, s * 0.117), V(-0.635, 0.235, s * 0.120), 0.006, graphite)
            let cover: [(Float, Float)] = [
                (-0.757, 0.433), (-0.725, 0.367), (-0.699, 0.341), (-0.625, 0.288),
                (-0.613, 0.286), (-0.551, 0.425), (-0.555, 0.438), (-0.601, 0.459),
                (-0.660, 0.466), (-0.704, 0.459), (-0.744, 0.444)
            ]
            panel(cover.map { V($0.0, $0.1, 0.104 * s) }, 0.018, 0.004, yellow)
            rod(V(-0.578, 0.422, 0.112 * s), V(-0.578, 0.422, 0.117 * s), 0.009, black)
            let edge = s * 0.114
            for k in 0..<3 {
                let p = V(-0.637 + 0.011 * Float(k), 0.329 + 0.024 * Float(k), edge)
                let delta = V(0.007, 0.016, 0)
                let across = V(0.016, -0.013, 0)
                panel([p, p + across, p + across + delta, p + delta], 0.002, 0, black)
            }
            let p = V(-0.691, 0.373, edge)
            let d = V(0.043, 0.079, 0)
            let side = V(0.042, -0.022, 0)
            let corners = [p, p + d, p + d + side, p + side]
            decal(forkNumber(), s > 0 ? corners : [corners[1], corners[0], corners[3], corners[2]])
        }
        // The caliper straddles the outer edge of the disc.
        let caliper: [(Float, Float)] = [
            (-0.544, 0.221), (-0.537, 0.211), (-0.516, 0.214), (-0.502, 0.224),
            (-0.492, 0.250), (-0.497, 0.280), (-0.509, 0.297), (-0.535, 0.302),
            (-0.544, 0.292), (-0.534, 0.278), (-0.528, 0.256), (-0.533, 0.232)
        ]
        panel([V(-0.613, 0.242, 0.072), V(-0.517, 0.221, 0.072), V(-0.514, 0.284, 0.072),
               V(-0.566, 0.261, 0.072), V(-0.610, 0.269, 0.072)], 0.012, 0.002, black)
        panel(caliper.map { V($0.0, $0.1, 0.073) }, 0.041, 0.006, red)
        tube([V(-0.526, 0.225, 0.092), V(-0.508, 0.246, 0.092),
              V(-0.510, 0.269, 0.092), V(-0.526, 0.290, 0.092)], 0.009, red)
        for y: Float in [0.233, 0.277] {
            rod(V(-0.521, y, 0.087), V(-0.521, y, 0.098), 0.011, red)
            rod(V(-0.521, y, 0.098), V(-0.521, y, 0.101), 0.004, graphite)
        }
        rod(V(-0.518, 0.292, 0.070), V(-0.513, 0.312, 0.075), 0.007, silver)
        tube([V(-0.518, 0.298, 0.070), V(-0.493, 0.369, 0.089),
              V(-0.471, 0.442, 0.095), V(-0.477, 0.519, 0.083), V(-0.493, 0.604, 0.069)], 0.005, rubber)
    }

    private func forkNumber() -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: CGSize(width: 152, height: 80), format: format).image { _ in
            let style: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 72, weight: .black), .foregroundColor: UIColor.white
            ]
            let caption = "26" as NSString
            let size = caption.size(withAttributes: style)
            caption.draw(at: CGPoint(x: (152 - size.width) / 2, y: (80 - size.height) / 2),
                         withAttributes: style)
        }
    }

    private func buildRearSuspension() {
        wheelGrid(10, 26, rubber) { j, i in
            let t = Float(j) * 0.2 - 1
            let a = -0.98 + Float(i) * 0.092
            let r = 0.277 - 0.012 * t * t - 0.034 * pow(abs(t), 6)
            return V(0.635 + r * sin(a), 0.235 + r * cos(a), t * 0.082)
        }
        hull([(0.261, 0.884, 0.907, 0.054), (0.274, 0.874, 0.920, 0.060),
              (0.399, 0.829, 0.888, 0.076), (0.459, 0.771, 0.850, 0.078),
              (0.513, 0.684, 0.790, 0.068)], graphite, power: 0.41)
        let angle: Float = 0.48
        box(V(0.886, 0.380, 0), V(0.018, 0.071, 0.140), 0.007, black).eulerAngles.z = angle
        box(V(0.899, 0.366, 0), V(0.010, 0.027, 0.105), 0.004, red).eulerAngles.z = angle
        for s: Float in [-1, 1] {
            rod(V(0.829, 0.390, s * 0.065), V(0.829, 0.390, s * 0.090), 0.030, black)
            rod(V(0.829, 0.390, s * 0.089), V(0.829, 0.390, s * 0.095), 0.024, amber)
            let low = V(0.668, 0.249, s * 0.128)
            let high = V(0.585, 0.516, s * 0.128)
            let axis = simd_normalize(high - low)
            let side = V(axis.y, -axis.x, 0)
            rod(low, high, 0.011, chrome)
            rod(low + 0.055 * axis, low + 0.145 * axis, 0.017, black)
            rod(low + 0.124 * axis, high, 0.019, rubber)
            rod(low + 0.036 * axis, low + 0.064 * axis, 0.019, graphite)
            let pivot = low + 0.046 * axis
            rod(pivot + V(0, 0, 0.012*s), pivot + V(0, 0, 0.023*s), 0.010, silver)
            rod(pivot + V(0, 0, 0.023*s), pivot + V(0, 0, 0.025*s), 0.005, black)
            for offset: Float in [0.063, 0.238] {
                let seat = low + axis * offset
                rod(seat, seat + 0.014 * axis, 0.024, silver)
                rod(seat + 0.008 * axis, seat + 0.012 * axis, 0.030, graphite)
            }
            var turn = [V]()
            for j in 0...128 {
                let f = Float(j) / 128
                let a = 16 * Float.pi * f
                let center = low + axis * (0.077 + 0.161 * f)
                turn.append(center + side * (0.026 * cos(a)) + V(0, 0, 0.026 * sin(a)))
            }
            tube(turn, 0.0045, red)
            rod(V(0.339, 0.204, s * 0.088), V(0.635, 0.235, s * 0.088), 0.025, black)
        }
        let caseOutline: [(Float, Float)] = [
            (0.352, 0.225), (0.363, 0.211), (0.665, 0.173), (0.688, 0.176),
            (0.704, 0.189), (0.713, 0.214), (0.716, 0.241), (0.706, 0.263),
            (0.684, 0.279), (0.476, 0.338), (0.452, 0.339), (0.365, 0.300), (0.355, 0.283)
        ]
        panel(caseOutline.map { V($0.0, $0.1, 0.111) }, 0.026, 0.006, black)
        panel(caseOutline.map { V($0.0, $0.1, 0.142) }, 0.043, 0.009, graphite)
        let inset = caseOutline.map { V(0.528 + ($0.0 - 0.528) * 0.866,
                                      0.247 + ($0.1 - 0.247) * 0.660, 0.166) }
        panel(inset, 0.008, 0.003, black)
        let face = inset.map { V(0.528 + ($0.x - 0.528) * 0.971, 0.247 + ($0.y - 0.247) * 0.908, 0.171) }
        panel(face, 0.004, 0.001, rubber)
        for y: Float in [0.204, 0.231, 0.258] {
            rod(V(0.673, y, 0.162), V(0.673, y, 0.174), 0.0065, black)
            rod(V(0.673, y, 0.174), V(0.673, y, 0.176), 0.0035, graphite)
        }
        tube([V(0.456, 0.291, 0.179), V(0.458, 0.184, 0.192),
              V(0.443, 0.159, 0.188), V(0.389, 0.152, 0.151), V(0.270, 0.158, 0.141)], 0.010, black)
        rod(V(0.456, 0.291, 0.164), V(0.456, 0.291, 0.195), 0.018, black)
        rod(V(0.456, 0.291, 0.195), V(0.456, 0.291, 0.199), 0.011, graphite)
        rod(V(0.456, 0.291, 0.199), V(0.456, 0.291, 0.200), 0.006, black)
    }
}
