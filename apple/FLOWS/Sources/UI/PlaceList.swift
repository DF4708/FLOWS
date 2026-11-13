// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import MapKit
import SwiftUI

/// The places along the chosen road for one Trip Options button (P7, P12,
/// W12). It asks once for each (kind, road, refresh) and keeps the answer,
/// so moving the map never reloads it. Nothing here reads the camera.
/// The places a Food search found, kept for the map to draw as green stars
/// (D-Q). Cleared when the list goes away.
@MainActor
final class FoodSearchStars: ObservableObject {
    static let shared = FoodSearchStars()
    @Published var places: [AlongPlace] = []
}

struct PlaceListView: View {
    @EnvironmentObject private var model: AppModel
    let kind: PlaceKind
    let route: PlannedRoute
    /// Words that must be in a name (Food search); empty shows all.
    var filter = ""
    /// Food search (D-Q): words looked for along the whole road. Empty shows
    /// the kind's usual list.
    var search = ""

    private struct Key: Hashable {
        let kind: PlaceKind
        let routeID: UUID
        let refresh: Int
        let search: String
    }

    @State private var list: PlaceList?
    @State private var refresh = 0
    @State private var notice: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(Self.title(kind), systemImage: Self.headerSymbol(kind))
                .scaledFont(.caption, weight: .bold)
            content
            if let notice {
                Text(notice).scaledFont(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.fill(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .task(id: Key(kind: kind, routeID: route.id, refresh: refresh, search: search)) {
            list = nil
            if search.isEmpty {
                list = await PlacesAlongRoute.list(
                    kind, route: route, refresh: refresh > 0,
                    stillLooking: kind == .truckParking
                        ? { notice = PlacesAlongRoute.stillLookingText } : nil)
                if notice == PlacesAlongRoute.stillLookingText { notice = nil }
            } else {
                FoodSearchStars.shared.places = []
                let found = await PlacesAlongRoute.search(search, route: route)
                list = found
                if case .ready(let places) = found { FoodSearchStars.shared.places = places }
            }
        }
        .onDisappear { if !search.isEmpty { FoodSearchStars.shared.places = [] } }
    }

    @ViewBuilder private var content: some View {
        switch list {
        case nil:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Looking along the road...").scaledFont(.caption).foregroundStyle(.secondary)
            }
        case .ready(let places)?:
            LazyVStack(alignment: .leading, spacing: 6) {
                ForEach(shown(places)) { place in row(place) }
            }
        case .empty(let why)?:
            emptyState(search.isEmpty ? "\(why)." : "No \(search) on this road")
        case .failed(let why)?:
            emptyState(why)
        }
    }

    private func shown(_ places: [AlongPlace]) -> [AlongPlace] {
        let words = filter.trimmingCharacters(in: .whitespaces)
        guard !words.isEmpty else { return places }
        return places.filter { $0.name.localizedCaseInsensitiveContains(words) }
    }

    private func emptyState(_ text: String) -> some View {
        HStack {
            Text(text).scaledFont(.caption).foregroundStyle(.secondary)
            Spacer(minLength: 4)
            Button("Refresh") { refresh += 1 }
                .scaledFont(.caption, weight: .bold)
                .buttonStyle(.plain)
                .foregroundStyle(.blue)
        }
    }

    private func row(_ place: AlongPlace) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: place.isPublicToilet ? "toilet.fill" : Self.symbol(place.icon))
                .scaledFont(size: 14, weight: .bold)
                .foregroundStyle((place.icon == .restroom || place.isPublicToilet) ? Color.blue : Theme.cta)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(place.name).scaledFont(size: 13, weight: .semibold).lineLimit(1)
                Text(
                    "\(place.milesAlong.fixed(0)) mi along, \(place.milesFromRoute.fixed(1)) mi off the road"
                )
                .scaledFont(.caption2)
                .foregroundStyle(.secondary)
                if let detail = place.detail {
                    Text(detail).scaledFont(.caption2).foregroundStyle(.secondary)
                }
                if let warning = place.warning {
                    Text(warning)
                        .scaledFont(.caption2, weight: .semibold)
                        .foregroundStyle(Theme.riskYellow)
                }
            }
            Spacer(minLength: 4)
            Button("Add") { add(place) }
                .scaledFont(size: 12, weight: .heavy)
                .buttonStyle(.plain)
                .padding(.horizontal, 12)
                .frame(minHeight: 30)
                .background(Theme.cta)
                .foregroundStyle(Theme.onCTA)
                .clipShape(Capsule())
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if kind == .tourist { showDetail(place) }
        }
    }

    // MARK: - Actions

    private func add(_ place: AlongPlace) {
        let item = place.mapItem
        Task { notice = await model.addToTrip(item) }
    }

    private func showDetail(_ place: AlongPlace) {
        let ranked = POIService.RankedPOI(
            item: place.mapItem, aheadMeters: place.milesAlong * 1609.344,
            detourMeters: place.milesFromRoute * 1609.344, pricePerUnit: nil)
        model.poi.choose(ranked)
        model.poi.touristDetail = ranked
    }

    // MARK: - Words and pictures

    static func title(_ kind: PlaceKind) -> String {
        switch kind {
        case .tourist: "Tourist stops along this route"
        case .fuel: "Fuel stations along this route"
        case .food: "Food along this route"
        case .showers: "Showers along this route"
        case .weighStations: "Weigh stations along this route"
        case .hotels: "Hotels along this route"
        case .rest: "Rest stops along this route"
        case .truckParking: "Truck parking along this route"
        }
    }

    static func headerSymbol(_ kind: PlaceKind) -> String {
        switch kind {
        case .tourist: "star.fill"
        case .fuel: "fuelpump.fill"
        case .food: "fork.knife"
        case .showers: "shower.fill"
        case .weighStations: "scalemass.fill"
        case .hotels: "bed.double.fill"
        case .rest: "toilet.fill"
        case .truckParking: "parkingsign"
        }
    }

    private static func symbol(_ icon: PlaceIcon) -> String {
        switch icon {
        case .restroom: "toilet.fill"
        case .truck: "box.truck.fill"
        case .store: "cart.fill"
        case .fuel: "fuelpump.fill"
        case .food: "fork.knife"
        case .bed: "bed.double.fill"
        case .scale: "scalemass.fill"
        case .shower: "shower.fill"
        case .sight: "star.fill"
        }
    }
}
