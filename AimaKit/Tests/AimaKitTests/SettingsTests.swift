import Foundation
import Testing
@testable import AimaKit

@MainActor
struct SettingsTests {
    let k1 = "00112233445566778899AABBCCDDEEFF"

    private func connected() async throws -> (FakeStandardVehicle, StandardVehicleDriver) {
        let vehicle = FakeStandardVehicle(ownerKey: [UInt8](hex: k1)!)
        let driver = try StandardVehicleDriver(k1: k1, transport: vehicle, timeout: .milliseconds(600))
        try await driver.authenticate()
        return (vehicle, driver)
    }

    @Test func featurePayloadsMatchOfficialLayout() throws {
        #expect(try VehicleFeature.mute.payload(1) == [1])
        #expect(try VehicleFeature.hillAssist.payload(1) == [1, 0])
        #expect(try VehicleFeature.energyRecovery.payload(3) == [3, 0])
        #expect(try VehicleFeature.autoPowerOff.payload(300) == [0x2C, 0x01])
        #expect(throws: AimaError.self) { try VehicleFeature.alarmSensitivity.payload(5) }
        #expect(try VehicleFeature.autoPowerOff.decode([0x2C, 0x01]) == 300)
        #expect(VehicleFeature.allCases.filter { $0.queryCommand != nil }.count == 8)
    }

    @Test func setAndReadFeature() async throws {
        let (vehicle, driver) = try await connected()
        try await driver.setFeature(.alarmSensitivity, value: 2)
        #expect(vehicle.log.last?.0 == .control && vehicle.log.last?.1 == 29)
        #expect(vehicle.lastControlData == [2])
        vehicle.queryReplies[29] = [2]
        #expect(try await driver.readFeature(.alarmSensitivity) == 2)
        vehicle.rejectControlCode = 4
        await #expect(throws: AimaError.rejected(code: 4)) { try await driver.setFeature(.mute, value: 1) }
    }

    @Test func nfcListParsesReversedIDs() async throws {
        #expect(try NFCKeyList.parseIDs([0x44, 0x33, 0x22, 0x11, 0, 0, 0, 0, 0xFF, 0xFF, 0xFF, 0xFF]) == ["11223344"])
        let (vehicle, driver) = try await connected()
        vehicle.queryReplies[36] = [0x44, 0x33, 0x22, 0x11] + [UInt8](repeating: 0, count: 8)
        vehicle.queryReplies[37] = [0]
        let list = try await driver.readNFC()
        #expect(list.ids == ["11223344"] && list.isEnabled)
        _ = try await driver.deleteNFC(id: "11223344")
        #expect(vehicle.lastControlData == [0x11, 0x22, 0x33, 0x44])
    }

    @Test func nfcLearningWaitsForFinalResult() async throws {
        let (vehicle, driver) = try await connected()
        #expect(try await driver.learnNFC(slot: 2) == .succeeded)
        #expect(vehicle.lastControlData == [2])
        vehicle.nfcLearnCode = 6
        #expect(try await driver.learnNFC(slot: 1) == .needPower)
    }

    @Test func soundSettingsRoundTrip() async throws {
        let parsed = try VehicleSoundSettings.parse([3, 2, 1, 0x1F, 0x05])
        #expect(parsed == VehicleSoundSettings(effectId: 3, volume: 2, eggEnabled: true, supportedEvents: 15, enabledEvents: 5))
        #expect(try parsed.payload() == [3, 2, 1, 5])
        #expect(try VehicleSoundSettings.parse([7]).volume == nil)
        let (vehicle, driver) = try await connected()
        vehicle.queryReplies[25] = [3, 4, 0, 0, 0]
        var sound = try await driver.readSound()
        sound.volume = 4
        _ = try await driver.writeSound(sound)
        #expect(vehicle.lastControlData == [3, 4, 0, 0])
        try await driver.playSound(effectId: 3)
        #expect(vehicle.lastControlData == [0, 3])
    }
}
