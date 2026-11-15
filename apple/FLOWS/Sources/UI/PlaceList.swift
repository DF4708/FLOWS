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
/// The places the open Trip Options list shows, kept for the map to draw as
/// marks (D-Q): green stars for Tourist stops and Food, the kind's own picture
/// for the rest. Cleared when the list goes away.
@MainActor
final class FoodSearchStars: ObservableObject {
    static let shared = FoodSearchStars()
    /// The most marks the map draws for one list.
    static let most = 80
    @Published var places: [AlongPlace] = []
    /// Which list the marks belong to.
    @Published var kind: PlaceKind = .food

    func show(_ found: [AlongPlace], kind: PlaceKind) {
        self.kind = kind
        places = Array(found.prefix(Self.most))
    }

    /// Clear the marks, but only the ones `kind`'s list put up.
    func clear(_ kind: PlaceKind) {
        if self.kind == kind, !places.isEmpty { places = [] }
    }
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
            // An answer for a button the driver has left must not land: it
            // would put that button's places under this one's heading.
            let found: PlaceList
            if search.isEmpty {
                found = await PlacesAlongRoute.list(
                    kind, route: route, refresh: refresh > 0,
                    stillLooking: kind == .truckParking
                        ? { if !Task.isCancelled { notice = PlacesAlongRoute.stillLookingText } }
                        : nil)
                if Task.isCancelled { return }
                if notice == PlacesAlongRoute.stillLookingText { notice = nil }
            } else {
                FoodSearchStars.shared.clear(kind)
                found = await PlacesAlongRoute.search(search, route: route)
                if Task.isCancelled { return }
            }
            list = found
            if case .ready(let places)? = list {
                if kind == .fuel, search.isEmpty {
                    model.fuelMilesPastEnd = (
                        route.id,
                        FuelPoints.milesPastEnd(
                            tripMiles: route.distanceMeters / 1609.344,
                            stations: places.map { ($0.milesAlong, $0.milesFromRoute) }))
                    model.recomputeFuelPlan()
                }
                FoodSearchStars.shared.show(shown(places), kind: kind)
            } else {
                FoodSearchStars.shared.clear(kind)
            }
        }
        .onDisappear { FoodSearchStars.shared.clear(kind) }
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
        Task { notice = await model.addToTrip(item, fuel: kind == .fuel) }
    }

    private func showDetail(_ place: AlongPlace) {
        let ranked = place.ranked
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

    static func symbol(_ icon: PlaceIcon) -> String {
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

extension AlongPlace {
    /// The place as a ranked stop, the form the tourist card reads.
    var ranked: POIService.RankedPOI {
        POIService.RankedPOI(
            item: mapItem, aheadMeters: milesAlong * 1609.344,
            detourMeters: milesFromRoute * 1609.344, pricePerUnit: nil)
    }
}

extension PlaceListView {
    /// The word a map mark is read out with ("Fuel: Kwik Trip").
    static func markWord(_ kind: PlaceKind) -> String {
        switch kind {
        case .tourist: "Tourist stop"
        case .fuel: "Fuel"
        case .food: "Food"
        case .showers: "Showers"
        case .weighStations: "Weigh station"
        case .hotels: "Hotel"
        case .rest: "Rest stop"
        case .truckParking: "Truck parking"
        }
    }
}
