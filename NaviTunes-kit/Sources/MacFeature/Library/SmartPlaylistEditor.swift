#if os(macOS)
import LibraryStore
import NaviTunesCore
import SwiftUI
import Tokens

/// A smart playlist defined on this device, in the sidebar below the built-in smart lists.
struct SmartPlaylistSidebarRow: View {
    let playlist: SmartPlaylistDefinition
    let session: AppModel.Session

    private var model: SmartPlaylists { session.smartPlaylists }

    var body: some View {
        Label(playlist.name, systemImage: SmartPlaylists.systemImage)
            .lineLimit(1)
            .contextMenu { menu }
    }

    @ViewBuilder
    private var menu: some View {
        let ids = model.trackIDs[playlist.id] ?? []
        Button("Play") { session.playback.play(trackIDs: ids, startAt: 0) }
            .disabled(ids.isEmpty)
        Button("Play Next") { session.playback.playNext(ids) }
            .disabled(ids.isEmpty)
        Button("Add to Up Next") { session.playback.enqueue(ids) }
            .disabled(ids.isEmpty)
        Divider()
        Button("Edit Smart Playlist…") { model.edit(playlist.id) }
        Button("Duplicate") { _ = model.duplicate(playlist.id) }
        Button("Delete…", role: .destructive) { model.confirmingDeletion = playlist }
        Divider()
        Button("New Smart Playlist…") { model.createNew() }
    }
}

extension View {
    /// The editor sheet, the delete confirmation and the error of the smart playlists. Attached to the sidebar.
    func smartPlaylistEditing(session: AppModel.Session) -> some View {
        modifier(SmartPlaylistEditing(session: session))
    }
}

private struct SmartPlaylistEditing: ViewModifier {
    let session: AppModel.Session

    private var model: SmartPlaylists { session.smartPlaylists }

    func body(content: Content) -> some View {
        @Bindable var model = session.smartPlaylists

        content
            .sheet(item: $model.draft) { draft in
                SmartPlaylistEditor(draft: draft, save: save) { model.draft = nil }
            }
            .confirmationDialog(
                "Delete the smart playlist “\(model.confirmingDeletion?.name ?? "")”?",
                isPresented: Binding(
                    get: { model.confirmingDeletion != nil },
                    set: { if !$0 { model.confirmingDeletion = nil } }
                ),
                presenting: model.confirmingDeletion
            ) { playlist in
                Button("Delete", role: .destructive) { model.delete(playlist.id) }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("The songs stay in the library.")
            }
            .alert(
                "Smart Playlist Not Saved",
                isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })
            ) {
                Button("OK") { model.error = nil }
            } message: {
                Text(model.error ?? "")
            }
            .onChange(of: model.definitions.map { $0.id }, initial: true) { _, ids in
                // The selected list was deleted, or the remembered selection is gone.
                if case .smartPlaylist(let id) = session.playlists.selection, !ids.contains(id) {
                    session.playlists.selection = .music
                }
            }
    }

    private func save(_ definition: SmartPlaylistDefinition) {
        let isNew = model.definition(definition.id) == nil
        model.save(definition)
        model.draft = nil
        if isNew { session.playlists.selection = .smartPlaylist(definition.id) }
    }
}

/// The sheet for creating and editing a smart playlist: name, rules, limit and order.
struct SmartPlaylistEditor: View {
    let isNew: Bool
    let save: (SmartPlaylistDefinition) -> Void
    let cancel: () -> Void

    @State private var definition: SmartPlaylistDefinition

    init(
        draft: SmartPlaylists.Draft, save: @escaping (SmartPlaylistDefinition) -> Void,
        cancel: @escaping () -> Void
    ) {
        isNew = draft.isNew
        self.save = save
        self.cancel = cancel
        _definition = State(initialValue: draft.definition)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            title
                .font(.headline)
            TextField("Name", text: $definition.name)
            matchRow
            rules
            limitRow
            orderRow
            Divider()
            footer
        }
        .padding(Spacing.xl)
        .frame(minWidth: 640, idealWidth: 700)
    }

    @ViewBuilder
    private var title: some View {
        if isNew {
            Text("New Smart Playlist")
        } else {
            Text("Edit Smart Playlist")
        }
    }

    private var matchRow: some View {
        Picker("Match", selection: $definition.match) {
            ForEach(SmartPlaylistDefinition.Match.allCases, id: \.self) { match in
                Text(match.label).tag(match)
            }
        }
        .fixedSize()
    }

    @ViewBuilder
    private var rules: some View {
        if definition.rules.isEmpty {
            Button("Add Rule", systemImage: "plus") { add(after: nil) }
        } else {
            VStack(alignment: .leading, spacing: Spacing.s) {
                ForEach($definition.rules) { $rule in
                    SmartPlaylistRuleRow(
                        rule: $rule,
                        add: { add(after: rule.id) },
                        remove: { remove(rule.id) }
                    )
                }
            }
            .padding(Spacing.m)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: Radius.thumbnail))
        }
    }

    private var limitRow: some View {
        HStack(spacing: Spacing.s) {
            Toggle("Limit number of songs to", isOn: $definition.hasLimit)
            TextField("Limit", value: $definition.limitValue, format: .number)
                .labelsHidden()
                .multilineTextAlignment(.trailing)
                .frame(width: 70)
                .disabled(!definition.hasLimit)
        }
    }

    private var orderRow: some View {
        HStack(spacing: Spacing.s) {
            Picker("Sort By", selection: $definition.orderChoice) {
                ForEach(SmartPlaylistOrderChoice.all) { choice in
                    Text(choice.label).tag(choice)
                }
            }
            .fixedSize()
            if !definition.isRandomOrder {
                Picker("Order", selection: $definition.isDescending) {
                    Text("Ascending").tag(false)
                    Text("Descending").tag(true)
                }
                .labelsHidden()
                .fixedSize()
            }
        }
    }

    private var footer: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.l) {
            Text("Smart playlists are kept on this device only. The server and your other devices don’t see them.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button("Cancel", role: .cancel, action: cancel)
                .keyboardShortcut(.cancelAction)
            Button("OK") { save(definition) }
                .keyboardShortcut(.defaultAction)
        }
    }

    private func add(after id: UUID?) {
        let rule = SmartPlaylistRule(field: .genre)
        if let id, let index = definition.rules.firstIndex(where: { $0.id == id }) {
            definition.rules.insert(rule, at: index + 1)
        } else {
            definition.rules.append(rule)
        }
    }

    private func remove(_ id: UUID) {
        definition.rules.removeAll { $0.id == id }
    }
}

/// One rule: field, operator, a value control that fits the field, and buttons to add and remove rules.
private struct SmartPlaylistRuleRow: View {
    @Binding var rule: SmartPlaylistRule
    let add: () -> Void
    let remove: () -> Void

    var body: some View {
        HStack(spacing: Spacing.s) {
            Picker("Field", selection: $rule.field) {
                ForEach(SmartPlaylistRule.Field.allCases, id: \.self) { field in
                    Text(field.label).tag(field)
                }
            }
            .labelsHidden()
            .fixedSize()
            Picker("Operator", selection: $rule.comparison) {
                ForEach(rule.field.kind.operators, id: \.self) { comparison in
                    Text(comparison.label).tag(comparison)
                }
            }
            .labelsHidden()
            .fixedSize()
            SmartPlaylistValueField(rule: $rule)
            Spacer(minLength: 0)
            buttons
        }
    }

    private var buttons: some View {
        HStack(spacing: Spacing.xs) {
            Button(action: remove) {
                Image(systemName: "minus")
                    .frame(width: 14, height: 14)
            }
            .help("Remove Rule")
            .accessibilityLabel("Remove Rule")
            Button(action: add) {
                Image(systemName: "plus")
                    .frame(width: 14, height: 14)
            }
            .help("Add Rule")
            .accessibilityLabel("Add Rule")
        }
    }
}

/// The value of a rule: text, one or two numbers, a number of days, a date, or nothing for true/false.
private struct SmartPlaylistValueField: View {
    @Binding var rule: SmartPlaylistRule

    var body: some View {
        switch rule.field.kind {
        case .text:
            TextField("Value", text: $rule.value.text)
                .labelsHidden()
                .frame(minWidth: 160)
        case .number:
            numbers
        case .date:
            date
        case .boolean:
            EmptyView()
        }
    }

    @ViewBuilder
    private var numbers: some View {
        HStack(spacing: Spacing.xs) {
            number($rule.value.number)
            if rule.comparison == .inRange {
                Text("to")
                number($rule.value.upperBound)
            }
            if let unit = rule.field.unit(for: shownNumber) {
                Text(unit)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var date: some View {
        switch rule.comparison {
        case .inLast, .notInLast:
            HStack(spacing: Spacing.xs) {
                number($rule.value.number)
                Text(SmartPlaylistRule.Operator.dayUnit(for: rule.value.number))
                    .foregroundStyle(.secondary)
            }
        default:
            DatePicker("Date", selection: $rule.value.date, displayedComponents: .date)
                .labelsHidden()
                .fixedSize()
        }
    }

    /// The number the unit refers to: the upper bound of a range.
    private var shownNumber: Int {
        rule.comparison == .inRange ? rule.value.upperBound : rule.value.number
    }

    private func number(_ value: Binding<Int>) -> some View {
        TextField("Value", value: value, format: .number)
            .labelsHidden()
            .multilineTextAlignment(.trailing)
            .frame(width: 70)
    }
}
#endif
