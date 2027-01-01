#if os(iOS) && KLANG_DEVICE_AUDIO
import KlangHardware
import AVFAudio
import Foundation

@MainActor
final class DeviceGraph {
    let engine: OpaquePointer
    let bridge: OpaquePointer
    private var device: OpaquePointer?
    private(set) var report = ""
    private(set) var valid = false
    private var destroyed = false
    init() throws {
        guard let engine = KlangRealtimeEngineCreate(48000, 1, 1024, 8, 256) else {
            throw EngineProbeFailure.check("engine create")
        }
        self.engine = engine
        bridge = KlangRealtimeEngineBridge(engine)!
    }
    private var gain: Float = 1
    func setGain(_ value: Float) {
        gain = value
        if let device { KlangDeviceGain(device, value) }
    }
    func hold() throws {
        if let device, KlangDevicePause(device) != 0 { throw EngineProbeFailure.check("RemoteIO pause") }
    }
    func start() throws {
        if let device {
            guard KlangDeviceStart(device) == 0 else { throw EngineProbeFailure.check("RemoteIO resume") }
            return
        }
        var status: Int32 = 0
        device = KlangDeviceCreate(bridge, &status)
        guard let device else { throw EngineProbeFailure.check("RemoteIO setup \(status)") }
        KlangDeviceGain(device, gain)
        status = KlangDeviceStart(device)
        guard status == 0 else { throw EngineProbeFailure.check("RemoteIO start \(status)") }
    }
    func stop() -> Bool {
        if let device {
            guard KlangDevicePause(device) == 0 else { return false }
            let count = KlangDeviceCallbacks(device), mask = KlangDeviceSignal(device)
            let error = KlangDeviceError(device), fault = KlangRealtimeFault(bridge)
            report = "callbacks=\(count) maxFrames=\(KlangDeviceMaxSlice(device)) channelsMask=\(mask) error=\(error) fault=\(fault)"
            valid = count > 0 && mask == 3 && fault == 0 && error == 0
            guard KlangDeviceDispose(device) == 0 else { return false }
            self.device = nil
        }
        return KlangRealtimeEngineStop(engine)
    }
    func destroy() {
        guard !destroyed else { return }
        if stop() { KlangRealtimeEngineDestroy(engine); destroyed = true }
    }
}

#endif
