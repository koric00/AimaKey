import SceneKit
import UIKit
import simd

extension A7Model {
    /// 与车身绑定的是细纹。长条柔光箱固定在摄影棚中，反射随观察方向变化。
    static let studioFinish = """
    #pragma body
    {
        float3 pos = (scn_frame.inverseViewTransform * float4(_surface.position, 1.0)).xyz;
        float3 nrm = normalize((scn_frame.inverseViewTransform * float4(_surface.normal, 0.0)).xyz);
        float3 eye = normalize(scn_frame.inverseViewTransform[3].xyz - pos);
        float3 ray = reflect(-eye,nrm);
        float grazing = 1.0 - saturate(dot(nrm,eye));
        float rough = float(_surface.roughness);
        float metal = float(_surface.metalness);
        float gloss = 1.0 - smoothstep(0.22,0.68,rough);

        // 两条顶灯及后侧的窄轮廓灯。用反射光线与灯平面的交点计算半影。
        float3 ceiling = pos + ray * ((2.78-pos.y) / max(0.04,ray.y));
        float penumbra = 0.06 + rough*rough*1.65;
        float bright = (1.0-smoothstep(0.045,0.055+penumbra,abs(ceiling.z + 0.54 - 0.13*ceiling.x)))
                    * (1.0-smoothstep(1.9,2.2+penumbra,abs(ceiling.x)));
        float broad = (1.0-smoothstep(0.04,0.24+penumbra,abs(ceiling.z - 1.27 + 0.30*ceiling.x)))
                    * (1.0-smoothstep(1.45,2.10+penumbra,abs(ceiling.x + 0.45)));
        float3 side = pos + ray * ((2.86-abs(pos.z)) / max(0.05,abs(ray.z)));
        float rim = (1.0-smoothstep(0.08,0.21+penumbra,abs(side.x + 1.25 - 0.24*side.y)))
                  * (1.0-smoothstep(0.92,1.2+penumbra,abs(side.y-1.35)));
        float reflectance = 0.012 + 0.32*gloss*gloss + 0.22*metal;
        float glossLight = ((bright + 0.4*broad)*step(0.0,ray.y) + 0.46*rim) * reflectance;
        float fresnel = grazing*grazing*grazing;
        float edgeLight = fresnel * (0.10+0.32*gloss) * smoothstep(-0.3,0.6,ray.y);

        // 降低轮毂、座桶底部和脚踏接缝的间接光，避免背光处像正面一样亮。
        float axleDist = length(float2(abs(pos.x)-0.635,pos.y-0.235));
        float behindRim = (1.0-smoothstep(0.105,0.175,axleDist)) * (1.0-smoothstep(0.028,0.090,abs(pos.z)));
        float underBody = (1.0-smoothstep(0.08,0.49,pos.y)) * (1.0-smoothstep(0.025,0.20,abs(pos.z)));
        float contact = 1.0 - 0.65*behindRim - (1.0-0.65*behindRim)*0.23*underBody;
        contact *= 0.45 + 0.55*smoothstep(0.0,0.076,pos.y);
        float3 result = float3(_output.color.rgb);
        result = result * (0.65 + 0.38*smoothstep(0.015,0.55,max(result.x,result.y)));
        float lightStrip = 1.0 - smoothstep(0.035,0.18+penumbra,abs(side.y-1.84+side.x*0.24));
        lightStrip *= 1.0 - smoothstep(1.9,3.1,abs(side.x));
        float flank = lightStrip * (0.022+0.28*gloss+0.09*metal);
        result += float3(1.0,0.995,0.98) * (glossLight + edgeLight + flank);
        // 刹车盘车削纹，和轮轴同心。仅作用于高金属度的刹车工作面。
        float annulus = smoothstep(0.089,0.100,axleDist) * (1.0-smoothstep(0.128,0.14,axleDist));
        float rotor = annulus * smoothstep(0.67,0.74,metal) * abs(nrm.z);
        float brush = sin(axleDist*4900.0) * (1.0-smoothstep(0.00075,0.002,fwidth(axleDist)));
        result += rotor * (0.083+0.05*brush+0.085*abs(nrm.z*pos.y));

        // 细颗粒使用三维坐标采样，相机拖动时不会滑过表面。
        float3 cell = floor(pos * 512.0);
        float3 h = fract(cell * float3(0.1031,0.1030,0.0973));
        h += dot(h, h.yzx + 33.33);
        float grain = fract((h.x + h.y)*h.z) - 0.5;
        float detail = 1.0-smoothstep(0.002,0.005,length(fwidth(pos)));
        result *= 1.0 + grain * detail * mix(0.023,0.25,smoothstep(0.35,0.81,rough));
        _output.color.rgb = result * contact;
    }
    """
}

extension A7Model {
    // 一张可以平铺的皮纹。用同一个高度场计算凹凸方向与颜色，以免暗面和高光错位。
    private static let grainMaps: (color: UIImage?, normal: UIImage?) = {
        let size = 256
        var seed: UInt32 = 6811
        var grain: [Float] = []
        for _ in 0..<(size*size) {
            seed = 1664525 &* seed &+ 1013904223
            grain.append(Float(seed >> 16) / 65535 - 0.5)
        }
        func value(_ x: Int, _ y: Int) -> Float {
            grain[(y & 255)*size+(x & 255)]
        }
        func height(_ x: Int, _ y: Int) -> Float {
            let surround = value(x-1,y) + value(x+1,y) + value(x,y-1) + value(x,y+1)
            let base = value(x,y) * 0.54 + surround * 0.20
            return base - max(0, -base - 0.12) * 0.83
        }
        var albedo = [UInt8](), relief = [UInt8]()
        albedo.reserveCapacity(size*size*4)
        relief.reserveCapacity(size*size*4)
        for y in 0..<size {
            for x in 0..<size {
                let b = UInt8(clamping: Int(45 + 21 * height(x,y)))
                albedo += [b,b,b+2,255]
                let dx = height(x-1,y) - height(x+1,y)
                let dy = height(x,y+1) - height(x,y-1)
                let n = simd_normalize(V(dx*0.29,dy*0.29,1)) * 127
                relief += [UInt8(n.x+128),UInt8(n.y+128),UInt8(n.z+128),255]
            }
        }
        func texture(_ bytes: [UInt8]) -> UIImage? {
            guard let provider = CGDataProvider(data: Data(bytes) as CFData),
                  let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let map = CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32,
                                    bytesPerRow: size*4, space: space,
                                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                                    provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
                else { return nil }
            return UIImage(cgImage: map)
        }
        return (texture(albedo), texture(relief))
    }()

    func finishSaddle() {
        let grain = Self.grainMaps
        guard let color = grain.color, let normal = grain.normal else { return }
        leather.diffuse.contents = color
        leather.normal.contents = normal
        for input in [leather.diffuse, leather.normal] {
            input.wrapS = .repeat
            input.wrapT = .repeat
            input.contentsTransform = SCNMatrix4MakeScale(3.4,1.85,1)
            input.mipFilter = .linear
            input.maxAnisotropy = 6
        }
    }

    // 透光漆层下的斜纹面板，按车体局部坐标映射，随视距滤掉过密的条纹。
    func weave(_ base: SCNMaterial) -> SCNMaterial {
        let m = base.copy() as! SCNMaterial
        m.roughness.contents = 0.41
        m.metalness.contents = 0.31
        m.shaderModifiers = [.fragment: Self.studioFinish + """

        {
            float3 p = (scn_frame.inverseViewTransform * float4(_surface.position,1.0)).xyz;
            float2 tex = float2(p.x+p.z,p.y-p.x*0.15) * 295.0;
            float2 tile = floor(tex);
            float axis = step(2.0,4.0*fract((tile.x+tile.y)*0.25));
            float k = mix(tex.x,tex.y,axis);
            float fine = cos(k*6.28318) * 0.33 + cos(k*25.13274)*0.14;
            float value = (axis-0.5)*0.57 + fine;
            _output.color.rgb *= 1.0 + value*(1.0-smoothstep(0.6,1.65,length(fwidth(tex))));
        }
        """]
        return m
    }
}
