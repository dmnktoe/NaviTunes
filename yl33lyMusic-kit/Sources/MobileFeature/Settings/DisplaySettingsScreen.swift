#if os(iOS)
import DesignSystem
import LibraryStore
import SwiftUI
import Tokens
import UIKit
import yl33lyMusicCore

struct DisplaySettingsScreen: View {
    let session: AppModel.Session

    @Environment(\.horizontalSizeClass) private var sizeClass
    @AppStorage(SettingsKey.mobileAppearance) private var appearance = Appearance.system
    @AppStorage(SettingsKey.mobileStillArtwork) private var holdsArtworkStill = false
    @AppStorage(SettingsKey.mobileRowDensity) private var density = TrackLabelStyle.Density.regular
    @AppStorage(SettingsKey.mobileRowSubtitle) private var subtitle = TrackLabelStyle.Subtitle.artistAndAlbum
    @AppStorage(SettingsKey.mobileRowArtwork) private var showsArtwork = true
    @AppStorage(SettingsKey.mobileRowDuration) private var showsDuration = true
    @AppStorage(SettingsKey.mobileRowFavorite) private var showsFavorite = true
    @AppStorage(SettingsKey.mobileRowSeparators) private var showsSeparators = true
    @AppStorage(SettingsKey.mobileAlbumColumns) private var compactColumns = GridColumns.automatic
    @AppStorage(SettingsKey.mobileAlbumColumnsRegular) private var regularColumns = GridColumns.automatic
    @AppStorage(SettingsKey.mobileTileTitles) private var showsTileTitles = true
    @AppStorage(SettingsKey.mobileAlbumLayout) private var albumLayout = CollectionLayout.grid
    @AppStorage(SettingsKey.mobilePlaylistLayout) private var playlistLayout = CollectionLayout.grid
    @AppStorage(SettingsKey.showFeaturedOnlyArtists, store: AppProfile.defaults) private var showFeaturedOnlyArtists = true
    @AppStorage(SettingsKey.mobileArtistLayout) private var artistLayout = CollectionLayout.list
    @AppStorage(SettingsKey.mobileHomeSections) private var homeLayout = HomeLayout.standard
    @AppStorage(SettingsKey.mobileTabs) private var tabChoice = TabChoice.standard
    @State private var showsTabEditor = false
    @State private var editedTabs: TabChoice?
    @AppStorage(SettingsKey.mobilePlayerBackground, store: AppProfile.defaults) private var background = PlayerBackground.colors
    @AppStorage(SettingsKey.mobilePlayerProgress) private var showsBarProgress = false
    @AppStorage(SettingsKey.mobileShowsRemaining, store: AppProfile.defaults) private var showsRemaining = true

    var body: some View {
        Form {
            appearanceSection
            songSection
            gridSection
            navigationSection
            playerSection
        }
        .navigationTitle("Display")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showsTabEditor, onDismiss: applyTabEdits) {
            NavigationStack {
                TabsScreen(choice: tabChoice, limit: tabLimit) { editedTabs = $0 }
            }
        }
    }

    // MARK: - Appearance

    private var appearanceSection: some View {
        Section {
            AppearancePicker(selection: $appearance)
                .listRowInsets(EdgeInsets(top: Spacing.l, leading: Spacing.l, bottom: Spacing.l, trailing: Spacing.l))
            Toggle("Hold Cover Animations Still", isOn: $holdsArtworkStill)
        } header: {
            Text("Appearance")
        } footer: {
            Text("Stops the moving covers behind Favorites and the drifting colours behind Now Playing.")
        }
    }

    // MARK: - Songs

    private var songSection: some View {
        Section {
            if let sample {
                TrackLabel(track: sample, covers: session.covers)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .animation(Motion.standard, value: rowStyleSignature)
            }
            Picker("Row Height", selection: $density) {
                Text("Compact").tag(TrackLabelStyle.Density.compact)
                Text("Standard").tag(TrackLabelStyle.Density.regular)
                Text("Spacious").tag(TrackLabelStyle.Density.spacious)
            }
            Picker("Second Line", selection: $subtitle) {
                Text("Artist").tag(TrackLabelStyle.Subtitle.artist)
                Text("Artist and Album").tag(TrackLabelStyle.Subtitle.artistAndAlbum)
                Text("None").tag(TrackLabelStyle.Subtitle.none)
            }
            Toggle("Covers", isOn: $showsArtwork)
            Toggle("Duration", isOn: $showsDuration)
            Toggle("Favorite Heart", isOn: $showsFavorite)
            Toggle("Separators", isOn: $showsSeparators)
        } header: {
            Text("Song Lists")
        } footer: {
            Text("Albums always number their songs.")
        }
    }

    private var sample: TrackRow? {
        let tracks = session.content.tracks
        return tracks.first { $0.coverArt != nil && $0.isStarred } ?? tracks.first { $0.coverArt != nil } ?? tracks.first
    }

    private var rowStyleSignature: [String] {
        [density.rawValue, subtitle.rawValue, "\(showsArtwork)", "\(showsDuration)", "\(showsFavorite)"]
    }

    // MARK: - Grids

    private var gridSection: some View {
        Section {
            Picker("Columns", selection: sizeClass == .regular ? $regularColumns : $compactColumns) {
                Text("Automatic").tag(GridColumns.automatic)
                ForEach(sizeClass == .regular ? GridColumns.regularChoices : GridColumns.compactChoices, id: \.self) { count in
                    Text(count, format: .number).tag(count)
                }
            }
            Toggle("Titles Below Tiles", isOn: $showsTileTitles)
            layoutPicker("Albums", selection: $albumLayout)
            layoutPicker("Playlists", selection: $playlistLayout)
            layoutPicker("Artists", selection: $artistLayout)
            Toggle("Show artists with only guest appearances", isOn: $showFeaturedOnlyArtists)
        } header: {
            Text("Grids")
        } footer: {
            Text("Albums, playlists and artists open in the chosen view. The button on each page still switches it.")
        }
    }

    private func layoutPicker(_ title: LocalizedStringKey, selection: Binding<CollectionLayout>) -> some View {
        Picker(title, selection: selection) {
            ForEach(CollectionLayout.allCases) { layout in
                Label(layout.title, systemImage: layout.systemImage).tag(layout)
            }
        }
    }

    // MARK: - Navigation

    private var tabLimit: Int {
        UIDevice.current.userInterfaceIdiom == .pad && sizeClass == .regular ? TabChoice.limit : TabChoice.compactLimit
    }

    private func applyTabEdits() {
        guard let editedTabs else { return }
        self.editedTabs = nil
        tabChoice = editedTabs
    }

    private var navigationSection: some View {
        Section {
            NavigationLink {
                HomeSectionsScreen()
            } label: {
                LabeledContent("Edit Sections") {
                    Text("\(homeLayout.shown.count) of \(HomeSection.allCases.count)")
                }
            }
            Button {
                showsTabEditor = true
            } label: {
                LabeledContent("Tabs") {
                    let pages = tabChoice.pages.prefix(tabLimit)
                    Text(verbatim: pages.isEmpty ? "–" : pages.map(\.title).formatted(.list(type: .and)))
                        .lineLimit(1)
                }
                .foregroundStyle(.primary)
            }
        } header: {
            Text("Navigation")
        }
    }

    // MARK: - Player

    private var playerSection: some View {
        Section {
            Picker("Background", selection: $background) {
                Text("Cover Colours").tag(PlayerBackground.colors)
                Text("Blurred Cover").tag(PlayerBackground.artwork)
                Text("Black").tag(PlayerBackground.black)
            }
            Toggle("Progress in Player Bar", isOn: $showsBarProgress)
            Toggle("Show Remaining Time", isOn: $showsRemaining)
        } header: {
            Text("Now Playing")
        } footer: {
            Text("A tap on the time in Now Playing also switches between remaining time and duration.")
        }
    }
}

private struct AppearancePicker: View {
    @Binding var selection: Appearance

    var body: some View {
        HStack(spacing: Spacing.l) {
            ForEach(Appearance.allCases) { appearance in
                Button {
                    selection = appearance
                } label: {
                    VStack(spacing: Spacing.s) {
                        AppearanceThumbnail(appearance: appearance)
                        Text(title(of: appearance))
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                        Image(systemName: selection == appearance ? "checkmark.circle.fill" : "circle")
                            .font(.title3)
                            .foregroundStyle(selection == appearance ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(title(of: appearance)))
                .accessibilityAddTraits(selection == appearance ? .isSelected : [])
            }
        }
        .animation(Motion.quick, value: selection)
        .sensoryFeedback(.selection, trigger: selection)
    }

    private func title(of appearance: Appearance) -> LocalizedStringKey {
        switch appearance {
        case .system: "Automatic"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
}

private struct AppearanceThumbnail: View {
    let appearance: Appearance

    var body: some View {
        RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
            .fill(fill)
            .overlay(alignment: .top) {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    ForEach(0..<Self.lines, id: \.self) { index in
                        Capsule()
                            .fill(lineColor(at: index))
                            .frame(width: index == 0 ? Self.width * 0.45 : Self.width * 0.62, height: Self.lineHeight)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Spacing.s)
                .padding(.top, Spacing.s)
            }
            .overlay {
                RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
                    .strokeBorder(.separator, lineWidth: Stroke.hairline)
            }
            .frame(width: Self.width, height: Self.height)
            .accessibilityHidden(true)
    }

    private var fill: AnyShapeStyle {
        switch appearance {
        case .light: AnyShapeStyle(Color.white)
        case .dark: AnyShapeStyle(Color.black)
        case .system:
            AnyShapeStyle(LinearGradient(stops: [.init(color: .white, location: 0.5), .init(color: .black, location: 0.5)], startPoint: .leading, endPoint: .trailing))
        }
    }

    private func lineColor(at index: Int) -> Color {
        if index == 0 { return Palette.accent }
        switch appearance {
        case .light: return .black.opacity(0.18)
        case .dark: return .white.opacity(0.3)
        case .system: return .gray.opacity(0.45)
        }
    }

    private static let width: CGFloat = 64
    private static let height: CGFloat = 110
    private static let radius: CGFloat = 12
    private static let lines = 4
    private static let lineHeight: CGFloat = 5
}

struct HomeSectionsScreen: View {
    @AppStorage(SettingsKey.mobileHomeSections) private var layout = HomeLayout.standard

    var body: some View {
        List {
            Section {
                ForEach($layout.entries) { $entry in
                    Toggle(isOn: $entry.isShown) {
                        Label(entry.section.title, systemImage: entry.section.systemImage)
                    }
                }
                .onMove { source, destination in
                    layout.entries.move(fromOffsets: source, toOffset: destination)
                }
            } footer: {
                Text("Drag the handles to change the order. Hidden sections stay off Home.")
            }
            Section {
                Button("Reset to Default") { layout = .standard }
                    .disabled(layout == .standard)
            }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle("Edit Sections")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct TabsScreen: View {
    let choice: TabChoice
    let limit: Int
    let save: (TabChoice) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var draft: TabChoice
    @State private var editMode: EditMode = .active

    init(choice: TabChoice, limit: Int, save: @escaping (TabChoice) -> Void) {
        self.choice = choice
        self.limit = limit
        self.save = save
        _draft = State(initialValue: choice)
    }

    var body: some View {
        List {
            Section {
                fixedTab("Home", systemImage: "music.note.house.fill")
                fixedTab("Library", systemImage: "square.stack.fill")

                ForEach(Array(draft.pages.enumerated()), id: \.element) { index, page in
                    HStack {
                        Label(page.title, systemImage: page.systemImage)
                        if index >= limit {
                            Spacer()
                            Text("Wide Layout")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .onMove { source, destination in
                    draft.pages.move(fromOffsets: source, toOffset: destination)
                }
                .onDelete { offsets in
                    draft.pages.remove(atOffsets: offsets)
                }
                fixedTab("Search", systemImage: "magnifyingglass")
            } header: {
                Text("In the Tab Bar")
            } footer: {
                Text("Home, Library and Search always stay. Up to \(limit) more tabs fit in between.")
            }
            let others = LibraryPage.allCases.filter { !draft.pages.contains($0) }
            if !others.isEmpty {
                Section("More Tabs") {
                    ForEach(others) { page in
                        Button {
                            draft.pages.append(page)
                        } label: {
                            HStack {
                                Label(page.title, systemImage: page.systemImage)
                                    .foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: "plus.circle.fill")
                                    .foregroundStyle(.green)
                                    .font(.title3)
                            }
                        }
                        .disabled(draft.pages.count >= limit)
                    }
                }
            }
            Section {
                Button("Reset to Default") { draft = .standard }
                    .disabled(draft == .standard)
            }
        }
        .environment(\.editMode, $editMode)
        .navigationTitle("Tabs")
        .navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled(draft != choice)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") {
                    save(draft)
                    dismiss()
                }
            }
        }
    }

    private func fixedTab(_ title: LocalizedStringKey, systemImage: String) -> some View {
        Label(title, systemImage: systemImage)
            .foregroundStyle(.secondary)
            .disabled(true)
            .moveDisabled(true)
            .deleteDisabled(true)
    }
}
#endif
