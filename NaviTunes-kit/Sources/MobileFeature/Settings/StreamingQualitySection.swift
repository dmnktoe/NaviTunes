#if os(iOS)
import NaviTunesCore
import SwiftUI

/// The streaming quality on Wi-Fi and on cellular. It applies from the next song that loads.
struct StreamingQualitySection: View {
    @AppStorage(SettingsKey.streamingQuality, store: AppProfile.defaults) private var wifiQuality = 0
    @AppStorage(SettingsKey.streamingQualityCellular, store: AppProfile.defaults) private var cellularQuality = 0

    var body: some View {
        Section {
            Picker("Wi-Fi", selection: $wifiQuality) { options }
            Picker("Cellular", selection: $cellularQuality) { options }
        } header: {
            Text("Streaming Quality")
        } footer: {
            Text("Songs above this bit rate are converted to MP3 by the server while streaming. Downloaded songs always play in their original quality.")
        }
    }

    private var options: some View {
        ForEach(StreamingQuality.allCases) { option in
            Text(option.title).tag(option.rawValue)
        }
    }
}
#endif
