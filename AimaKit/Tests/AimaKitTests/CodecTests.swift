import Foundation
import Testing
@testable import AimaKit

private func hex(_ value: String) -> [UInt8] { [UInt8](hex: value)! }

/// 标准答案来自 OpenRide `StandardProtocolChecks.kt` 与 `AimaCloudClientTest.kt`。
struct CodecTests {
    @Test func crc16MatchesGoldenValue() {
        #expect(StandardCodec.crc16(hex("0325005A")) == 0xC895)
    }

    @Test func plaintextFrameMatchesGolden() throws {
        let frame = try StandardCodec.encode(command: 0x25, data: hex("5A"))
        #expect(frame == hex("000325955A"))
        let reply = try StandardCodec.decode(frame)
        #expect(reply == StandardReply(command: 0x25, data: hex("5A")))
    }

    @Test func encryptedFrameMatchesGolden() throws {
        let key = hex("000102030405060708090A0B0C0D0E0F")
        let frame = try StandardCodec.encode(command: 0x25, data: hex("5A"), key: key)
        #expect(frame == hex("8D10A6BB8F09EF154E05693E2C3ECF43176E"))
        #expect(try StandardCodec.decode(frame, key: key) == StandardReply(command: 0x25, data: hex("5A")))
    }

    @Test func aesECBKnownAnswer() throws {
        // NIST SP 800-38A；PKCS7 会多出一个整块填充，只比较第一块。
        let out = try AimaCrypto.aesECB(hex("6BC1BEE22E409F96E93D7E117393172A"),
                                        key: hex("2B7E151628AED2A6ABF7158809CF4F3C"), encrypt: true)
        #expect(Array(out.prefix(16)) == hex("3AD77BB40D7A3660A89ECAF32466EF97"))
    }

    @Test func blockAlignedBodyUsesZeroPaddingFlag() throws {
        let key = hex("000102030405060708090A0B0C0D0E0F")
        let data = (1...14).map(UInt8.init)
        let packet = try StandardCodec.encode(command: 0x31, data: data, key: key)
        #expect(packet[0] == 0x80)
        #expect(try StandardCodec.decode(packet, key: key).data == data)
    }

    @Test func decoderRejectsCorruption() throws {
        var badCRC = hex("000325955A")
        badCRC[3] ^= 1
        #expect(throws: AimaError.self) { try StandardCodec.decode(badCRC) }

        let key = hex("000102030405060708090A0B0C0D0E0F")
        var tampered = try StandardCodec.encode(command: 0x25, data: (0..<24).map(UInt8.init), key: key)
        tampered[2] ^= 1
        #expect(throws: (any Error).self) { try StandardCodec.decode(tampered, key: key) }

        var badLength = hex("000325955A")
        badLength[1] += 1
        #expect(throws: AimaError.self) { try StandardCodec.decode(badLength) }

        // 有密钥时拒绝明文应答
        let plain = try StandardCodec.encode(command: 0x83, data: [1])
        #expect(throws: AimaError.self) { try StandardCodec.decode(plain, key: key) }
    }

    @Test func assemblerHandlesFragmentsAndCombinedPackets() throws {
        let first = hex("000325955A")
        let second = hex("8D10A6BB8F09EF154E05693E2C3ECF43176E")
        var assembler = StandardFrameAssembler()
        #expect(try assembler.append(Array(first[0..<3])).isEmpty)
        let frames = try assembler.append(Array(first[3...]) + second)
        #expect(frames == [first, second])
    }

    @Test func cloudSigningMatchesOfficialVectors() {
        let regular = AimaCloudSigning.body(
            path: "/user/appUser/sendSmsCode",
            fields: ["mobile": .string("13800138000"), "type": .string("2")],
            now: Date(timeIntervalSince1970: 1_700_000_000.123), nonce: "0123456789abcdefghij")
        #expect(regular["timestamp"] == .string("1700000000123"))
        #expect(regular["url"] == .string("/appUser/sendSmsCode"))
        #expect(regular["sign"] == .string("18EB26D485F42979147865B050A205B32FB0A805"))

        let empty = AimaCloudSigning.body(
            path: "/veh/userVehicleRelation/myVehicleList",
            now: Date(timeIntervalSince1970: 1_700_000_000.456), nonce: "ABCDEFGHIJKLMNOPQRST")
        #expect(Set(empty.keys) == ["timestamp", "nonce", "url", "sign"])
        #expect(empty["url"] == .string("/userVehicleRelation/myVehicleList"))
        #expect(empty["sign"] == .string("EC49F67649612197CB480E87A727025D7F161F84"))
    }

    /// 与实车广播结构相同的虚构数据。
    @Test func advertisementMAC() {
        let manufacturer = hex("A801") + hex("000102030405060708090A0B0CF6E5D4C3B2A10000000000")
        let mac = AimaAdvertisement.vehicleMAC(manufacturerData: manufacturer)
        #expect(mac == "A1:B2:C3:D4:E5:F6")
        #expect(AimaAdvertisement.nameMatches("AIMA-D4E5F6", mac: mac!))
        #expect(!AimaAdvertisement.nameMatches("AIMA-000000", mac: mac!))
        #expect(AimaAdvertisement.vehicleMAC(manufacturerData: hex("4C00") + manufacturer) == nil)
    }

    @Test func macNormalization() {
        #expect(MACAddress.normalize("a1-b2-c3-d4-e5-f6") == "A1:B2:C3:D4:E5:F6")
        #expect(MACAddress.normalize("A1B2C3D4E5F6") == "A1:B2:C3:D4:E5:F6")
        #expect(MACAddress.normalize("00:00:00:00:00:00") == nil)
        #expect(MACAddress.normalize("12345") == nil)
    }

    @Test func importsOpenRideKeyFile() throws {
        let json = #"{"protocol":"STANDARD","bluetoothMac":"aa:bb:cc:dd:ee:ff","k1":"00112233445566778899aabbccddeeff"}"#
        let key = try VehicleKey.importJSON(Data(json.utf8))
        #expect(key.protocol == .standard)
        #expect(key.bluetoothMac == "AA:BB:CC:DD:EE:FF")
        #expect(key.k1 == "00112233445566778899AABBCCDDEEFF")
        #expect(throws: AimaError.self) {
            try VehicleKey.importJSON(Data(#"{"protocol":"STANDARD","bluetoothMac":"AA:BB:CC:DD:EE:FF","k0":"00"}"#.utf8))
        }
    }

    @Test func cloudVehicleParsing() {
        let standard = AimaCloudClient.parseVehicle(
            ["id": 7, "vehicleNick": "小绿", "bluetoothMac": "a1b2c3d4e5f6",
             "bluetoothKey": "00112233445566778899aabbccddeeff", "evcuType": 10], index: 0)
        #expect(standard.key?.protocol == .standard)
        #expect(standard.key?.k1 == "00112233445566778899AABBCCDDEEFF")
        #expect(standard.mac == "A1:B2:C3:D4:E5:F6")
        #expect(standard.evcuType == "10")
        #expect(standard.note == nil)

        let k0Only = AimaCloudClient.parseVehicle(["bluetoothMac": "A1:B2:C3:D4:E5:F6", "cdKey": "X"], index: 1)
        #expect(k0Only.key == nil)
        #expect(k0Only.note != nil)
    }
}
