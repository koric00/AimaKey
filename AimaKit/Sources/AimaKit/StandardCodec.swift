import Foundation

/// 爱玛 Standard / Standard 2.1 协议（GATT 7800/7801/7802）的帧编解码。
/// 移植自 OpenRide `AimaStandardCodec`（Apache-2.0）。
public struct StandardReply: Equatable, Sendable {
    public let command: UInt8
    public let data: [UInt8]
}

public enum StandardCodec {
    /// CRC-16：初值 0，多项式 0xA8B3，MSB 优先，不反转。
    public static func crc16(_ data: [UInt8]) -> UInt16 {
        var crc: UInt16 = 0
        for byte in data {
            crc ^= UInt16(byte) << 8
            for _ in 0..<8 {
                crc = (crc & 0x8000) != 0 ? (crc << 1) ^ 0xA8B3 : crc << 1
            }
        }
        return crc
    }

    /// 外层帧：`[flags][len][body]`，body = `[cmd][crc8][data…]`，有密钥时 body 做 AES-ECB。
    public static func encode(command: UInt8, data: [UInt8] = [], key: [UInt8]? = nil) throws -> [UInt8] {
        guard data.count <= 222 else { throw AimaError.invalidFrame("数据过长") }
        var plain: [UInt8] = [UInt8(data.count + 2), command, 0] + data
        plain[2] = UInt8(crc16(plain) & 0xFF)
        let body = Array(plain[1...])
        let encoded = try key.map { try AimaCrypto.aesECB(body, key: $0, encrypt: true) } ?? body
        let padding = key == nil ? 0 : encoded.count - body.count
        let flags = UInt8((padding & 0x8F) | (key == nil ? 0 : 0x80))
        return [flags, UInt8(encoded.count)] + encoded
    }

    public static func decode(_ packet: [UInt8], key: [UInt8]? = nil, requireEncryption: Bool? = nil) throws -> StandardReply {
        guard packet.count >= 4, Int(packet[1]) + 2 == packet.count else { throw AimaError.invalidFrame("长度错误") }
        let encrypted = packet[0] & 0x80 != 0
        if (requireEncryption ?? (key != nil)) && !encrypted { throw AimaError.invalidFrame("应答未加密") }
        guard packet[0] & 0x70 == 0 else { throw AimaError.invalidFrame("标志位错误") }
        let payload = Array(packet[2...])
        let body: [UInt8]
        if encrypted {
            guard let key else { throw AimaError.invalidFrame("缺少会话密钥") }
            body = try AimaCrypto.aesECB(payload, key: key, encrypt: false)
        } else {
            body = payload
        }
        guard body.count >= 2 else { throw AimaError.invalidFrame("内容过短") }
        let padding = Int(packet[0] & 0x7F)
        let expectedPadding = packet.count - 2 - body.count
        let paddingOK = encrypted ? (padding == expectedPadding || (padding == 0 && expectedPadding == 16)) : padding == 0
        guard paddingOK else { throw AimaError.invalidFrame("填充错误") }
        var check: [UInt8] = [UInt8(body.count)] + body
        check[2] = 0
        guard UInt8(crc16(check) & 0xFF) == body[1] else { throw AimaError.invalidFrame("校验失败") }
        return StandardReply(command: body[0], data: Array(body[2...]))
    }
}

/// 把通知分片重组成完整帧（按 `[1] + 2` 计算长度）。
public struct StandardFrameAssembler: Sendable {
    private var pending: [UInt8] = []
    public init() {}

    public mutating func append(_ fragment: [UInt8]) throws -> [[UInt8]] {
        guard !fragment.isEmpty, pending.count + fragment.count <= 2048 else {
            pending = []
            throw AimaError.invalidFrame("分片长度异常")
        }
        pending += fragment
        var frames: [[UInt8]] = []
        while pending.count >= 2 {
            let size = Int(pending[1]) + 2
            guard (4...258).contains(size) else {
                pending = []
                throw AimaError.invalidFrame("帧长度异常")
            }
            guard pending.count >= size else { break }
            frames.append(Array(pending[0..<size]))
            pending.removeFirst(size)
        }
        return frames
    }
}
