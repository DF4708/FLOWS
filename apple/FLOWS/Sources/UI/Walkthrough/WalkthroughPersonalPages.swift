// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import MapKit
import SwiftUI

/// The personal page's questions: who to tell in a crash, text size,
/// favourite places, keys for extra info, and "Take a tutorial?".
struct WalkthroughPersonalPage: View {
    let step: PersonalStep
    @Binding var draft: WalkthroughDraft
    @Binding var textTouched: Bool
    /// The keys still to ask for.
    let missingKeys: [LinkService]
    @EnvironmentObject private var model: AppModel
    @Environment(\.dynamicTypeSize) private var systemTypeSize
    #if os(iOS)
        @State private var showContacts = false
    #endif

    var body: some View {
        VStack(alignment: .leading, spacing: GoldenLive.gap(12)) {
            switch step {
            case .contact: contact
            case .textSize: textSize
            case .places: WalkthroughPlacesStep(draft: $draft)
            case .keys: keys
            case .tutorial: tutorial
            }
        }
    }

    private func title(_ text: String, _ help: String) -> some View {
        VStack(alignment: .leading, spacing: GoldenLive.gap(4)) {
            Text(text).walkthroughTitleFont()
            Text(help).walkthroughBodyFont().foregroundStyle(Color.primary.opacity(0.8))
        }
    }

    private var contact: some View {
        VStack(alignment: .leading, spacing: GoldenLive.gap(12)) {
            title(
                "Who should we tell if there is a crash?",
                "Their name, phone and address. You can skip this and add it later in Settings.")
            #if os(iOS)
                Button {
                    showContacts = true
                } label: {
                    WalkthroughOptionLabel(
                        title: "Pick from my contacts", systemImage: "person.crop.circle.badge.plus")
                }
                .buttonStyle(.plain)
                .sheet(isPresented: $showContacts) {
                    ContactPicker(onAddress: { draft.emergencyAddress = $0 }) { name, phone in
                        draft.emergencyContact = name
                        draft.emergencyPhone = phone
                    }
                }
            #endif
            contactField("person.fill", "Name", $draft.emergencyContact)
                #if os(iOS)
                    .textContentType(.name)
                    .textInputAutocapitalization(.words)
                #endif
            contactField("phone.fill", "Phone", $draft.emergencyPhone)
                #if os(iOS)
                    .textContentType(.telephoneNumber)
                    .keyboardType(.phonePad)
                #endif
            contactField("house.fill", "Address", $draft.emergencyAddress)
                #if os(iOS)
                    .textContentType(.fullStreetAddress)
                #endif
        }
    }

    private func contactField(_ symbol: String, _ label: String, _ text: Binding<String>) -> some View {
        HStack(spacing: GoldenLive.gap(8)) {
            Image(systemName: symbol).goldenFrame(width: 22).foregroundStyle(Theme.cta)
                .accessibilityHidden(true)
            TextField(label, text: text)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
        }
    }

    private var textSize: some View {
        let top = max(model.textSizeMaxIndex, 1)
        let current = textTouched ? Int(draft.textScale) : TextScale.index(of: systemTypeSize)
        return VStack(alignment: .leading, spacing: GoldenLive.gap(12)) {
            title("How big should the words be?", "Slide until it is easy to read.")
                .dynamicTypeSize(TextScale.steps[max(0, min(current, TextScale.steps.count - 1))])
            HStack(spacing: GoldenLive.gap(10)) {
                Text("A").scaledFont(size: 12, weight: .semibold)
                Slider(
                    value: Binding(
                        get: { Double(min(current, top)) },
                        set: {
                            draft.textScale = $0.rounded()
                            textTouched = true
                        }),
                    in: 0...Double(top), step: 1
                )
                .accessibilityLabel("Text size")
                Text("A").scaledFont(size: 22, weight: .semibold)
            }
            if textTouched {
                Button {
                    textTouched = false
                } label: {
                    WalkthroughOptionLabel(title: "Match the phone's text size")
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var keys: some View {
        VStack(alignment: .leading, spacing: GoldenLive.gap(12)) {
            title(
                "Keys for extra info",
                "These add photos, reviews and traffic. They are optional. Each one stays on this device.")
            ForEach(missingKeys, id: \.self) { service in
                LinkSetupView(service: service, title: Self.name(service), walkthroughLook: true)
                Divider()
            }
        }
    }

    private var tutorial: some View {
        VStack(alignment: .leading, spacing: GoldenLive.gap(12)) {
            title(
                "Take a tutorial?",
                "A short tour of each screen and what its buttons do. You can skip it and take it later from Settings.")
            if Tutorial.isHere {
                WalkthroughSwitch(
                    isOn: Binding(
                        get: { draft.takeTutorial },
                        set: { draft.takeTutorial = $0 ?? false }),
                    label: "Take a tutorial")
            } else {
                // H4: the tour's pictures are not on this device.
                Text(IntroContent.removedWords)
                    .scaledFont(.callout)
                    .foregroundStyle(.white.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private static func name(_ service: LinkService) -> String {
        guard case .other(let key) = service else { return "Key" }
        switch key {
        case "googlePlaces.key": return "Google Places key"
        case "yelp.key": return "Yelp key"
        case "tomtom.key": return "TomTom key"
        default: return "Key"
        }
    }
}

/// The top matching addresses for what is being typed (owner, 2026-11-14).
@MainActor
final class WalkthroughAddressSuggester: NSObject, ObservableObject {
    struct Match: Identifiable, Equatable, Sendable {
        let title: String
        let subtitle: String
        var id: String { title + "|" + subtitle }
        /// The whole address on one line.
        var line: String { subtitle.isEmpty ? title : title + ", " + subtitle }
    }

    @Published private(set) var matches: [Match] = []
    private let completer = MKLocalSearchCompleter()
    private var asked = ""

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = .address
    }

    /// Fewer than three letters is not enough to guess from.
    func update(_ text: String) {
        let fragment = text.trimmingCharacters(in: .whitespaces)
        asked = fragment
        guard fragment.count >= 3 else {
            clear()
            return
        }
        completer.queryFragment = fragment
    }

    func clear() {
        asked = ""
        completer.cancel()
        matches = []
    }
}

extension WalkthroughAddressSuggester: MKLocalSearchCompleterDelegate {
    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        // Value copies before the hop: a completion is not Sendable.
        let rows = completer.results.prefix(3).map { Match(title: $0.title, subtitle: $0.subtitle) }
        Task { @MainActor in
            guard !self.asked.isEmpty else { return }
            self.matches = Array(rows)
        }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        Task { @MainActor in self.matches = [] }
    }
}

/// Favourite places (owner, 2026-11-14): Home, Office and a Secret hideout
/// to start, a plus for another and a minus for the last. One place is open
/// at a time, so the window never scrolls: its name and its address can be
/// changed, the three best matches show while typing, and Save keeps it.
/// An address no lookup matches is still saved, as typed.
struct WalkthroughPlacesStep: View {
    @Binding var draft: WalkthroughDraft

    private struct Row: Identifiable, Equatable {
        let id = UUID()
        var name: String
        var symbolRaw: String
        var address = ""
        /// Saved with its words only: no lookup matched it.
        var unmatched = false
        /// The name and address it is saved under in the draft.
        var savedName: String?
        var savedAddress: String?
        /// Saved, and not changed since.
        var saved: Bool { savedName == name && savedAddress == address }
    }

    @State private var rows: [Row] = []
    @State private var open: UUID?
    @State private var saving: UUID?
    /// A match was just tapped: the fill itself asks for no new matches.
    @State private var filled = false
    @StateObject private var suggester = WalkthroughAddressSuggester()
    #if os(iOS)
        @State private var showCard = false
    #endif

    private static let defaults: [(String, FavoriteAddress.Symbol)] = [
        ("Home", .home), ("Office", .office), ("Secret hideout", .other),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: GoldenLive.gap(8)) {
            header
            #if os(iOS)
                Button {
                    showCard = true
                } label: {
                    WalkthroughOptionLabel(
                        title: "Use places saved on this phone",
                        systemImage: "person.crop.rectangle")
                }
                .buttonStyle(.plain)
                .sheet(isPresented: $showCard) {
                    WalkthroughCardPicker { found in take(found) }
                }
            #endif
            Text("Tap a place to change its name or address. You can skip any of them.")
                .walkthroughBodyFont().foregroundStyle(Color.primary.opacity(0.8))
            ForEach($rows) { $row in
                if row.id == open {
                    openRow($row)
                        .transition(.opacity)
                } else {
                    closedRow(row)
                }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: open)
        .onAppear {
            if rows.isEmpty {
                rows = Self.start(from: draft.favourites)
                open = rows.first { !$0.saved }?.id
            }
        }
    }

    private var header: some View {
        HStack(spacing: 2) {
            Text("Your favorite places").walkthroughTitleFont()
            Spacer(minLength: 6)
            Button {
                if let last = rows.last { remove(last.id) }
            } label: {
                Image(systemName: "minus.circle.fill").font(.title2)
                    .goldenFrame(minWidth: Theme.tapMinimum, minHeight: Theme.tapMinimum)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(rows.isEmpty)
            .accessibilityLabel("Remove the last place")
            Text("|")
                .walkthroughTitleFont()
                .foregroundStyle(Color.primary.opacity(0.45))
                .accessibilityHidden(true)
            Button {
                addRow()
            } label: {
                Image(systemName: "plus.circle.fill").font(.title2)
                    .goldenFrame(minWidth: Theme.tapMinimum, minHeight: Theme.tapMinimum)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add a place")
        }
        .foregroundStyle(Theme.cta)
    }

    /// The next suggestion (Home, Office, Secret hideout), then "Favorite".
    private func addRow() {
        let next = Self.defaults.first { name, _ in !rows.contains { $0.name == name } }
        let row = Row(name: next?.0 ?? "Favorite", symbolRaw: (next?.1 ?? .other).rawValue)
        rows.append(row)
        show(row.id)
    }

    private static func start(from saved: [WalkthroughPlace]) -> [Row] {
        var rows = saved.map { place -> Row in
            var row = Row(name: place.name, symbolRaw: place.symbolRaw)
            row.address = place.address ?? ""
            row.savedAddress = row.address
            row.unmatched = place.latitude == 0 && place.longitude == 0
            row.savedName = place.name
            return row
        }
        for (name, symbol) in defaults where !rows.contains(where: { $0.name == name }) {
            rows.append(Row(name: name, symbolRaw: symbol.rawValue))
        }
        return rows
    }

    private func show(_ id: UUID) {
        suggester.clear()
        open = id
    }

    private func symbol(_ row: Row) -> FavoriteAddress.Symbol {
        FavoriteAddress.Symbol(rawValue: row.symbolRaw) ?? .other
    }

    /// One line: the place, its address, and a check once it is saved.
    private func closedRow(_ row: Row) -> some View {
        Button {
            show(row.id)
        } label: {
            HStack(spacing: GoldenLive.gap(8)) {
                Image(systemName: symbol(row).systemImage).goldenFrame(width: 22)
                Text(row.name.isEmpty ? "Favorite" : row.name)
                    .walkthroughOptionFont().lineLimit(1)
                Spacer(minLength: 6)
                Text(row.address.isEmpty ? "Add an address" : row.address)
                    .walkthroughBodyFont()
                    .foregroundStyle(Color.primary.opacity(0.7))
                    .lineLimit(1).truncationMode(.tail)
                if row.saved {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.cta)
                        .accessibilityLabel("Saved")
                }
            }
            .goldenPadding(.horizontal, 10)
            .goldenFrame(maxWidth: .infinity, minHeight: Theme.tapMinimum, alignment: .leading)
            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: GoldenLive.gap(10)))
            .contentShape(RoundedRectangle(cornerRadius: GoldenLive.gap(10)))
        }
        .buttonStyle(.plain)
    }

    private func openRow(_ row: Binding<Row>) -> some View {
        let value = row.wrappedValue
        return VStack(alignment: .leading, spacing: GoldenLive.gap(6)) {
            HStack(spacing: GoldenLive.gap(8)) {
                Image(systemName: symbol(value).systemImage).goldenFrame(width: 22)
                TextField("Name", text: row.name)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                Button {
                    remove(value.id)
                } label: {
                    CloseGlyph()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove \(value.name)")
            }
            HStack(spacing: GoldenLive.gap(8)) {
                TextField("Address", text: row.address)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    #if os(iOS)
                        .textContentType(.fullStreetAddress)
                    #endif
                    .onChange(of: value.address) { _, text in
                        if text != value.savedAddress { row.wrappedValue.unmatched = false }
                        if filled {
                            filled = false
                        } else {
                            suggester.update(text)
                        }
                    }
                Button {
                    save(value.id)
                } label: {
                    WalkthroughOptionLabel(title: value.saved ? "Saved" : "Save", on: value.saved)
                        .goldenFrame(width: 96)
                }
                .buttonStyle(.plain)
                .disabled(
                    saving != nil || value.saved
                        || value.address.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            ForEach(suggester.matches) { match in
                Button {
                    filled = true
                    row.wrappedValue.address = match.line
                    suggester.clear()
                } label: {
                    HStack(spacing: GoldenLive.gap(6)) {
                        Image(systemName: "mappin.and.ellipse").goldenFrame(width: 22)
                        Text(match.line).walkthroughBodyFont().lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .goldenFrame(minHeight: 30)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if value.unmatched {
                Text("FLOWS did not find this on the map. It is saved the way you typed it.")
                    .walkthroughBodyFont().foregroundStyle(Color.primary.opacity(0.8))
            }
        }
        .goldenPadding(8)
        .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: GoldenLive.gap(10)))
    }

    private func remove(_ id: UUID) {
        guard let index = rows.firstIndex(where: { $0.id == id }) else { return }
        let gone = rows.remove(at: index)
        if let name = gone.savedName { draft.favourites.removeAll { $0.name == name } }
        if open == id { open = nil }
    }

    /// Look the address up and keep the place. With no match it is kept
    /// with its words only.
    private func save(_ id: UUID) {
        guard let index = rows.firstIndex(where: { $0.id == id }) else { return }
        let row = rows[index]
        let address = row.address.trimmingCharacters(in: .whitespaces)
        let name = row.name.trimmingCharacters(in: .whitespaces)
        guard !address.isEmpty else { return }
        saving = id
        suggester.clear()
        Task {
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = address
            let item = try? await MKLocalSearch(request: request).start().mapItems.first
            saving = nil
            guard let at = rows.firstIndex(where: { $0.id == id }) else { return }
            let coordinate = item?.placemark.coordinate
            let kept = name.isEmpty ? symbol(row).rawValue : name
            if let old = rows[at].savedName { draft.favourites.removeAll { $0.name == old } }
            draft.favourites.removeAll { $0.name == kept }
            draft.favourites.append(
                WalkthroughPlace(
                    name: kept, symbolRaw: row.symbolRaw,
                    latitude: coordinate?.latitude ?? 0, longitude: coordinate?.longitude ?? 0,
                    address: address))
            if rows[at].address != address {
                filled = true
                rows[at].address = address
            }
            rows[at].name = kept
            rows[at].savedName = kept
            rows[at].savedAddress = address
            rows[at].unmatched = coordinate == nil
        }
    }

    #if os(iOS)
        /// Addresses from a contact card: "home" fills Home, "work" fills
        /// Office, any other gets a row of its own. Each is saved at once.
        private func take(_ found: [(label: String, address: String)]) {
            for entry in found {
                let id: UUID
                if let at = rows.firstIndex(where: { $0.name == entry.label }) {
                    rows[at].address = entry.address
                    id = rows[at].id
                } else {
                    let symbol = Self.defaults.first { $0.0 == entry.label }?.1 ?? .other
                    var row = Row(name: entry.label, symbolRaw: symbol.rawValue)
                    row.address = entry.address
                    rows.append(row)
                    id = row.id
                }
                save(id)
            }
        }
    #endif
}

#if os(iOS)
    import ContactsUI

    /// One contact card, picked by the traveler: its postal addresses with
    /// plain labels. The picker needs no permission and hands over only the
    /// card that was picked.
    struct WalkthroughCardPicker: UIViewControllerRepresentable {
        var onPick: ([(label: String, address: String)]) -> Void

        func makeUIViewController(context: Context) -> CNContactPickerViewController {
            let picker = CNContactPickerViewController()
            picker.delegate = context.coordinator
            return picker
        }

        func updateUIViewController(_ controller: CNContactPickerViewController, context: Context) {}

        func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

        final class Coordinator: NSObject, CNContactPickerDelegate {
            let onPick: ([(label: String, address: String)]) -> Void
            init(onPick: @escaping ([(label: String, address: String)]) -> Void) {
                self.onPick = onPick
            }

            func contactPicker(_ picker: CNContactPickerViewController, didSelect contact: CNContact) {
                var seen = Set<String>()
                var found: [(label: String, address: String)] = []
                for entry in contact.postalAddresses {
                    let line = CNPostalAddressFormatter.string(from: entry.value, style: .mailingAddress)
                        .split(whereSeparator: \.isNewline).joined(separator: ", ")
                    guard !line.isEmpty else { continue }
                    var label: String
                    switch entry.label {
                    case CNLabelHome?: label = "Home"
                    case CNLabelWork?: label = "Office"
                    default: label = "Favorite"
                    }
                    // Two "home" addresses: the second gets a name of its own.
                    var count = 2
                    let base = label
                    while seen.contains(label) {
                        label = "\(base) \(count)"
                        count += 1
                    }
                    seen.insert(label)
                    found.append((label, line))
                }
                onPick(found)
            }
        }
    }
#endif
