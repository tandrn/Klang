#include "CommandFenceBridge.h"
#include <limits.h>
#include <math.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

// Hardware must tolerate bursty decoder work around codec changes. Keep
// the small deterministic ring for the hosted capacity/overflow contracts.
#ifdef KLANG_DEVICE_AUDIO
enum { PCM_SLOTS = 16 };
#else
enum { PCM_SLOTS = 4 };
#endif
enum { PCM_FRAMES = 1024, COMMANDS = 16, EVENTS = 256 };
_Static_assert(ATOMIC_INT_LOCK_FREE == 2 && ATOMIC_LLONG_LOCK_FREE == 2, "Lock-free bridge required");
typedef struct {
    float samples[2][PCM_FRAMES];
    uint64_t token, generation, sourceStart;
    uint32_t frames;
    float gain;
} FencePCM;

struct KlangFenceBridge {
    FencePCM pcm[PCM_SLOTS];
    KlangFenceCommand commands[COMMANDS], pending[COMMANDS];
    KlangFenceEvent events[EVENTS];
    _Atomic unsigned pcmWrite, pcmRead, commandWrite, commandRead, outstanding, eventWrite, eventRead, fault;
    _Atomic long long admissionEnd, firstLost;
    uint64_t lastSubmitted; // Producer-owned; duplicate publication never reaches render.
    uint64_t epoch, generation, activeToken, incomingToken, largestToken; // Render-owned.
    int64_t cursor;
    uint32_t offset, pendingCount, eventCapacity;
    bool paused;
};

KlangFenceBridge *KlangFenceCreate(uint64_t epoch, uint64_t generation, uint64_t token, uint32_t capacity) {
    if (!epoch || !generation || !token || !capacity || capacity > EVENTS) return NULL;
    KlangFenceBridge *b = calloc(1, sizeof(*b));
    if (!b) return NULL;
    atomic_init(&b->pcmWrite, 0); atomic_init(&b->pcmRead, 0);
    atomic_init(&b->commandWrite, 0); atomic_init(&b->commandRead, 0);
    atomic_init(&b->outstanding, 0); atomic_init(&b->eventWrite, 0); atomic_init(&b->eventRead, 0);
    atomic_init(&b->fault, 0); atomic_init(&b->admissionEnd, 0); atomic_init(&b->firstLost, -1);
    b->epoch = epoch; b->generation = generation; b->activeToken = b->largestToken = token;
    b->eventCapacity = capacity;
    return b;
}
void KlangFenceDestroy(KlangFenceBridge *b) { free(b); }
uint64_t KlangFenceAllocatedBytes(void) { return sizeof(KlangFenceBridge); }
uint32_t KlangFenceFault(KlangFenceBridge *b) { return atomic_load_explicit(&b->fault, memory_order_acquire); }
int64_t KlangFenceAdmissionEnd(KlangFenceBridge *b) { return atomic_load_explicit(&b->admissionEnd, memory_order_acquire); }
int64_t KlangFenceFirstLostFrame(KlangFenceBridge *b) { return atomic_load_explicit(&b->firstLost, memory_order_acquire); }
uint32_t KlangFencePendingPCM(KlangFenceBridge *b) {
    return atomic_load_explicit(&b->pcmWrite, memory_order_acquire) - atomic_load_explicit(&b->pcmRead, memory_order_acquire);
}

uint32_t KlangFenceSubmit(KlangFenceBridge *b, KlangFenceCommand command) {
    if (KlangFenceFault(b)) return 3;
    if (!command.sequence || command.sequence <= b->lastSubmitted || !command.generation ||
        command.effectiveFrame < 0 || command.kind < KlangFenceArm || command.kind > KlangFenceResume) return 1;
    if (atomic_load_explicit(&b->outstanding, memory_order_acquire) >= COMMANDS) return 2;
    unsigned write = atomic_load_explicit(&b->commandWrite, memory_order_relaxed);
    // outstanding bounds ring + render-pending storage together. Future commands
    // cannot fill pending storage and conceal a later urgent cancellation behind them.
    atomic_fetch_add_explicit(&b->outstanding, 1, memory_order_acq_rel);
    b->commands[write % COMMANDS] = command;
    b->lastSubmitted = command.sequence;
    atomic_store_explicit(&b->commandWrite, write + 1, memory_order_release);
    return 0;
}

bool KlangFenceEnqueue(KlangFenceBridge *b, const float *left, const float *right, uint32_t frames,
                       uint64_t token, uint64_t generation, uint64_t sourceStart, float gain) {
    if (KlangFenceFault(b) || !left || !right || !token || !generation || !frames || frames > PCM_FRAMES ||
        sourceStart > (uint64_t)INT64_MAX - frames || !isfinite(gain) || gain < 0) return false;
    unsigned write = atomic_load_explicit(&b->pcmWrite, memory_order_relaxed);
    if (write - atomic_load_explicit(&b->pcmRead, memory_order_acquire) >= PCM_SLOTS) return false;
    FencePCM *slot = &b->pcm[write % PCM_SLOTS];
    memcpy(slot->samples[0], left, frames * sizeof(float)); memcpy(slot->samples[1], right, frames * sizeof(float));
    slot->token = token; slot->generation = generation; slot->sourceStart = sourceStart;
    slot->frames = frames; slot->gain = gain;
    atomic_store_explicit(&b->pcmWrite, write + 1, memory_order_release);
    return true;
}

static bool observe(KlangFenceBridge *b, KlangFenceEvent event) {
    unsigned write = atomic_load_explicit(&b->eventWrite, memory_order_relaxed);
    if (write - atomic_load_explicit(&b->eventRead, memory_order_acquire) >= b->eventCapacity) {
        atomic_store_explicit(&b->firstLost, event.outputFrame, memory_order_release);
        atomic_store_explicit(&b->fault, 1, memory_order_release);
        return false;
    }
    b->events[write % EVENTS] = event;
    atomic_store_explicit(&b->eventWrite, write + 1, memory_order_release);
    return true;
}

static int earliest(KlangFenceBridge *b) {
    int best = -1;
    for (unsigned i = 0; i < b->pendingCount; ++i) {
        KlangFenceCommand c = b->pending[i];
        if (best < 0 || c.effectiveFrame < b->pending[best].effectiveFrame ||
            (c.effectiveFrame == b->pending[best].effectiveFrame && c.sequence < b->pending[best].sequence)) best = (int)i;
    }
    return best;
}

static bool apply(KlangFenceBridge *b, KlangFenceCommand c, int64_t tick) {
    uint32_t status = KlangFenceApplied;
    if (c.effectiveFrame < tick) status = KlangFenceLate;
    else if (c.generation != b->generation) status = KlangFenceStale;
    else if (c.kind == KlangFenceArm) {
        if (b->incomingToken || c.token <= b->largestToken) status = KlangFenceConflict;
        else { b->incomingToken = b->largestToken = c.token; }
    } else if (c.kind == KlangFenceCancel) {
        if (!c.token || c.token != b->incomingToken) status = KlangFenceObsolete;
        else b->incomingToken = 0;
    } else if (c.kind == KlangFenceInvalidate) {
        if (b->generation == UINT64_MAX || c.successor != b->generation + 1) status = KlangFenceConflict;
        else {
#ifndef KLANG_FENCE_NEGATIVE_NO_INVALIDATE
            b->generation = c.successor; b->incomingToken = 0; b->paused = true;
#endif
        }
    } else if (c.kind == KlangFenceResume) b->paused = false;
    bool recorded = observe(b, (KlangFenceEvent){.epoch=b->epoch, .sequence=c.sequence, .generation=b->generation,
        .token=b->activeToken, .relatedToken=c.token, .outputFrame=tick, .requestedFrame=c.effectiveFrame,
        .kind=KlangFenceAcknowledgement, .status=status});
    atomic_fetch_sub_explicit(&b->outstanding, 1, memory_order_release);
    return recorded;
}

static FencePCM *head(KlangFenceBridge *b) {
    for (unsigned count = 0; count < PCM_SLOTS; ++count) {
        unsigned read = atomic_load_explicit(&b->pcmRead, memory_order_relaxed);
        if (read == atomic_load_explicit(&b->pcmWrite, memory_order_acquire)) return NULL;
        FencePCM *slot = &b->pcm[read % PCM_SLOTS];
        if (slot->generation > b->generation) return NULL; // Future generation waits for its fence.
        if (slot->generation == b->generation && slot->token > b->largestToken) return NULL;
        if (slot->generation == b->generation &&
            (slot->token == b->activeToken || slot->token == b->incomingToken)) return slot;
        b->offset = 0; // Cancelled tokens / old generations never reach output.
        atomic_store_explicit(&b->pcmRead, read + 1, memory_order_release);
    }
    return NULL;
}

OSStatus KlangFenceRender(KlangFenceBridge *b, int64_t start, uint32_t frames, AudioBufferList *output) {
    if (start < 0 || start > INT64_MAX - frames || start != b->cursor || output->mNumberBuffers != 2) {
        atomic_store_explicit(&b->fault, 2, memory_order_release); return kAudio_ParamError;
    }
    for (unsigned c = 0; c < 2; ++c) {
        if (!output->mBuffers[c].mData || output->mBuffers[c].mDataByteSize / sizeof(float) < frames) {
            atomic_store_explicit(&b->fault, 2, memory_order_release); return kAudio_ParamError;
        }
        memset(output->mBuffers[c].mData, 0, frames * sizeof(float));
    }
    if (KlangFenceFault(b)) return kAudio_ParamError;
    atomic_store_explicit(&b->admissionEnd, start + frames, memory_order_release);
    // This snapshot is the admission cutoff. Commands published during this
    // callback are considered next time; already elapsed fences get a Late ACK.
    unsigned write = atomic_load_explicit(&b->commandWrite, memory_order_acquire);
    unsigned read = atomic_load_explicit(&b->commandRead, memory_order_relaxed);
    while (read != write) {
        if (b->pendingCount == COMMANDS) { atomic_store(&b->fault, 3); return kAudio_ParamError; }
        b->pending[b->pendingCount++] = b->commands[read % COMMANDS]; ++read;
    }
    atomic_store_explicit(&b->commandRead, read, memory_order_release);
    uint32_t rendered = 0;
    while (rendered < frames) {
        int64_t tick = start + rendered;
        int index;
        while ((index = earliest(b)) >= 0 && b->pending[index].effectiveFrame <= tick) {
            KlangFenceCommand c = b->pending[index];
            b->pending[index] = b->pending[--b->pendingCount];
            if (!apply(b, c, tick)) return kAudio_ParamError;
        }
        index = earliest(b);
        uint32_t count = frames - rendered;
        if (index >= 0 && b->pending[index].effectiveFrame - tick < count)
            count = (uint32_t)(b->pending[index].effectiveFrame - tick);
        FencePCM *slot = head(b);
        if (b->paused || !slot) {
            if (!observe(b, (KlangFenceEvent){.epoch=b->epoch, .generation=b->generation, .outputFrame=tick,
                .frames=count, .kind=KlangFenceSilence, .status=b->paused ? 1 : 2})) return kAudio_ParamError;
            rendered += count; continue;
        }
        if (slot->frames - b->offset < count) count = slot->frames - b->offset;
        if (slot->token == b->incomingToken && slot->gain > 0) {
            if (!observe(b, (KlangFenceEvent){.epoch=b->epoch, .generation=b->generation, .token=slot->token,
                .relatedToken=b->activeToken, .sourceStart=slot->sourceStart + b->offset,
                .outputFrame=tick, .kind=KlangFenceBoundary})) return kAudio_ParamError;
            b->activeToken = b->incomingToken; b->incomingToken = 0;
        }
        if (!observe(b, (KlangFenceEvent){.epoch=b->epoch, .generation=b->generation, .token=slot->token,
            .sourceStart=slot->sourceStart + b->offset, .outputFrame=tick, .frames=count,
            .kind=slot->gain > 0 ? KlangFencePositive : KlangFenceMuted})) return kAudio_ParamError;
        for (unsigned c = 0; c < 2; ++c) {
            float *destination = output->mBuffers[c].mData;
            for (uint32_t f = 0; f < count; ++f) destination[rendered + f] = slot->samples[c][b->offset + f] * slot->gain;
        }
        b->offset += count; rendered += count;
        if (b->offset == slot->frames) {
            b->offset = 0;
            unsigned consumed = atomic_load_explicit(&b->pcmRead, memory_order_relaxed);
            atomic_store_explicit(&b->pcmRead, consumed + 1, memory_order_release);
        }
    }
    b->cursor = start + frames;
    return noErr;
}

bool KlangFencePop(KlangFenceBridge *b, KlangFenceEvent *event) {
    unsigned read = atomic_load_explicit(&b->eventRead, memory_order_relaxed);
    if (read == atomic_load_explicit(&b->eventWrite, memory_order_acquire)) return false;
    *event = b->events[read % EVENTS];
    atomic_store_explicit(&b->eventRead, read + 1, memory_order_release);
    return true;
}
