// Compiled without ARC: the cached render block is copied/released only on the
// control side. The realtime path is a C call and cached block invocation.
#import <AVFAudio/AVFAudio.h>
#include "RealtimeEngineHost.h"
#include <assert.h>
#include <math.h>
#include <stdlib.h>

struct KlangRealtimeEngine {
    AVAudioEngine *engine;
    AVAudioSourceNode *source;
    AVAudioEngineManualRenderingBlock render;
    KlangRealtimeBridge *bridge;
    bool stopped;
};
static int32_t renderEngine(void *context, uint32_t frames, AudioBufferList *output, OSStatus *error) {
    KlangRealtimeEngine *host = context;
    return (int32_t)host->render(frames, output, error);
}
static BOOL connectNodes(AVAudioEngine *engine, AVAudioNode *from, AVAudioNode *to, AVAudioFormat *format) {
    if (@available(macOS 27.0, iOS 27.0, *)) {
        return [engine connect:from to:to format:format error:NULL];
    } else {
        [engine connect:from to:to format:format];
        return YES;
    }
}
KlangRealtimeEngine *KlangRealtimeEngineCreate(double rate, uint64_t epoch, uint32_t frames,
                                              uint32_t receipts, uint32_t events) {
    if (!isfinite(rate) || rate < 8000 || rate > 192000) return NULL;
    KlangRealtimeEngine *host = calloc(1, sizeof(*host));
    if (!host) return NULL;
    host->bridge = KlangRealtimeCreate(epoch, frames, receipts, events);
    if (!host->bridge) { free(host); return NULL; }
    host->engine = [AVAudioEngine new];
    AVAudioFormat *format = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:rate channels:2];
    @try {
        if (![host->engine enableManualRenderingMode:AVAudioEngineManualRenderingModeRealtime format:format
                                   maximumFrameCount:frames error:nil]) @throw [NSException exceptionWithName:@"setup" reason:nil userInfo:nil];
        KlangRealtimeBridge *bridge = host->bridge;
        // ObjC-only block, immutable raw context capture, no Swift thunk or actor.
        host->source = [[AVAudioSourceNode alloc] initWithFormat:format renderBlock:
            ^OSStatus(BOOL *silent, const AudioTimeStamp *time, AVAudioFrameCount count, AudioBufferList *data) {
                *silent = NO;
                return KlangRealtimeSource(bridge, time, count, data);
            }];
        [host->engine attachNode:host->source];
        if (!connectNodes(host->engine, host->source, host->engine.mainMixerNode, format) ||
            !connectNodes(host->engine, host->engine.mainMixerNode, host->engine.outputNode, format) ||
            ![host->engine startAndReturnError:nil]) @throw [NSException exceptionWithName:@"start" reason:nil userInfo:nil];
        host->render = [host->engine.manualRenderingBlock copy];
        if (!host->render || !KlangRealtimeStart(host->bridge, renderEngine, host))
            @throw [NSException exceptionWithName:@"render" reason:nil userInfo:nil];
    } @catch (NSException *exception) {
        (void)exception;
        [format release]; KlangRealtimeRequestStop(host->bridge);
        KlangRealtimeEngineStop(host); KlangRealtimeEngineDestroy(host); return NULL;
    }
    [format release];
    return host;
}
KlangRealtimeBridge *KlangRealtimeEngineBridge(KlangRealtimeEngine *host) { return host->bridge; }
bool KlangRealtimeEngineStop(KlangRealtimeEngine *host) {
    KlangRealtimeRequestStop(host->bridge);
    if (!KlangRealtimeQuiescent(host->bridge)) return false;
    if (!host->stopped) { [host->engine stop]; host->stopped = true; }
    return true;
}
void KlangRealtimeEngineDestroy(KlangRealtimeEngine *host) {
    if (!host) return;
    assert(host->stopped && KlangRealtimeQuiescent(host->bridge));
    [host->render release]; [host->source release]; [host->engine release];
    KlangRealtimeDestroy(host->bridge); free(host);
}
