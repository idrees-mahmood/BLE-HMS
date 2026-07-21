#pragma once

#include <Arduino.h>
#include <ArduinoJson.h>
#include "config.h"

struct BleMessage {
    String messageId;
    String messageType;
    String senderDeviceId;
    int    senderLamportClock;
    String timestamp;
    int    ttl;
    int    hopCount;
    String rawJson;
    bool   isValid;
};

class MessageParser {
public:
    static BleMessage parse(const String& json) {
        BleMessage msg;
        msg.rawJson  = json;
        msg.isValid  = false;

        DynamicJsonDocument doc(MSG_BUFFER_MAX_BYTES);
        DeserializationError err = deserializeJson(doc, json);

        if (err != DeserializationError::Ok) {
            Serial.printf("[Parser] deserializeJson failed: %s\n", err.c_str());
            return msg;
        }

        if (!doc.containsKey("messageId") || !doc.containsKey("messageType") ||
            !doc.containsKey("senderDeviceId")) {
            Serial.println("[Parser] Missing required fields");
            return msg;
        }

        msg.messageId           = doc["messageId"].as<String>();
        msg.messageType         = doc["messageType"].as<String>();
        msg.senderDeviceId      = doc["senderDeviceId"].as<String>();
        msg.senderLamportClock  = doc["senderLamportClock"] | 0;
        msg.timestamp           = doc["timestamp"].as<String>();
        msg.ttl                 = doc["ttl"] | DEFAULT_TTL;
        msg.hopCount            = doc["hopCount"] | 0;
        msg.isValid             = true;

        return msg;
    }

    // Build an ACK message. `highestLamportSeen` lets the receiving phone
    // advance its per-peer lastAckedLamport watermark so subsequent
    // outbound deltas only re-send rows beyond what we have stored.
    static String buildAck(const String& localDeviceId, const String& ackedMsgId,
                           const String& newMsgId,
                           uint32_t highestLamportSeen = 0) {
        // 1024 not 512: the ack tree + string copies need ~500 bytes
        // on ESP32. At 512 ArduinoJson silently truncates the last
        // string ("success" → "succe" + heap garbage), producing
        // corrupted JSON that central-side peers can't parse.
        DynamicJsonDocument doc(1024);
        doc["messageId"]          = newMsgId;
        doc["messageType"]        = MSG_TYPE_ACK;
        doc["senderDeviceId"]     = localDeviceId;
        doc["senderLamportClock"] = 0;
        doc["timestamp"]          = "";
        doc["ttl"]                = DEFAULT_TTL;
        doc["hopCount"]           = 0;
        JsonObject payload        = doc.createNestedObject("payload");
        // Field name matches the Flutter SyncBloc consumer (ackedMessageId,
        // not acknowledgedMessageId — older builds used the verbose form
        // and the client's "ack from ... for ?" log lines were the
        // symptom).
        payload["ackedMessageId"]    = ackedMsgId;
        payload["highestLamportSeen"] = highestLamportSeen;
        payload["status"]            = "success";

        // DIAG: same heap-truncation guard as hop-forward. The ack is the
        // message that arrived "succe"+heap-pointer on the wire. If
        // wrote<measure here, serialize ran out of heap building it — and
        // doc(1024) is NOT the cause (this fires below the doc pool).
        size_t need  = measureJson(doc);
        String out;
        size_t wrote = serializeJson(doc, out);
        Serial.printf("[Build] ack measure=%u wrote=%u outLen=%u "
                      "freeHeap=%u maxAlloc=%u tail=%02x%02x%02x%02x\n",
                      (unsigned)need, (unsigned)wrote, (unsigned)out.length(),
                      (unsigned)ESP.getFreeHeap(),
                      (unsigned)ESP.getMaxAllocHeap(),
                      out.length() >= 4 ? (uint8_t)out[out.length() - 4] : 0,
                      out.length() >= 3 ? (uint8_t)out[out.length() - 3] : 0,
                      out.length() >= 2 ? (uint8_t)out[out.length() - 2] : 0,
                      out.length() >= 1 ? (uint8_t)out[out.length() - 1] : 0);
        return out;
    }

    // Scope B (2026-05-25): peer-hello envelope. Sent by the central
    // side of a peer pair right after subscribing to the peripheral's
    // notify so the peripheral can identify the central by deviceId
    // and register a return-path send fn. ttl=1 because peer_hello is
    // never relayed — it's a 1-hop introduction only.
    static String buildPeerHello(const String& localDeviceId,
                                 const String& newMsgId) {
        DynamicJsonDocument doc(256);
        doc["messageId"]          = newMsgId;
        doc["messageType"]        = MSG_TYPE_PEER_HELLO;
        doc["senderDeviceId"]     = localDeviceId;
        doc["senderLamportClock"] = 0;
        doc["timestamp"]          = "";
        doc["ttl"]                = 1;
        doc["hopCount"]           = 0;

        String out;
        if (serializeJson(doc, out) == 0 || out.isEmpty()) {
            Serial.println("[!Build] peerHello serialize failed (heap?)");
            return "";
        }
        return out;
    }

    static String buildHopForward(const String& rawJson) {
        DynamicJsonDocument doc(MSG_BUFFER_MAX_BYTES);
        DeserializationError he = deserializeJson(doc, rawJson);
        if (he != DeserializationError::Ok) {
            // DIAG: did the digest/data arrive already corrupt at THIS
            // hop (i.e. the phone→ESP32 leg truncated it)? If so the
            // re-serialize below never runs and we silently drop.
            Serial.printf("[Build] hopFwd PARSE-FAIL in=%u err=%s "
                          "freeHeap=%u\n",
                          (unsigned)rawJson.length(), he.c_str(),
                          (unsigned)ESP.getFreeHeap());
            return "";
        }

        int ttl      = (doc["ttl"] | DEFAULT_TTL) - 1;
        int hopCount = (doc["hopCount"] | 0) + 1;
        if (ttl <= 0) return "";

        doc["ttl"]      = ttl;
        doc["hopCount"] = hopCount;

        // DIAG: measureJson() is the INTENDED serialized length. If
        // wrote/outLen come back short of measure, the String failed to
        // grow (heap exhaustion) and the payload is truncated mid-build —
        // the exact 397B half-digest seen on the wire. tail = last 4
        // bytes actually in the String (heap-pointer garbage if realloc
        // failed). maxAlloc = largest contiguous block = fragmentation.
        size_t need  = measureJson(doc);
        String out;
        size_t wrote = serializeJson(doc, out);
        Serial.printf("[Build] hopFwd in=%u measure=%u wrote=%u outLen=%u "
                      "freeHeap=%u maxAlloc=%u tail=%02x%02x%02x%02x\n",
                      (unsigned)rawJson.length(), (unsigned)need,
                      (unsigned)wrote, (unsigned)out.length(),
                      (unsigned)ESP.getFreeHeap(),
                      (unsigned)ESP.getMaxAllocHeap(),
                      out.length() >= 4 ? (uint8_t)out[out.length() - 4] : 0,
                      out.length() >= 3 ? (uint8_t)out[out.length() - 3] : 0,
                      out.length() >= 2 ? (uint8_t)out[out.length() - 2] : 0,
                      out.length() >= 1 ? (uint8_t)out[out.length() - 1] : 0);
        return out;
    }
};
