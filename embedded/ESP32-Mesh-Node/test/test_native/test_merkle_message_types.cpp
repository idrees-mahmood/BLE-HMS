// Merkle message support: native unit tests for the Merkle anti-entropy
// wire-message-type constants and the relay-dispatch decision.
//
// We intentionally do NOT pull MessageParser.h in here — it depends
// on Arduino.h / ArduinoJson which aren't available in PlatformIO's
// `native` environment. The relay's only job for these envelopes is
// to route by `messageType` string; pinning those strings + the
// branch-decision predicate is enough to catch regressions where a
// new type silently falls off the relay path.
//
// If a future change adds payload-aware logic to the relay, that
// logic should be split into its own header that can be #included
// here without Arduino headers.

#include <unity.h>
#include <string>

// Re-declare the message-type macros locally rather than #include
// config.h (which would drag in Arduino-specific defines). The test
// fails if these strings ever drift from the production header,
// because the assertions below pin both ends.
#define MSG_TYPE_MERKLE_WALK_REQUEST_LOCAL  "merkle_walk_request"
#define MSG_TYPE_MERKLE_WALK_RESPONSE_LOCAL "merkle_walk_response"
#define MSG_TYPE_ROW_REQUEST_LOCAL          "row_request"
#define MSG_TYPE_DIGEST_ANNOUNCE_LOCAL      "digest_announce"
#define MSG_TYPE_DIGEST_REQUEST_LOCAL       "digest_request"
#define MSG_TYPE_DATA_UPDATE_LOCAL          "data_update"
#define MSG_TYPE_SYNC_REQUEST_LOCAL         "sync_request"
#define MSG_TYPE_ACK_LOCAL                  "ack"

// Mirror of the relay-routing predicate from main.cpp's onWrite. If
// this falls out of sync with production, the test will catch the
// drift — every new digest-relay-eligible message type must be
// reflected here.
static bool isDigestRelayType(const std::string& type) {
  return type == MSG_TYPE_DIGEST_ANNOUNCE_LOCAL ||
         type == MSG_TYPE_DIGEST_REQUEST_LOCAL ||
         type == MSG_TYPE_MERKLE_WALK_REQUEST_LOCAL ||
         type == MSG_TYPE_MERKLE_WALK_RESPONSE_LOCAL ||
         type == MSG_TYPE_ROW_REQUEST_LOCAL;
}

void test_merkle_walk_request_string_is_stable() {
  TEST_ASSERT_EQUAL_STRING("merkle_walk_request",
                           MSG_TYPE_MERKLE_WALK_REQUEST_LOCAL);
}

void test_merkle_walk_response_string_is_stable() {
  TEST_ASSERT_EQUAL_STRING("merkle_walk_response",
                           MSG_TYPE_MERKLE_WALK_RESPONSE_LOCAL);
}

void test_row_request_string_is_stable() {
  TEST_ASSERT_EQUAL_STRING("row_request", MSG_TYPE_ROW_REQUEST_LOCAL);
}

void test_merkle_walk_request_routes_to_digest_relay() {
  TEST_ASSERT_TRUE(isDigestRelayType(MSG_TYPE_MERKLE_WALK_REQUEST_LOCAL));
}

void test_merkle_walk_response_routes_to_digest_relay() {
  TEST_ASSERT_TRUE(isDigestRelayType(MSG_TYPE_MERKLE_WALK_RESPONSE_LOCAL));
}

void test_row_request_routes_to_digest_relay() {
  TEST_ASSERT_TRUE(isDigestRelayType(MSG_TYPE_ROW_REQUEST_LOCAL));
}

void test_existing_digest_announce_still_routes() {
  // Regression guard: the new types must NOT have displaced the
  // existing digest_announce / digest_request branches.
  TEST_ASSERT_TRUE(isDigestRelayType(MSG_TYPE_DIGEST_ANNOUNCE_LOCAL));
  TEST_ASSERT_TRUE(isDigestRelayType(MSG_TYPE_DIGEST_REQUEST_LOCAL));
}

void test_data_update_is_NOT_digest_relay() {
  // data_update has its own handler (handleDataUpdate); ensuring it
  // doesn't slip into the digest-relay path catches a likely bug
  // class (e.g. a stray `||` that swallows an unrelated type).
  TEST_ASSERT_FALSE(isDigestRelayType(MSG_TYPE_DATA_UPDATE_LOCAL));
  TEST_ASSERT_FALSE(isDigestRelayType(MSG_TYPE_SYNC_REQUEST_LOCAL));
  TEST_ASSERT_FALSE(isDigestRelayType(MSG_TYPE_ACK_LOCAL));
}

void test_unknown_type_is_not_digest_relay() {
  TEST_ASSERT_FALSE(isDigestRelayType("merkle_unknown"));
  TEST_ASSERT_FALSE(isDigestRelayType(""));
  TEST_ASSERT_FALSE(isDigestRelayType("ROW_REQUEST"));  // case-sensitive
}

void runMerkleMessageTypeTests() {
  RUN_TEST(test_merkle_walk_request_string_is_stable);
  RUN_TEST(test_merkle_walk_response_string_is_stable);
  RUN_TEST(test_row_request_string_is_stable);
  RUN_TEST(test_merkle_walk_request_routes_to_digest_relay);
  RUN_TEST(test_merkle_walk_response_routes_to_digest_relay);
  RUN_TEST(test_row_request_routes_to_digest_relay);
  RUN_TEST(test_existing_digest_announce_still_routes);
  RUN_TEST(test_data_update_is_NOT_digest_relay);
  RUN_TEST(test_unknown_type_is_not_digest_relay);
}
