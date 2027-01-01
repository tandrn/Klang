#include "DeviceOutput.h"
#include <TargetConditionals.h>
#if TARGET_OS_IOS
#include <stdatomic.h>
#include <stdlib.h>
#include <math.h>

struct KlangDevice {
    AudioUnit unit;
    KlangRealtimeBridge *bridge;
    atomic_uint callbacks, maxSlice, signal;
    atomic_int error;
    _Atomic(float) target;
    float gain;
    bool started, initialized;
};

// RemoteIO owns the callback lifetime. No Swift, allocation, locks or logging here.
static OSStatus output(void *ctx, AudioUnitRenderActionFlags *flags, const AudioTimeStamp *time,
                       UInt32 bus, UInt32 frames, AudioBufferList *buffers) {
    KlangDevice *d = ctx;
    OSStatus status = KlangRealtimeOutput(d->bridge, flags, time, bus, frames, buffers);
    if (status) {
        atomic_store_explicit(&d->error, status, memory_order_relaxed);
        return status;
    }
    const float target = atomic_load_explicit(&d->target, memory_order_relaxed);
    float *left = buffers->mBuffers[0].mData, *right = buffers->mBuffers[1].mData;
    for (UInt32 i = 0; i < frames; ++i) {
        d->gain += fmaxf(-1.f/960, fminf(1.f/960, target - d->gain));
        left[i] *= d->gain;
        right[i] *= d->gain;
    }
    unsigned channels = 0;
    for (unsigned c = 0; c < 2; ++c) {
        const float *samples = buffers->mBuffers[c].mData;
        for (UInt32 i = 0; i < frames; ++i) {
            if (fabsf(samples[i]) > 0.00001f) { channels |= 1u << c; break; }
        }
    }
    atomic_fetch_or_explicit(&d->signal, channels, memory_order_relaxed);
    atomic_fetch_add_explicit(&d->callbacks, 1, memory_order_relaxed);
    if (frames > atomic_load_explicit(&d->maxSlice, memory_order_relaxed))
        atomic_store_explicit(&d->maxSlice, frames, memory_order_relaxed);
    return noErr;
}

OSStatus KlangDeviceDispose(KlangDevice *d) {
    if (!d) return noErr;
    OSStatus status;
    if (d->started && (status = AudioOutputUnitStop(d->unit))) return status;
    d->started = false;
    if (d->initialized && (status = AudioUnitUninitialize(d->unit))) return status;
    d->initialized = false;
    if (d->unit && (status = AudioComponentInstanceDispose(d->unit))) return status;
    free(d);
    return noErr;
}

KlangDevice *KlangDeviceCreate(KlangRealtimeBridge *bridge, OSStatus *error) {
    AudioComponentDescription desc = {kAudioUnitType_Output, kAudioUnitSubType_RemoteIO,
                                       kAudioUnitManufacturer_Apple, 0, 0};
    AudioComponent component = AudioComponentFindNext(NULL, &desc);
    *error = kAudio_ParamError;
    if (!component || !bridge) return NULL;
    KlangDevice *d = calloc(1, sizeof(*d));
    if (!d) return NULL;
    d->bridge = bridge;
    atomic_init(&d->target, 1.f);
    atomic_init(&d->callbacks, 0); atomic_init(&d->maxSlice, 0);
    atomic_init(&d->signal, 0); atomic_init(&d->error, 0);
    AudioStreamBasicDescription fmt = {48000, kAudioFormatLinearPCM,
        kAudioFormatFlagsNativeFloatPacked | kAudioFormatFlagIsNonInterleaved,
        sizeof(float), 1, sizeof(float), 2, 32, 0};
    AURenderCallbackStruct cb = {output, d};
    if ((*error = AudioComponentInstanceNew(component, &d->unit)) ||
        (*error = AudioUnitSetProperty(d->unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &fmt, sizeof(fmt))) ||
        (*error = AudioUnitSetProperty(d->unit, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &cb, sizeof(cb))) ||
        (*error = AudioUnitInitialize(d->unit))) {
        KlangDeviceDispose(d);
        return NULL;
    }
    d->initialized = true;
    return d;
}
void KlangDeviceGain(KlangDevice *d, float gain) {
    if (isfinite(gain) && gain >= 0 && gain <= 1) atomic_store_explicit(&d->target, gain, memory_order_relaxed);
}
OSStatus KlangDevicePause(KlangDevice *d) {
    if (!d->started) return noErr;
    OSStatus status = AudioOutputUnitStop(d->unit);
    if (!status) d->started = false;
    return status;
}
OSStatus KlangDeviceStart(KlangDevice *d) {
    if (d->started) return noErr;
    OSStatus status = AudioOutputUnitStart(d->unit);
    if (!status) d->started = true;
    return status;
}
uint32_t KlangDeviceCallbacks(KlangDevice *d) { return atomic_load(&d->callbacks); }
uint32_t KlangDeviceMaxSlice(KlangDevice *d) { return atomic_load(&d->maxSlice); }
uint32_t KlangDeviceSignal(KlangDevice *d) { return atomic_load(&d->signal); }
int32_t KlangDeviceError(KlangDevice *d) { return atomic_load(&d->error); }
#endif
