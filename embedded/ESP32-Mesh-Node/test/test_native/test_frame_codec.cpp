// Native unit tests for the portable phone<->ESP frame codec
// (src/FrameCodec.h). Includes the REAL production header (Arduino-free by
// design), so the native suite exercises the actual code path — the
// byte-for-byte twin of mobile-app's frame_codec.dart.
//
// Aggregation: exposes runFrameCodecTests(); the single UNITY entry point
// lives in test_test_mode.cpp's main().

#include <unity.h>
#include <cstdint>
#include <cstddef>
#include <vector>
#include <string>
#include "../../src/FrameCodec.h"

// ── reassembler test helpers ──
static std::vector<uint8_t> mkframe(const std::string& s) {
  std::vector<uint8_t> out(framecodec::HEADER_LEN + s.size());
  framecodec::encode((const uint8_t*)s.data(), (uint16_t)s.size(), out.data());
  return out;
}
static std::vector<std::string> feedAll(framecodec::Reassembler& r,
                                        const std::vector<uint8_t>& bytes) {
  std::vector<std::string> out;
  r.feed(bytes.data(), bytes.size(), [&](const uint8_t* p, size_t n) {
    out.emplace_back((const char*)p, n);
  });
  return out;
}
static std::vector<uint8_t> concat(const std::vector<uint8_t>& a,
                                   const std::vector<uint8_t>& b) {
  std::vector<uint8_t> out = a;
  out.insert(out.end(), b.begin(), b.end());
  return out;
}

void test_framecodec_crc_check_value() {
    const uint8_t d[] = "123456789";
    TEST_ASSERT_EQUAL_HEX16(0x29B1, framecodec::crc16Ccitt(d, 9));
}

void test_framecodec_crc_vectors() {
    const uint8_t a[] = "{}";
    const uint8_t b[] = "{\"t\":1}";
    TEST_ASSERT_EQUAL_HEX16(0x6696, framecodec::crc16Ccitt(a, 2));
    TEST_ASSERT_EQUAL_HEX16(0x5594, framecodec::crc16Ccitt(b, 7));
}

void test_framecodec_encode_header_bytes() {
    const uint8_t p[] = "{}";
    uint8_t out[16];
    size_t n = framecodec::encode(p, 2, out);
    const uint8_t exp[] = {0xF1, 0x5C, 0x01, 0x00, 0x00, 0x02, 0x66, 0x96, '{', '}'};
    TEST_ASSERT_EQUAL_UINT(10, (unsigned)n);
    TEST_ASSERT_EQUAL_HEX8_ARRAY(exp, out, 10);
}

// ── framecodec::Reassembler — twin of the Dart FrameReassembler matrix ──

void test_reasm_roundtrip() {
  framecodec::Reassembler r;
  auto out = feedAll(r, mkframe("{\"a\":1}"));
  TEST_ASSERT_EQUAL_UINT(1, out.size());
  TEST_ASSERT_EQUAL_STRING("{\"a\":1}", out[0].c_str());
}

void test_reasm_split_across_chunks() {
  framecodec::Reassembler r;
  auto f = mkframe("{\"hello\":\"world\"}");
  std::vector<uint8_t> a(f.begin(), f.begin() + 5);
  std::vector<uint8_t> b(f.begin() + 5, f.end());
  TEST_ASSERT_EQUAL_UINT(0, feedAll(r, a).size());
  auto out = feedAll(r, b);
  TEST_ASSERT_EQUAL_UINT(1, out.size());
  TEST_ASSERT_EQUAL_STRING("{\"hello\":\"world\"}", out[0].c_str());
}

void test_reasm_two_in_one_feed() {
  framecodec::Reassembler r;
  auto out = feedAll(r, concat(mkframe("{\"a\":1}"), mkframe("{\"b\":2}")));
  TEST_ASSERT_EQUAL_UINT(2, out.size());
  TEST_ASSERT_EQUAL_STRING("{\"a\":1}", out[0].c_str());
  TEST_ASSERT_EQUAL_STRING("{\"b\":2}", out[1].c_str());
}

void test_reasm_garbage_prefix_skipped() {
  framecodec::Reassembler r;
  std::vector<uint8_t> g = {0x01, 0x02, 0x7B};
  auto out = feedAll(r, concat(g, mkframe("{\"a\":1}")));
  TEST_ASSERT_EQUAL_UINT(1, out.size());
  TEST_ASSERT_EQUAL_STRING("{\"a\":1}", out[0].c_str());
}

void test_reasm_corrupt_crc_then_next() {
  framecodec::Reassembler r;
  auto bad = mkframe("{\"a\":1}");
  bad[7] ^= 0xFF;  // flip a CRC byte
  auto out = feedAll(r, concat(bad, mkframe("{\"b\":2}")));
  TEST_ASSERT_EQUAL_UINT(1, out.size());
  TEST_ASSERT_EQUAL_STRING("{\"b\":2}", out[0].c_str());
}

void test_reasm_head_of_line_truncated_then_next() {
  framecodec::Reassembler r;
  auto a = mkframe(std::string("{\"big\":\"") + std::string(400, 'x') + "\"}");
  std::vector<uint8_t> truncatedA(a.begin(), a.end() - 100);  // drop tail
  TEST_ASSERT_EQUAL_UINT(0, feedAll(r, truncatedA).size());
  auto out = feedAll(r, mkframe("{\"b\":2}"));  // must still emit
  TEST_ASSERT_EQUAL_UINT(1, out.size());
  TEST_ASSERT_EQUAL_STRING("{\"b\":2}", out[0].c_str());
}

void test_reasm_nonzero_flags_rejected() {
  framecodec::Reassembler r;
  auto f = mkframe("{\"a\":1}");
  f[3] = 0x01;  // reserved flag set
  auto out = feedAll(r, concat(f, mkframe("{\"b\":2}")));
  TEST_ASSERT_EQUAL_UINT(1, out.size());
  TEST_ASSERT_EQUAL_STRING("{\"b\":2}", out[0].c_str());
}

void test_reasm_oversize_len_rejected() {
  framecodec::Reassembler r;
  // forged header: len = 0xFFFF (> MAX_PAYLOAD), no payload
  std::vector<uint8_t> forged = {framecodec::MAGIC0, framecodec::MAGIC1,
                                 framecodec::VERSION, 0x00, 0xFF, 0xFF, 0x00, 0x00};
  auto out = feedAll(r, concat(forged, mkframe("{\"b\":2}")));
  TEST_ASSERT_EQUAL_UINT(1, out.size());
  TEST_ASSERT_EQUAL_STRING("{\"b\":2}", out[0].c_str());
}

void test_reasm_zero_length_payload() {
  framecodec::Reassembler r;
  auto out = feedAll(r, mkframe(""));
  TEST_ASSERT_EQUAL_UINT(1, out.size());
  TEST_ASSERT_EQUAL_UINT(0, out[0].size());
}

void test_reasm_maximal_payload_accepted() {
  framecodec::Reassembler r;
  std::string big(framecodec::MAX_PAYLOAD, 'y');
  auto out = feedAll(r, mkframe(big));
  TEST_ASSERT_EQUAL_UINT(1, out.size());
  TEST_ASSERT_EQUAL_UINT(framecodec::MAX_PAYLOAD, out[0].size());
}

void test_reasm_single_byte_feed_with_truncation() {
  framecodec::Reassembler r;
  auto a = mkframe(std::string("{\"x\":\"") + std::string(50, '9') + "\"}");
  std::vector<uint8_t> truncatedA(a.begin(), a.end() - 20);
  auto stream = concat(concat(truncatedA, mkframe("{\"a\":1}")), mkframe("{\"b\":2}"));
  std::vector<std::string> out;
  for (uint8_t byte : stream) {
    r.feed(&byte, 1, [&](const uint8_t* p, size_t n) {
      out.emplace_back((const char*)p, n);
    });
  }
  TEST_ASSERT_EQUAL_UINT(2, out.size());
  TEST_ASSERT_EQUAL_STRING("{\"a\":1}", out[0].c_str());
  TEST_ASSERT_EQUAL_STRING("{\"b\":2}", out[1].c_str());
}

void runFrameCodecTests() {
    RUN_TEST(test_framecodec_crc_check_value);
    RUN_TEST(test_framecodec_crc_vectors);
    RUN_TEST(test_framecodec_encode_header_bytes);
    RUN_TEST(test_reasm_roundtrip);
    RUN_TEST(test_reasm_split_across_chunks);
    RUN_TEST(test_reasm_two_in_one_feed);
    RUN_TEST(test_reasm_garbage_prefix_skipped);
    RUN_TEST(test_reasm_corrupt_crc_then_next);
    RUN_TEST(test_reasm_head_of_line_truncated_then_next);
    RUN_TEST(test_reasm_nonzero_flags_rejected);
    RUN_TEST(test_reasm_oversize_len_rejected);
    RUN_TEST(test_reasm_zero_length_payload);
    RUN_TEST(test_reasm_maximal_payload_accepted);
    RUN_TEST(test_reasm_single_byte_feed_with_truncation);
}
