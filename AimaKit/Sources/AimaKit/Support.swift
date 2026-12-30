import CommonCrypto
import CryptoKit
import Foundation
import Security

/// 协议与网络层统一使用的错误类型，消息直接面向用户（中文）。
public enum AimaError: LocalizedError, Equatable, Sendable {
    case timeout
    case invalidFrame(String)
    case notAuthorized
    case authenticationFailed(String)
    case rejected(code: Int)
    case bluetooth(String)
    case cloud(String, requiresLogin: Bool = false)
    case invalidKey(String)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .timeout: "车辆应答超时"
        case .invalidFrame(let reason): "车辆数据格式无效：\(reason)"
        case .notAuthorized: "尚未通过车辆认证"
        case .authenticationFailed(let reason): "车辆认证失败：\(reason)"
        case .rejected(let code): "车辆拒绝了指令（状态码 \(code)）"
        case .bluetooth(let message): message
        case .cloud(let message, _): message
        case .invalidKey(let reason): "钥匙无效：\(reason)"
        case .cancelled: "操作已取消"
        }
    }

    public var requiresLogin: Bool {
        if case .cloud(_, let requiresLogin) = self { return requiresLogin }
        return false
    }
}

// MARK: - 字节工具

public extension Array where Element == UInt8 {
    init?(hex: String) {
        let clean = hex.filter { !$0.isWhitespace }
        guard clean.count % 2 == 0 else { return nil }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(clean.count / 2)
        var index = clean.startIndex
        while index < clean.endIndex {
            let next = clean.index(index, offsetBy: 2)
            guard let byte = UInt8(clean[index..<next], radix: 16) else { return nil }
            bytes.append(byte)
            index = next
        }
        self = bytes
    }

    var hex: String { map { String(format: "%02X", $0) }.joined() }
}

// MARK: - 密码学

public enum AimaCrypto {
    public static func sha256(_ data: [UInt8]) -> [UInt8] { Array(SHA256.hash(data: data)) }

    public static func sha1Hex(_ text: String) -> String {
        Insecure.SHA1.hash(data: Data(text.utf8)).map { String(format: "%02X", $0) }.joined()
    }

    public static func random(_ count: Int) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: count)
        let status = SecRandomCopyBytes(kSecRandomDefault, count, &bytes)
        precondition(status == errSecSuccess, "系统随机数生成失败")
        return bytes
    }

    /// AES-128-ECB + PKCS7。CryptoKit 不提供 ECB，因此使用 CommonCrypto。
    public static func aesECB(_ data: [UInt8], key: [UInt8], encrypt: Bool) throws -> [UInt8] {
        guard key.count == kCCKeySizeAES128 else { throw AimaError.invalidKey("AES 密钥必须为 16 字节") }
        var output = [UInt8](repeating: 0, count: data.count + kCCBlockSizeAES128)
        var moved = 0
        let outputCount = output.count
        let status = key.withUnsafeBytes { keyBytes in
            data.withUnsafeBytes { input in
                output.withUnsafeMutableBytes { out in
                    CCCrypt(CCOperation(encrypt ? kCCEncrypt : kCCDecrypt), CCAlgorithm(kCCAlgorithmAES),
                            CCOptions(kCCOptionECBMode | kCCOptionPKCS7Padding),
                            keyBytes.baseAddress, key.count, nil,
                            input.baseAddress, data.count,
                            out.baseAddress, outputCount, &moved)
                }
            }
        }
        guard status == kCCSuccess else { throw AimaError.invalidFrame("AES 运算失败（\(status)）") }
        return Array(output.prefix(moved))
    }
}

// MARK: - MAC 地址

public enum MACAddress {
    /// 规范化为 `AA:BB:CC:DD:EE:FF`；全 0 或全 F 视为无效。
    public static func normalize(_ value: String) -> String? {
        let compact = value.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: ":", with: "")
            .replacingOccurrences(of: "-", with: "")
            .uppercased()
        guard compact.count == 12, compact.allSatisfy(\.isHexDigit),
              !compact.allSatisfy({ $0 == "0" }), !compact.allSatisfy({ $0 == "F" }) else { return nil }
        var parts: [String] = []
        var index = compact.startIndex
        while index < compact.endIndex {
            let next = compact.index(index, offsetBy: 2)
            parts.append(String(compact[index..<next]))
            index = next
        }
        return parts.joined(separator: ":")
    }
}

// MARK: - 广播解析

public enum AimaAdvertisement {
    public static let companyID: UInt16 = 0x01A8

    /// 解析 CoreBluetooth 的 `CBAdvertisementDataManufacturerDataKey`：
    /// 前 2 字节为小端序公司 ID（A8 01），随后 24 字节中第 13–18 字节倒序即车辆 MAC。
    public static func vehicleMAC(manufacturerData data: [UInt8]) -> String? {
        guard data.count >= 2 + 19, data[0] == 0xA8, data[1] == 0x01 else { return nil }
        let value = Array(data[2...])
        let mac = (13...18).reversed().map { String(format: "%02X", value[$0]) }.joined(separator: ":")
        return MACAddress.normalize(mac)
    }

    /// 广播名形如 `AIMA-D4E5F6`，后 6 位为 MAC 末 3 字节。
    public static func nameMatches(_ name: String?, mac: String) -> Bool {
        guard let name, name.uppercased().hasPrefix("AIMA-") else { return false }
        let suffix = mac.replacingOccurrences(of: ":", with: "").suffix(6)
        return name.uppercased().hasSuffix(suffix)
    }
}
