#include "RealtimeTestDriver.h"
#include <assert.h>
#include <pthread.h>
#include <stdlib.h>

struct KlangRealtimeTestDriver {
    KlangRealtimeBridge *bridge;
    pthread_t worker;
    pthread_mutex_t mutex;
    pthread_cond_t condition;
    bool pending, ready, stopped;
    uint32_t frames;
    OSStatus result;
    float samples[2][1024];
};
static void *worker(void *context) {
    KlangRealtimeTestDriver *d = context;
    struct { AudioBufferList list; AudioBuffer second; } out;
    pthread_mutex_lock(&d->mutex);
    while (!d->stopped) {
        while (!d->pending && !d->stopped) pthread_cond_wait(&d->condition,&d->mutex);
        if (d->stopped) break;
        uint32_t frames=d->frames;
        pthread_mutex_unlock(&d->mutex);
        out.list.mNumberBuffers=2;
        for(unsigned c=0;c<2;++c)out.list.mBuffers[c]=(AudioBuffer){1,frames*sizeof(float),d->samples[c]};
        AudioUnitRenderActionFlags flags=0;
        // The only actual callback region; all host pacing is outside it.
        OSStatus result=KlangRealtimeOutput(d->bridge,&flags,NULL,0,frames,&out.list);
        pthread_mutex_lock(&d->mutex);
        d->result=result;d->ready=true;d->pending=false;
        pthread_cond_broadcast(&d->condition);
    }
    pthread_mutex_unlock(&d->mutex);return NULL;
}
KlangRealtimeTestDriver *KlangRealtimeTestDriverCreate(KlangRealtimeBridge *bridge) {
    KlangRealtimeTestDriver *d=calloc(1,sizeof(*d));if(!d)return NULL;
    d->bridge=bridge;
    assert(pthread_mutex_init(&d->mutex,NULL)==0 && pthread_cond_init(&d->condition,NULL)==0);
    if(pthread_create(&d->worker,NULL,worker,d)!=0){pthread_cond_destroy(&d->condition);pthread_mutex_destroy(&d->mutex);free(d);return NULL;}
    return d;
}
bool KlangRealtimeTestDriverBegin(KlangRealtimeTestDriver *d,uint32_t frames) {
    pthread_mutex_lock(&d->mutex);
    bool okay=!d->pending && !d->ready && !d->stopped && frames>0 && frames<=1024;
    if(okay){d->frames=frames;d->pending=true;pthread_cond_broadcast(&d->condition);}
    pthread_mutex_unlock(&d->mutex);return okay;
}
OSStatus KlangRealtimeTestDriverAwait(KlangRealtimeTestDriver *d) {
    pthread_mutex_lock(&d->mutex);
    while(!d->ready)pthread_cond_wait(&d->condition,&d->mutex);
    OSStatus result=d->result;d->ready=false;pthread_mutex_unlock(&d->mutex);return result;
}
const float *KlangRealtimeTestDriverSamples(KlangRealtimeTestDriver *d,uint32_t c){return c<2?d->samples[c]:NULL;}
void KlangRealtimeTestDriverDestroy(KlangRealtimeTestDriver *d) {
    if(!d)return;
    pthread_mutex_lock(&d->mutex);d->stopped=true;pthread_cond_broadcast(&d->condition);pthread_mutex_unlock(&d->mutex);
    assert(pthread_join(d->worker,NULL)==0);pthread_cond_destroy(&d->condition);pthread_mutex_destroy(&d->mutex);free(d);
}
