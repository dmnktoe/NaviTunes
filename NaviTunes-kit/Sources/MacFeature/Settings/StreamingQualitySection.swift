#if os(macOS)
import NaviTunesCore
import SwiftUI

/// The streaming quality in the playback settings. It applies from the next song that loads.
struct StreamingQualitySection: View {
    @AppStorage(SettingsKey.streamingQuality, store: AppProfile.defaults) private var quality = 0

    var body: some View {
        Section {
            Picker("Streaming quality", selection: $quality) {
                ForEach(StreamingQuality.allCases) { option in
                    Text(option.title).tag(option.rawValue)
                }
            }
        } footer: {
            Text("Songs above this bit rate are converted to MP3 by the server while streaming. Downloaded songs always play in their original quality.")
        }
    }
}
#endif
