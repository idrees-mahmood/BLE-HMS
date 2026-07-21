// tools/ble-proxy/Sources/BLEProxy/Wire.swift
//
// JSON envelopes for the BLE-proxy ↔ Flutter clients TCP IPC.
// Must match mobile-app/lib/features/sync/proxy_ipc_messages.dart
// byte-for-byte on the wire.

import Foundation

enum IpcIn: Codable {
    case hello(phoneUid: String, version: Int)
    case listEsps
    case connect(espId: String)
    case disconnect(espId: String)
    case write(espId: String, msgId: String, framedB64: String)
    case shutdown

    private enum CodingKeys: String, CodingKey {
        case type, phone_uid, version, esp_id, msg_id, framed_b64
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let type = try c.decode(String.self, forKey: .type)
        switch type {
        case "hello":
            self = .hello(
                phoneUid: try c.decode(String.self, forKey: .phone_uid),
                version: try c.decodeIfPresent(Int.self, forKey: .version) ?? 1)
        case "list_esps":
            self = .listEsps
        case "connect":
            self = .connect(espId: try c.decode(String.self, forKey: .esp_id))
        case "disconnect":
            self = .disconnect(espId: try c.decode(String.self, forKey: .esp_id))
        case "write":
            self = .write(
                espId: try c.decode(String.self, forKey: .esp_id),
                msgId: try c.decode(String.self, forKey: .msg_id),
                framedB64: try c.decode(String.self, forKey: .framed_b64))
        case "shutdown":
            self = .shutdown
        default:
            throw DecodingError.dataCorruptedError(
                forKey: .type, in: c, debugDescription: "unknown type \(type)")
        }
    }

    func encode(to encoder: Encoder) throws {
        // Outbound from server side only — clients send IpcIn, server replies with IpcOut.
        // Encoding IpcIn (e.g. for debugging) is symmetric.
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .hello(let phoneUid, let version):
            try c.encode("hello", forKey: .type)
            try c.encode(phoneUid, forKey: .phone_uid)
            try c.encode(version, forKey: .version)
        case .listEsps:
            try c.encode("list_esps", forKey: .type)
        case .connect(let espId):
            try c.encode("connect", forKey: .type)
            try c.encode(espId, forKey: .esp_id)
        case .disconnect(let espId):
            try c.encode("disconnect", forKey: .type)
            try c.encode(espId, forKey: .esp_id)
        case .write(let espId, let msgId, let framedB64):
            try c.encode("write", forKey: .type)
            try c.encode(espId, forKey: .esp_id)
            try c.encode(msgId, forKey: .msg_id)
            try c.encode(framedB64, forKey: .framed_b64)
        case .shutdown:
            try c.encode("shutdown", forKey: .type)
        }
    }
}

struct EspDevice: Codable {
    let id: String
    let name: String
    let rssi: Int
}

enum IpcOut: Codable {
    case helloAck(proxyVersion: Int)
    case esps(devices: [EspDevice])
    case tetherStatus(espId: String, status: String, rssi: Int?, error: String?)
    case recv(espId: String, framedB64: String, targetPhone: String)
    case error_(code: String, message: String, correlation: String?)

    private enum CodingKeys: String, CodingKey {
        case type, proxy_version, devices, esp_id, status, rssi, error,
             framed_b64, target_phone, code, message, correlation
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let type = try c.decode(String.self, forKey: .type)
        switch type {
        case "hello_ack":
            self = .helloAck(
                proxyVersion: try c.decodeIfPresent(Int.self, forKey: .proxy_version) ?? 1)
        case "esps":
            self = .esps(devices: try c.decode([EspDevice].self, forKey: .devices))
        case "tether_status":
            self = .tetherStatus(
                espId: try c.decode(String.self, forKey: .esp_id),
                status: try c.decode(String.self, forKey: .status),
                rssi: try c.decodeIfPresent(Int.self, forKey: .rssi),
                error: try c.decodeIfPresent(String.self, forKey: .error))
        case "recv":
            self = .recv(
                espId: try c.decode(String.self, forKey: .esp_id),
                framedB64: try c.decode(String.self, forKey: .framed_b64),
                targetPhone: try c.decode(String.self, forKey: .target_phone))
        case "error":
            self = .error_(
                code: try c.decode(String.self, forKey: .code),
                message: try c.decode(String.self, forKey: .message),
                correlation: try c.decodeIfPresent(String.self, forKey: .correlation))
        default:
            throw DecodingError.dataCorruptedError(
                forKey: .type, in: c, debugDescription: "unknown type \(type)")
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .helloAck(let v):
            try c.encode("hello_ack", forKey: .type)
            try c.encode(v, forKey: .proxy_version)
        case .esps(let devices):
            try c.encode("esps", forKey: .type)
            try c.encode(devices, forKey: .devices)
        case .tetherStatus(let espId, let status, let rssi, let error):
            try c.encode("tether_status", forKey: .type)
            try c.encode(espId, forKey: .esp_id)
            try c.encode(status, forKey: .status)
            if let r = rssi { try c.encode(r, forKey: .rssi) }
            if let e = error { try c.encode(e, forKey: .error) }
        case .recv(let espId, let framedB64, let targetPhone):
            try c.encode("recv", forKey: .type)
            try c.encode(espId, forKey: .esp_id)
            try c.encode(framedB64, forKey: .framed_b64)
            try c.encode(targetPhone, forKey: .target_phone)
        case .error_(let code, let message, let correlation):
            try c.encode("error", forKey: .type)
            try c.encode(code, forKey: .code)
            try c.encode(message, forKey: .message)
            if let cor = correlation { try c.encode(cor, forKey: .correlation) }
        }
    }
}

/// Encode an IpcOut as a newline-terminated JSON line.
func encodeOut(_ msg: IpcOut) throws -> Data {
    var data = try JSONEncoder().encode(msg)
    data.append(0x0A)  // \n
    return data
}

/// Decode one IpcIn from a JSON line (no trailing newline).
func decodeIn(_ line: Data) throws -> IpcIn {
    return try JSONDecoder().decode(IpcIn.self, from: line)
}
