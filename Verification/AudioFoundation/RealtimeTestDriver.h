#pragma once
#include "RealtimeRenderBridge.h"
// Test-only external callback host. Mutex/condition pacing is outside render.
typedef struct KlangRealtimeTestDriver KlangRealtimeTestDriver;
KlangRealtimeTestDriver *KlangRealtimeTestDriverCreate(KlangRealtimeBridge *);
bool KlangRealtimeTestDriverBegin(KlangRealtimeTestDriver *, uint32_t frames);
OSStatus KlangRealtimeTestDriverAwait(KlangRealtimeTestDriver *);
const float *KlangRealtimeTestDriverSamples(KlangRealtimeTestDriver *, uint32_t channel);
void KlangRealtimeTestDriverDestroy(KlangRealtimeTestDriver *);
