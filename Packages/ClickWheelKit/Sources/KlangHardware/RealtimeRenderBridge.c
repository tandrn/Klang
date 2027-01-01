#include "RealtimeRenderBridge.h"
#include <assert.h>
#include <limits.h>
#include <math.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

enum { STOP = 1, ACTIVE = 2 };
_Static_assert(ATOMIC_INT_LOCK_FREE == 2, "Lock-free render gate required");
struct KlangRealtimeBridge {
    KlangFenceBridge *fence;
    KlangRealtimeReceipt receipts[KlangRealtimeMaximumReceipts];
    _Atomic unsigned gate, fault, read, write;
    KlangRealtimeRenderBlock render;
    void *context;
    uint64_t epoch;
    uint32_t maximumFrames, receiptCapacity;
    bool started, transaction;
    int64_t cursor, sourceNext, transactionEnd; // Render-owned, no engine getters.
    uint32_t sourceFailure;
};

KlangRealtimeBridge *KlangRealtimeCreate(uint64_t epoch, uint32_t frames, uint32_t receipts, uint32_t events) {
    if (!epoch || !frames || frames > 1024 || !receipts || receipts > KlangRealtimeMaximumReceipts) return NULL;
    KlangRealtimeBridge *b = calloc(1, sizeof(*b));
    if (!b) return NULL;
    b->fence = KlangFenceCreate(epoch, 1, 1, events);
    if (!b->fence) { free(b); return NULL; }
    atomic_init(&b->gate, STOP); atomic_init(&b->fault, 0);
    atomic_init(&b->read, 0); atomic_init(&b->write, 0);
    b->epoch = epoch; b->maximumFrames = frames; b->receiptCapacity = receipts;
    return b;
}
bool KlangRealtimeStart(KlangRealtimeBridge *b, KlangRealtimeRenderBlock render, void *context) {
    if (b->started || !render || !KlangRealtimeQuiescent(b)) return false;
    b->render = render; b->context = context; b->started = true;
    atomic_store_explicit(&b->gate, 0, memory_order_release);
    return true;
}
void KlangRealtimeRequestStop(KlangRealtimeBridge *b) { atomic_fetch_or_explicit(&b->gate, STOP, memory_order_acq_rel); }
bool KlangRealtimeQuiescent(KlangRealtimeBridge *b) { return atomic_load_explicit(&b->gate, memory_order_acquire) == STOP; }
uint32_t KlangRealtimeFault(KlangRealtimeBridge *b) { return atomic_load_explicit(&b->fault, memory_order_acquire); }
uint64_t KlangRealtimeAllocatedBytes(void) { return sizeof(KlangRealtimeBridge) + KlangFenceAllocatedBytes(); }
int64_t KlangRealtimeAdmissionEnd(KlangRealtimeBridge *b) { return KlangFenceAdmissionEnd(b->fence); }
uint32_t KlangRealtimePendingPCM(KlangRealtimeBridge *b) { return KlangFencePendingPCM(b->fence); }
static void fail(KlangRealtimeBridge *b, uint32_t reason) {
    unsigned expected = 0;
    atomic_compare_exchange_strong_explicit(&b->fault, &expected, reason, memory_order_acq_rel, memory_order_acquire);
    KlangRealtimeRequestStop(b);
}
uint32_t KlangRealtimeSubmit(KlangRealtimeBridge *b, KlangFenceCommand command) {
    if (atomic_load_explicit(&b->gate, memory_order_acquire) & STOP) return 3;
    return KlangFenceSubmit(b->fence, command);
}
bool KlangRealtimeEnqueue(KlangRealtimeBridge *b, const float *left, const float *right, uint32_t frames,
                          uint64_t token, uint64_t generation, uint64_t start, float gain) {
    if (atomic_load_explicit(&b->gate, memory_order_acquire) & STOP) return false;
    return KlangFenceEnqueue(b->fence, left, right, frames, token, generation, start, gain);
}
static bool validBuffers(AudioBufferList *out, uint32_t frames) {
    if (!out || out->mNumberBuffers != 2) return false;
    for (unsigned c = 0; c < 2; ++c)
        if (out->mBuffers[c].mNumberChannels != 1 || !out->mBuffers[c].mData ||
            out->mBuffers[c].mDataByteSize < frames * sizeof(float)) return false;
    return true;
}
static void silence(AudioBufferList *out, uint32_t frames) {
    if (!out || out->mNumberBuffers != 2) return;
    for (unsigned c = 0; c < 2; ++c) {
        size_t bytes = frames * sizeof(float);
        if (bytes > out->mBuffers[c].mDataByteSize) bytes = out->mBuffers[c].mDataByteSize;
        if (out->mBuffers[c].mData) memset(out->mBuffers[c].mData, 0, bytes);
    }
}
OSStatus KlangRealtimeSource(KlangRealtimeBridge *b, const AudioTimeStamp *time, uint32_t frames, AudioBufferList *out) {
    // The graph has identical source/output rates and no time effects. HAL/host
    // timestamps are not canonical pass coordinates and are not used for commands.
    if (!b->transaction || !time || !(time->mFlags & kAudioTimeStampSampleTimeValid) ||
        !isfinite(time->mSampleTime) || time->mSampleTime != (double)b->sourceNext ||
        !frames || frames > b->maximumFrames || b->sourceNext > b->transactionEnd - frames ||
        !validBuffers(out, frames)) {
        b->sourceFailure = 1; return kAudio_ParamError;
    }
    OSStatus status = KlangFenceRender(b->fence, b->sourceNext, frames, out);
    if (status != noErr) b->sourceFailure = 1;
    else b->sourceNext += frames;
    return status;
}
OSStatus KlangRealtimeOutput(void *context, AudioUnitRenderActionFlags *flags, const AudioTimeStamp *time,
                            UInt32 bus, UInt32 frames, AudioBufferList *out) {
    KlangRealtimeBridge *b = context;
    if (!b || !frames || frames > b->maximumFrames || bus || !validBuffers(out, frames)) {
        if (b) fail(b, KlangRealtimeInvalidBuffer);
        // Invalid frame counts are not trusted as byte lengths.
        if (b && frames <= b->maximumFrames) silence(out, frames);
        return kAudio_ParamError;
    }
    // time is the external host's domain. Engine source timestamps are validated
    // separately from zero each epoch; sample/host time translation is not guessed.
    (void)time;
    unsigned expected = 0;
    if (!atomic_compare_exchange_strong_explicit(&b->gate, &expected, ACTIVE,
                                                 memory_order_acq_rel, memory_order_acquire)) {
        if (expected & ACTIVE) fail(b, KlangRealtimeConcurrentCallback);
        silence(out, frames); return kAudio_ParamError;
    }
    // An engine may change returned buffer pointers or byte counts on failure.
    // These validated incoming host buffers remain authoritative for cleanup.
    AudioBuffer original[2] = {out->mBuffers[0], out->mBuffers[1]};
    OSStatus result = kAudio_ParamError;
    unsigned write = atomic_load_explicit(&b->write, memory_order_relaxed);
    if (write - atomic_load_explicit(&b->read, memory_order_acquire) >= b->receiptCapacity) {
        fail(b, KlangRealtimeReceiptOverflow); goto done;
    }
    if (b->cursor > INT64_MAX - frames) { fail(b, KlangRealtimeTimelineFailure); goto done; }
    b->sourceNext = b->cursor; b->transactionEnd = b->cursor + frames;
    b->sourceFailure = 0; b->transaction = true;
    OSStatus error = noErr;
    int32_t status = b->render(b->context, frames, out, &error);
    b->transaction = false;
#ifdef KLANG_REALTIME_NEGATIVE_ACCEPT_FAILED_OUTPUT
    status = 0; error = noErr;
#endif
    if (status != 0 || error != noErr) { fail(b, KlangRealtimeOutputFailure); goto done; }
    if (b->sourceFailure || KlangFenceFault(b->fence)) { fail(b, KlangRealtimeSourceFailure); goto done; }
    if (!validBuffers(out, frames) || out->mBuffers[0].mDataByteSize != frames * sizeof(float) ||
        out->mBuffers[1].mDataByteSize != frames * sizeof(float) ||
        out->mBuffers[0].mData != original[0].mData || out->mBuffers[1].mData != original[1].mData) {
        fail(b, KlangRealtimeInvalidBuffer); goto done;
    }
    if (b->sourceNext != b->transactionEnd) { fail(b, KlangRealtimeTimelineFailure); goto done; }
    KlangRealtimeReceipt *receipt = &b->receipts[write % KlangRealtimeMaximumReceipts];
    receipt->epoch = b->epoch; receipt->start = b->cursor; receipt->frames = frames; receipt->eventCount = 0;
    KlangFenceEvent event;
    int64_t covered = b->cursor;
    while (KlangFencePop(b->fence, &event)) {
        if (receipt->eventCount == KlangRealtimeMaximumEvents || event.epoch != b->epoch ||
            event.outputFrame != covered || event.outputFrame >= b->transactionEnd ||
            event.frames > (uint64_t)(b->transactionEnd - covered) ||
            (event.kind <= KlangFenceSilence ? !event.frames : event.frames != 0)) {
            fail(b, KlangRealtimeTimelineFailure); goto done;
        }
        receipt->events[receipt->eventCount++] = event;
        covered += event.frames;
    }
    if (covered != b->transactionEnd || KlangRealtimeFault(b)) { fail(b, KlangRealtimeTimelineFailure); goto done; }
    b->cursor = b->transactionEnd;
    atomic_store_explicit(&b->write, write + 1, memory_order_release);
    if (flags) *flags &= ~kAudioUnitRenderAction_OutputIsSilence;
    result = noErr;
done:
    if (result != noErr) {
#ifdef KLANG_REALTIME_NEGATIVE_PARTIAL_CLEANUP
        silence(out, frames);
#else
        out->mNumberBuffers = 2;
        for (unsigned c = 0; c < 2; ++c) {
            out->mBuffers[c] = original[c];
            out->mBuffers[c].mDataByteSize = frames * sizeof(float);
            memset(original[c].mData, 0, frames * sizeof(float));
        }
#endif
        if (flags) *flags |= kAudioUnitRenderAction_OutputIsSilence;
        // No partial receipt or retry of an unknown-applied engine transaction.
        KlangFenceEvent discarded;
        while (KlangFencePop(b->fence, &discarded)) {}
    }
    atomic_fetch_and_explicit(&b->gate, ~ACTIVE, memory_order_release);
    return result;
}
bool KlangRealtimePop(KlangRealtimeBridge *b, KlangRealtimeReceipt *receipt) {
    unsigned read = atomic_load_explicit(&b->read, memory_order_relaxed);
    if (read == atomic_load_explicit(&b->write, memory_order_acquire)) return false;
    *receipt = b->receipts[read % KlangRealtimeMaximumReceipts];
    atomic_store_explicit(&b->read, read + 1, memory_order_release);
    return true;
}
void KlangRealtimeDestroy(KlangRealtimeBridge *b) {
    if (!b) return;
    assert(KlangRealtimeQuiescent(b));
    KlangFenceDestroy(b->fence); free(b);
}
