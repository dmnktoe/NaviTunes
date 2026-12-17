#if os(iOS)
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftData
import SwiftUI
import Tokens

struct StorageScreen: View {
    let session: AppModel.Session

    @Environment(AppModel.self) private var app
    @Query private var states: [LibraryState]

    @AppStorage(SettingsKey.coverCacheLimit)
    private var coverCacheLimit = SettingsKey.defaultCoverCacheLimit

    @AppStorage(SettingsKey.prefetchCovers) private var prefetchCovers = true

    @State private var coverBytes: Int?
    @State private var databaseBytes: Int?
    @State private var freeBytes: Int?

    private var downloads: DownloadsModel { session.downloads }

    var body: some View {
        Form {
            deviceSection
            serverSection
            coverCacheSection
            coverPrefetchSection
        }
        .navigationTitle("Storage")
        .navigationBarTitleDisplayMode(.inline)
        .task { await measure() }
        .onChange(of: downloads.totalBytes) {
            Task { await measure() }
        }
        .onChange(of: prefetchCovers) { app.prefetchCovers() }
        .onChange(of: app.coverPrefetch == nil) {
            Task { await measure() }
        }
        .onChange(of: coverCacheLimit) {
            app.pruneCoverCache()
            Task {
                try? await Task.sleep(for: .milliseconds(300))
                await measure()
            }
        }
    }

    // MARK: - Device

    private var deviceSegments: [StorageSegment] {
        [
            StorageSegment(
                id: "downloads", name: String(localized: "Downloads"),
                trackCount: downloads.downloadedIDs.count, size: downloads.totalBytes, color: .accentColor
            ),
            StorageSegment(id: "covers", name: String(localized: "Covers"), size: coverBytes ?? 0, color: .orange),
            StorageSegment(id: "database", name: String(localized: "Library Database"), size: databaseBytes ?? 0, color: .blue),
        ]
    }

    private var deviceSection: some View {
        let segments = deviceSegments
        return Section {
            StorageSummary(
                title: String(localized: "On This Device"),
                total: segments.reduce(0) { $0 + $1.size },
                segments: segments,
                isMeasuring: coverBytes == nil
            )
            ForEach(segments) { segment in
                StorageRow(segment: segment)
            }
        } footer: {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                if let freeBytes {
                    Text("\(Formats.size(bytes: freeBytes)) still available on this device.")
                }
                Text("Covers and the library database are copies from the server and are downloaded again when needed.")
            }
        }
    }

    // MARK: - Server

    private var serverSection: some View {
        let formats = states.first?.formats ?? []
        let segments = StorageSegment.formats(formats)
        return Section {
            StorageSummary(
                title: String(localized: "On the Server"),
                total: formats.reduce(0) { $0 + $1.size },
                segments: segments,
                isMeasuring: false
            )
            if segments.isEmpty {
                Text("No songs loaded yet")
                    .foregroundStyle(.secondary)
            }
            ForEach(segments) { segment in
                StorageRow(segment: segment)
            }
        } footer: {
            Text("Your music on the server, by file format.")
        }
    }

    // MARK: - Covers

    private var coverCacheSection: some View {
        Section {
            Picker("Cover Cache Limit", selection: $coverCacheLimit) {
                Text("250 MB").tag(250)
                Text("500 MB").tag(500)
                Text("1 GB").tag(1000)
                Text("2 GB").tag(2000)
                Text("Unlimited").tag(0)
            }
            Button("Clear Cover Cache") {
                Task {
                    await session.covers.removeAll()
                    await measure()
                }
            }
            .disabled(coverBytes == 0)
        } header: {
            Text("Covers")
        }
    }

    private var coverPrefetchSection: some View {
        Section {
            Toggle("Preload Album Covers", isOn: $prefetchCovers)
            if let progress = app.coverPrefetch {
                ProgressView(value: Double(progress.done), total: Double(max(progress.total, 1))) {
                    Text("\(progress.done.formatted()) of \(progress.total.formatted()) album covers")
                }
            } else {
                Button("Load All Album Covers Now") { app.prefetchCovers(manual: true) }
            }
        } footer: {
            Text(app.coverPrefetchNote ?? String(localized: "After every sync, yl33ly Music downloads the covers of all albums instead of waiting until you scroll. Automatically only on Wi-Fi; the button also downloads over cellular."))
        }
    }

    private func measure() async {
        coverBytes = await session.covers.diskUsage()
        databaseBytes = session.library.databaseSize()
        freeBytes = Self.freeSpace()
    }

    private static func freeSpace() -> Int? {
        let values = try? URL.homeDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage.map(Int.init)
    }
}

private struct StorageSummary: View {
    let title: String
    let total: Int
    let segments: [StorageSegment]
    let isMeasuring: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: title)
                    .font(.headline)
                Spacer(minLength: Spacing.s)
                Text(verbatim: Formats.size(bytes: total))
                    .font(.headline)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
                    .redacted(reason: isMeasuring ? .placeholder : [])
            }
            StorageBar(segments: segments, height: Self.barHeight)
        }
        .padding(.vertical, Spacing.xs)
        .accessibilityElement(children: .combine)
    }

    private static let barHeight: CGFloat = 14
}

private struct StorageRow: View {
    let segment: StorageSegment

    var body: some View {
        HStack(spacing: Spacing.m) {
            Circle()
                .fill(segment.color.gradient)
                .frame(width: Self.dot, height: Self.dot)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(verbatim: segment.name)
                if let count = segment.trackCount {
                    Text(verbatim: Formats.songCount(count))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: Spacing.s)
            Text(verbatim: Formats.size(bytes: segment.size))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private static let dot: CGFloat = 10
}
#endif
