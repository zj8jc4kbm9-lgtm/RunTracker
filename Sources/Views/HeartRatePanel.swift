import SwiftUI
import CoreBluetooth

final class HeartRateMonitor: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    @Published private(set) var bpm: Int?
    @Published private(set) var devices: [CBPeripheral] = []
    @Published private(set) var connectedName: String?
    @Published private(set) var status = "Не подключён"
    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var lastUpdate = Date.distantPast
    private let service = CBUUID(string: "180D")
    private let measurement = CBUUID(string: "2A37")
    func scan() {
        if central == nil { central = CBCentralManager(delegate: self, queue: .main); return }
        guard central?.state == .poweredOn else { status = "Bluetooth недоступен"; return }
        devices = []
        status = "Поиск пульсометров"
        central?.scanForPeripherals(withServices: [service])
    }
    func connect(_ device: CBPeripheral) {
        central?.stopScan()
        if let peripheral { central?.cancelPeripheralConnection(peripheral) }
        peripheral = device
        status = "Подключение"
        central?.connect(device)
    }
    func disconnect() {
        central?.stopScan()
        if let peripheral { central?.cancelPeripheralConnection(peripheral) }
        peripheral = nil; connectedName = nil; bpm = nil; status = "Не подключён"
    }
    func expire() { if Date().timeIntervalSince(lastUpdate) > 15 { bpm = nil } }
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state == .poweredOn { scan() }
        else { status = "Включи Bluetooth и разреши доступ"; bpm = nil }
    }
    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        if !devices.contains(where: { $0.identifier == peripheral.identifier }) { devices.append(peripheral) }
    }
    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard self.peripheral?.identifier == peripheral.identifier else { central.cancelPeripheralConnection(peripheral); return }
        connectedName = peripheral.name ?? "Пульсометр"; status = "Подключён"; peripheral.delegate = self
        peripheral.discoverServices([service])
    }
    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard self.peripheral?.identifier == peripheral.identifier else { return }
        connectedName = nil; bpm = nil; status = "Связь потеряна"; self.peripheral = nil
    }
    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        guard self.peripheral?.identifier == peripheral.identifier else { return }
        status = "Не удалось подключиться"; self.peripheral = nil
    }
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        for s in peripheral.services ?? [] where s.uuid == service { peripheral.discoverCharacteristics([measurement], for: s) }
    }
    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        for c in service.characteristics ?? [] where c.uuid == measurement { peripheral.setNotifyValue(true, for: c) }
    }
    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard self.peripheral?.identifier == peripheral.identifier, error == nil, characteristic.uuid == measurement, let data = characteristic.value else { return }
        let bytes = [UInt8](data)
        guard bytes.count >= 2 else { return }
        let wide = bytes[0] & 1 != 0
        guard !wide || bytes.count >= 3 else { return }
        let value = wide ? Int(bytes[1]) | (Int(bytes[2]) << 8) : Int(bytes[1])
        guard (20...250).contains(value) else { return }
        bpm = value; lastUpdate = Date()
    }
}
struct HeartRatePanel: View {
    @ObservedObject var monitor: HeartRateMonitor
    @State private var show = false
    var body: some View {
        HStack {
            Image(systemName: "heart.fill").foregroundStyle(monitor.bpm == nil ? Color.primary : Color.runAccent)
            VStack(alignment: .leading) {
                Text("Пульс").font(.caption).foregroundStyle(.secondary)
                Text(monitor.bpm.map { "\($0) уд/мин" } ?? "—").font(.title2.bold().monospacedDigit()).contentTransition(.numericText())
            }
            Spacer()
            Button(monitor.connectedName ?? "Подключить") { show = true; if monitor.connectedName == nil { monitor.scan() } }
                .modifier(RunGlassButton())
        }.padding(16).background(.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 20))
        .sheet(isPresented: $show) {
            NavigationStack {
                List {
                    Section { Text(monitor.status); if let name = monitor.connectedName { Text(name); Button("Отключить", role: .destructive) { monitor.disconnect() } } }
                    Section("Пульсометры") {
                        ForEach(monitor.devices, id: \.identifier) { device in
                            Button(device.name ?? device.identifier.uuidString) { monitor.connect(device) }
                        }
                        Button("Обновить поиск") { monitor.scan() }
                    }
                }.navigationTitle("Bluetooth").toolbar { ToolbarItem(placement: .confirmationAction) { Button("Готово") { show = false } } }
            }
        }
    }
}
