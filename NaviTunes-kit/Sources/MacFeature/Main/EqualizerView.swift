#if os(macOS)
import AppKit
import AudioEngine
import DesignSystem
import NaviTunesCore
import SwiftUI

/// The Equalizer window: on/off, presets, preamp and ten bands, as in iTunes.
struct EqualizerView: View {
    @Environment(AppModel.self) private var app

    private static let labels = ["32", "64", "125", "250", "500", "1K", "2K", "4K", "8K", "16K"]

    var body: some View {
        let playback = app.session?.playback
        let equalizer = playback?.equalizer ?? Equalizer()

        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Toggle("On", isOn: Binding(
                    get: { equalizer.isEnabled },
                    set: { value in change { $0.isEnabled = value } }
                ))
                .accessibilityIdentifier("equalizer.enabled")
                Spacer()
                Picker("Preset", selection: Binding(
                    get: { equalizer.preset?.name ?? "" },
                    set: { name in
                        guard let preset = Equalizer.Preset.all.first(where: { $0.name == name }) else { return }
                        change { $0.apply(preset) }
                    }
                )) {
                    if equalizer.preset == nil {
                        Text("Manual").tag("")
                        Divider()
                    }
                    ForEach(Equalizer.Preset.all) { preset in
                        Text(preset.name).tag(preset.name)
                    }
                }
                .labelsHidden()
                .frame(width: 190)
                .accessibilityIdentifier("equalizer.preset")
            }

            HStack(alignment: .top, spacing: 10) {
                band(title: String(localized: "Preamp"), value: equalizer.preamp) { value in change { $0.preamp = value } }
                    .frame(width: 84)
                scale
                ForEach(Equalizer.frequencies.indices, id: \.self) { index in
                    band(title: Self.labels[index], value: equalizer.bands[index]) { value in
                        change { $0.bands[index] = value }
                    }
                    .accessibilityLabel("\(Self.labels[index]) Hertz")
                }
            }
        }
        .padding(16)
        .fixedSize()
        .disabled(playback == nil)
    }

    private func change(_ edit: (inout Equalizer) -> Void) {
        guard let playback = app.session?.playback else { return }
        var equalizer = playback.equalizer
        edit(&equalizer)
        playback.setEqualizer(equalizer)
    }

    private func band(title: String, value: Float, set: @escaping (Float) -> Void) -> some View {
        VStack(spacing: 6) {
            VerticalSlider(value: value, range: Equalizer.range, onChange: set)
                .frame(width: 22, height: 132)
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize()
        }
        .frame(minWidth: 30)
        .help(Formats.decibel(value))
    }

    private var scale: some View {
        VStack(alignment: .trailing) {
            Text("+12 dB")
            Spacer()
            Text("0 dB")
            Spacer()
            Text("−12 dB")
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .frame(height: 132)
    }
}

/// A vertical slider. On the Mac, SwiftUI only has horizontal ones.
private struct VerticalSlider: NSViewRepresentable {
    var value: Float
    var range: ClosedRange<Float>
    var onChange: (Float) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onChange: onChange) }

    func makeNSView(context: Context) -> NSSlider {
        let slider = NSSlider(
            value: Double(value), minValue: Double(range.lowerBound), maxValue: Double(range.upperBound),
            target: context.coordinator, action: #selector(Coordinator.changed(_:))
        )
        slider.isVertical = true
        slider.isContinuous = true
        slider.controlSize = .small
        return slider
    }

    func updateNSView(_ slider: NSSlider, context: Context) {
        context.coordinator.onChange = onChange
        if abs(slider.floatValue - value) > 0.001 { slider.floatValue = value }
    }

    final class Coordinator: NSObject {
        var onChange: (Float) -> Void

        init(onChange: @escaping (Float) -> Void) { self.onChange = onChange }

        @objc func changed(_ sender: NSSlider) {
            // Near the middle, the slider snaps to zero.
            let value = abs(sender.floatValue) < 0.4 ? 0 : sender.floatValue
            onChange(value)
        }
    }
}

/// “Window > Equalizer” (⌥⌘E).
struct EqualizerCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(before: .windowList) {
            Button("Equalizer") { openWindow(id: "equalizer") }
                .keyboardShortcut("e", modifiers: [.command, .option])
            Divider()
        }
    }
}
#endif
