import LibraryStore
import NaviTunesUI
import SwiftData
import SwiftUI

/// Alle Alben als Raster mit Covern.
struct AlbumGridView: View {
    let content: LibraryContent
    let covers: CoverArtCache
    let playback: Playback
    let filter: TrackFilter
    /// Doppelklick oder „Titel anzeigen“: das Album in der Titelliste öffnen.
    let onReveal: (BrowserSelection) -> Void

    /// Kantenlänge der Cover; der Regler in der Statusleiste stellt sie ein.
    @AppStorage(SettingsKey.albumGridCoverSize, store: AppProfile.defaults) private var coverSize = CoverSizes.gridStandard

    /// Breite des Rasters; daraus ergibt sich die Zahl der Spalten.
    @State private var width: CGFloat = 0

    private static let spacing: CGFloat = 20
    private static let margin: CGFloat = 24

    /// So viele Cover der gewünschten Größe passen nebeneinander. Die Spalten füllen die Breite immer ganz;
    /// der Regler wählt damit Stufen, und zwischen zwei Stufen gleiten die Cover an ihren neuen Platz.
    private var columnCount: Int {
        max(1, Int((width - Self.margin * 2 + Self.spacing) / (coverSize + Self.spacing)))
    }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(minimum: 40), spacing: Self.spacing, alignment: .top), count: columnCount)
    }

    var body: some View {
        let albums = filter.apply(to: content.albums)
        Group {
            if albums.isEmpty {
                LibraryEmptyState(search: filter.search, isFiltered: !filter.isEmpty)
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: Self.spacing + 2) {
                        ForEach(albums) { album in
                            let isCurrent = playback.track?.albumID == album.id
                            AlbumCell(album: album, covers: covers, isCurrent: isCurrent, isPlaying: isCurrent && playback.isPlaying) {
                                // Beim laufenden Album hält der Knopf an und spielt weiter, wie in der Steuerung.
                                if isCurrent {
                                    playback.togglePlayPause()
                                } else {
                                    playback.play(trackIDs: playback.albumTrackIDs(album.id), startAt: 0)
                                }
                            }
                                .onTapGesture(count: 2) { onReveal(album.selection) }
                                .contextMenu {
                                    Button("Wiedergeben") {
                                        playback.play(trackIDs: playback.albumTrackIDs(album.id), startAt: 0)
                                    }
                                    Button("Als Nächstes spielen") { playback.playNext(playback.albumTrackIDs(album.id)) }
                                    Button("Zur Warteschlange hinzufügen") { playback.enqueue(playback.albumTrackIDs(album.id)) }
                                    Divider()
                                    Button("Titel anzeigen") { onReveal(album.selection) }
                                    Button("Interpret anzeigen") { onReveal(BrowserSelection(artistKey: album.artistKey)) }
                                }
                        }
                    }
                    .padding(Self.margin)
                    // Nur der Regler bewegt die Cover weich; beim ersten Aufbau und beim Ziehen am Fenster
                    // stehen sie sofort richtig.
                    .animation(.snappy(duration: 0.34), value: coverSize)
                    .opacity(width > 0 ? 1 : 0)
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            StatusBar(text: status(albums.count), tools: .albumGrid)
        }
    }

    private func status(_ shown: Int) -> String {
        guard content.isLoaded else { return "" }
        let albums = Formats.count(shown, one: "Album", many: "Alben")
        guard filter.isEmpty else { return albums }
        return albums + ", " + Formats.summary(tracks: content.tracks.count, seconds: content.totalDuration, bytes: content.totalSize)
    }
}

extension AlbumRow {
    fileprivate var selection: BrowserSelection {
        BrowserSelection(artistKey: artistKey, albumID: id)
    }
}

private struct AlbumCell: View {
    let album: AlbumRow
    let covers: CoverArtCache
    /// Der laufende Titel stammt aus diesem Album.
    let isCurrent: Bool
    let isPlaying: Bool
    let onPlay: () -> Void

    @State private var isHovered = false

    /// Dunkel getöntes Glas: Das weiße Symbol bleibt auch auf hellen Covern lesbar.
    private static let coverGlass = Glass.clear.tint(.black.opacity(0.55))

    private var buttonTitle: String {
        isCurrent && isPlaying ? "Pause" : "\(album.name) wiedergeben"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            CoverView(id: album.coverArt, size: .grid, covers: covers)
                .clipShape(.rect(cornerRadius: 6, style: .continuous))
                .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
                // Läuft das Album, trägt es unten links ein kleines Glasschild mit Lautsprecher.
                .overlay(alignment: .bottomLeading) {
                    if isCurrent {
                        Image(systemName: "speaker.wave.2.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .symbolEffect(.variableColor.iterative, isActive: isPlaying)
                            .foregroundStyle(.white)
                            .frame(width: 30, height: 24)
                            .glassEffect(Self.coverGlass, in: .capsule)
                            .padding(8)
                            .transition(.scale(scale: 0.6).combined(with: .opacity))
                            .accessibilityLabel(isPlaying ? "Läuft gerade" : "Angehalten")
                    }
                }
                // Unter der Maus erscheint ein Glasknopf, der das Album abspielt.
                .overlay(alignment: .bottomTrailing) {
                    if isHovered {
                        Button(action: onPlay) {
                            Label(buttonTitle, systemImage: isCurrent && isPlaying ? "pause.fill" : "play.fill")
                                .labelStyle(.iconOnly)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 36, height: 36)
                                .contentShape(.circle)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(Self.coverGlass.interactive(), in: .circle)
                        .allowsWindowActivationEvents(true)
                        .shadow(color: .black.opacity(0.3), radius: 6, y: 2)
                        .padding(8)
                        .transition(.scale(scale: 0.7).combined(with: .opacity))
                        .help(isCurrent && isPlaying ? "Pause" : "Album wiedergeben")
                    }
                }
                .animation(.spring(duration: 0.25), value: isHovered)
                .animation(.spring(duration: 0.3), value: isCurrent)
                .onHover { isHovered = $0 }

            VStack(alignment: .leading, spacing: 1) {
                Text(album.name.isEmpty ? "Unbekanntes Album" : album.name)
                    .font(.callout.weight(.semibold))
                    .lineLimit(1)
                Text(album.artist.isEmpty ? "Unbekannter Interpret" : album.artist)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .contentShape(.rect)
        .help("\(album.name) – \(album.artist)")
        .accessibilityElement(children: .combine)
    }
}

/// Was „Musik“ zeigt, wenn es nichts zu zeigen gibt: Suche ohne Treffer, Server weg, noch am Laden oder wirklich leer.
struct LibraryEmptyState: View {
    let search: String
    /// Suche oder Auswahl im Spaltenbrowser schränken die Ansicht ein.
    let isFiltered: Bool

    @Environment(AppModel.self) private var app
    @Query private var states: [LibraryState]

    var body: some View {
        if !search.trimmingCharacters(in: .whitespaces).isEmpty {
            ContentUnavailableView.search(text: search)
        } else if isFiltered {
            ContentUnavailableView("Keine Titel", systemImage: "music.note", description: Text("Zu dieser Auswahl gibt es keine Titel."))
        } else if app.session?.content.isLoaded == false, let error = app.session?.content.loadError {
            ContentUnavailableView("Mediathek nicht lesbar", systemImage: "externaldrive.badge.exclamationmark", description: Text(error))
        } else if app.session?.content.isLoaded == false {
            ProgressView("Mediathek wird geladen …")
        } else if case .offline(let reason) = app.connection {
            ContentUnavailableView("Server nicht erreichbar", systemImage: "wifi.slash", description: Text(reason))
        } else if app.connection == .unauthorized {
            ContentUnavailableView(
                "Anmeldung fehlgeschlagen", systemImage: "lock",
                description: Text("Gib dein Passwort unter „Server“ in der Seitenleiste erneut ein.")
            )
        } else if let error = app.syncError {
            ContentUnavailableView("Abgleich fehlgeschlagen", systemImage: "exclamationmark.triangle", description: Text(error))
        } else if app.isSynchronizing || (states.first?.lastFullSync == nil && AppProfile.demoTrackCount == nil) {
            ProgressView("Mediathek wird geladen …")
        } else {
            ContentUnavailableView(
                "Keine Musik", systemImage: "music.note",
                description: Text("Auf dem Server wurden keine Alben gefunden.")
            )
        }
    }
}
