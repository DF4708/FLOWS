// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import MapKit
import SwiftUI

/// Food on the road (P10): three centred, underlined headings. With Meal
/// timing on, each food stop sits under the meal whose stretch of road it is
/// on. With it off, one list of all the food shows under the headings.
struct MealListsView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var stage: PlannerStageModel
    let route: PlannedRoute
    /// The cuisine or name asked for; the meal lists hold only those places.
    var search = ""

    @State private var list: PlaceList?
    @ObservedObject private var stars = FoodSearchStars.shared
    @State private var refresh = 0
    @ObservedObject private var habits = StopHabits.shared
    @Environment(\.golden) private var golden
    /// Stars, review counts and cost for the top rows of each meal.
    @State private var facts: [String: StopRanking.Facts] = [:]
    /// The words the rows on screen were found for.
    @State private var shownSearch: String?
    /// Each meal's row order, held while that meal's list is rolled.
    @State private var held: [Meal: [String]] = [:]

    /// The food stop already on the trip inside this meal's stretch of road
    /// (owner, 2026-11-16): a meal that is picked shows no more choices.
    private func picked(_ meal: Meal) -> AppModel.PlannedStop? {
        let stretches = stage.ovals.filter { $0.meal == meal }
        return model.plannedStops.first { stop in
            guard stop.symbol == "fork.knife" else { return false }
            let mile =
                PlacesAlongRoute.milesAlong(of: stop.item.placemark.coordinate, route: route)
                ?? stop.milesAlong
            return stretches.contains { mile >= $0.fromMile && mile <= $0.toMile }
        }
    }

    /// The stretches of road still to look along: the meals not yet picked.
    private var openStretches: [ClosedRange<Double>] {
        Self.meals.filter { picked($0.meal) == nil }.flatMap { entry in
            stage.ovals.filter { $0.meal == entry.meal }.map {
                min($0.fromMile, $0.toMile)...max($0.fromMile, $0.toMile)
            }
        }
    }

    /// Rows a meal shows before it scrolls: three on a phone, a few more
    /// where there is room.
    private var rowsPerMeal: Int { min(5, StopPicks.rowsInView(screen: golden.size)) }

    private static let meals: [(meal: Meal, title: String)] = [
        (.breakfast, "Breakfast"), (.lunch, "Lunch"), (.dinner, "Dinner"),
    ]

    var body: some View {
        ScrollViewReader { scroller in
            lists
                .onChange(of: stars.bringIntoView) { _, _ in
                    guard let id = stars.focusID else { return }
                    withAnimation(.easeInOut(duration: 0.25)) { scroller.scrollTo(id, anchor: .center) }
                }
        }
    }

    private var lists: some View {
        VStack(alignment: .leading, spacing: GoldenLive.gap(8)) {
            if stage.ovals.contains(where: \.usesDeviceClock) {
                Text("Times use this phone's clock.")
                    .scaledFont(.caption2).foregroundStyle(.secondary)
            }
            ForEach(Self.meals, id: \.meal) { entry in
                VStack(alignment: .leading, spacing: GoldenLive.gap(4)) {
                    Text(entry.title)
                        .scaledFont(.caption, weight: .bold)
                        .underline()
                        .frame(maxWidth: .infinity, alignment: .center)
                    // "11:30 to 1:30, miles 51 to 230", one line per stretch
                    // (a long trip can pass a meal time on two days).
                    ForEach(stage.ovals.filter { $0.meal == entry.meal }, id: \.fromMile) { oval in
                        Text(oval.stretchText)
                            .scaledFont(.caption2).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                    section(entry.meal)
                }
            }
        }
        .goldenPadding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.fill(0.05))
        .clipShape(RoundedRectangle(cornerRadius: GoldenLive.gap(10), style: .continuous))
        .task(id: "\(route.id)|\(refresh)|\(search)|\(stretchKey)") {
            // The same search on a road whose meal stretches moved a little
            // keeps its rows until the new ones are whole: blanking them put
            // the list back at its top under the finger.
            if shownSearch != search {
                list = nil
                held = [:]
            }
            let kept = list != nil
            if search.isEmpty {
                list = await PlacesAlongRoute.list(
                    .food, route: route, refresh: refresh > 0, spread: false)
            } else {
                FoodSearchStars.shared.clear(.food, by: "meals")
                // Only the open meals' stretches are asked about, the first
                // meal first, and its rows show while the next is looked for.
                let found = await PlacesAlongRoute.search(
                    search, route: route, stretches: openStretches,
                    early: { rows in
                        guard !kept, !Task.isCancelled else { return }
                        shownSearch = search
                        list = .ready(rows)
                        updateStars()
                    })
                if Task.isCancelled { return }
                list = found
                updateStars()
            }
            shownSearch = search
            // Stars, reviews and cost for each meal's top rows, then one more sort.
            guard case .ready(let places)? = list else { return }
            // What was learned a short while ago goes in first, so the same
            // search comes up in the order it had.
            let before = StopRanking.remembered(for: places)
            if !before.isEmpty { facts.merge(before) { mine, _ in mine } }
            // The facts move rows, and the new top rows are asked about too,
            // three rounds at most: the order settles on the first look and
            // the next look has nothing new to ask.
            var asked: Set<String> = []
            for _ in 0..<3 {
                let top = Self.meals.flatMap {
                    ordered(places, meal: $0.meal).prefix(StopRanking.askedAbout)
                        .filter { facts[$0.id] == nil && !asked.contains($0.id) }
                }
                if top.isEmpty { break }
                asked.formUnion(top.map(\.id))
                for start in stride(from: 0, to: top.count, by: StopRanking.askedAbout) {
                    let batch = Array(top[start..<min(top.count, start + StopRanking.askedAbout)])
                    let known = await StopRanking.facts(for: batch)
                    if Task.isCancelled { return }
                    if !known.isEmpty, stars.focusID == nil { facts.merge(known) { _, new in new } }
                }
            }
        }
        .onChange(of: stage.ovals) { _, _ in updateStars() }
        .onDisappear { FoodSearchStars.shared.clear(.food, by: "meals") }
    }

    /// The map's green stars: only the places inside a meal oval, the same
    /// ones the three lists show.
    private func updateStars() {
        guard !search.isEmpty, case .ready(let places)? = list else { return }
        let inside = Self.meals.flatMap { ordered(places, meal: $0.meal) }
        FoodSearchStars.shared.show(
            places.filter { p in inside.contains { $0.id == p.id } }, kind: .food, by: "meals")
    }

    /// The open meals' stretches as words, so a picked meal starts a new look.
    private var stretchKey: String {
        openStretches.map { "\(Int($0.lowerBound))-\(Int($0.upperBound))" }.joined(separator: ",")
    }

    /// A meal's rows, best first; none for a meal already picked.
    private func ordered(_ places: [AlongPlace], meal: Meal) -> [AlongPlace] {
        guard picked(meal) == nil else { return [] }
        // A meal is hours ahead: a place closed right now (a breakfast
        // place at midnight) may be open then, so "closed now" is left out.
        // A place known to stay closed through every stretch of this meal
        // (it opens after the meal time) sinks.
        let times = stage.ovals.filter { $0.meal == meal }.compactMap { oval in
            oval.fromTime.flatMap { from in oval.toTime.map { (from, $0) } }
        }
        let later = facts.mapValues { known in
            var known = known
            let shut =
                !times.isEmpty
                && times.allSatisfy {
                    OpenHours.closedThrough(weekly: known.weekly, status: known.status, from: $0.0, to: $0.1)
                }
            known.isOpen = shut ? false : nil
            return known
        }
        return StopRanking.ranked(
            Self.rows(places, meal: meal, ovals: stage.ovals), kind: .food, facts: later)
    }

    @ViewBuilder
    private func section(_ meal: Meal) -> some View {
        if let stop = picked(meal) {
            // The meal is chosen: one line, and the later meals keep their lists.
            HStack(spacing: GoldenLive.gap(6)) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(AddedStopMark.color)
                Text(BrandMark.displayName(stop.name)).scaledFont(size: 13, weight: .semibold).lineLimit(1)
                Spacer(minLength: 4)
                AddOrRemoveButton(name: stop.name, coordinate: stop.item.placemark.coordinate) {
                } said: {
                    stage.stopNotice = $0
                }
            }
        } else {
            openSection(meal)
        }
    }

    @ViewBuilder
    private func openSection(_ meal: Meal) -> some View {
        switch list {
        case nil:
            ProgressView().controlSize(.small).frame(maxWidth: .infinity)
        case .ready(let places)?:
            let rows = HeldRows.apply(ordered(places, meal: meal), held: held[meal]) { $0.id }
            if rows.isEmpty {
                Text("Nothing on the road at that time.")
                    .scaledFont(.caption2).foregroundStyle(.secondary)
            } else {
                // The top rows show; the rest are a scroll away.
                ScrollWhenTight(
                    topRows: rowsPerMeal,
                    scrolled: { away in held[meal] = away ? rows.map(\.id) : nil }
                ) {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { index, place in
                            row(place).topRow(index)
                        }
                    }
                }
            }
        case .empty(let why)?:
            Text("\(why).").scaledFont(.caption2).foregroundStyle(.secondary)
        case .failed(let why)?:
            HStack {
                Text(why).scaledFont(.caption2).foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Button("Refresh") { refresh += 1 }
                    .scaledFont(.caption, weight: .bold)
                    .buttonStyle(.plain)
                    .foregroundStyle(.blue)
            }
        }
    }

    /// Which stops belong under a meal: those inside any of its stretches of
    /// road (a two-day trip has a dinner on each day).
    static func rows(_ places: [AlongPlace], meal: Meal, ovals: [MealOval]) -> [AlongPlace] {
        let stretches = ovals.filter { $0.meal == meal }
        return places.filter { place in
            stretches.contains { place.milesAlong >= $0.fromMile && place.milesAlong <= $0.toMile }
        }
    }

    private func row(_ place: AlongPlace) -> some View {
        HStack(spacing: GoldenLive.gap(8)) {
            VStack(alignment: .leading, spacing: 1) {
                Text(BrandMark.displayName(place.name)).scaledFont(size: 13, weight: .semibold).lineLimit(1)
                Text(
                    "\(place.milesAlong.fixed(0)) mi along, \(place.milesFromRoute.fixed(1)) mi off the road"
                )
                .scaledFont(.caption2).foregroundStyle(.secondary)
                // Open or closed and the phone, as on every other list
                // (the meal rows had been left without them).
                PlaceFactsLookup(
                    name: place.name, coordinate: place.coordinate, knownPhone: place.phone,
                    secondsFromGMT: place.mapItem.timeZone?.secondsFromGMT(),
                    holdsLine: true
                )
                .scaledFont(.caption2)
            }
            Spacer(minLength: 4)
            AddOrRemoveButton(name: place.name, coordinate: place.coordinate) {
                let item = MKMapItem(placemark: MKPlacemark(coordinate: place.coordinate))
                item.name = place.name
                habits.picked(
                    kind: .food, name: place.name,
                    costTier: facts[place.id]?.costTier ?? BrandKnowledge.costTier(name: place.name))
                Task { stage.stopNotice = await model.addToTrip(item, symbol: "fork.knife") }
            } said: {
                stage.stopNotice = $0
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
        .onTapGesture { stars.focusID = place.id }
        .id(place.id)
    }
}

/// The black ovals on the road where each meal falls (P10).
struct MealOvalsLayer: MapContent {
    let ovals: [MealOval]
    /// The road's west and east ends (longitude), when known.
    var westEast: ClosedRange<Double>?

    var body: some MapContent {
        ForEach(Array(ovals.enumerated()), id: \.offset) { _, oval in
            let east = Self.labelGoesEast(oval.centre.longitude, westEast: westEast)
            // A light fill: the road's own colour still reads inside it.
            MapPolygon(coordinates: Self.outline(oval))
                .foregroundStyle(Color.black.opacity(0.12))
                .stroke(Color.black, lineWidth: 2)
            // "Dinner 5:30 to 7:30": which meal the oval is, and when. It sits
            // beside the oval, on the side with more of the road's map.
            Annotation("", coordinate: oval.centre, anchor: east ? .leading : .trailing) {
                Text(Self.label(oval))
                    .scaledFont(size: 11, weight: .heavy)
                    .goldenPadding(.horizontal, 8).goldenPadding(.vertical, 3)
                    .background(Color.black.opacity(0.82))
                    .foregroundStyle(.white)
                    .clipShape(Capsule())
                    .goldenPadding(east ? .leading : .trailing, 16)
                    .allowsHitTesting(false)
                    .accessibilityLabel(oval.cardText)
            }
        }
    }

    /// A label hangs west of its oval. The map is fitted to the road and a
    /// label is about a third of a phone's width, so an oval in the road's
    /// west half may have too little map on that side and its label would
    /// run off the screen: that one hangs east, where more of the road is.
    static func labelGoesEast(_ longitude: Double, westEast: ClosedRange<Double>?) -> Bool {
        guard let westEast, westEast.upperBound > westEast.lowerBound else { return false }
        return (longitude - westEast.lowerBound) / (westEast.upperBound - westEast.lowerBound) < 0.5
    }

    static func label(_ oval: MealOval) -> String {
        let name: String
        switch oval.meal {
        case .breakfast: name = "Breakfast"
        case .lunch: name = "Lunch"
        case .dinner: name = "Dinner"
        }
        return "\(name) \(MealOval.clockText(oval.fromClockSeconds)) to \(MealOval.clockText(oval.toClockSeconds))"
    }

    /// The meal area as map points: a band `widthMeters` wide that follows
    /// the road, with rounded ends. A stretch with no road points (or one
    /// not much longer than the band is wide) is a plain ellipse.
    static func outline(_ oval: MealOval) -> [CLLocationCoordinate2D] {
        guard oval.path.count >= 2, oval.lengthMeters > oval.widthMeters * 1.5 else {
            return ellipse(oval)
        }
        let b = oval.widthMeters / 2
        let metersPerDegree = 111_320.0
        let origin = oval.path[0]
        let cosLat = max(0.05, cos(origin.latitude * .pi / 180))
        // Local metres (east, north) around the first point.
        let pts: [(Double, Double)] = oval.path.map {
            (
                ($0.longitude - origin.longitude) * metersPerDegree * cosLat,
                ($0.latitude - origin.latitude) * metersPerDegree
            )
        }
        // Direction of the road at each point, from its neighbours.
        let dirs: [(Double, Double)] = pts.indices.map { i in
            let p = pts[max(0, i - 1)]
            let q = pts[min(pts.count - 1, i + 1)]
            let dx = q.0 - p.0
            let dy = q.1 - p.1
            let len = max(1e-9, (dx * dx + dy * dy).squareRoot())
            return (dx / len, dy / len)
        }
        func coord(_ e: Double, _ n: Double) -> CLLocationCoordinate2D {
            CLLocationCoordinate2D(
                latitude: origin.latitude + n / metersPerDegree,
                longitude: origin.longitude + e / (metersPerDegree * cosLat))
        }
        var ring: [CLLocationCoordinate2D] = []
        // Left side going out, a round cap at the far end, the right side
        // coming back, a round cap at the start.
        for (i, p) in pts.enumerated() {
            ring.append(coord(p.0 - dirs[i].1 * b, p.1 + dirs[i].0 * b))
        }
        let capSteps = 12
        func cap(at i: Int, forward sign: Double) {
            let p = pts[i]
            let d = dirs[i]
            for k in 1..<capSteps {
                var t = Double(k) / Double(capSteps) * .pi
                // The start cap is entered at the right normal, so it runs backwards.
                if sign < 0 { t = .pi - t }
                let nx = -d.1 * cos(t) + sign * d.0 * sin(t)
                let ny = d.0 * cos(t) + sign * d.1 * sin(t)
                ring.append(coord(p.0 + nx * b, p.1 + ny * b))
            }
        }
        cap(at: pts.count - 1, forward: 1)
        for (i, p) in pts.enumerated().reversed() {
            ring.append(coord(p.0 + dirs[i].1 * b, p.1 - dirs[i].0 * b))
        }
        cap(at: 0, forward: -1)
        return ring
    }

    /// An ellipse, long side along the road, as map points.
    static func ellipse(_ oval: MealOval) -> [CLLocationCoordinate2D] {
        let steps = 48
        let a = oval.lengthMeters / 2
        let b = oval.widthMeters / 2
        let bearing = oval.bearingDegrees * .pi / 180
        let metersPerDegree = 111_320.0
        let cosLat = max(0.05, cos(oval.centre.latitude * .pi / 180))
        return (0..<steps).map { i in
            let t = Double(i) / Double(steps) * 2 * .pi
            let along = a * cos(t)
            let across = b * sin(t)
            // North and east parts of the point, the road facing `bearing`.
            let north = along * cos(bearing) - across * sin(bearing)
            let east = along * sin(bearing) + across * cos(bearing)
            return CLLocationCoordinate2D(
                latitude: oval.centre.latitude + north / metersPerDegree,
                longitude: oval.centre.longitude + east / (metersPerDegree * cosLat))
        }
    }
}
