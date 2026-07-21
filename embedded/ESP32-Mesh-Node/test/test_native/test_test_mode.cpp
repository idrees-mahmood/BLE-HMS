#include <unity.h>
#include "../../src/TestMode.h"
#include <string>

void test_initial_state_has_no_test() {
  TestMode tm;
  TEST_ASSERT_EQUAL_STRING("", tm.testId().c_str());
  TEST_ASSERT_EQUAL_STRING("", tm.step().c_str());
  TEST_ASSERT_FALSE(tm.isActive());
}

void test_test_begin_sets_state() {
  TestMode tm;
  tm.feedLine("TEST_BEGIN test_id=t1 step=setup");
  TEST_ASSERT_EQUAL_STRING("t1", tm.testId().c_str());
  TEST_ASSERT_EQUAL_STRING("setup", tm.step().c_str());
  TEST_ASSERT_TRUE(tm.isActive());
}

void test_test_step_updates_step_only() {
  TestMode tm;
  tm.feedLine("TEST_BEGIN test_id=t1 step=setup");
  tm.feedLine("TEST_STEP step=T+5s");
  TEST_ASSERT_EQUAL_STRING("t1", tm.testId().c_str());
  TEST_ASSERT_EQUAL_STRING("T+5s", tm.step().c_str());
}

void test_test_end_clears_state() {
  TestMode tm;
  tm.feedLine("TEST_BEGIN test_id=t1 step=setup");
  tm.feedLine("TEST_END");
  TEST_ASSERT_EQUAL_STRING("", tm.testId().c_str());
  TEST_ASSERT_FALSE(tm.isActive());
}

void test_unknown_line_is_ignored() {
  TestMode tm;
  tm.feedLine("FOO bar");
  TEST_ASSERT_FALSE(tm.isActive());
}

// Defined in test_merkle_message_types.cpp — registers the Phase C
// Merkle-envelope dispatch tests with Unity. Kept as a single
// entry point so all native tests live under one UNITY_BEGIN / END
// block and PlatformIO reports a single suite.
extern void runMerkleMessageTypeTests();
// Patch B (2026-05-20): peer-id deliveredTo semantics for the
// 2-ESP32 multi-hop reconnect-replay path.
extern void runPeerReplayTests();
// Patch C (2026-05-20): NodeDiscovery address dedup invariants for
// periodic re-scan resilience.
extern void runPeerAddressDedupTests();
// 2026-06-01: per-hop reliable peer transport — portable core unit tests.
extern void runPeerFrameTests();
extern void runPeerReassemblerTests();
extern void runPeerArqTests();
// 2026-06-03: phone<->ESP length-prefixed framing — codec + reassembler.
extern void runFrameCodecTests();
// 2026-06-04: thread-safe PeerRegistry with compare-and-erase.
extern void runPeerRegistryTests();

int main(int argc, char** argv) {
  UNITY_BEGIN();
  RUN_TEST(test_initial_state_has_no_test);
  RUN_TEST(test_test_begin_sets_state);
  RUN_TEST(test_test_step_updates_step_only);
  RUN_TEST(test_test_end_clears_state);
  RUN_TEST(test_unknown_line_is_ignored);
  runMerkleMessageTypeTests();
  runPeerReplayTests();
  runPeerAddressDedupTests();
  runPeerFrameTests();
  runPeerReassemblerTests();
  runPeerArqTests();
  runFrameCodecTests();
  runPeerRegistryTests();
  return UNITY_END();
}
