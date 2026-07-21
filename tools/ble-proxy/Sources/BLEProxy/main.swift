// tools/ble-proxy/Sources/BLEProxy/main.swift
import Foundation
import CoreBluetooth

let version = "0.1.7"  // per-worker proxy model: scan-free connect via retrievePeripherals(withIdentifiers:) + stop-scan-on-connect (one BLE handle per sim phone)

func printUsage() {
    FileHandle.standardError.write(Data("""
    ble-proxy \(version)
      --port-file=<path>   Write the TCP port to this file after binding
      --version
      --help

    """.utf8))
}

if CommandLine.arguments.contains("--version") {
    print(version)
    exit(0)
}
if CommandLine.arguments.contains("--help") {
    printUsage()
    exit(0)
}

var portFile: String? = nil
for a in CommandLine.arguments {
    if a.hasPrefix("--port-file=") {
        portFile = String(a.dropFirst("--port-file=".count))
    }
}

FileHandle.standardError.write(Data("ble-proxy \(version) starting\n".utf8))

// ── Bootstrap ────────────────────────────────────────────────────

let server: IPCServer
do {
    server = try IPCServer()
} catch {
    FileHandle.standardError.write(Data(
        "ble-proxy: bind failed: \(error)\n".utf8))
    exit(2)
}
let port = server.port
FileHandle.standardError.write(Data(
    "ble-proxy: listening on 127.0.0.1:\(port)\n".utf8))

if let pf = portFile {
    let tmp = pf + ".tmp"
    do {
        try "\(port)\n".write(toFile: tmp, atomically: false, encoding: .utf8)
        try FileManager.default.moveItem(atPath: tmp, toPath: pf)
    } catch {
        FileHandle.standardError.write(Data(
            "ble-proxy: port-file write failed: \(error)\n".utf8))
        exit(3)
    }
}

let router = Router()
let ble = BLE()
let chunker = ChunkAccumulator()
let scan = ScanSnapshot()

// ── BLE callbacks ────────────────────────────────────────────────

// BLEBridge holds the latest scan snapshot behind an actor (CoreBluetooth
// callbacks fire from the CB queue; IPC handlers run on Task contexts —
// both read/write the snapshot).
actor ScanSnapshot {
    private(set) var esps: [EspDevice] = []
    func update(_ next: [EspDevice]) { esps = next }
}

final class BLEBridge: BLECallbacks {
    let scan: ScanSnapshot
    let server: IPCServer
    let router: Router
    let chunker: ChunkAccumulator
    init(scan: ScanSnapshot, server: IPCServer, router: Router,
         chunker: ChunkAccumulator) {
        self.scan = scan; self.server = server
        self.router = router; self.chunker = chunker
    }
    func bleScanResult(esps: [EspDevice]) {
        Task {
            await scan.update(esps)
            await server.broadcast(.esps(devices: esps))
        }
    }
    func bleTetherStatus(espId: String, status: String, rssi: Int?, error: String?) {
        Task { await server.broadcast(.tetherStatus(
            espId: espId, status: status, rssi: rssi, error: error)) }
    }
    func bleNotificationChunk(espId: String, chunk: Data) {
        // feed() is sync — call it directly from the CB queue so the
        // byte-stream ordering CoreBluetooth gave us is preserved.
        // Only the broadcast hop needs a Task (server.broadcast is
        // actor-isolated, and per-frame order is irrelevant — each
        // is a self-contained msgId).
        let payloads = chunker.feed(chunk)
        for framed in payloads {
            let b64 = framed.base64EncodedString()
            // V1: pure fan-out. Every inbound frame goes to every client.
            Task { await server.broadcast(.recv(
                espId: espId, framedB64: b64, targetPhone: "*")) }
        }
    }
}
let bridge = BLEBridge(scan: scan, server: server, router: router, chunker: chunker)
ble.callbacks = bridge

// ── IPC dispatch ─────────────────────────────────────────────────

Task {
    await server.setHandlers(
        onMessage: { clientId, msg in
            Task {
                switch msg {
                case .hello(let phoneUid, _):
                    await router.bindPhone(clientId: clientId, phoneUid: phoneUid)
                    await server.send(clientId, .helloAck(proxyVersion: 1))
                    // Send current scan snapshot to the new client.
                    let esps = await scan.esps
                    await server.send(clientId, .esps(devices: esps))
                case .listEsps:
                    let esps = await scan.esps
                    await server.send(clientId, .esps(devices: esps))
                case .connect(let espId):
                    ble.connect(espId: espId)
                case .disconnect(let espId):
                    ble.disconnect(espId: espId)
                case .write(_, let msgId, let framedB64):
                    // V1: no per-message routing. The msgId is preserved in
                    // the envelope for V2 / logging, but we don't store it.
                    guard let _ = await router.phoneFor(clientId: clientId)
                    else {
                        await server.send(clientId, .error_(
                            code: "no_hello",
                            message: "client must send Hello first",
                            correlation: nil))
                        return
                    }
                    guard let framed = Data(base64Encoded: framedB64) else {
                        await server.send(clientId, .error_(
                            code: "bad_framed",
                            message: "framed_b64 not valid base64",
                            correlation: msgId))
                        return
                    }
                    ble.write(framed: framed)
                case .shutdown:
                    FileHandle.standardError.write(Data(
                        "ble-proxy: shutdown requested by client \(clientId)\n".utf8))
                    exit(0)
                }
            }
        },
        onDisconnect: { clientId in
            Task { await router.unbindClient(clientId) }
        })
}

RunLoop.main.run()
