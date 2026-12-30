import Foundation

public enum VehicleProtocolKind: String, Codable, Sendable, Hashable {
    case standard = "STANDARD"
    case standard21 = "STANDARD_2_1"
    case v1 = "V1"
    case v2 = "V2"
    case v3Bind = "V3_BIND"

    /// 本 App 目前只实现了 Standard 系列。
    public var isSupported: Bool { self == .standard || self == .standard21 }
}

/// 本机保存的一辆车的蓝牙钥匙。字段名与 OpenRide 导出的 JSON 兼容。
public struct VehicleKey: Codable, Sendable, Hashable, Identifiable {
    public var id: String { bluetoothMac }
    public var `protocol`: VehicleProtocolKind
    public var bluetoothMac: String
    public var name: String
    public var k1: String?
    public var userId: String?
    public var bluetoothKey: String?
    public var evcuType: String?
    /// 车架号。用于云端 4G 定位等接口；旧版本保存的钥匙没有这一项，同步车辆列表后补上。
    public var vinCode: String?

    public init(protocol: VehicleProtocolKind, bluetoothMac: String, name: String, k1: String? = nil,
                userId: String? = nil, bluetoothKey: String? = nil, evcuType: String? = nil,
                vinCode: String? = nil) {
        self.protocol = `protocol`
        self.bluetoothMac = bluetoothMac
        self.name = name
        self.k1 = k1
        self.userId = userId
        self.bluetoothKey = bluetoothKey
        self.evcuType = evcuType
        self.vinCode = vinCode
    }

    /// 导入 OpenRide 格式的钥匙 JSON：`{"protocol":"STANDARD","bluetoothMac":"…","k1":"…"}`。
    public static func importJSON(_ data: Data) throws -> VehicleKey {
        guard data.count <= 8 * 1024,
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AimaError.invalidKey("不是有效的 JSON")
        }
        let protocolName = (object["protocol"] as? String) ?? "STANDARD"
        guard let kind = VehicleProtocolKind(rawValue: protocolName.uppercased()) else {
            throw AimaError.invalidKey("未知协议 \(protocolName)")
        }
        guard let mac = (object["bluetoothMac"] as? String).flatMap(MACAddress.normalize) else {
            throw AimaError.invalidKey("缺少有效的 bluetoothMac")
        }
        let name = (object["name"] as? String) ?? "AIMA-" + mac.replacingOccurrences(of: ":", with: "").suffix(6)
        var key = VehicleKey(protocol: kind, bluetoothMac: mac, name: name)
        if kind.isSupported {
            guard let k1 = object["k1"] as? String, [UInt8](hex: k1)?.count == 16 else {
                throw AimaError.invalidKey("Standard 协议需要 32 位十六进制的 k1（暂不支持仅含 k0 的首次配对）")
            }
            key.k1 = k1.uppercased()
        } else {
            key.userId = (object["userId"] as? String) ?? (object["uuid"] as? String)
            key.bluetoothKey = object["bluetoothKey"] as? String
        }
        return key
    }
}
