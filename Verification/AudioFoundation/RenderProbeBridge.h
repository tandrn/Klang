#pragma once
#include <AudioToolbox/AudioToolbox.h>
#include <stdbool.h>
#include <stdint.h>

// Verification-only SPSC bridge. One control producer, one render consumer; the
// observation ring runs in the opposite direction. Destroy only after engine.stop.
// No codec, file, allocation, lock, Swift task or store access in KlangProbeRender.
typedef struct KlangProbeBridge KlangProbeBridge;
typedef struct {
    uint64_t token;
    int64_t outputStart;
    uint64_t sourceStart; // Normalized PCM domain, NOT original compressed packets.
    uint32_t frames;
    uint32_t kind; // 1 = positive gain, 2 = underrun, 3 = zero gain.
} KlangProbeSpan;

KlangProbeBridge *KlangProbeCreate(uint32_t observationCapacity);
void KlangProbeDestroy(KlangProbeBridge *bridge);
uint64_t KlangProbeAllocatedBytes(void);
uint32_t KlangProbePending(KlangProbeBridge *bridge);
bool KlangProbeEnqueue(KlangProbeBridge *bridge, const float *left, const float *right,
                       uint32_t frames, uint64_t token, uint64_t sourceStart, float gain);
OSStatus KlangProbeRender(KlangProbeBridge *bridge, int64_t outputStart,
                          uint32_t frames, AudioBufferList *output);
bool KlangProbePop(KlangProbeBridge *bridge, KlangProbeSpan *span);
// Loss is sticky until a new bridge/epoch; later records cannot imply continuity.
uint64_t KlangProbeLostFrames(KlangProbeBridge *bridge);
int64_t KlangProbeFirstLostTick(KlangProbeBridge *bridge);
// Fault injection: source supplies candidates, then returns an actual render error.
void KlangProbeFailNextRender(KlangProbeBridge *bridge);
uint32_t KlangProbeSourceFailures(KlangProbeBridge *bridge);
