#if os(iOS)
import SwiftUI
import Tokens
import UIKit
import WidgetKit

/// Small: cover and play state above the song. Medium: cover beside the song.
struct NowPlayingWidgetView: View {
    let entry: NowPlayingEntry

    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if family == .systemMedium {
                medium
            } else {
                small
            }
        }
        .containerBackground(.fill.tertiary, for: .widget)
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack(alignment: .top) {
                cover
                    .frame(width: CoverMetric.listItem, height: CoverMetric.listItem)
                Spacer(minLength: 0)
                stateIcon
            }
            Spacer(minLength: 0)
            titles
        }
    }

    private var medium: some View {
        HStack(spacing: Spacing.l) {
            cover
            VStack(alignment: .leading, spacing: Spacing.s) {
                stateIcon
                Spacer(minLength: 0)
                titles
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var cover: some View {
        ZStack {
            if let data = entry.cover, let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(1, contentMode: .fill)
            } else {
                Rectangle().fill(.quaternary)
                    .overlay {
                        Image(systemName: "music.note")
                            .foregroundStyle(.secondary)
                    }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(.rect(cornerRadius: Radius.thumbnail))
        .accessibilityHidden(true)
    }

    private var titles: some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            Text(entry.snapshot?.title ?? String(localized: "Not Playing", bundle: .module))
                .font(.headline)
                .lineLimit(2)
            if let artist = entry.snapshot?.artist, !artist.isEmpty {
                Text(artist)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    @ViewBuilder
    private var stateIcon: some View {
        if let snapshot = entry.snapshot {
            Image(systemName: snapshot.isPlaying ? "waveform" : "pause.fill")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityLabel(Text(stateLabel(isPlaying: snapshot.isPlaying)))
        }
    }

    private func stateLabel(isPlaying: Bool) -> String {
        isPlaying ? String(localized: "Playing", bundle: .module) : String(localized: "Paused", bundle: .module)
    }
}
#endif
