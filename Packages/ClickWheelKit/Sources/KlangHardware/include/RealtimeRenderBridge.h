#pragma once
#include "CommandFenceBridge.h"

// One serial control producer, one render consumer. All storage is allocated at
// creation. Only the wrapper consumes raw Fence events; they are not receipts.
typedef struct KlangRealtimeBridge KlangRealtimeBridge;
typedef int32_t (*KlangRealtimeRenderBlock)(void *, uint32_t, AudioBufferList *, OSStatus *);
enum { KlangRealtimeMaximumEvents = 256, KlangRealtimeMaximumReceipts = 8 };
enum { KlangRealtimeOutputFailure = 1, KlangRealtimeSourceFailure = 2,
       KlangRealtimeReceiptOverflow = 3, KlangRealtimeInvalidBuffer = 4,
       KlangRealtimeTimelineFailure = 5, KlangRealtimeConcurrentCallback = 6 };
typedef struct {
    uint64_t epoch;
    int64_t start;
    uint32_t frames, eventCount;
    KlangFenceEvent events[KlangRealtimeMaximumEvents];
} KlangRealtimeReceipt;

KlangRealtimeBridge *KlangRealtimeCreate(uint64_t epoch, uint32_t maximumFrames,
                                       uint32_t receiptCapacity, uint32_t eventCapacity);
// Configure/start once, before callbacks; new graph = new bridge and unique epoch.
bool KlangRealtimeStart(KlangRealtimeBridge *, KlangRealtimeRenderBlock, void *);
uint32_t KlangRealtimeSubmit(KlangRealtimeBridge *, KlangFenceCommand);
bool KlangRealtimeEnqueue(KlangRealtimeBridge *, const float *, const float *, uint32_t,
                          uint64_t token, uint64_t generation, uint64_t sourceStart, float gain);
uint32_t KlangRealtimePendingPCM(KlangRealtimeBridge *);
int64_t KlangRealtimeAdmissionEnd(KlangRealtimeBridge *);
uint32_t KlangRealtimeFault(KlangRealtimeBridge *);
uint64_t KlangRealtimeAllocatedBytes(void);
// AURenderCallback-shaped host boundary. Confirmation means complete engine output
// returned to this host, not hardware delivery or audibility. Bus must be zero.
OSStatus KlangRealtimeOutput(void *, AudioUnitRenderActionFlags *, const AudioTimeStamp *,
                            UInt32 bus, UInt32 frames, AudioBufferList *);
// Called only by the engine's ObjC source block, inside the current output call.
OSStatus KlangRealtimeSource(KlangRealtimeBridge *, const AudioTimeStamp *, uint32_t, AudioBufferList *);
bool KlangRealtimePop(KlangRealtimeBridge *, KlangRealtimeReceipt *);
// Single atomic gate prevents a new engine call from racing a quiescence check.
void KlangRealtimeRequestStop(KlangRealtimeBridge *);
bool KlangRealtimeQuiescent(KlangRealtimeBridge *);
// Control must detach/join the callback host AND stop the engine before destroy.
void KlangRealtimeDestroy(KlangRealtimeBridge *);
