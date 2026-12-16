#if os(macOS)
import DesignSystem
import NaviTunesCore
import SwiftUI

/// Downloaded songs in the storage settings: the space they take and removing all of them.
struct DownloadStorageSection: View {
    @Environment(AppModel.self) private var app
    @State private var isConfirmingRemoval = false

    private var downloads: DownloadsModel? { app.session?.downloads }

    var body: some View {
        Section {
            LabeledContent("Downloaded songs", value: usage)
            LabeledContent {
                Button("Remove All Downloads…") { isConfirmingRemoval = true }
                    .disabled(isEmpty)
            } label: {
                Text("Downloads")
            }
            .confirmationDialog("Remove All Downloads?", isPresented: $isConfirmingRemoval) {
                Button("Remove All Downloads", role: .destructive) { downloads?.removeAll() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Albums and playlists are no longer kept offline. The music on the server isn’t affected.")
            }
        } footer: {
            Text("Downloaded songs play from this Mac, even without a connection.")
        }
    }

    private var isEmpty: Bool {
        guard let downloads else { return true }
        return downloads.downloadedIDs.isEmpty && downloads.transfers.isEmpty
    }

    private var usage: String {
        guard let downloads else { return "–" }
        let count = downloads.downloadedIDs.count
        let songs = count == 1 ? String(localized: "1 song") : String(localized: "\(count.formatted()) songs")
        return "\(songs), \(Formats.size(bytes: downloads.totalBytes))"
    }
}
#endif
