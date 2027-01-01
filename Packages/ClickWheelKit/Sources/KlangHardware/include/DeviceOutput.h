#pragma once
#include "RealtimeEngineHost.h"
typedef struct KlangDevice KlangDevice;
KlangDevice *KlangDeviceCreate(KlangRealtimeBridge *bridge, OSStatus *error);
void KlangDeviceGain(KlangDevice *, float);
OSStatus KlangDevicePause(KlangDevice *);
OSStatus KlangDeviceStart(KlangDevice *);
OSStatus KlangDeviceDispose(KlangDevice *);
uint32_t KlangDeviceCallbacks(KlangDevice *);
uint32_t KlangDeviceMaxSlice(KlangDevice *);
uint32_t KlangDeviceSignal(KlangDevice *);
int32_t KlangDeviceError(KlangDevice *);
