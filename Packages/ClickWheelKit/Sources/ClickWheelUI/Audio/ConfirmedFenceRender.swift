#if os(iOS) && KLANG_DEVICE_AUDIO
import KlangHardware
import AVFAudio
import Foundation

/// Created only after the harness has checked the complete successful output.
/// The realtime lifecycle constructs it only inside whole-receipt acceptance.
struct ConfirmedFenceRender {
    let epoch: UInt64
    let sampleRate: Double
    let output: Range<Int64>
    let events: [KlangFenceEvent]
    init(epoch: UInt64, sampleRate: Double, output: Range<Int64>, events: [KlangFenceEvent]) {
        self.epoch = epoch; self.sampleRate = sampleRate; self.output = output; self.events = events
    }
}

#endif
