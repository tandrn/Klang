#if os(iOS) && DEBUG
import SwiftUI
import ClickWheelCore

struct DebugTuningView: View {
    @Bindable var model: PrototypeModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Gesture") {
                    slider("Degrees per step", value: $model.configuration.degreesPerStep,
                           range: 6...30, step: 1, suffix: "°")
                    slider("Reverse hysteresis", value: $model.configuration.reversalHysteresis,
                           range: 0.5...6, step: 0.5, suffix: "°")
                    slider("Rotation starts", value: $model.configuration.rotationStartDegrees,
                           range: 2...12, step: 1, suffix: "°")
                    slider("Tap slop", value: $model.configuration.tapSlop,
                           range: 3...16, step: 1, suffix: " pt")
                    slider("Tap time", value: $model.configuration.maximumTapDuration,
                           range: 0.15...0.6, step: 0.05, suffix: " s")
                    slider("MENU half angle", value: $model.configuration.menuHalfAngle,
                           range: 15...40, step: 1, suffix: "°")
                    slider("Maximum sample gap", value: $model.configuration.maximumSampleGap,
                           range: 0.1...0.5, step: 0.05, suffix: " s")
                }
                Section("Acceleration") {
                    slider("Slow threshold", value: $model.configuration.slowSpeed,
                           range: 30...180, step: 5, suffix: "°/s")
                    slider("Fast threshold", value: $model.configuration.fastSpeed,
                           range: 240...900, step: 15, suffix: "°/s")
                    slider("Maximum gain", value: $model.configuration.maximumGain,
                           range: 1...4, step: 0.1, suffix: "×")
                    Stepper("Max steps per update: \(model.configuration.maximumStepsPerUpdate)",
                            value: $model.configuration.maximumStepsPerUpdate, in: 1...12)
                }
                Section("Springs (screen / press only)") {
                    slider("Response", value: $model.configuration.springResponse,
                           range: 0.12...0.6, step: 0.01, suffix: " s")
                    slider("Damping", value: $model.configuration.springDamping,
                           range: 0.4...1, step: 0.01)
                    slider("Pressed scale", value: $model.configuration.pressedScale,
                           range: 0.90...1, step: 0.01)
                }
                Section("Test session") {
                    LabeledContent("Selection", value: (model.state.selection + 1).formatted())
                    LabeledContent("Selection haptic requests", value: model.hapticCount.formatted())
                    Button("Reset tuning", action: model.resetTuning)
                    Button("Reset trial to item 01", action: model.resetTrial)
                }
            }
            .navigationTitle("Wheel tuning")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            } }
        }
    }

    private func slider(_ label: String, value: Binding<Double>, range: ClosedRange<Double>,
                        step: Double, suffix: String = "") -> some View {
        TuningSlider(title: label, value: value, range: range, step: step, suffix: suffix)
    }
}
#endif
