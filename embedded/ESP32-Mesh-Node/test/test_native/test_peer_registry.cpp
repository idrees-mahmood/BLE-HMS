// Native unit tests for the production PeerRegistry. PeerRegistry is
// header-only + dependency-free, so we instantiate it directly with a no-op lock
// and a fake transport — no mirror class, no drift.
#include <unity.h>
#include <string>
#include "PeerRegistry.h"

namespace {

struct NoOpLock {
    struct Guard { explicit Guard(NoOpLock&) {} };
};

struct FakeTransport {
    int    enqueueCalls = 0;
    bool   enqueueOk    = true;
    bool enqueue() { enqueueCalls++; return enqueueOk; }
};

using Reg = PeerRegistry<std::string, FakeTransport, NoOpLock>;

void test_forEachExcept_skips_only_the_source() {
    Reg reg;
    FakeTransport a, b, c;
    reg.add("A", &a);
    reg.add("B", &b);
    reg.add("C", &c);
    auto results = reg.forEachExcept("B", [](FakeTransport* t) { return t->enqueue(); });
    TEST_ASSERT_EQUAL(1, a.enqueueCalls);
    TEST_ASSERT_EQUAL(0, b.enqueueCalls);
    TEST_ASSERT_EQUAL(1, c.enqueueCalls);
    TEST_ASSERT_EQUAL_size_t(2, results.size());
}

void test_add_returns_displaced_pointer() {
    Reg reg;
    FakeTransport p1, p2;
    TEST_ASSERT_NULL(reg.add("X", &p1));
    TEST_ASSERT_EQUAL_PTR(&p1, reg.add("X", &p2));
    TEST_ASSERT_EQUAL_size_t(1, reg.size());
}

void test_remove_matching_pointer_erases() {
    Reg reg;
    FakeTransport p;
    reg.add("X", &p);
    TEST_ASSERT_TRUE(reg.remove("X", &p));
    TEST_ASSERT_EQUAL_size_t(0, reg.size());
}

void test_remove_stale_pointer_is_noop() {
    Reg reg;
    FakeTransport oldPt, freshPt;
    reg.add("X", &oldPt);
    reg.add("X", &freshPt);
    TEST_ASSERT_FALSE(reg.remove("X", &oldPt));
    TEST_ASSERT_EQUAL_size_t(1, reg.size());
    auto results = reg.forEachExcept("", [](FakeTransport* t) { return t->enqueue(); });
    TEST_ASSERT_EQUAL(1, freshPt.enqueueCalls);
}

void test_remove_absent_is_noop() {
    Reg reg;
    FakeTransport p;
    TEST_ASSERT_FALSE(reg.remove("nope", &p));
}

void test_forEachExcept_collects_status() {
    Reg reg;
    FakeTransport ok, bad;
    bad.enqueueOk = false;
    reg.add("ok", &ok);
    reg.add("bad", &bad);
    auto results = reg.forEachExcept("", [](FakeTransport* t) { return t->enqueue(); });
    int failures = 0;
    for (auto& r : results) if (!r.second) failures++;
    TEST_ASSERT_EQUAL(1, failures);
}

} // namespace

// Single UNITY entry point lives in test_test_mode.cpp; this file exposes a
// registration function called from there (NO standalone main / setUp / tearDown).
void runPeerRegistryTests() {
    RUN_TEST(test_forEachExcept_skips_only_the_source);
    RUN_TEST(test_add_returns_displaced_pointer);
    RUN_TEST(test_remove_matching_pointer_erases);
    RUN_TEST(test_remove_stale_pointer_is_noop);
    RUN_TEST(test_remove_absent_is_noop);
    RUN_TEST(test_forEachExcept_collects_status);
}
