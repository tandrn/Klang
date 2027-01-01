#pragma once
#include "RenderProbeBridge.h"

// Verification-only, fixed-capacity SPSC channels. One serial control producer and
// one render consumer; candidate events flow in the opposite direction. Stop the
// graph before destruction. All tokens/epochs are nonzero and never reused.
typedef struct KlangFenceBridge KlangFenceBridge;
enum { KlangFenceArm = 1, KlangFenceCancel = 2, KlangFenceInvalidate = 3, KlangFenceResume = 4 };
enum { KlangFenceApplied = 1, KlangFenceStale = 2, KlangFenceLate = 3,
       KlangFenceConflict = 4, KlangFenceObsolete = 5 };
enum { KlangFencePositive = 1, KlangFenceMuted = 2, KlangFenceSilence = 3,
       KlangFenceBoundary = 4, KlangFenceAcknowledgement = 5 };

typedef struct {
    uint64_t sequence, generation, successor, token;
    int64_t effectiveFrame;
    uint32_t kind;
} KlangFenceCommand;

typedef struct {
    uint64_t epoch, sequence, generation, token, relatedToken, sourceStart;
    int64_t outputFrame, requestedFrame;
    uint32_t frames, kind, status;
} KlangFenceEvent;

KlangFenceBridge *KlangFenceCreate(uint64_t epoch, uint64_t generation, uint64_t activeToken,
                                  uint32_t eventCapacity);
void KlangFenceDestroy(KlangFenceBridge *bridge);
uint64_t KlangFenceAllocatedBytes(void);
// Submit: 0 published, 1 invalid/duplicate sequence, 2 capacity exhausted, 3 closed.
// Publication is NOT application. Every published command needs a confirmed ACK.
// Up to 16 outstanding commands (including pending future commands) and four PCM slots.
uint32_t KlangFenceSubmit(KlangFenceBridge *bridge, KlangFenceCommand command);
bool KlangFenceEnqueue(KlangFenceBridge *bridge, const float *left, const float *right,
                       uint32_t frames, uint64_t token, uint64_t generation,
                       uint64_t sourceStart, float gain);
uint32_t KlangFencePendingPCM(KlangFenceBridge *bridge);
OSStatus KlangFenceRender(KlangFenceBridge *bridge, int64_t start, uint32_t frames,
                          AudioBufferList *output);
bool KlangFencePop(KlangFenceBridge *bridge, KlangFenceEvent *event);
// Callback-entry reservation horizon; a racy publication still needs its ACK.
int64_t KlangFenceAdmissionEnd(KlangFenceBridge *bridge);
uint32_t KlangFenceFault(KlangFenceBridge *bridge);
int64_t KlangFenceFirstLostFrame(KlangFenceBridge *bridge);
