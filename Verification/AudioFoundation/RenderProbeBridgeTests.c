#include "RenderProbeBridge.h"
#include <assert.h>
#include <pthread.h>
#include <sched.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>

// A bounded concurrent FIFO check, not an audio deadline/latency benchmark.
enum { BLOCKS = 20000, FRAMES = 64 };
typedef struct { KlangProbeBridge *bridge; _Atomic int failure; } Context;

static float sample(unsigned block, unsigned channel) {
    return (float)((block % 127) + channel * 127) / 512.0f;
}

static void *render_worker(void *opaque) {
    Context *context = opaque;
    AudioBufferList *output = calloc(1, sizeof(AudioBufferList) + sizeof(AudioBuffer));
    assert(output);
    float left[FRAMES], right[FRAMES];
    output->mNumberBuffers = 2;
    output->mBuffers[0] = (AudioBuffer){1, sizeof(left), left};
    output->mBuffers[1] = (AudioBuffer){1, sizeof(right), right};
    for (unsigned block = 0; block < BLOCKS; ++block) {
        // Only this stress harness waits. KlangProbeRender never does.
        while (KlangProbePending(context->bridge) == 0) sched_yield();
        OSStatus status = KlangProbeRender(context->bridge, (int64_t)block * FRAMES, FRAMES, output);
        if (status != noErr) atomic_store(&context->failure, 1);
        for (unsigned frame = 0; frame < FRAMES; ++frame) {
            if (left[frame] != sample(block, 0) || right[frame] != sample(block, 1))
                atomic_store(&context->failure, 1);
        }
    }
    free(output);
    return NULL;
}

static void consume(KlangProbeBridge *bridge, uint64_t *observed) {
    KlangProbeSpan span;
    while (KlangProbePop(bridge, &span)) {
        assert(span.kind == 1 && span.frames == FRAMES && span.sourceStart == 0);
        assert(span.outputStart == (int64_t)*observed && span.token == *observed / FRAMES + 1);
        *observed += span.frames;
    }
}

int main(void) {
    Context context = {.bridge = KlangProbeCreate(256)};
    assert(context.bridge);
    atomic_init(&context.failure, 0);
    pthread_t worker;
    assert(pthread_create(&worker, NULL, render_worker, &context) == 0);
    uint64_t observed = 0;
    float left[FRAMES], right[FRAMES];
    for (unsigned block = 0; block < BLOCKS; ++block) {
        for (unsigned frame = 0; frame < FRAMES; ++frame) {
            left[frame] = sample(block, 0); right[frame] = sample(block, 1);
        }
        while (!KlangProbeEnqueue(context.bridge, left, right, FRAMES, block + 1, 0, 1)) {
            consume(context.bridge, &observed);
            sched_yield();
        }
        consume(context.bridge, &observed);
    }
    assert(pthread_join(worker, NULL) == 0);
    consume(context.bridge, &observed);
    uint64_t lost = KlangProbeLostFrames(context.bridge);
    assert(atomic_load(&context.failure) == 0);
    assert(observed + lost == (uint64_t)BLOCKS * FRAMES);
    assert(KlangProbePending(context.bridge) == 0);
    if (lost) assert(KlangProbeFirstLostTick(context.bridge) == (int64_t)observed);
    else assert(KlangProbeFirstLostTick(context.bridge) == -1);
    printf("{\"blocks\":%u,\"pcm_frames_verified\":%u,\"observed_frames\":%llu,"
           "\"explicitly_lost_frames\":%llu,\"maximum_pcm_slots\":4}\n",
           BLOCKS, BLOCKS * FRAMES, (unsigned long long)observed, (unsigned long long)lost);
    KlangProbeDestroy(context.bridge);
    return 0;
}
