#include "RenderProbeBridge.h"
#include <limits.h>
#include <math.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

enum { PCM_SLOTS = 4, PCM_FRAMES = 1024, SPAN_SLOTS = 256 };
_Static_assert(ATOMIC_INT_LOCK_FREE == 2, "Render indexes must be lock free");
_Static_assert(ATOMIC_LLONG_LOCK_FREE == 2, "Render loss counters must be lock free");

typedef struct {
    float samples[2][PCM_FRAMES];
    uint64_t token, sourceStart;
    uint32_t frames;
    float gain;
} PCMSlot;

struct KlangProbeBridge {
    PCMSlot pcm[PCM_SLOTS];
    KlangProbeSpan spans[SPAN_SLOTS];
    _Atomic unsigned pcmWrite, pcmRead, spanWrite, spanRead, failNextRender, sourceFailures;
    _Atomic unsigned long long lostFrames;
    _Atomic long long firstLostTick;
    uint32_t observationCapacity;
    uint32_t offset; // Render-owned cursor into the current PCM slot.
};

KlangProbeBridge *KlangProbeCreate(uint32_t capacity) {
    if (capacity == 0 || capacity > SPAN_SLOTS) return NULL;
    KlangProbeBridge *b = calloc(1, sizeof(*b));
    if (!b) return NULL;
    atomic_init(&b->pcmWrite, 0); atomic_init(&b->pcmRead, 0);
    atomic_init(&b->spanWrite, 0); atomic_init(&b->spanRead, 0);
    atomic_init(&b->failNextRender, 0);
    atomic_init(&b->sourceFailures, 0);
    atomic_init(&b->lostFrames, 0); atomic_init(&b->firstLostTick, -1);
    b->observationCapacity = capacity;
    return b;
}
void KlangProbeDestroy(KlangProbeBridge *b) { free(b); }
uint64_t KlangProbeAllocatedBytes(void) { return sizeof(KlangProbeBridge); }
uint32_t KlangProbePending(KlangProbeBridge *b) {
    return atomic_load_explicit(&b->pcmWrite, memory_order_acquire) -
           atomic_load_explicit(&b->pcmRead, memory_order_acquire);
}

bool KlangProbeEnqueue(KlangProbeBridge *b, const float *left, const float *right,
                      uint32_t frames, uint64_t token, uint64_t sourceStart, float gain) {
    if (!left || !right || frames == 0 || frames > PCM_FRAMES || token == 0 ||
        !isfinite(gain) || gain < 0) return false;
    unsigned write = atomic_load_explicit(&b->pcmWrite, memory_order_relaxed);
    if (write - atomic_load_explicit(&b->pcmRead, memory_order_acquire) >= PCM_SLOTS) return false;
    PCMSlot *slot = &b->pcm[write % PCM_SLOTS];
    memcpy(slot->samples[0], left, frames * sizeof(float));
    memcpy(slot->samples[1], right, frames * sizeof(float));
    slot->frames = frames; slot->token = token; slot->sourceStart = sourceStart; slot->gain = gain;
    atomic_store_explicit(&b->pcmWrite, write + 1, memory_order_release);
    return true;
}

static void observe(KlangProbeBridge *b, KlangProbeSpan span) {
    unsigned write = atomic_load_explicit(&b->spanWrite, memory_order_relaxed);
    if (atomic_load_explicit(&b->firstLostTick, memory_order_relaxed) >= 0 ||
        write - atomic_load_explicit(&b->spanRead, memory_order_acquire) >= b->observationCapacity) {
        if (atomic_load_explicit(&b->firstLostTick, memory_order_relaxed) < 0)
            atomic_store_explicit(&b->firstLostTick, span.outputStart, memory_order_release);
        atomic_fetch_add_explicit(&b->lostFrames, span.frames, memory_order_release);
        return;
    }
    b->spans[write % SPAN_SLOTS] = span;
    atomic_store_explicit(&b->spanWrite, write + 1, memory_order_release);
}

OSStatus KlangProbeRender(KlangProbeBridge *b, int64_t start, uint32_t frames, AudioBufferList *output) {
    if (start < 0 || start > INT64_MAX - frames || output->mNumberBuffers != 2) {
        atomic_fetch_add_explicit(&b->sourceFailures, 1, memory_order_release);
        return kAudio_ParamError;
    }
    for (unsigned c = 0; c < 2; ++c) {
        if (!output->mBuffers[c].mData || output->mBuffers[c].mDataByteSize / sizeof(float) < frames) {
            atomic_fetch_add_explicit(&b->sourceFailures, 1, memory_order_release);
            return kAudio_ParamError;
        }
        memset(output->mBuffers[c].mData, 0, frames * sizeof(float));
    }
    uint32_t rendered = 0;
    while (rendered < frames) {
        unsigned read = atomic_load_explicit(&b->pcmRead, memory_order_relaxed);
        if (read == atomic_load_explicit(&b->pcmWrite, memory_order_acquire)) {
            observe(b, (KlangProbeSpan){0, start + rendered, 0, frames - rendered, 2});
            break;
        }
        PCMSlot *slot = &b->pcm[read % PCM_SLOTS];
        uint32_t count = slot->frames - b->offset;
        if (count > frames - rendered) count = frames - rendered;
        for (unsigned c = 0; c < 2; ++c) {
            float *destination = output->mBuffers[c].mData;
            for (uint32_t f = 0; f < count; ++f)
                destination[rendered + f] = slot->samples[c][b->offset + f] * slot->gain;
        }
        observe(b, (KlangProbeSpan){slot->token, start + rendered,
                                  slot->sourceStart + b->offset, count, slot->gain > 0 ? 1 : 3});
        b->offset += count; rendered += count;
        if (b->offset == slot->frames) {
            b->offset = 0;
            atomic_store_explicit(&b->pcmRead, read + 1, memory_order_release);
        }
    }
    if (atomic_exchange_explicit(&b->failNextRender, 0, memory_order_relaxed)) {
        atomic_fetch_add_explicit(&b->sourceFailures, 1, memory_order_release);
        return kAudio_ParamError;
    }
    return noErr;
}

bool KlangProbePop(KlangProbeBridge *b, KlangProbeSpan *span) {
    unsigned read = atomic_load_explicit(&b->spanRead, memory_order_relaxed);
    if (read == atomic_load_explicit(&b->spanWrite, memory_order_acquire)) return false;
    *span = b->spans[read % SPAN_SLOTS];
    atomic_store_explicit(&b->spanRead, read + 1, memory_order_release);
    return true;
}
uint64_t KlangProbeLostFrames(KlangProbeBridge *b) {
    return atomic_load_explicit(&b->lostFrames, memory_order_acquire);
}
int64_t KlangProbeFirstLostTick(KlangProbeBridge *b) {
    return atomic_load_explicit(&b->firstLostTick, memory_order_acquire);
}
void KlangProbeFailNextRender(KlangProbeBridge *b) {
    atomic_store_explicit(&b->failNextRender, 1, memory_order_relaxed);
}
uint32_t KlangProbeSourceFailures(KlangProbeBridge *b) {
    return atomic_load_explicit(&b->sourceFailures, memory_order_acquire);
}
