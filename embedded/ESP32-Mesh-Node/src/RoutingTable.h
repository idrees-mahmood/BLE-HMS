#pragma once

#include <map>
#include <vector>
#include <Arduino.h>

struct DeviceEntry {
    String        deviceId;
    uint16_t      connHandle;
    bool          isEsp32Node;
    unsigned long lastSeenMs;
};

class RoutingTable {
public:
    void upsert(const String& deviceId, uint16_t connHandle, bool isEsp32Node) {
        // Only log on first-insert. Subsequent sync_requests from the
        // same phone re-upsert every ~3s; logging each was console
        // spam masking real state changes.
        bool isNew = _byDeviceId.count(deviceId) == 0;
        DeviceEntry entry{deviceId, connHandle, isEsp32Node, millis()};
        _byDeviceId[deviceId]     = entry;
        _byConnHandle[connHandle] = deviceId;
        if (isNew) {
            Serial.printf("[Routing] + %s handle=%d esp32=%d\n",
                          deviceId.c_str(), connHandle, isEsp32Node);
        }
    }

    void remove(uint16_t connHandle) {
        auto it = _byConnHandle.find(connHandle);
        if (it != _byConnHandle.end()) {
            Serial.printf("[Routing] - %s (handle=%d)\n",
                          it->second.c_str(), connHandle);
            _byDeviceId.erase(it->second);
            _byConnHandle.erase(it);
        }
    }

    String getDeviceId(uint16_t connHandle) const {
        auto it = _byConnHandle.find(connHandle);
        return it != _byConnHandle.end() ? it->second : "";
    }

    std::vector<uint16_t> getPhoneHandles(const String& excludeDeviceId) const {
        std::vector<uint16_t> handles;
        for (const auto& pair : _byDeviceId) {
            if (!pair.second.isEsp32Node && pair.first != excludeDeviceId) {
                handles.push_back(pair.second.connHandle);
            }
        }
        return handles;
    }

    // All conn_handles for connected ESP32 peer nodes (used by multi-hop forwarding).
    std::vector<uint16_t> getEsp32Handles() const {
        std::vector<uint16_t> handles;
        for (const auto& pair : _byDeviceId) {
            if (pair.second.isEsp32Node) {
                handles.push_back(pair.second.connHandle);
            }
        }
        return handles;
    }

    bool hasDevice(const String& deviceId) const {
        return _byDeviceId.count(deviceId) > 0;
    }

    size_t phoneCount() const {
        size_t n = 0;
        for (const auto& pair : _byDeviceId) {
            if (!pair.second.isEsp32Node) n++;
        }
        return n;
    }

private:
    std::map<String, DeviceEntry>  _byDeviceId;
    std::map<uint16_t, String>     _byConnHandle;
};
