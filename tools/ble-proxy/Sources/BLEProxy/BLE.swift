// tools/ble-proxy/Sources/BLEProxy/BLE.swift
//
// CBCentralManager wrapper. One instance per process owns the radio.
// Scans for the FYP service UUID, connects to one ESP at a time,
// negotiates MTU, writes chunks via writeValue(...withResponse),
// subscribes to the data-transfer characteristic for notifications.

import Foundation
import CoreBluetooth

// Constants — must match mobile-app/lib/core/constants/ble_constants.dart
let kServiceUUID = CBUUID(string: "a1b2c3d4-e5f6-7890-abcd-ef1234567890")
let kDataTransferCharUUID = CBUUID(string: "a1b2c3d4-e5f6-7890-abcd-ef1234567892")

protocol BLECallbacks: AnyObject {
    func bleScanResult(esps: [EspDevice])
    func bleTetherStatus(espId: String, status: String, rssi: Int?, error: String?)
    func bleNotificationChunk(espId: String, chunk: Data)
}

final class BLE: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    weak var callbacks: BLECallbacks?
    private var central: CBCentralManager!
    private var discovered: [String: (peripheral: CBPeripheral, name: String, rssi: Int)] = [:]
    private var connectedPeripheral: CBPeripheral?
    private var dataChar: CBCharacteristic?
    private var negotiatedMtu: Int = 23  // GATT default; updated after connect
    // The ESP this proxy WANTS to be connected to (set by connect()). The
    // link-up is completed by tryConnectDesired() from whichever event
    // resolves the peripheral — poweredOn, a scan hit (didDiscover), or a
    // scan-free retrieve-by-id. This makes connect() timing-independent: a
    // per-worker proxy spawns just before its worker, so a connect can race
    // the radio coming up or the first advertisement, and the IPC connect
    // is one-shot (no retry) — so it must wait, not fail.
    private var desiredEspId: String?

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: nil)
    }

    // ── Public API ────────────────────────────────────────────────

    func startScan() {
        guard central.state == .poweredOn else { return }
        central.scanForPeripherals(
            withServices: [kServiceUUID],
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        FileHandle.standardError.write(Data("[ble] scan started\n".utf8))
    }

    func currentEsps() -> [EspDevice] {
        return discovered.map { (id, v) in
            EspDevice(id: id, name: v.name, rssi: v.rssi)
        }
    }

    func connect(espId: String) {
        // Already connected to this ESP? Idempotent ack.
        if let p = connectedPeripheral, p.identifier.uuidString == espId {
            callbacks?.bleTetherStatus(
                espId: espId, status: "tethered",
                rssi: discovered[espId]?.rssi, error: nil)
            return
        }
        // Record intent + report searching. The actual link-up happens in
        // tryConnectDesired(), which fires now if the peripheral is already
        // resolvable and again from didDiscover / didUpdateState otherwise —
        // so a connect that races the radio coming up or the first scan hit
        // never hard-fails its one-shot IPC request; it just waits.
        desiredEspId = espId
        callbacks?.bleTetherStatus(
            espId: espId, status: "searching", rssi: nil, error: nil)
        tryConnectDesired()
    }

    /// Connect to [desiredEspId] when the radio is up and the peripheral is
    /// resolvable — scan cache first, then a scan-free
    /// retrievePeripherals(withIdentifiers:) so a per-worker proxy can attach
    /// to a KNOWN ESP without depending on its OWN scan. macOS delivers
    /// advertisements unreliably when several processes scan at once; the
    /// supervisor already discovered + pinned the id, and a CBPeripheral
    /// identifier is host-stable across processes, so retrieve-by-id resolves
    /// the same ESP. No-op (keep waiting; the ongoing scan's didDiscover
    /// retries this) when not yet resolvable.
    private func tryConnectDesired() {
        guard let espId = desiredEspId,
              connectedPeripheral == nil,
              central.state == .poweredOn else { return }
        let peripheral: CBPeripheral
        if let entry = discovered[espId] {
            peripheral = entry.peripheral
        } else if let uuid = UUID(uuidString: espId),
                  let p = central.retrievePeripherals(
                      withIdentifiers: [uuid]).first {
            FileHandle.standardError.write(Data(
                ("[ble] connect: \(espId) not in scan cache — "
                + "resolved via retrievePeripherals\n").utf8))
            peripheral = p
        } else {
            return  // not resolvable yet — wait for a scan hit
        }
        peripheral.delegate = self
        connectedPeripheral = peripheral
        central.connect(peripheral, options: nil)
    }

    func disconnect(espId: String) {
        // Clear intent so a stray scan hit can't auto-reconnect after an
        // explicit disconnect.
        desiredEspId = nil
        guard let p = connectedPeripheral, p.identifier.uuidString == espId else { return }
        central.cancelPeripheralConnection(p)
    }

    /// Serial write queue. Each write(framed:) call appends a Task that
    /// awaits the previous tail before running. The chain guarantees only
    /// one writeSerially is in flight, so the shared
    /// `inflightContinuation` is never stomped by a concurrent caller.
    ///
    /// CRITICAL: writeTail mutation itself MUST be atomic. BLE is a
    /// non-actor `final class` and `write(framed:)` is invoked from
    /// per-IPC-message Tasks in main.swift — two concurrent .write
    /// messages from different proxy clients can land in write() at the
    /// same time. Without a lock, both reads of `writeTail` may see the
    /// same `prev`, both fork chains from it, both run writeSerially in
    /// parallel, both stomp `inflightContinuation` — and one cont is
    /// dropped without being resumed (the "SWIFT TASK CONTINUATION
    /// MISUSE: writeSerially leaked its continuation" warning). The
    /// half-written frame then blocks sync forever.
    private let writeTailLock = NSLock()
    private var writeTail: Task<Void, Never> = Task {}

    private var inflightContinuation: CheckedContinuation<Void, Never>?

    func write(framed: Data) {
        guard let p = connectedPeripheral, let c = dataChar else {
            FileHandle.standardError.write(Data(
                "[ble] write dropped: no connected peripheral\n".utf8))
            return
        }
        let chunkSize = max(20, negotiatedMtu - 3)
        writeTailLock.lock()
        let prev = writeTail
        writeTail = Task { [weak self] in
            await prev.value
            await self?.writeSerially(p: p, c: c, framed: framed, chunkSize: chunkSize)
        }
        writeTailLock.unlock()
    }

    private func writeSerially(p: CBPeripheral, c: CBCharacteristic,
                               framed: Data, chunkSize: Int) async {
        var offset = 0
        while offset < framed.count {
            let end = min(offset + chunkSize, framed.count)
            let chunk = framed.subdata(in: offset..<end)
            await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                inflightContinuation = cont
                p.writeValue(chunk, for: c, type: .withResponse)
            }
            offset = end
        }
    }

    // CBPeripheralDelegate — completion for writeValue(..withResponse)
    func peripheral(_ peripheral: CBPeripheral,
                    didWriteValueFor characteristic: CBCharacteristic,
                    error: Error?) {
        if let e = error {
            FileHandle.standardError.write(Data(
                "[ble] write failed: \(e)\n".utf8))
        }
        let cont = inflightContinuation
        inflightContinuation = nil
        cont?.resume()
    }

    // ── CBCentralManagerDelegate ─────────────────────────────────

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        FileHandle.standardError.write(Data(
            "[ble] adapter state → \(central.state.rawValue)\n".utf8))
        if central.state == .poweredOn {
            startScan()
            tryConnectDesired()  // complete a connect that raced the radio
        }
    }

    func centralManager(_ central: CBCentralManager,
                        didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any],
                        rssi RSSI: NSNumber) {
        let id = peripheral.identifier.uuidString
        let name = peripheral.name ?? (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? "Unknown"
        let isNew = discovered[id] == nil
        discovered[id] = (peripheral: peripheral, name: name, rssi: RSSI.intValue)
        if isNew {
            FileHandle.standardError.write(Data(
                "[ble] discovered \(name) \(id) rssi=\(RSSI.intValue)\n".utf8))
        }
        callbacks?.bleScanResult(esps: currentEsps())
        tryConnectDesired()  // a pending connect may have been waiting for this
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        let id = peripheral.identifier.uuidString
        negotiatedMtu = peripheral.maximumWriteValueLength(for: .withResponse) + 3
        // Stop scanning now that we're attached. A per-worker proxy that
        // keeps scanning post-connect is a rogue scanner that degrades every
        // OTHER proxy's discovery (macOS multi-process scan unreliability).
        // We resolve the ESP by id, so duplicates buy us nothing here.
        central.stopScan()
        FileHandle.standardError.write(Data(
            "[ble] connected to \(id) MTU=\(negotiatedMtu) — scan stopped\n".utf8))
        peripheral.discoverServices([kServiceUUID])
    }

    func centralManager(_ central: CBCentralManager,
                        didFailToConnect peripheral: CBPeripheral, error: Error?) {
        let id = peripheral.identifier.uuidString
        callbacks?.bleTetherStatus(
            espId: id, status: "disconnected", rssi: nil,
            error: error?.localizedDescription ?? "connect failed")
        connectedPeripheral = nil
        resumeInflightForFailure(reason: "connect failed")
    }

    func centralManager(_ central: CBCentralManager,
                        didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        let id = peripheral.identifier.uuidString
        callbacks?.bleTetherStatus(
            espId: id, status: "disconnected", rssi: nil,
            error: error?.localizedDescription)
        connectedPeripheral = nil
        dataChar = nil
        resumeInflightForFailure(reason: "peripheral disconnected")
    }

    /// Drain any in-flight write continuation when the peripheral goes
    /// away. Without this, writeSerially's `await
    /// withCheckedContinuation { ... }` blocks forever (didWriteValueFor
    /// will never fire for a write whose peripheral is gone), the Task
    /// hangs in writeTail, and any subsequent write() chains onto a Task
    /// that will never complete → the whole pipeline wedges. The
    /// continuation type is `Void, Never`, so we resume with success and
    /// let the next chunk attempt fail at p.writeValue.
    private func resumeInflightForFailure(reason: String) {
        if let cont = inflightContinuation {
            FileHandle.standardError.write(Data(
                "[ble] draining inflight write continuation: \(reason)\n".utf8))
            inflightContinuation = nil
            cont.resume()
        }
    }

    // ── CBPeripheralDelegate ─────────────────────────────────────

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let svc = peripheral.services?.first(where: { $0.uuid == kServiceUUID })
        else {
            callbacks?.bleTetherStatus(
                espId: peripheral.identifier.uuidString,
                status: "disconnected", rssi: nil,
                error: "service \(kServiceUUID) not found")
            return
        }
        peripheral.discoverCharacteristics([kDataTransferCharUUID], for: svc)
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard let c = service.characteristics?.first(where: { $0.uuid == kDataTransferCharUUID })
        else {
            callbacks?.bleTetherStatus(
                espId: peripheral.identifier.uuidString,
                status: "disconnected", rssi: nil,
                error: "data-transfer characteristic not found")
            return
        }
        dataChar = c
        peripheral.setNotifyValue(true, for: c)
        let id = peripheral.identifier.uuidString
        let rssi = discovered[id]?.rssi
        callbacks?.bleTetherStatus(
            espId: id, status: "tethered", rssi: rssi, error: nil)
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let data = characteristic.value else { return }
        let id = peripheral.identifier.uuidString
        callbacks?.bleNotificationChunk(espId: id, chunk: data)
    }
}
