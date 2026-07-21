#include "EventEmit.h"

TestMode gTestMode;

void emitTestEvent(const char* type, const String& extra) {
    if (!gTestMode.isActive()) return;
    Serial.printf("EVENT|test_id=%s|step=%s|type=%s|%s\n",
                  gTestMode.testId().c_str(),
                  gTestMode.step().c_str(),
                  type,
                  extra.c_str());
}
