// tools/ble-proxy/Sources/BLEProxy/Router.swift
//
// V1 routing is pure fan-out — every inbound ESP frame is broadcast
// to every connected client. This actor only tracks the
// clientId ↔ phoneUid binding so the supervisor can later be given
// a deterministic list of which phones are present (for crash
// recovery, etc.). No per-message routing state.
//
// V2 may add type-specific reply routing (parse payload.requestId
// for manifest_page, payload.acknowledgedMessageId for ack, etc.)
// if pure fan-out's 2x SyncEngine work becomes a measured cost.

import Foundation

actor Router {
    private var clientToPhone: [Int: String] = [:]
    private var phoneToClient: [String: Int] = [:]

    func bindPhone(clientId: Int, phoneUid: String) {
        clientToPhone[clientId] = phoneUid
        phoneToClient[phoneUid] = clientId
    }

    func unbindClient(_ clientId: Int) {
        if let phone = clientToPhone.removeValue(forKey: clientId) {
            phoneToClient.removeValue(forKey: phone)
        }
    }

    func phoneFor(clientId: Int) -> String? {
        return clientToPhone[clientId]
    }

    func clientIdFor(phoneUid: String) -> Int? {
        return phoneToClient[phoneUid]
    }

    func boundPhones() -> [String] {
        return Array(phoneToClient.keys)
    }
}
