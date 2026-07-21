#pragma once

#include <Arduino.h>
#include "TestMode.h"

/// Shared TestMode instance and event-emitter. main.cpp owns the
/// instance; other translation units (MessageRouter, MessageQueue,
/// ...) import via this header so they can call emitTestEvent()
/// without forward-declaring statics across files.
extern TestMode gTestMode;

/// Prints a structured event line to Serial. Format:
/// EVENT|test_id=<id>|step=<step>|type=<event_type>|<extra>
/// No-op when no test is active, so production logs are unaffected.
void emitTestEvent(const char* type, const String& extra);
