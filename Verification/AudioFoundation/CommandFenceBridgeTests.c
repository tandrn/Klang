#include "CommandFenceBridge.h"
#include <assert.h>
#include <pthread.h>
#include <sched.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>

// Only this harness waits; the bridge callback never waits, locks or allocates.
enum { BLOCKS = 20000, FRAMES = 64 };
typedef struct { KlangFenceBridge *bridge; _Atomic int failure; } Stress;
static float sample(unsigned block, unsigned channel) { return (float)((block % 127) + channel * 127) / 512.0f; }

static void *render_worker(void *opaque) {
    Stress *context = opaque;
    AudioBufferList *output = calloc(1, sizeof(AudioBufferList) + sizeof(AudioBuffer));
    assert(output);
    float left[FRAMES], right[FRAMES];
    output->mNumberBuffers = 2;
    output->mBuffers[0] = (AudioBuffer){1, sizeof(left), left};
    output->mBuffers[1] = (AudioBuffer){1, sizeof(right), right};
    for (unsigned block = 0; block < BLOCKS; ++block) {
        while (KlangFencePendingPCM(context->bridge) == 0 && !atomic_load(&context->failure)) sched_yield();
        if (atomic_load(&context->failure)) break;
        if (KlangFenceRender(context->bridge, (int64_t)block * FRAMES, FRAMES, output) != noErr) {
            atomic_store(&context->failure, 1); break;
        }
        for (unsigned f = 0; f < FRAMES; ++f)
            if (left[f] != sample(block, 0) || right[f] != sample(block, 1)) atomic_store(&context->failure, 1);
    }
    free(output);
    return NULL;
}

static void consume(Stress *context, uint64_t *events) {
    KlangFenceEvent event;
    while (KlangFencePop(context->bridge, &event)) {
        uint64_t block = *events / 3, phase = *events % 3;
        assert(event.epoch == 1 && event.generation == 1 && event.outputFrame == (int64_t)block * FRAMES);
        if (phase == 0) assert(event.kind == KlangFenceAcknowledgement && event.status == KlangFenceApplied && event.sequence == block + 1);
        if (phase == 1) assert(event.kind == KlangFenceBoundary && event.token == block + 2 && event.relatedToken == block + 1);
        if (phase == 2) assert(event.kind == KlangFencePositive && event.token == block + 2 && event.sourceStart == 0 && event.frames == FRAMES);
        ++*events;
    }
}

int main(void) {
    Stress context = {.bridge = KlangFenceCreate(1, 1, 1, 256)};
    assert(context.bridge); atomic_init(&context.failure, 0);
    pthread_t worker; assert(pthread_create(&worker, NULL, render_worker, &context) == 0);
    uint64_t events = 0;
    float left[FRAMES], right[FRAMES];
    for (unsigned block = 0; block < BLOCKS && !atomic_load(&context.failure); ++block) {
        KlangFenceCommand command = {.sequence=block + 1, .generation=1, .token=block + 2,
                                      .effectiveFrame=(int64_t)block * FRAMES, .kind=KlangFenceArm};
        uint32_t result;
        while ((result = KlangFenceSubmit(context.bridge, command)) == 2 && !atomic_load(&context.failure)) {
            consume(&context, &events); sched_yield();
        }
        assert(result == 0);
        for (unsigned f = 0; f < FRAMES; ++f) { left[f] = sample(block, 0); right[f] = sample(block, 1); }
        while (!KlangFenceEnqueue(context.bridge, left, right, FRAMES, block + 2, 1, 0, 1) && !atomic_load(&context.failure)) {
            consume(&context, &events); sched_yield();
        }
        consume(&context, &events);
    }
    assert(pthread_join(worker, NULL) == 0);
    consume(&context, &events);
    assert(!atomic_load(&context.failure) && KlangFenceFault(context.bridge) == 0 && events == BLOCKS * 3 &&
           KlangFenceFirstLostFrame(context.bridge) == -1 && KlangFencePendingPCM(context.bridge) == 0);
    printf("{\"blocks\":%u,\"pcm_frames_verified\":%u,\"ordered_events\":%llu,\"event_loss\":0}\n",
           BLOCKS, BLOCKS * FRAMES, (unsigned long long)events);
    KlangFenceDestroy(context.bridge);
    return 0;
}
