#if os(iOS)
import AudioEngine
import DesignSystem
import yl33lyMusicCore
import SwiftUI
import Tokens

struct EqualizerScreen: View {
    let playback: Playback

    private var equalizer: Equalizer { playback.equalizer }

    var body: some View {
        Form {
            Section {
                Toggle("Equalizer", isOn: Binding(get: { equalizer.isEnabled }, set: { value in change { $0.isEnabled = value } }))
                Picker("Preset", selection: Binding(
                    get: { equalizer.preset?.name ?? "" },
                    set: { name in
                        guard let preset = Equalizer.Preset.all.first(where: { $0.name == name }) else { return }
                        change { $0.apply(preset) }
                    }
                )) {
                    if equalizer.preset == nil {
                        Text("Custom").tag("")
                    }
                    ForEach(Equalizer.Preset.all) { preset in
                        Text(preset.name).tag(preset.name)
                    }
                }
            }
            Section {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(Equalizer.frequencies.indices, id: \.self) { index in
                        BandSlider(
                            label: Self.labels[index],
                            frequency: Int(Equalizer.frequencies[index]),
                            value: equalizer.bands[index]
                        ) { value in
                            change { $0.bands[index] = value }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.vertical, Spacing.s)
                LabeledContent {
                    Text(Formats.decibel(equalizer.preamp))
                        .monospacedDigit()
                } label: {
                    Text("Preamp")
                }
                Slider(
                    value: Binding(get: { equalizer.preamp }, set: { value in change { $0.preamp = value.rounded() } }),
                    in: Equalizer.range
                )
                .accessibilityLabel(Text("Preamp"))
            }
            .disabled(!equalizer.isEnabled)
            .opacity(equalizer.isEnabled ? 1 : Self.disabledOpacity)
            Section {
                Button("Reset") { change { $0.apply(.flat); $0.preamp = 0 } }
                    .disabled(!equalizer.isEnabled || (equalizer.preset == .flat && equalizer.preamp == 0))
            }
        }
        .navigationTitle("Equalizer")
        .navigationBarTitleDisplayMode(.inline)
        .animation(Motion.quick, value: equalizer.isEnabled)
    }

    private func change(_ edit: (inout Equalizer) -> Void) {
        var equalizer = playback.equalizer
        edit(&equalizer)
        playback.setEqualizer(equalizer)
    }

    private static let labels = ["32", "64", "125", "250", "500", "1K", "2K", "4K", "8K", "16K"]
    private static let disabledOpacity = 0.45
}

private struct BandSlider: View {
    let label: String
    let frequency: Int
    let value: Float
    let onChange: (Float) -> Void

    @GestureState private var isDragging = false

    var body: some View {
        VStack(spacing: Spacing.s) {
            Text(value, format: .number.precision(.fractionLength(0...1)).sign(strategy: .always(includingZero: false)))
                .font(.caption2.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(value == 0 ? .tertiary : .secondary)
            track
                .frame(width: Self.trackWidth, height: Self.trackHeight)
            Text(label)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .fixedSize()
        }
        .accessibilityElement()
        .accessibilityLabel(Text(verbatim: "\(frequency.formatted()) Hz"))
        .accessibilityValue(Text(Formats.decibel(value)))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onChange(min(value + 1, Equalizer.range.upperBound))
            case .decrement: onChange(max(value - 1, Equalizer.range.lowerBound))
            @unknown default: break
            }
        }
    }

    private var track: some View {
        let range = Equalizer.range
        let span = range.upperBound - range.lowerBound
        let level = CGFloat((value - range.lowerBound) / span)
        let zero = CGFloat(-range.lowerBound / span)
        let height = Self.trackHeight
        return ZStack(alignment: .bottom) {
            Capsule()
                .fill(Color(.tertiarySystemFill))
            Capsule()
                .fill(.tint)
                .frame(height: abs(level - zero) * height)
                .offset(y: -min(level, zero) * height)
            Circle()
                .fill(.white)
                .shadow(color: .black.opacity(Self.knobShadowOpacity), radius: Spacing.xxs, y: 1)
                .frame(width: Self.knobSide, height: Self.knobSide)
                .offset(y: -level * height + Self.knobSide / 2)
        }
        .contentShape(.rect.inset(by: -Spacing.s))
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { gesture in
                    let fraction = Float(min(max(1 - gesture.location.y / height, 0), 1))
                    let snapped = ((range.lowerBound + fraction * span) * 2).rounded() / 2
                    if snapped != value { onChange(snapped) }
                }
                .updating($isDragging) { _, dragging, _ in dragging = true }
        )
        .sensoryFeedback(trigger: value) { old, new in
            guard isDragging, old != new else { return nil }
            if new == 0 { return .impact(weight: .light) }
            return new == range.lowerBound || new == range.upperBound ? .impact(flexibility: .rigid) : nil
        }
    }

    private static let trackWidth: CGFloat = 6
    private static let trackHeight: CGFloat = 160
    private static let knobSide: CGFloat = 20
    private static let knobShadowOpacity = 0.25
}
#endif
