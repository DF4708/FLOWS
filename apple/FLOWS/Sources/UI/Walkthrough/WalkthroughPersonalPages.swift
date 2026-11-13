// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import MapKit
import SwiftUI

/// The personal page's four questions: who to tell in a crash, text size,
/// favourite places, and keys for extra info.
struct WalkthroughPersonalPage: View {
    let step: PersonalStep
    @Binding var draft: WalkthroughDraft
    @Binding var textTouched: Bool
    @EnvironmentObject private var model: AppModel
    @Environment(\.dynamicTypeSize) private var systemTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch step {
            case .contact: contact
            case .textSize: textSize
            case .places: WalkthroughPlacesStep(draft: $draft)
            case .keys: keys
            }
        }
    }

    private func title(_ text: String, _ help: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(text).walkthroughTitleFont()
            Text(help).walkthroughBodyFont().foregroundStyle(Color.primary.opacity(0.8))
        }
    }

    private var contact: some View {
        VStack(alignment: .leading, spacing: 12) {
            title(
                "Who should we tell if there is a crash?",
                "A name from your contacts. You can skip this and add it later in Settings.")
            TextField("Name", text: $draft.emergencyContact)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
        }
    }

    private var textSize: some View {
        let top = max(model.textSizeMaxIndex, 1)
        let current = textTouched ? Int(draft.textScale) : TextScale.index(of: systemTypeSize)
        return VStack(alignment: .leading, spacing: 12) {
            title("How big should the words be?", "Slide until it is easy to read.")
                .dynamicTypeSize(TextScale.steps[max(0, min(current, TextScale.steps.count - 1))])
            HStack(spacing: 10) {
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
        VStack(alignment: .leading, spacing: 12) {
            title(
                "Keys for extra info",
                "These add photos, reviews and traffic. They are optional. Each one stays on this device.")
            ForEach(LinkSetup.otherServices, id: \.self) { service in
                LinkSetupView(service: service, title: Self.name(service), walkthroughLook: true)
                Divider()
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

/// Favourite places: Home, Office and a Secret hideout to start, a plus for
/// another and a minus for each. A place is saved once its address is found.
struct WalkthroughPlacesStep: View {
    @Binding var draft: WalkthroughDraft

    private struct Row: Identifiable, Equatable {
        let id = UUID()
        var name: String
        var symbolRaw: String
        var address = ""
        var found = false
        var failed = false
    }

    @State private var rows: [Row] = []
    @State private var searching: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Your favorite places").walkthroughTitleFont()
                Button {
                    if let last = rows.last { remove(last.id) }
                } label: {
                    Image(systemName: "minus.circle.fill").font(.title2)
                        .frame(minWidth: Theme.tapMinimum, minHeight: Theme.tapMinimum)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(rows.isEmpty)
                .accessibilityLabel("Remove the last place")
                Button {
                    addRow()
                } label: {
                    Image(systemName: "plus.circle.fill").font(.title2)
                        .frame(minWidth: Theme.tapMinimum, minHeight: Theme.tapMinimum)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add a place")
                Spacer(minLength: 0)
            }
            .foregroundStyle(Theme.cta)
            Text("Type an address and press Find. You can skip any of them.")
                .walkthroughBodyFont().foregroundStyle(Color.primary.opacity(0.8))
            ForEach($rows) { $row in
                rowView($row)
            }
        }
        .onAppear { if rows.isEmpty { rows = Self.start(from: draft.favourites) } }
    }

    /// The next suggestion (Home, Office, Secret hideout), then plain "Favorite".
    private func addRow() {
        let suggestions: [(String, FavoriteAddress.Symbol)] = [
            ("Home", .home), ("Office", .office), ("Secret hideout", .other),
        ]
        let next = suggestions.first { name, _ in !rows.contains { $0.name == name } }
        rows.append(
            Row(
                name: next?.0 ?? "Favorite",
                symbolRaw: (next?.1 ?? .other).rawValue))
    }

    private static func start(from saved: [WalkthroughPlace]) -> [Row] {
        var rows = saved.map { place -> Row in
            var row = Row(name: place.name, symbolRaw: place.symbolRaw)
            row.address = "Saved"
            row.found = true
            return row
        }
        let defaults: [(String, FavoriteAddress.Symbol)] = [
            ("Home", .home), ("Office", .office), ("Secret hideout", .other),
        ]
        for (name, symbol) in defaults where !rows.contains(where: { $0.name == name }) {
            rows.append(Row(name: name, symbolRaw: symbol.rawValue))
        }
        return rows
    }

    private func rowView(_ row: Binding<Row>) -> some View {
        let symbol = FavoriteAddress.Symbol(rawValue: row.wrappedValue.symbolRaw) ?? .other
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Image(systemName: symbol.systemImage).frame(width: 22)
                Text(row.wrappedValue.name).walkthroughOptionFont()
                Spacer()
                Button {
                    remove(row.wrappedValue.id)
                } label: {
                    CloseGlyph()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove \(row.wrappedValue.name)")
            }
            HStack {
                TextField("Address", text: row.address)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .onChange(of: row.wrappedValue.address) { _, _ in
                        row.wrappedValue.found = false
                        row.wrappedValue.failed = false
                    }
                Button {
                    find(row.wrappedValue.id)
                } label: {
                    WalkthroughOptionLabel(
                        title: row.wrappedValue.found ? "Saved" : "Find",
                        on: row.wrappedValue.found
                    )
                    .frame(width: 96)
                }
                .buttonStyle(.plain)
                .disabled(
                    searching != nil || row.wrappedValue.found
                        || row.wrappedValue.address.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if row.wrappedValue.failed {
                Text("That address was not found. Try the street, city and state.")
                    .walkthroughBodyFont().foregroundStyle(.red)
            }
        }
    }

    private func remove(_ id: UUID) {
        guard let index = rows.firstIndex(where: { $0.id == id }) else { return }
        let gone = rows.remove(at: index)
        draft.favourites.removeAll { $0.name == gone.name && $0.symbolRaw == gone.symbolRaw }
    }

    private func find(_ id: UUID) {
        guard let index = rows.firstIndex(where: { $0.id == id }) else { return }
        let row = rows[index]
        searching = id
        Task {
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = row.address
            let item = try? await MKLocalSearch(request: request).start().mapItems.first
            searching = nil
            guard let at = rows.firstIndex(where: { $0.id == id }) else { return }
            guard let item else {
                rows[at].failed = true
                return
            }
            let coordinate = item.placemark.coordinate
            draft.favourites.removeAll { $0.name == row.name && $0.symbolRaw == row.symbolRaw }
            draft.favourites.append(
                WalkthroughPlace(
                    name: row.name, symbolRaw: row.symbolRaw,
                    latitude: coordinate.latitude, longitude: coordinate.longitude))
            rows[at].found = true
        }
    }
}
