#pragma once
// Thread-safe, NON-owning registry of peer transports for message fan-out.
// Header-only + standard-C++-only so the REAL class is unit-testable
// natively: T is opaque (only ever passed to the caller's fn — the registry
// never calls a T method), and Lock is a policy with a nested RAII `Guard`
// (FreeRTOS mutex on device — see FreeRtosLock.h; a no-op in tests). K is the
// key type: Arduino `String` on device, `std::string` in the native tests —
// both supply the operator</== that std::map needs.
//
// Caller invariants: the fn passed to forEachExcept runs UNDER the
// lock and must be non-blocking, non-logging, non-re-entrant, with only bounded
// heap allocation; remove(id, expected) before the transport is deleted.
#include <map>
#include <vector>
#include <functional>

template <class K, class T, class Lock>
class PeerRegistry {
public:
    // Upsert. Returns the displaced pointer (nullptr if the key was new).
    T* add(const K& id, T* pt) {
        typename Lock::Guard g(_lock);
        auto it = _peers.find(id);
        if (it != _peers.end()) { T* prev = it->second; it->second = pt; return prev; }
        _peers.emplace(id, pt);
        return nullptr;
    }

    // Compare-and-erase: removes only if the stored pointer == expected.
    bool remove(const K& id, T* expected) {
        typename Lock::Guard g(_lock);
        auto it = _peers.find(id);
        if (it != _peers.end() && it->second == expected) { _peers.erase(it); return true; }
        return false;
    }

    // Calls fn(pt) for every peer whose id != exceptId, UNDER the lock; returns
    // {id, fn-result} so the caller logs/handles failures AFTER the lock releases.
    std::vector<std::pair<K, bool>>
    forEachExcept(const K& exceptId, const std::function<bool(T*)>& fn) const {
        typename Lock::Guard g(_lock);
        std::vector<std::pair<K, bool>> out;
        for (auto& kv : _peers) {
            if (kv.first == exceptId) continue;
            out.emplace_back(kv.first, fn(kv.second));
        }
        return out;
    }

    size_t size() const {
        typename Lock::Guard g(_lock);
        return _peers.size();
    }

private:
    std::map<K, T*> _peers;
    // mutable: size()/forEachExcept() are logically const (they don't mutate the
    // map), but Guard takes the OS mutex — a non-const op on _lock alone.
    mutable Lock    _lock;
};
