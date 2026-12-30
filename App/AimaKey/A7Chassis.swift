import SceneKit
import UIKit

@MainActor
extension A7Model {
    func buildChassis() {
        hull([
            (0.128,-0.298,0.318,0.113), (0.139,-0.316,0.355,0.14),
            (0.165,-0.341,0.376,0.157), (0.252,-0.359,0.417,0.186),
            (0.280,-0.352,0.422,0.191), (0.294,-0.340,0.419,0.184)
        ], black, power: 0.30)
        box(V(0.004,0.287,0), V(0.627,0.023,0.365), 0.011, black)
        box(V(-0.115,0.298,0), V(0.369,0.009,0.322), 0.004, graphite)
        box(V(-0.091,0.302,0), V(0.291,0.004,0.304), 0.002, rubber)
        for i in 0..<7 {
            let x = -0.230 + Float(i) * 0.039
            for s: Float in [-1,1] {
                rod(V(x,0.304,0.010*s), V(x+0.018,0.304,0.124*s), 0.0023, graphite)
                rod(V(x+0.018,0.304,0.124*s), V(x+0.03,0.304,0.124*s), 0.0023, graphite)
                rod(V(x+0.005,0.304,0.056*s), V(x+0.005,0.305,0.056*s), 0.0038, black)
            }
        }
        // 前围顺着轮拱让出转向间隙，再与上车头的黑色灯座搭接。
        hull([
            (0.158,-0.345,-0.243,0.143), (0.218,-0.365,-0.200,0.181),
            (0.272,-0.380,-0.189,0.193), (0.314,-0.399,-0.242,0.196),
            (0.356,-0.421,-0.264,0.198), (0.433,-0.459,-0.281,0.196),
            (0.509,-0.517,-0.296,0.194), (0.546,-0.609,-0.306,0.189),
            (0.566,-0.674,-0.311,0.181), (0.581,-0.677,-0.310,0.189),
            (0.590,-0.638,-0.318,0.182)
        ], black, power: 0.38)
        let number = racingNumber()
        let vent = weave(graphite)
        for s: Float in [-1,1] {
            func side(_ p: [(Float, Float)], _ z: Float) -> [V] { p.map { V($0.0,$0.1,z*s) } }
            panel(side([(-0.408,0.306),(-0.492,0.547),(-0.345,0.585),(-0.307,0.533),
                        (-0.274,0.43),(-0.263,0.349),(-0.236,0.3),(-0.18,0.284),(0.036,0.287),
                        (0.094,0.21),(0.071,0.172),(-0.286,0.171),(-0.338,0.195)],
                       0.174), 0.042, 0.010, black)
            panel(side([(-0.028,0.28),(0.357,0.282),(0.304,0.21),(0.056,0.186)],
                       0.180), 0.029, 0.005, graphite)
            panel(side([(0.006,0.273),(0.345,0.275),(0.295,0.216),(0.065,0.195),(0.035,0.219)],
                       0.195), 0.006, 0.002, black)
            panel(side([(0.326,0.285),(0.390,0.322),(0.309,0.183),(0.273,0.184)],
                       0.188), 0.028, 0.006, rubber)
            panel(side([(-0.467,0.533),(-0.402,0.487),(-0.331,0.243),(-0.351,0.205),(-0.384,0.263)],
                       0.193), 0.018, 0.005, black)
            panel(side([(-0.459,0.521),(-0.408,0.48),(-0.339,0.246),(-0.352,0.219),(-0.379,0.271)],
                       0.202), 0.005, 0.002, vent)
            for x: Float in [0.242, 0.105, -0.21] {
                rod(V(x,0.203,s*0.189), V(x,0.203,s*0.198), 0.006, graphite)
                rod(V(x,0.203,s*0.198), V(x,0.203,s*0.199), 0.0035, black)
            }
            let trim = side([(-0.342,0.581),(-0.307,0.529),(-0.296,0.505),(-0.270,0.364),
                             (-0.256,0.325),(-0.237,0.296),(-0.213,0.282),(-0.186,0.279),(0.015,0.279)],0.197)
            tube(trim,0.0064,yellow)
            var corners = side([(-0.448,0.542),(-0.348,0.582),(-0.321,0.517),(-0.414,0.478)],0.198)
            if s < 0 { corners = [corners[1],corners[0],corners[3],corners[2]] }
            decal(number,corners)
            panel(side([(-0.036,0.155),(-0.004,0.192),(0.060,0.197),(0.081,0.17)],
                       0.19), 0.039,0.006,graphite)
            rod(V(0.042,0.141,s*0.166),V(0.283,0.143,s*0.166),0.009,black)
            rod(V(0.283,0.143,s*0.166),V(0.304,0.193,s*0.166),0.009,black)
            rod(V(0.026,0.147,s*0.163),V(0.026,0.147,s*0.196),0.015,black)
            rod(V(0.026,0.147,s*0.195),V(0.026,0.147,s*0.198),0.006,graphite)
            for x: Float in [-0.249,0.011] {
                rod(V(x,0.300,0.143*s), V(x,0.304,0.143*s), 0.0043,silver)
            }
        }
    }

    private func racingNumber() -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: CGSize(width: 184, height: 114), format: format).image { _ in
            ("26" as NSString).draw(at: CGPoint(x: 16, y: -2), withAttributes: [
                .font: UIFont.italicSystemFont(ofSize: 104).withWeight(.black), .foregroundColor: UIColor.white
            ])
        }
    }
}

private extension UIFont {
    func withWeight(_ weight: UIFont.Weight) -> UIFont {
        let descriptor = fontDescriptor.addingAttributes([.traits: [UIFontDescriptor.TraitKey.weight:weight]])
        return UIFont(descriptor: descriptor, size: pointSize)
    }
}
