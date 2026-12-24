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
    /// The place the driver is pointing at, in the list or on the map: its
    /// row and its map mark both light up.
    @Published var focusID: String?
    /// The row the pointer rests on (Mac and iPad pointer); lit the same way.
    @Published var hoverID: String?

    func lit(_ id: String) -> Bool { focusID == id || hoverID == id }
    /// Counts up when a map mark is pressed, so the list brings that row
    /// into view.
    @Published var bringIntoView = 0

    /// A map mark was pressed: light it and ask the list to show its row.
    func pressedOnMap(_ id: String) {
        focusID = id
        bringIntoView += 1
    }

    /// Which list put the marks up: the meal lists and the plain list swap
    /// places, and the one leaving must not wipe the marks of the one that
    /// came (the food marks were missing with Meal timing off).
    private var owner = "list"

    func show(_ found: [AlongPlace], kind: PlaceKind, by owner: String = "list") {
        self.kind = kind
        self.owner = owner
        places = Array(found.prefix(Self.most))
    }

    /// Clear the marks a different plain list left behind.
    func clearOthers(than kind: PlaceKind) {
        if self.kind != kind, owner == "list" { clear(self.kind) }
    }

    /// Clear the marks, but only the ones `kind`'s list put up.
    func clear(_ kind: PlaceKind, by owner: String = "list") {
        if self.kind == kind, self.owner == owner, !places.isEmpty {
            places = []
            focusID = nil
            hoverID = nil
        }
    }
}

/// A list being rolled keeps its rows where they are (owner, 2026-11-17: the
/// food list jumped and lost its place while more rows and their hours came
/// in). The order held when the roll began stays; places found after that
/// go under it, and the list sorts again once it is back at its top.
enum HeldRows {
    static func apply<Row>(_ rows: [Row], held: [String]?, id: (Row) -> String) -> [Row] {
        guard let held else { return rows }
        var byID: [String: Row] = [:]
        for row in rows { byID[id(row)] = row }
        let kept = held.compactMap { byID[$0] }
        let known = Set(held)
        return kept + rows.filter { !known.contains(id($0)) }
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
    /// More rows are still coming in under the ones shown.
    @State private var loading = false
    /// The button and words the rows on screen belong to.
    @State private var shownFor: String?
    @ObservedObject private var stars = FoodSearchStars.shared
    @ObservedObject private var habits = StopHabits.shared
    @Environment(\.golden) private var golden
    /// The fuel plan and chosen fuel stops the Fuel list is cut by (owner,
    /// 2026-11-16): stations are offered from the last fuel stop to the
    /// next red line only.
    @State private var fuel: FuelCut?
    /// Stars, review counts and cost for the places at the top, asked after
    /// the first rows are up; the list is put in order once more with them.
    @State private var facts: [String: StopRanking.Facts] = [:]
    /// The first rows are asked about while the rest of the list still loads.
    @State private var earlyFacts: Task<Void, Never>?
    /// The row order held while the list is rolled off its top.
    @State private var heldOrder: [String]?

    /// Stars, reviews, hours and cost for the top rows, then one more sort;
    /// not under a row the driver has already pressed. A closed place drops
    /// down the list and others take its row: the new top rows are asked
    /// about too, three rounds at most.
    private func learnFacts(_ places: [AlongPlace], for key: String) async {
        guard search.isEmpty || kind == .food, StopRanking.ranks(kind) else { return }
        var asked: Set<String> = []
        for _ in 0..<3 {
            let top = ordered(places).map(\.place).prefix(StopRanking.askedAbout)
                .filter { facts[$0.id] == nil && !asked.contains($0.id) }
            if top.isEmpty { break }
            asked.formUnion(top.map(\.id))
            let known = await StopRanking.facts(for: Array(top))
            if Task.isCancelled || stars.focusID != nil || shownFor != key { return }
            if known.isEmpty { break }
            facts.merge(known) { _, new in new }
            if case .ready(let now)? = list {
                FoodSearchStars.shared.show(ordered(now).map(\.place), kind: kind)
            }
        }
    }

    /// What was learned about these places a short while ago goes back in
    /// before they show, so a list opened again has the order it had.
    private func recall(_ places: [AlongPlace]) {
        guard StopRanking.ranks(kind) else { return }
        let known = StopRanking.remembered(for: places)
        if !known.isEmpty { facts.merge(known) { mine, _ in mine } }
    }

    /// A row found out by itself whether its place is open (the list's own
    /// question about it can fail once and is not asked again). What the
    /// row shows and where it sits must agree: a closed place goes under
    /// the open ones, not under a row the driver has already pressed.
    private func rowLearned(open: Bool, id: String) {
        guard search.isEmpty || kind == .food, StopRanking.ranks(kind), stars.focusID == nil,
            facts[id]?.isOpen != open
        else { return }
        var known = facts[id] ?? StopRanking.Facts()
        known.isOpen = open
        facts[id] = known
        StopRanking.remember([id: known])
        if case .ready(let now)? = list {
            FoodSearchStars.shared.show(ordered(now).map(\.place), kind: kind)
        }
    }

    private struct FuelCut: Equatable {
        var plan: FuelPlan
        var stops: [Double]
        var window: StopPicks.FuelWindow
    }

    /// One row of the list and, on the Fuel list, where it sits in the stretch.
    private struct Shown: Identifiable {
        let place: AlongPlace
        let band: StopPicks.Band?
        var id: String { place.id }
    }

    private var tripMiles: Double { route.distanceMeters / 1609.344 }

    /// The stretch the Fuel list looks at on this road, from this vehicle's
    /// tank and the fuel stops already added.
    private func fuelCut() -> FuelCut? {
        guard kind == .fuel, search.isEmpty else { return nil }
        let stops = model.plannedStops.filter(\.isFuel).compactMap { stop -> FuelStop? in
            let at = stop.item.placemark.coordinate
            guard let mile = PlacesAlongRoute.milesAlong(of: at, route: route) else { return nil }
            return FuelStop(mile: mile, coordinate: at)
        }
        let plan = FuelPoints.compute(route: route, vehicle: model.vehicle, stops: stops)
        let miles = stops.map(\.mile)
        return FuelCut(
            plan: plan, stops: miles,
            window: StopPicks.fuelWindow(hereMile: 0, endMile: tripMiles, stops: miles, plan: plan))
    }

    /// The rows in the order to show them: fuel by its stretch and bands,
    /// food and hotels best first, the rest in road order.
    private func ordered(_ places: [AlongPlace]) -> [Shown] {
        HeldRows.apply(ranked(places), held: heldOrder) { $0.id }
    }

    private func ranked(_ places: [AlongPlace]) -> [Shown] {
        let base = shown(places)
        // A typed search keeps the order the search gave; a food search (a
        // cuisine press) is still put best first.
        guard search.isEmpty || kind == .food else { return base.map { Shown(place: $0, band: nil) } }
        if kind == .fuel, let fuel {
            let rows = base.map { StopRanking.row($0, kind: .fuel, facts: facts[$0.id]) }
            let (_, order) = StopPicks.fuelOrder(
                hereMile: 0, endMile: tripMiles, budget: habits.usualCost(kind: .fuel),
                stops: fuel.stops, plan: fuel.plan, rows: rows)
            return order.map { Shown(place: base[$0.index], band: $0.band) }
        }
        return StopRanking.ranked(base, kind: kind, facts: facts).map { Shown(place: $0, band: nil) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: GoldenLive.gap(6)) {
            Label(Self.title(kind), systemImage: Self.headerSymbol(kind))
                .scaledFont(.caption, weight: .bold)
            // A line parts the heading from the rows under it (owner).
            Divider()
            content
            if let notice {
                Text(notice).scaledFont(.caption2).foregroundStyle(.secondary)
            }
        }
        .goldenPadding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.fill(0.05))
        .clipShape(RoundedRectangle(cornerRadius: GoldenLive.gap(10), style: .continuous))
        .task(id: Key(kind: kind, routeID: route.id, refresh: refresh, search: search)) {
            // The same list on a road that changed (a stop was added or
            // taken off) keeps its rows until the new ones come.
            let asked = "\(kind)/\(search)"
            if shownFor != asked {
                list = nil
                heldOrder = nil
            }
            // The marks of the list shown before (hotels under Showers) go
            // at once; this list puts its own up when its rows come.
            FoodSearchStars.shared.clearOthers(than: kind)
            // Rows kept from the road before stay whole until the new list
            // is whole: the first few new rows must not take their place.
            let keptRows = list != nil
            earlyFacts?.cancel()
            earlyFacts = nil
            loading = true
            PlacesAlongRoute.dropPreload(except: search.isEmpty ? kind : nil, route: route)
            // An answer for a button the driver has left must not land: it
            // would put that button's places under this one's heading.
            let found: PlaceList
            // The Fuel list asks the map only about the stretch the tank
            // covers, so its first rows come sooner; a tank that covers the
            // whole road asks about all of it, as before.
            let cut = fuelCut()
            if cut != fuel { fuel = cut }
            var stretch: ClosedRange<Double>?
            if let window = cut?.window, window.from > 0.5 || window.red != nil {
                stretch = window.from...max(window.from, window.red ?? tripMiles)
            }
            if search.isEmpty {
                found = await PlacesAlongRoute.list(
                    kind, route: route, refresh: refresh > 0, spread: stretch == nil, miles: stretch,
                    early: { partial in
                        guard !keptRows, !Task.isCancelled, case .ready(let places) = partial
                        else { return }
                        recall(places)
                        list = partial
                        shownFor = asked
                        FoodSearchStars.shared.show(ordered(places).map(\.place), kind: kind)
                        if earlyFacts == nil {
                            earlyFacts = Task { await learnFacts(places, for: asked) }
                        }
                    },
                    stillLooking: kind == .truckParking
                        ? { if !Task.isCancelled { notice = PlacesAlongRoute.stillLookingText } }
                        : nil)
                if Task.isCancelled { return }
                if notice == PlacesAlongRoute.stillLookingText { notice = nil }
            } else {
                FoodSearchStars.shared.clear(kind)
                // The first rows show while the far end of the road is
                // still being asked about (the plain food list waited about
                // 20 seconds for the whole road, 2026-11-17).
                found = await PlacesAlongRoute.search(
                    search, route: route,
                    early: { places in
                        guard !keptRows, !Task.isCancelled, !places.isEmpty else { return }
                        recall(places)
                        list = .ready(places)
                        shownFor = asked
                        FoodSearchStars.shared.show(ordered(places).map(\.place), kind: kind)
                        if earlyFacts == nil {
                            earlyFacts = Task { await learnFacts(places, for: asked) }
                        }
                    })
                if Task.isCancelled { return }
            }
            if case .ready(let places) = found { recall(places) }
            list = found
            shownFor = asked
            loading = false
            if case .ready(let places)? = list {
                // Stations past the end are looked for only when the list
                // reaches the end of the road.
                if kind == .fuel, search.isEmpty, cut?.window.red == nil {
                    model.fuelMilesPastEnd = (
                        route.id,
                        FuelPoints.milesPastEnd(
                            tripMiles: route.distanceMeters / 1609.344,
                            stations: places.map { ($0.milesAlong, $0.milesFromRoute) })
                    )
                    model.recomputeFuelPlan()
                }
                FoodSearchStars.shared.show(ordered(places).map(\.place), kind: kind)
                earlyFacts?.cancel()
                await learnFacts(places, for: asked)
            } else {
                FoodSearchStars.shared.clear(kind)
            }
        }
        .onDisappear {
            earlyFacts?.cancel()
            FoodSearchStars.shared.clear(kind)
        }
    }

    @ViewBuilder private var content: some View {
        switch list {
        case nil:
            HStack(spacing: GoldenLive.gap(6)) {
                ProgressView().controlSize(.small)
                Text("Looking along the road...").scaledFont(.caption).foregroundStyle(.secondary)
            }
        case .ready(let places)?:
            // A pressed map mark brings its row into view (owner 2026-11-15).
            // The top rows show; the rest are a scroll away, so the road
            // stays in view on a small screen (owner 2026-11-16).
            let rows = ordered(places)
            ScrollViewReader { scroller in
                ScrollWhenTight(
                    topRows: StopPicks.rowsInView(screen: golden.size),
                    scrolled: { away in heldOrder = away ? rows.map(\.id) : nil }
                ) {
                    LazyVStack(alignment: .leading, spacing: GoldenLive.gap(6)) {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { index, shown in
                            row(shown.place, band: shown.band).id(shown.id).topRow(index)
                        }
                        if loading {
                            HStack(spacing: GoldenLive.gap(6)) {
                                ProgressView().controlSize(.small)
                                Text("Looking farther along the road...")
                                    .scaledFont(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .onChange(of: stars.bringIntoView) { _, _ in
                    guard let id = stars.focusID else { return }
                    withAnimation(.easeInOut(duration: 0.25)) {
                        scroller.scrollTo(id, anchor: .center)
                    }
                }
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

    private func row(_ place: AlongPlace, band: StopPicks.Band? = nil) -> some View {
        // The picture sits level with the middle of its card.
        HStack(alignment: .center, spacing: GoldenLive.gap(8)) {
            Image(systemName: place.isPublicToilet ? "toilet.fill" : Self.symbol(place.icon))
                .scaledFont(size: 14, weight: .bold)
                .foregroundStyle(Self.tint(place))
                .goldenFrame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: GoldenLive.gap(4)) {
                    if let band {
                        Circle().fill(Self.bandColor(band))
                            .goldenFrame(width: 9, height: 9)
                            .accessibilityLabel(Self.bandWords(band))
                    }
                    Text(BrandMark.displayName(place.name)).scaledFont(size: 13, weight: .semibold).lineLimit(1)
                }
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
                PlaceFactsLookup(
                    name: place.name, coordinate: place.coordinate, knownPhone: place.phone,
                    secondsFromGMT: place.mapItem.timeZone?.secondsFromGMT(),
                    // Food rows keep room for the open line, so a row does
                    // not grow under the finger when its hours come.
                    holdsLine: kind == .food,
                    learned: { open in rowLearned(open: open, id: place.id) }
                )
                .scaledFont(.caption2)
            }
            Spacer(minLength: 4)
            AddOrRemoveButton(name: place.mapItem.name ?? place.name, coordinate: place.coordinate) {
                add(place)
            } said: {
                notice = $0
            }
        }
        .goldenPadding(4)
        .background(
            RoundedRectangle(cornerRadius: GoldenLive.gap(8), style: .continuous)
                .fill(stars.lit(place.id) ? Theme.cta.opacity(0.22) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: GoldenLive.gap(8), style: .continuous)
                .stroke(stars.lit(place.id) ? Theme.cta : Color.clear, lineWidth: 1.5)
        )
        .contentShape(Rectangle())
        .onHover { inside in
            if inside {
                stars.hoverID = place.id
            } else if stars.hoverID == place.id {
                stars.hoverID = nil
            }
        }
        .onTapGesture {
            stars.focusID = place.id
            if kind == .tourist { showDetail(place) }
        }
    }

    // MARK: - Actions

    private func add(_ place: AlongPlace) {
        let item = place.mapItem
        let symbol = place.isPublicToilet ? "toilet.fill" : Self.symbol(place.icon)
        if search.isEmpty || kind == .food {
            habits.picked(
                kind: kind, name: place.name,
                costTier: facts[place.id]?.costTier ?? BrandKnowledge.costTier(name: place.name))
        }
        Task { notice = await model.addToTrip(item, fuel: kind == .fuel, symbol: symbol) }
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
        case .visitorCenters: "Visitor centers along this route"
        case .campgrounds: "Campgrounds along this route"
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
        case .visitorCenters: "info.circle.fill"
        case .campgrounds: "tent.fill"
        }
    }

    /// The dot beside a fuel station's name: where it sits against the
    /// yellow and red lines on the road.
    static func bandColor(_ band: StopPicks.Band) -> Color {
        switch band {
        case .green: Theme.riskGreen
        case .yellow: Theme.riskYellow
        case .red: Theme.riskRed
        }
    }

    static func bandWords(_ band: StopPicks.Band) -> String {
        switch band {
        case .green: "Near the start of this tank"
        case .yellow: "Near the yellow line"
        case .red: "Near the red line"
        }
    }

    /// Blue for a restroom, pink for a members-only gym, the app colour for the rest.
    static func tint(_ place: AlongPlace) -> Color {
        if place.icon == .restroom || place.isPublicToilet { return .blue }
        return place.icon == .gym ? .pink : Theme.cta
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
        case .gym: "dumbbell.fill"
        case .visitor: "info.circle.fill"
        case .camp: "tent.fill"
        }
    }
}

extension AlongPlace {
    /// The place as a ranked stop, the form the tourist card reads.
    var ranked: POIService.RankedPOI {
        var r = POIService.RankedPOI(
            item: mapItem, aheadMeters: milesAlong * 1609.344,
            detourMeters: milesFromRoute * 1609.344, pricePerUnit: nil)
        r.phone = phone
        return r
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
        case .visitorCenters: "Visitor center"
        case .campgrounds: "Campground"
        }
    }
}

/// The button at the end of a Trip Options row. "Add" puts the place on the
/// trip; once it is on, the same button reads "Remove" and takes it off
/// again (owner 2026-11-15).
struct AddOrRemoveButton: View {
    @EnvironmentObject private var model: AppModel
    let name: String
    let coordinate: CLLocationCoordinate2D
    let add: () -> Void
    /// What happened, in plain words, for the list's note line.
    let said: (String) -> Void

    var body: some View {
        let added = model.plannedStopIndex(name: name, coordinate: coordinate) != nil
        Button(added ? "Remove" : "Add") {
            if added {
                Task { said(await model.removeFromTrip(name: name, coordinate: coordinate)) }
            } else {
                add()
            }
        }
        // One size with the drive lists' "Add stop".
        .scaledFont(size: 13, weight: .heavy)
        .buttonStyle(.plain)
        .goldenPadding(.horizontal, 12)
        .goldenFrame(minHeight: 32)
        .background(added ? AddedStopMark.color : Theme.cta)
        .foregroundStyle(added ? Color.white : Theme.onCTA)
        .clipShape(Capsule())
        .disabled(model.stopsPlanning)
        .accessibilityLabel(
            added
                ? "Remove \(BrandMark.displayName(name)) from the trip"
                : "Add \(BrandMark.displayName(name)) to the trip")
    }
}

/// How a place added to the trip looks on the map: its own picture on a
/// blue-violet disc, so it stands apart from the green marks of the open list.
enum AddedStopMark {
    static let color = Color(red: 0.36, green: 0.30, blue: 0.86)
}
