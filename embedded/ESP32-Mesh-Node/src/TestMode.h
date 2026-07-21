#pragma once

#include <string>

/// Parses TEST_BEGIN / TEST_STEP / TEST_END lines from UART and
/// exposes the current (test_id, step). The router reads these on
/// every event emit so structured logs carry the active test and step tags.
class TestMode {
public:
  TestMode();

  /// Feed one fully-received line (no trailing newline).
  void feedLine(const std::string& line);

  const std::string& testId() const { return _testId; }
  const std::string& step() const { return _step; }
  bool isActive() const { return !_testId.empty(); }

private:
  std::string _testId;
  std::string _step;

  static bool _startsWith(const std::string& s, const char* prefix);
  static std::string _readField(const std::string& s, const char* key);
};
