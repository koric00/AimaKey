import AimaKit
import CoreBluetooth
import Foundation
import UIKit

/// CoreBluetooth 实现的 Standard 协议传输层。所有回调走主队列。
@MainActor
final class BLEVehicleTransport: NSObject, VehicleTransport {
    private static let identifierDefaultsKey = "vehicle.peripheral."
    private static let advertisedServices = [CBUUID(string: "FF78")]
    /// 实车广播里同时带 FF78（控制服务）和 1812（HID）。后台扫描必须指定服务号，否则 iOS 不返回任何结果。
    private static let backgroundScanServices = advertisedServices + [CBUUID(string: "1812")]

    let mac: String
    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var characteristics: [StandardChannel: CBCharacteristic] = [:]
    private var queues: [StandardChannel: FragmentQueue] = [:]

    private let poweredOn = PendingOperation()
    private let found = PendingOperation()
    private let connected = PendingOperation()
    private let servicesDiscovered = PendingOperation()
    private let characteristicsDiscovered = PendingOperation()
    private let notifyEnabled = PendingOperation()
    private let written = PendingOperation()
    private var pendingCharacteristicServices = 0

    /// 状态说明，供界面显示。
    var onStatus: ((String) -> Void)?
    var onDisconnect: (() -> Void)?

    init(mac: String) {
        self.mac = mac
        super.init()
        StandardChannel.allCases.forEach { queues[$0] = FragmentQueue() }
        central = CBCentralManager(delegate: self, queue: nil)
    }

    var isConnected: Bool { peripheral?.state == .connected && characteristics.count == StandardChannel.allCases.count }

    // MARK: VehicleTransport

    func connect() async throws {
        if isConnected { return }
        try await waitForPoweredOn()
        let target: CBPeripheral
        if let known = knownPeripheral(), (try? await open(known, timeout: .seconds(6))) != nil {
            target = known
        } else {
            target = try await scanForVehicle()
            try await open(target, timeout: .seconds(10))
        }
        UserDefaults.standard.set(target.identifier.uuidString, forKey: Self.identifierDefaultsKey + mac)

        onStatus?("正在读取车辆服务…")
        characteristics = [:]
        try await servicesDiscovered.wait(timeout: .seconds(8)) { target.discoverServices(nil) }
        let services = target.services ?? []
        pendingCharacteristicServices = services.count
        if !services.isEmpty {
            try await characteristicsDiscovered.wait(timeout: .seconds(8)) {
                services.forEach { target.discoverCharacteristics(nil, for: $0) }
            }
        }
        for service in services {
            for characteristic in service.characteristics ?? [] {
                if let channel = StandardChannel.allCases.first(where: { CBUUID(string: $0.shortUUID) == characteristic.uuid }) {
                    characteristics[channel] = characteristic
                }
            }
        }
        guard characteristics.count == StandardChannel.allCases.count else {
            let found = services.map(\.uuid.uuidString).joined(separator: ", ")
            disconnect()
            throw AimaError.bluetooth("车辆缺少 7800/7801/7802 特征，可能不是 Standard 协议（发现的服务：\(found)）")
        }
        for channel in StandardChannel.allCases {
            guard let characteristic = characteristics[channel], !characteristic.isNotifying else { continue }
            try await notifyEnabled.wait(timeout: .seconds(5)) { target.setNotifyValue(true, for: characteristic) }
        }
        onStatus?("已连接")
    }

    func write(_ packet: [UInt8], channel: StandardChannel) async throws {
        guard let peripheral, let characteristic = characteristics[channel], peripheral.state == .connected else {
            throw AimaError.bluetooth("车辆蓝牙未连接")
        }
        let withResponse = characteristic.properties.contains(.write)
        let type: CBCharacteristicWriteType = withResponse ? .withResponse : .withoutResponse
        guard packet.count <= peripheral.maximumWriteValueLength(for: type) else {
            throw AimaError.bluetooth("数据包超过蓝牙单次写入长度")
        }
        if withResponse {
            try await written.wait(timeout: .seconds(5)) { peripheral.writeValue(Data(packet), for: characteristic, type: type) }
        } else {
            peripheral.writeValue(Data(packet), for: characteristic, type: type)
        }
    }

    func read(channel: StandardChannel, timeout: Duration) async throws -> [UInt8] {
        try await queues[channel]!.next(timeout: timeout)
    }

    func discardResponses(channel: StandardChannel) { queues[channel]!.clear() }

    func disconnect() {
        if central.isScanning { central.stopScan() }
        if let peripheral { central.cancelPeripheralConnection(peripheral) }
        characteristics = [:]
    }

    // MARK: 查找车辆

    private func waitForPoweredOn() async throws {
        switch central.state {
        case .poweredOn: return
        case .unauthorized: throw AimaError.bluetooth("请在“设置”中允许本 App 使用蓝牙")
        case .unsupported: throw AimaError.bluetooth("此设备不支持蓝牙低功耗（模拟器无法连接真车）")
        case .poweredOff: throw AimaError.bluetooth("请打开手机蓝牙")
        default:
            do {
                try await poweredOn.wait(timeout: .seconds(5)) {}
            } catch AimaError.timeout {
                throw AimaError.bluetooth("手机蓝牙尚未就绪，请确认蓝牙已打开")
            }
        }
    }

    /// 已被系统连接的车辆（车辆同时广播 HID 服务，可能被系统保持连接），或上次连接过的车辆。
    private func knownPeripheral() -> CBPeripheral? {
        let systemConnected = central.retrieveConnectedPeripherals(withServices: Self.advertisedServices + [CBUUID(string: "1812")])
        if let match = systemConnected.first(where: { AimaAdvertisement.nameMatches($0.name, mac: mac) }) {
            return match
        }
        if let saved = UserDefaults.standard.string(forKey: Self.identifierDefaultsKey + mac),
           let uuid = UUID(uuidString: saved) {
            return central.retrievePeripherals(withIdentifiers: [uuid]).first
        }
        return nil
    }

    private func open(_ target: CBPeripheral, timeout: Duration) async throws {
        peripheral = target
        target.delegate = self
        guard target.state != .connected else { return }
        onStatus?("正在连接…")
        do {
            try await connected.wait(timeout: timeout) { central.connect(target) }
        } catch {
            central.cancelPeripheralConnection(target)
            throw error
        }
    }

    /// 扫描广播：按厂商数据中的 MAC 精确匹配，广播名兜底。
    private func scanForVehicle() async throws -> CBPeripheral {
        onStatus?("正在搜索车辆…")
        candidate = nil
        // 前台不过滤服务号，兼容广播里不带 FF78 的车型；
        // 后台（锁屏控件、小组件、快捷指令唤起）只能按服务号扫描，iOS 会忽略不带服务号的后台扫描。
        let inForeground = UIApplication.shared.applicationState == .active
        let services = inForeground ? nil : Self.backgroundScanServices
        do {
            try await found.wait(timeout: .seconds(inForeground ? 12 : 15)) {
                central.scanForPeripherals(withServices: services, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
            }
        } catch AimaError.timeout {
            central.stopScan()
            throw AimaError.bluetooth("附近没有找到车辆，请靠近车辆并关闭官方 App 后重试")
        }
        central.stopScan()
        guard let candidate else { throw AimaError.bluetooth("附近没有找到车辆") }
        return candidate
    }

    private var candidate: CBPeripheral?
}

extension BLEVehicleTransport: @preconcurrency CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn: poweredOn.succeed()
        case .poweredOff: poweredOn.fail(AimaError.bluetooth("请打开手机蓝牙"))
        case .unauthorized: poweredOn.fail(AimaError.bluetooth("请在“设置”中允许本 App 使用蓝牙"))
        case .unsupported: poweredOn.fail(AimaError.bluetooth("此设备不支持蓝牙低功耗（模拟器无法连接真车）"))
        default: break
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let manufacturer = (advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data).map { [UInt8]($0) }
        let advertisedMAC = manufacturer.flatMap(AimaAdvertisement.vehicleMAC(manufacturerData:))
        let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name
        let matches = advertisedMAC.map { $0 == mac } ?? AimaAdvertisement.nameMatches(name, mac: mac)
        guard matches, candidate == nil else { return }
        candidate = peripheral
        found.succeed()
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        connected.succeed()
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        connected.fail(AimaError.bluetooth("连接车辆失败：\(error?.localizedDescription ?? "未知错误")"))
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard peripheral == self.peripheral else { return }
        characteristics = [:]
        let failure = AimaError.bluetooth("车辆蓝牙连接已断开")
        [connected, servicesDiscovered, characteristicsDiscovered, notifyEnabled, written].forEach { $0.fail(failure) }
        queues.values.forEach { $0.fail(failure) }
        onDisconnect?()
    }
}

extension BLEVehicleTransport: @preconcurrency CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        if let error { servicesDiscovered.fail(AimaError.bluetooth("读取服务失败：\(error.localizedDescription)")) }
        else { servicesDiscovered.succeed() }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        pendingCharacteristicServices -= 1
        if pendingCharacteristicServices <= 0 { characteristicsDiscovered.succeed() }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        if let error { notifyEnabled.fail(AimaError.bluetooth("订阅车辆应答失败：\(error.localizedDescription)")) }
        else { notifyEnabled.succeed() }
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        if let error { written.fail(AimaError.bluetooth("写入失败：\(error.localizedDescription)")) }
        else { written.succeed() }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, let value = characteristic.value, !value.isEmpty,
              let channel = characteristics.first(where: { $0.value == characteristic })?.key else { return }
        queues[channel]?.push([UInt8](value))
    }
}
