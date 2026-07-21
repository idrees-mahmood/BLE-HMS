// Native unit tests for the address-deduplication invariant in
// NodeDiscovery (Patch C). The dedup logic is pure-string-set logic —
// it has no NimBLE dependency — so we mirror it locally and test it
// independently. If NodeDiscovery's implementation drifts, the tests
// here will still pin the expected behaviour.
//
// Production-side behaviour (NodeDiscovery::onResult, after Patch C):
//   - First sighting of an address → push to _pendingPeers, add to
//     _knownAddresses.
//   - Subsequent sightings → skip (already known).
//   - On peer disconnect → remove from _knownAddresses so a later
//     re-scan can rediscover.

#include <unity.h>
#include <string>
#include <set>

namespace {

// Mirror of the address-tracking set + helper from NodeDiscovery.
class AddressTrackerMirror {
public:
    // Return true if this is a new address (and now tracked). False if
    // already known. Mirrors NodeDiscovery::onResult's dedup decision.
    bool acceptIfNew(const std::string& addr) {
        if (_known.count(addr)) return false;
        _known.insert(addr);
        return true;
    }

    void forget(const std::string& addr) {
        _known.erase(addr);
    }

    bool isKnown(const std::string& addr) const {
        return _known.count(addr) > 0;
    }

    size_t size() const { return _known.size(); }

private:
    std::set<std::string> _known;
};

}  // namespace

void test_first_sighting_is_accepted() {
    AddressTrackerMirror t;
    TEST_ASSERT_TRUE(t.acceptIfNew("aa:bb:cc:dd:ee:01"));
    TEST_ASSERT_EQUAL_INT(1, t.size());
}

void test_duplicate_sighting_is_rejected() {
    AddressTrackerMirror t;
    t.acceptIfNew("aa:bb:cc:dd:ee:01");
    TEST_ASSERT_FALSE(t.acceptIfNew("aa:bb:cc:dd:ee:01"));
    TEST_ASSERT_EQUAL_INT(1, t.size());
}

void test_distinct_addresses_each_accepted() {
    AddressTrackerMirror t;
    TEST_ASSERT_TRUE(t.acceptIfNew("aa:bb:cc:dd:ee:01"));
    TEST_ASSERT_TRUE(t.acceptIfNew("aa:bb:cc:dd:ee:02"));
    TEST_ASSERT_TRUE(t.acceptIfNew("aa:bb:cc:dd:ee:03"));
    TEST_ASSERT_EQUAL_INT(3, t.size());
}

void test_forget_allows_rediscovery() {
    // After a peer disconnects, the discovery layer removes the address
    // so a later re-scan can rediscover (Patch A's periodic re-scan
    // depends on this; otherwise once-disconnected peers stay
    // unreachable until reboot).
    AddressTrackerMirror t;
    t.acceptIfNew("aa:bb:cc:dd:ee:01");
    t.forget("aa:bb:cc:dd:ee:01");

    TEST_ASSERT_FALSE(t.isKnown("aa:bb:cc:dd:ee:01"));
    TEST_ASSERT_TRUE(t.acceptIfNew("aa:bb:cc:dd:ee:01"));
}

void test_case_sensitivity_matches_ble_canonical_form() {
    // NimBLEAddress::toString returns lowercase hex; the dedup set is
    // populated with whatever string the scan callback hands us. We
    // pin this so a future change to upper-case canonicalisation
    // doesn't silently break dedup (lower-case "aa:..." and upper-case
    // "AA:..." would otherwise be treated as distinct).
    AddressTrackerMirror t;
    t.acceptIfNew("aa:bb:cc:dd:ee:01");
    TEST_ASSERT_FALSE(t.isKnown("AA:BB:CC:DD:EE:01"));
    TEST_ASSERT_TRUE(t.acceptIfNew("AA:BB:CC:DD:EE:01"));
}

void test_forget_unknown_address_is_noop() {
    AddressTrackerMirror t;
    t.forget("never-seen");  // must not crash, must not poison the set
    TEST_ASSERT_EQUAL_INT(0, t.size());
}

void runPeerAddressDedupTests() {
    RUN_TEST(test_first_sighting_is_accepted);
    RUN_TEST(test_duplicate_sighting_is_rejected);
    RUN_TEST(test_distinct_addresses_each_accepted);
    RUN_TEST(test_forget_allows_rediscovery);
    RUN_TEST(test_case_sensitivity_matches_ble_canonical_form);
    RUN_TEST(test_forget_unknown_address_is_noop);
}
