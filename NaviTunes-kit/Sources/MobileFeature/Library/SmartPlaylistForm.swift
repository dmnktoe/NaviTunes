#if os(iOS)
import LibraryStore
import NaviTunesCore
import SwiftUI
import Tokens

/// A smart playlist defined on this device, on the library home screen below the built-in smart lists.
struct SmartPlaylistLink: View {
    let playlist: SmartPlaylistDefinition
    let session: AppModel.Session

    private var model: SmartPlaylists { session.smartPlaylists }

    var body: some View {
        NavigationLink(value: MobileRoute.smartPlaylist(playlist.id)) {
            Label(playlist.name, systemImage: SmartPlaylists.systemImage)
                .badge(model.count(playlist.id))
        }
        .contextMenu {
            Button("Edit", systemImage: "slider.horizontal.3") { model.edit(playlist.id) }
            Button("Duplicate", systemImage: "plus.square.on.square") { _ = model.duplicate(playlist.id) }
            Button("Delete", systemImage: "trash", role: .destructive) { model.confirmingDeletion = playlist }
        }
        .swipeActions {
            Button("Delete", systemImage: "trash", role: .destructive) { model.confirmingDeletion = playlist }
        }
    }
}

extension View {
    /// The editor sheet, the delete confirmation and the error of the smart playlists. Attached to the tab view.
    func smartPlaylistSheets(session: AppModel.Session) -> some View {
        modifier(SmartPlaylistSheets(session: session))
    }
}

private struct SmartPlaylistSheets: ViewModifier {
    let session: AppModel.Session

    func body(content: Content) -> some View {
        @Bindable var model = session.smartPlaylists

        content
            .sheet(item: $model.draft) { draft in
                SmartPlaylistForm(draft: draft) { definition in
                    model.save(definition)
                    model.draft = nil
                } cancel: {
                    model.draft = nil
                }
            }
            .confirmationDialog(
                "Delete the smart playlist “\(model.confirmingDeletion?.name ?? "")”?",
                isPresented: Binding(
                    get: { model.confirmingDeletion != nil },
                    set: { if !$0 { model.confirmingDeletion = nil } }
                ),
                titleVisibility: .visible,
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
    }
}

/// Creating and editing a smart playlist: name, rules, limit and order in a form.
struct SmartPlaylistForm: View {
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
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $definition.name)
                }
                rulesSection
                limitSection
                orderSection
            }
            .navigationTitle(isNew ? String(localized: "New Smart Playlist") : String(localized: "Edit Smart Playlist"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: cancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save(definition) }
                }
            }
        }
    }

    private var rulesSection: some View {
        Section("Rules") {
            Picker("Match", selection: $definition.match) {
                ForEach(SmartPlaylistDefinition.Match.allCases, id: \.self) { match in
                    Text(match.label).tag(match)
                }
            }
            ForEach($definition.rules) { $rule in
                SmartPlaylistRuleEditor(rule: $rule)
            }
            .onDelete { definition.rules.remove(atOffsets: $0) }
            Button("Add Rule", systemImage: "plus") {
                definition.rules.append(SmartPlaylistRule(field: .genre))
            }
        }
    }

    private var limitSection: some View {
        Section {
            Toggle("Limit Number of Songs", isOn: $definition.hasLimit)
            if definition.hasLimit {
                Stepper(value: $definition.limitValue, in: 1...10_000, step: 5) {
                    LabeledContent("Number of Songs") {
                        TextField("Number of Songs", value: $definition.limitValue, format: .number)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                    }
                }
            }
        }
    }

    private var orderSection: some View {
        Section {
            Picker("Sort By", selection: $definition.orderChoice) {
                ForEach(SmartPlaylistOrderChoice.all) { choice in
                    Text(choice.label).tag(choice)
                }
            }
            if !definition.isRandomOrder {
                Picker("Order", selection: $definition.isDescending) {
                    Text("Ascending").tag(false)
                    Text("Descending").tag(true)
                }
            }
        } footer: {
            Text("Smart playlists are kept on this device only. The server and your other devices don’t see them.")
        }
    }
}

/// One rule in the form: field and operator as menus, below them the value.
private struct SmartPlaylistRuleEditor: View {
    @Binding var rule: SmartPlaylistRule

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack(spacing: Spacing.s) {
                Picker("Field", selection: $rule.field) {
                    ForEach(SmartPlaylistRule.Field.allCases, id: \.self) { field in
                        Text(field.label).tag(field)
                    }
                }
                Picker("Operator", selection: $rule.comparison) {
                    ForEach(rule.field.kind.operators, id: \.self) { comparison in
                        Text(comparison.label).tag(comparison)
                    }
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            value
        }
        .padding(.vertical, Spacing.xs)
    }

    @ViewBuilder
    private var value: some View {
        switch rule.field.kind {
        case .text:
            TextField("Value", text: $rule.value.text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
        case .number:
            numbers
        case .date:
            date
        case .boolean:
            EmptyView()
        }
    }

    private var numbers: some View {
        HStack(spacing: Spacing.s) {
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
            HStack(spacing: Spacing.s) {
                number($rule.value.number)
                Text(SmartPlaylistRule.Operator.dayUnit(for: rule.value.number))
                    .foregroundStyle(.secondary)
            }
        default:
            DatePicker("Date", selection: $rule.value.date, displayedComponents: .date)
        }
    }

    /// The number the unit refers to: the upper bound of a range.
    private var shownNumber: Int {
        rule.comparison == .inRange ? rule.value.upperBound : rule.value.number
    }

    private func number(_ value: Binding<Int>) -> some View {
        TextField("Value", value: value, format: .number)
            .keyboardType(.numberPad)
            .textFieldStyle(.roundedBorder)
            .frame(maxWidth: 100)
    }
}
#endif
