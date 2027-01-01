#include "RealtimeRenderBridge.h"
#include <assert.h>
#include <math.h>
#include <pthread.h>
#include <sched.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

// Blocking/barriers are confined to this hostile fake engine, never the adapter.
typedef struct { AudioBufferList list; AudioBuffer second; float left[1024], right[1024]; } Output;
static void prepare(Output *out, unsigned frames) {
    memset(out, 0, sizeof(*out)); out->list.mNumberBuffers = 2;
    out->list.mBuffers[0] = (AudioBuffer){1, frames * sizeof(float), out->left};
    out->list.mBuffers[1] = (AudioBuffer){1, frames * sizeof(float), out->right};
}
typedef struct {
    KlangRealtimeBridge *bridge;
    int64_t cursor;
    unsigned mode;
    _Atomic unsigned reached, release, failure;
} Fake;
static int32_t render(void *context, uint32_t frames, AudioBufferList *output, OSStatus *error) {
    Fake *f = context;
    if (f->mode == 5) return 0;
    AudioTimeStamp time = {.mSampleTime=(double)f->cursor + (f->mode == 6 ? 1 : 0), .mFlags=kAudioTimeStampSampleTimeValid};
    OSStatus status = KlangRealtimeSource(f->bridge, &time, frames, output);
    f->cursor += frames;
    if (f->mode == 7) {
        atomic_store(&f->reached, 1);
        while (!atomic_load(&f->release)) sched_yield();
    }
    if (f->mode == 1 || f->mode == 4) { *error = kAudio_ParamError; return f->mode == 1 ? -1 : 2; }
    if (f->mode == 2) return 0; // Deliberately conceal source failure, like a mixer can.
    if (f->mode == 3) output->mBuffers[0].mDataByteSize -= sizeof(float);
    if (f->mode == 8) {
        output->mBuffers[0].mData = output->mBuffers[1].mData;
        output->mNumberBuffers = 1; // Reject/restore changed metadata, never trust it for cleanup.
    }
    return status == noErr ? 0 : -1;
}
static void create(Fake *f, unsigned receipts, unsigned events) {
    memset(f, 0, sizeof(*f)); atomic_init(&f->reached, 0); atomic_init(&f->release, 0); atomic_init(&f->failure, 0);
    f->bridge = KlangRealtimeCreate(1, 1024, receipts, events); assert(f->bridge);
    assert(KlangRealtimeStart(f->bridge, render, f));
}
static void destroy(Fake *f) { KlangRealtimeRequestStop(f->bridge); assert(KlangRealtimeQuiescent(f->bridge)); KlangRealtimeDestroy(f->bridge); }
static void enqueue(Fake *f, unsigned frames, uint64_t token, uint64_t generation, uint64_t source, float value) {
    float pcm[1024]; for (unsigned i=0; i<frames; ++i) pcm[i]=value;
    assert(KlangRealtimeEnqueue(f->bridge, pcm, pcm, frames, token, generation, source, 1));
}
static OSStatus output(Fake *f, Output *out, unsigned frames) {
    prepare(out, frames); AudioUnitRenderActionFlags flags=0;
    return KlangRealtimeOutput(f->bridge, &flags, NULL, 0, frames, &out->list);
}
static KlangRealtimeReceipt pop(Fake *f) { KlangRealtimeReceipt r; assert(KlangRealtimePop(f->bridge, &r)); return r; }
static void submit(Fake *f, uint32_t kind, uint64_t sequence, int64_t tick, uint64_t generation, uint64_t successor, uint64_t token) {
    assert(KlangRealtimeSubmit(f->bridge, (KlangFenceCommand){.kind=kind,.sequence=sequence,.effectiveFrame=tick,
        .generation=generation,.successor=successor,.token=token}) == 0);
}
static void failureCases(void) {
    const unsigned modes[] = {1,2,3,4,5,6,8};
    for (unsigned index=0; index<sizeof(modes)/sizeof(modes[0]); ++index) {
        unsigned mode=modes[index];
        Fake f; create(&f, 8, 256); f.mode=mode;
        enqueue(&f, 64, 1, 1, 0, .25f);
        // Partial output must carry nonzero PCM to its last requested frame;
        // otherwise a preexisting paused tail masks incomplete failure cleanup.
        submit(&f, KlangFenceInvalidate, 1, mode == 3 || mode == 8 ? 96 : 32, 1, 2, 0);
        if (mode == 2) { f.mode=2; f.cursor=1; }
        Output out; OSStatus status=output(&f,&out,64); KlangRealtimeReceipt r;
        if (status == noErr || KlangRealtimePop(f.bridge,&r)) {
            fprintf(stderr,"RealtimeBridge check failed: failed output confirmed command\n"); exit(1);
        }
        assert(KlangRealtimeFault(f.bridge) && KlangRealtimeQuiescent(f.bridge));
        assert(!KlangRealtimeEnqueue(f.bridge,out.left,out.right,64,1,1,64,1));
        for (unsigned i=0;i<64;++i) if(out.left[i]!=0 || out.right[i]!=0) {
            fprintf(stderr,"RealtimeBridge check failed: failed output left nonzero samples\n");exit(1);
        }
        destroy(&f);
    }
}
static void bounds(void) {
    Fake f;create(&f,1,256);Output out;
    assert(output(&f,&out,64)==noErr);
    assert(output(&f,&out,64)!=noErr && KlangRealtimeFault(f.bridge)==KlangRealtimeReceiptOverflow);
    KlangRealtimeReceipt r=pop(&f);assert(r.start==0 && r.frames==64);
    assert(!KlangRealtimePop(f.bridge,&r));destroy(&f);
    create(&f,8,1);submit(&f,KlangFenceInvalidate,1,0,1,2,0);
    assert(output(&f,&out,64)!=noErr);assert(!KlangRealtimePop(f.bridge,&r));destroy(&f);
    create(&f,8,256);
    for (unsigned i=0;i<16;++i) submit(&f,KlangFenceResume,i+1,10000+i,1,0,0);
    KlangFenceCommand extra={.kind=KlangFenceResume,.sequence=17,.generation=1,.effectiveFrame=20000};
    assert(KlangRealtimeSubmit(f.bridge,extra)==2);
    for (unsigned i=0;i<4;++i) enqueue(&f,64,1,1,i*64,.25f);
    assert(!KlangRealtimeEnqueue(f.bridge,out.left,out.right,64,1,1,256,1));
    assert(output(&f,&out,64)==noErr);r=pop(&f);assert(r.eventCount==1);
    destroy(&f);
    create(&f,8,256);prepare(&out,64);out.list.mBuffers[0].mNumberChannels=2;
    assert(KlangRealtimeOutput(f.bridge,NULL,NULL,0,64,&out.list)!=noErr);destroy(&f);
}
static void *once(void *context) { Fake *f=context;Output out;if(output(f,&out,64)!=noErr)atomic_store(&f->failure,1);return NULL; }
static void inFlight(bool stop) {
    Fake f;create(&f,8,256);f.mode=7;enqueue(&f,128,1,1,0,.25f);
    pthread_t worker;assert(pthread_create(&worker,NULL,once,&f)==0);
    while (!atomic_load(&f.reached)) sched_yield();
    KlangRealtimeReceipt r;assert(!KlangRealtimePop(f.bridge,&r));
    if (stop) {KlangRealtimeRequestStop(f.bridge);assert(!KlangRealtimeQuiescent(f.bridge));}
    else submit(&f,KlangFenceInvalidate,1,32,1,2,0);
    atomic_store(&f.release,1);assert(pthread_join(worker,NULL)==0);assert(!atomic_load(&f.failure));
    r=pop(&f);assert(r.eventCount==1 && r.events[0].kind==KlangFencePositive);
    f.mode=0;Output out;
    if (stop) {
        assert(KlangRealtimeQuiescent(f.bridge));assert(output(&f,&out,64)!=noErr);
        assert(!KlangRealtimePop(f.bridge,&r));
    } else {
        assert(output(&f,&out,64)==noErr);r=pop(&f);
        assert(r.events[0].kind==KlangFenceAcknowledgement && r.events[0].status==KlangFenceLate);
        for(unsigned i=0;i<64;++i)assert(out.left[i]==.25f);
    }
    destroy(&f);
}
static void concurrentCallback(void) {
    Fake f;create(&f,8,256);f.mode=7;enqueue(&f,64,1,1,0,.25f);
    pthread_t worker;assert(pthread_create(&worker,NULL,once,&f)==0);
    while(!atomic_load(&f.reached))sched_yield();
    Output out;assert(output(&f,&out,64)!=noErr);
    assert(KlangRealtimeFault(f.bridge)==KlangRealtimeConcurrentCallback);
    atomic_store(&f.release,1);assert(pthread_join(worker,NULL)==0);
    KlangRealtimeReceipt r;assert(atomic_load(&f.failure) && !KlangRealtimePop(f.bridge,&r));
    destroy(&f);
}
static void boundaries(void) {
    for (int delta=-1;delta<=1;++delta) {
        Fake f;create(&f,8,256);enqueue(&f,32,1,1,0,.25f);enqueue(&f,96,2,1,0,.5f);
        submit(&f,KlangFenceArm,1,0,1,0,2);submit(&f,KlangFenceInvalidate,2,32+delta,1,2,0);
        Output out;assert(output(&f,&out,64)==noErr);KlangRealtimeReceipt r=pop(&f);
        unsigned boundaries=0;for(unsigned i=0;i<r.eventCount;++i)boundaries+=r.events[i].kind==KlangFenceBoundary;
        assert(boundaries==(delta>0 ? 1u : 0u));
        for(unsigned i=0;i<64;++i)assert(out.left[i]==(i<(unsigned)(32+delta) ? (i<32?.25f:.5f) : 0));
        destroy(&f);
    }
}
enum { BLOCKS=10000, FRAMES=64 };
static void *stressRender(void *context) {
    Fake *f=context;Output out;
    for(unsigned block=0;block<BLOCKS;++block) {
        while (!KlangRealtimePendingPCM(f->bridge)) sched_yield();
        if (output(f,&out,FRAMES)!=noErr) {atomic_store(&f->failure,1);return NULL;}
        float expected=(float)(block%127)/512;
        for(unsigned i=0;i<FRAMES;++i)assert(out.left[i]==expected && out.right[i]==expected);
        // Host pacing belongs to the test, keeping bounded receipts below capacity.
        while(atomic_load(&f->release)<block+1) sched_yield();
    }
    return NULL;
}
static void stress(void) {
    Fake f;create(&f,8,256);pthread_t worker;assert(pthread_create(&worker,NULL,stressRender,&f)==0);
    uint64_t events=0;
    for(unsigned block=0;block<BLOCKS;++block) {
        submit(&f,KlangFenceArm,block+1,(int64_t)block*FRAMES,1,0,block+2);
        enqueue(&f,FRAMES,block+2,1,0,(float)(block%127)/512);
        KlangRealtimeReceipt r;while(!KlangRealtimePop(f.bridge,&r)) {assert(!atomic_load(&f.failure));sched_yield();}
        assert(r.start==(int64_t)block*FRAMES && r.frames==FRAMES && r.eventCount==3);
        assert(r.events[0].kind==KlangFenceAcknowledgement && r.events[0].status==KlangFenceApplied);
        assert(r.events[1].kind==KlangFenceBoundary && r.events[1].token==block+2);
        assert(r.events[2].kind==KlangFencePositive);events+=3;
        atomic_store(&f.release,block+1);
    }
    assert(pthread_join(worker,NULL)==0 && !atomic_load(&f.failure));destroy(&f);
    printf("{\"groups\":7,\"failure_modes\":7,\"boundary_cases\":3,\"blocks\":%u,\"frames\":%u,\"events\":%llu,\"loss\":0}\n",BLOCKS,BLOCKS*FRAMES,(unsigned long long)events);
}
int main(void) {failureCases();bounds();inFlight(false);inFlight(true);concurrentCallback();boundaries();stress();return 0;}
