#include "TestMode.h"

TestMode::TestMode() = default;

void TestMode::feedLine(const std::string& line) {
  if (_startsWith(line, "TEST_BEGIN")) {
    _testId = _readField(line, "test_id=");
    _step = _readField(line, "step=");
  } else if (_startsWith(line, "TEST_STEP")) {
    const auto step = _readField(line, "step=");
    if (!step.empty()) _step = step;
  } else if (_startsWith(line, "TEST_END")) {
    _testId.clear();
    _step.clear();
  }
  // Unknown commands are ignored — keeps firmware robust against
  // accidental serial debug output mistaken for a test command.
}

bool TestMode::_startsWith(const std::string& s, const char* prefix) {
  return s.rfind(prefix, 0) == 0;
}

std::string TestMode::_readField(const std::string& s, const char* key) {
  const auto pos = s.find(key);
  if (pos == std::string::npos) return "";
  const auto valStart = pos + std::string(key).size();
  // Read until next space or end of line.
  auto valEnd = s.find(' ', valStart);
  if (valEnd == std::string::npos) valEnd = s.size();
  return s.substr(valStart, valEnd - valStart);
}
