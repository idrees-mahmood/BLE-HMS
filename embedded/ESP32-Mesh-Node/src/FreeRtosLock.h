#pragma once
// On-device Lock policy for PeerRegistry: a FreeRTOS-mutex RAII guard. Kept in
// its own header (not PeerRegistry.h) so the registry header stays dependency-
// free + native-testable. Construct after FreeRTOS is up (the registry lives
// inside MessageRouter, created in setup()).
#include "freertos/FreeRTOS.h"
#include "freertos/semphr.h"

struct FreeRtosLock {
    SemaphoreHandle_t m;
    FreeRtosLock() : m(xSemaphoreCreateMutex()) { configASSERT(m != nullptr); }
    FreeRtosLock(const FreeRtosLock&) = delete;
    FreeRtosLock& operator=(const FreeRtosLock&) = delete;
    struct Guard {
        SemaphoreHandle_t m;
        explicit Guard(FreeRtosLock& l) : m(l.m) { if (m) xSemaphoreTake(m, portMAX_DELAY); }
        ~Guard() { if (m) xSemaphoreGive(m); }
        Guard(const Guard&) = delete;
        Guard& operator=(const Guard&) = delete;
    };
};
