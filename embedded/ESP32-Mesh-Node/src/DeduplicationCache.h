#pragma once

#include <deque>
#include <Arduino.h>
#include "config.h"

class DeduplicationCache {
public:
    bool isDuplicate(const String& messageId) const {
        for (const auto& id : _seen) {
            if (id == messageId) return true;
        }
        return false;
    }

    void add(const String& messageId) {
        if (_seen.size() >= DEDUP_CACHE_SIZE) {
            _seen.pop_front();
        }
        _seen.push_back(messageId);
    }

private:
    std::deque<String> _seen;
};
