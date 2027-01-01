#pragma once
#include "RealtimeRenderBridge.h"
// Setup/stop/destroy are serial control calls; context stays alive until the
// external callback host is detached/joined. No hardware or AVAudioSession here.
typedef struct KlangRealtimeEngine KlangRealtimeEngine;
KlangRealtimeEngine *KlangRealtimeEngineCreate(double rate, uint64_t epoch, uint32_t maximumFrames,
                                              uint32_t receipts, uint32_t events);
KlangRealtimeBridge *KlangRealtimeEngineBridge(KlangRealtimeEngine *);
bool KlangRealtimeEngineStop(KlangRealtimeEngine *);
void KlangRealtimeEngineDestroy(KlangRealtimeEngine *);
