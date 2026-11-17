// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import CoreLocation
import FlowsBridge
import Foundation
import MapKit
import os

private let placesLog = Logger(subsystem: "com.flows.app", category: "places")

/// What a Trip Options list shows (E1).
enum PlaceKind: Hashable, Sendable {
    case tourist, fuel, food, showers, weighStations, hotels, rest, truckParking
    /// The two halves of the Rest button (owner, 2026-11-17).
    case visitorCenters, campgrounds
}

enum PlaceIcon: Equatable, Sendable {
    case restroom, truck, store, fuel, food, bed, scale, shower, sight, gym, visitor, camp
}

struct AlongPlace: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let coordinate: CLLocationCoordinate2D
    let milesFromRoute: Double
    let milesAlong: Double
    let detail: String?
    let warning: String?
    let icon: PlaceIcon
    /// The road and way a federal row serves ("I-94W"); nil for other sources.
    var facing: String? = nil
    /// The place's own web page when the map gave one (D-K); nil shows no Website row.
    var website: URL? = nil
    /// MapKit's own category word for the place, when it gave one.
    var categoryRaw: String? = nil
    /// The place's phone number as the map wrote it, when it gave one.
    var phone: String? = nil
    /// A public roadside toilet (the blue toilet icon); false for every other
    /// stop, rest areas and travel centers included.
    var isPublicToilet: Bool = false

    static func == (a: AlongPlace, b: AlongPlace) -> Bool { a.id == b.id }
}

extension AlongPlace {
    /// The place as a map item that keeps its web page and category, so the
    /// tourist card can show them.
    var mapItem: MKMapItem {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
        item.name = name
        item.url = website
        item.phoneNumber = phone
        if let categoryRaw {
            item.pointOfInterestCategory = MKPointOfInterestCategory(rawValue: categoryRaw)
        }
        return item
    }
}

enum PlaceList: Equatable, Sendable {
    case ready([AlongPlace])
    case empty(String)
    case failed(String)
}

/// Places along a planned route. MapKit answers fuel, food, hotels, tourist
/// sights and weigh stations; Overpass answers showers, rest stops and truck
/// parking (through the mirror ladder); rest stops and truck parking also take
/// the rows of the federal Truck Stop Parking survey (FederalTruckParking). Which of them lie within reach of the
/// road, how far off and how far along, is decided in
/// rust/flows-core/src/places_along.rs; what a rest stop or parking element
/// must be to be offered is in rust/flows-core/src/rest_filter.rs.
@MainActor
enum PlacesAlongRoute {
    private static var cache: [String: [AlongPlace]] = [:]
    /// The last stretch looked at for a list, when only a stretch was asked.
    private static var stretches: [String: (from: Double, to: Double, places: [AlongPlace])] = [:]

    private static let maxOffMiles = 5.0
    private static let metersPerMile = 1609.344
    private static let maxCorridorPoints = 1500
    /// Search centres sit this far apart (further on a very long route), each
    /// looking about 11 miles around itself, so the circles overlap and no
    /// stretch of road goes unasked.
    private static let searchStepMiles = 20.0
    private static let maxSearchCenters = 30
    private nonisolated static let searchRadiusMeters = 18_000.0
    private static let throttleRetries = 2
    private static let throttleWait: Duration = .seconds(3)

    static let emptyText = "None found on this route"
    /// What a list says while the map's own rows are still coming, and how
    /// long the screen waits before saying it.
    static let stillLookingText = "Still looking…"
    static let stillLookingAfterSeconds = 15.0

    /// `spread` thins the list so every 40-mile stretch keeps its share (the
    /// rows of a Trip Options list). The meal lists pass false and take every
    /// place found, since they cut by their own stretch of road.
    /// `early` is called once, before the map's rows arrive, with the rows
    /// already known (federal rows and the bundled truck stops; rest stops,
    /// truck parking and showers only); the answer that is returned holds both.
    /// `stillLooking` is called once when 15 s pass before the answer is
    /// ready (D-O), so the screen can say "Still looking…".
    static func list(
        _ kind: PlaceKind, route: PlannedRoute, refresh: Bool = false, spread: Bool = true,
        miles: ClosedRange<Double>? = nil,
        early: ((PlaceList) -> Void)? = nil, stillLooking: (() -> Void)? = nil
    ) async -> PlaceList {
        let key = "\(route.id.uuidString)/\(kind)"
        if !refresh, let hit = cache[key] { return answer(hit, spread: spread) }
        if let miles {
            // Only a stretch of the road is asked for (owner, 2026-11-16: fuel
            // up to the red line, a meal inside its half hour), so the first
            // rows come sooner. A stretch already looked at is not asked twice.
            if !refresh, let part = stretches[key], part.from <= miles.lowerBound + 0.5,
                part.to >= miles.upperBound - 0.5
            {
                return answer(part.places, spread: spread)
            }
            dropPreload(except: nil, route: route)
            return await load(
                kind, route: route, key: key, spread: spread, miles: miles, early: early,
                stillLooking: stillLooking)
        }
        // A list that was started ahead is joined, not asked a second time.
        if !refresh, spread, let running = ahead[key] {
            if let rows = aheadRows[key] { early?(rows) }
            aheadWatch[key] = early
            let got = await running.value
            if let hit = cache[key] { return answer(hit, spread: spread) }
            return got
        }
        return await load(
            kind, route: route, key: key, spread: spread, early: early, stillLooking: stillLooking)
    }

    // MARK: - Loading ahead

    private static var ahead: [String: Task<PlaceList, Never>] = [:]
    private static var aheadRows: [String: PlaceList] = [:]
    private static var aheadWatch: [String: (PlaceList) -> Void] = [:]

    /// Start a list before its button is pressed (owner 2026-11-15). One at
    /// a time: the map allows only so many searches a minute, and the list
    /// the driver does open must not wait behind a guess.
    static func preload(_ kind: PlaceKind, route: PlannedRoute) {
        let key = "\(route.id.uuidString)/\(kind)"
        guard cache[key] == nil, ahead[key] == nil else { return }
        dropPreload(except: nil, route: route)
        ahead[key] = Task(priority: .utility) {
            let got = await load(
                kind, route: route, key: key, spread: true,
                early: { rows in
                    aheadRows[key] = rows
                    aheadWatch[key]?(rows)
                }, stillLooking: nil)
            ahead[key] = nil
            aheadRows[key] = nil
            aheadWatch[key] = nil
            return got
        }
    }

    /// The driver opened a list: a different one started ahead stops asking.
    static func dropPreload(except kind: PlaceKind?, route: PlannedRoute) {
        let keep = kind.map { "\(route.id.uuidString)/\($0)" }
        for (key, task) in ahead where key != keep {
            task.cancel()
            ahead[key] = nil
            aheadRows[key] = nil
            aheadWatch[key] = nil
        }
    }

    private static func load(
        _ kind: PlaceKind, route: PlannedRoute, key: String, spread: Bool,
        miles: ClosedRange<Double>? = nil,
        early: ((PlaceList) -> Void)?, stillLooking: (() -> Void)?
    ) async -> PlaceList {
        let flat = route.flatCoordinates
        guard flat.count >= 4 else { return .failed("This route has no road to look along.") }
        let watch: Task<Void, Never>? = stillLooking.map { say in
            Task {
                try? await Task.sleep(for: .seconds(stillLookingAfterSeconds))
                if !Task.isCancelled { say() }
            }
        }
        defer { watch?.cancel() }
        let total = route.distanceMeters / metersPerMile
        let candidates: [Candidate]?
        var complete = true
        // The map is asked from the start of the road to its end, so the
        // rows nearest the driver are shown first while the rest come in.
        let soFar: ([Candidate]) -> Void = { rows in
            guard let early, !Task.isCancelled else { return }
            let partial = answer(
                sideChecked(corridor(rows, flat: flat), route: route, kind: kind), spread: spread)
            if case .ready = partial { early(partial) }
        }
        switch kind {
        case .showers:
            let found = await showerCandidates(route: route, flat: flat, totalMiles: total) { first in
                guard let early, !Task.isCancelled else { return }
                let partial = answer(
                    sideChecked(corridor(first, flat: flat), route: route, kind: kind), spread: spread)
                if case .ready = partial { early(partial) }
            }
            candidates = found?.rows
            complete = found?.complete ?? true
        case .rest, .truckParking:
            let found = await overpassCandidates(kind, flat: flat) { first in
                guard let early else { return }
                early(
                    answer(
                        sideChecked(corridor(first, flat: flat), route: route, kind: kind),
                        spread: spread))
            }
            candidates = found?.rows
            complete = found?.complete ?? true
        case .visitorCenters, .campgrounds:
            let found = await recreationCandidates(
                kind, route: route, flat: flat, totalMiles: total, early: soFar)
            candidates = found?.rows
            complete = found?.complete ?? true
        case .weighStations:
            // The map's own search and the state weigh stations of OpenStreetMap
            // are asked together; either alone is shown but not remembered (D-M).
            async let mapRows = mapKitCandidates(kind, route: route, totalMiles: total, progress: nil)
            async let stateRows = overpassCandidates(kind, flat: flat) { _ in }
            let (fromMap, fromState) = await (mapRows, stateRows)
            if fromMap == nil && fromState == nil {
                candidates = nil
            } else {
                var rows = fromState?.rows ?? []
                for m in fromMap ?? [] where !rows.contains(where: { near($0, m) }) { rows.append(m) }
                candidates = rows
                complete = fromMap != nil && (fromState?.complete ?? false)
            }
        default:
            candidates = await mapKitCandidates(
                kind, route: route, totalMiles: total, miles: miles, progress: soFar)
        }
        guard let candidates else {
            return .failed("Could not look for places right now. Check your connection and try again.")
        }
        let places = sideChecked(corridor(candidates, flat: flat), route: route, kind: kind)
        // A list missing the map's rows is shown but not remembered.
        if complete {
            if let miles {
                stretches[key] = (miles.lowerBound, miles.upperBound, places)
            } else {
                cache[key] = places
            }
        }
        return answer(places, spread: spread)
    }

    /// Two rows within about 200 m of each other are the same place.
    private static func near(_ a: Candidate, _ b: Candidate) -> Bool {
        abs(a.latitude - b.latitude) < 0.002 && abs(a.longitude - b.longitude) < 0.002
    }

    /// Looks for places by words along the whole road, a stretch at a time
    /// like the other lists (D-Q): the Food search's entry point. Rows come
    /// back in road order within 5 miles of the road; the screen cuts them by
    /// its own stretch.
    ///
    /// With `stretches` (owner, 2026-11-16: a meal's half hour of road) only
    /// those miles are asked about, the first stretch first, and `early` gets
    /// the rows found so far after each one, so the first meal shows while
    /// the later ones are still being looked for.
    static func search(
        _ query: String, route: PlannedRoute, stretches: [ClosedRange<Double>] = [],
        early: (([AlongPlace]) -> Void)? = nil
    ) async -> PlaceList {
        let words = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return .empty(emptyText) }
        let whole = "\(route.id.uuidString)/search:\(words.lowercased())"
        if let hit = cache[whole] { return answer(hit, spread: false) }
        let flat = route.flatCoordinates
        guard flat.count >= 4 else { return .failed("This route has no road to look along.") }
        let total = route.distanceMeters / metersPerMile
        if !stretches.isEmpty {
            var places: [AlongPlace] = []
            var answered = false
            for stretch in stretches.sorted(by: { $0.lowerBound < $1.lowerBound }) {
                if Task.isCancelled { return .failed("Stopped looking.") }
                let key = "\(whole)@\(Int(stretch.lowerBound))-\(Int(stretch.upperBound))"
                var part = cache[key]
                if part == nil,
                    let found = await mapKitSearch(
                        query: words, icon: .food, route: route, totalMiles: total,
                        attractionsOnly: false, payScaleNote: false, miles: stretch)
                {
                    let rows = sideChecked(corridor(found, flat: flat), route: route, kind: .food)
                    cache[key] = rows
                    part = rows
                }
                guard let part else { continue }
                answered = true
                for place in part where !places.contains(where: { $0.id == place.id }) {
                    places.append(place)
                }
                places.sort { $0.milesAlong < $1.milesAlong }
                early?(places)
            }
            guard answered else {
                return .failed("Could not look for places right now. Check your connection and try again.")
            }
            return answer(places, spread: false)
        }
        let key = whole
        // The whole road is asked a stop at a time; the rows found so far
        // go up after each stop that answers, so the first rows do not wait
        // for the far end of a long road.
        guard
            let found = await mapKitSearch(
                query: words, icon: .food, route: route, totalMiles: total, attractionsOnly: false,
                payScaleNote: false,
                progress: early.map { early in
                    { soFar in
                        let rows = sideChecked(corridor(soFar, flat: flat), route: route, kind: .food)
                        if case .ready(let shown) = answer(rows, spread: false) { early(shown) }
                    }
                })
        else {
            return .failed("Could not look for places right now. Check your connection and try again.")
        }
        let places = sideChecked(corridor(found, flat: flat), route: route, kind: .food)
        cache[key] = places
        return answer(places, spread: false)
    }

    /// The federal rows name the road and way they serve. A row for the other
    /// way of a divided road is dropped; one the text and road cannot settle
    /// stays, marked. Rows with no road text on a rest, truck parking or
    /// weigh station list that sit across the road from a row on the driver's
    /// right are dropped too (D-O).
    static func sideChecked(
        _ places: [AlongPlace], route: PlannedRoute, kind: PlaceKind? = nil
    ) -> [AlongPlace] {
        let named: [AlongPlace] = places.compactMap { p in
            guard let facing = p.facing else { return p }
            let bearing = route.point(atMile: p.milesAlong)?.bearingDegrees ?? .nan
            switch RoadSide.classify(route: facing, bearing: bearing) {
            case .same: return p
            case .opposite: return nil
            case .unclear:
                return AlongPlace(
                    id: p.id, name: p.name, coordinate: p.coordinate,
                    milesFromRoute: p.milesFromRoute, milesAlong: p.milesAlong,
                    detail: p.detail, warning: RoadSide.unclearNote, icon: p.icon, facing: facing,
                    website: p.website, categoryRaw: p.categoryRaw, phone: p.phone,
                    isPublicToilet: p.isPublicToilet)
            }
        }
        let single = dropPhoneTwins(named)
        switch kind {
        case .rest?, .truckParking?, .weighStations?:
            return dropFarSideTwins(single, route: route)
        default:
            return single
        }
    }

    /// One place the map lists twice under two names (a station and the brand
    /// on its pumps) answers one phone at one spot: rows that share a full
    /// phone number within about 300 m are one row. It stays where the first
    /// one was found and carries the name that sorts first, so every list
    /// shows the same name for it whatever order the map answered in.
    static func dropPhoneTwins(_ places: [AlongPlace]) -> [AlongPlace] {
        var out: [AlongPlace] = []
        var seen: [(digits: String, at: CLLocationCoordinate2D, slot: Int)] = []
        for p in places {
            let digits = (p.phone ?? "").filter(\.isNumber)
            guard digits.count >= 7 else {
                out.append(p)
                continue
            }
            let twin = seen.first { s in
                s.digits == digits && abs(s.at.latitude - p.coordinate.latitude) < 0.003
                    && abs(s.at.longitude - p.coordinate.longitude) < 0.003
            }
            if let twin {
                if twinNameWins(p.name, over: out[twin.slot].name) { out[twin.slot] = p }
            } else {
                seen.append((digits, p.coordinate, out.count))
                out.append(p)
            }
        }
        return out
    }

    /// Of two names for one place, the one every list keeps: the one that
    /// sorts first without case. No name loses to any name.
    nonisolated static func twinNameWins(_ name: String?, over kept: String?) -> Bool {
        guard let name, !name.isEmpty else { return false }
        guard let kept, !kept.isEmpty else { return true }
        return name.lowercased() < kept.lowercased()
    }

    /// A pair of rows within 2 miles along the road and a third of a mile of
    /// each other, one on the driver's right and one on the left, is the same
    /// stop (same name) on both ways of a divided road: the left one cannot be reached.
    /// Only rows with no road text are judged here; the federal rows were
    /// judged by their text.
    private static func dropFarSideTwins(_ places: [AlongPlace], route: PlannedRoute) -> [AlongPlace] {
        guard places.count > 1 else { return places }
        // +1 right of the way the road heads there, -1 left, 0 cannot say.
        let sides: [Int] = places.map { p in
            guard p.milesFromRoute > 0.01, let at = route.point(atMile: p.milesAlong),
                at.bearingDegrees.isFinite
            else { return 0 }
            let radians = at.bearingDegrees * .pi / 180
            let east =
                (p.coordinate.longitude - at.coordinate.longitude)
                * cos(at.coordinate.latitude * .pi / 180)
            let north = p.coordinate.latitude - at.coordinate.latitude
            let cross = sin(radians) * north - cos(radians) * east
            return cross < 0 ? 1 : -1
        }
        var out: [AlongPlace] = []
        for (i, p) in places.enumerated() {
            var farSide = false
            if p.facing == nil, sides[i] == -1 {
                let here = CLLocation(latitude: p.coordinate.latitude, longitude: p.coordinate.longitude)
                farSide = places.indices.contains { j in
                    guard sides[j] == 1, abs(places[j].milesAlong - p.milesAlong) <= 2,
                        sameStop(places[j], p)
                    else { return false }
                    let other = places[j].coordinate
                    return here.distance(
                        from: CLLocation(latitude: other.latitude, longitude: other.longitude))
                        <= 0.35 * metersPerMile
                }
            }
            if !farSide { out.append(p) }
        }
        return out
    }

    /// The same place mapped twice: one name once spaces, case and marks are
    /// taken out, or the same source identity. Two different names never are.
    private static func sameStop(_ a: AlongPlace, _ b: AlongPlace) -> Bool {
        if a.id == b.id { return true }
        func key(_ s: String) -> String {
            s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
                .filter { $0.isLetter || $0.isNumber }
        }
        let x = key(a.name)
        return !x.isEmpty && x == key(b.name)
    }

    private static func answer(_ places: [AlongPlace], spread: Bool) -> PlaceList {
        var rows = places
        if spread {
            let kept = PlaceSpread.keep(
                along: places.map(\.milesAlong), off: places.map(\.milesFromRoute))
            rows = kept.map { places[$0] }
        }
        // Rows that read the same "N mi along" go nearest the road first
        // (owner, 2026-11-15: closest first). The sort keeps equal rows in
        // the order they came.
        rows = rows.enumerated().sorted { a, b in
            let (x, y) = (a.element.milesAlong.rounded(), b.element.milesAlong.rounded())
            if x != y { return x < y }
            let (p, q) = (a.element.milesFromRoute, b.element.milesFromRoute)
            return p != q ? p < q : a.offset < b.offset
        }.map(\.element)
        return rows.isEmpty ? .empty(emptyText) : .ready(rows)
    }

    /// A place a source found, before the route has been asked.
    struct Candidate: Sendable {
        let name: String
        let latitude: Double
        let longitude: Double
        let detail: String?
        let warning: String?
        let icon: PlaceIcon
        var facing: String? = nil
        var website: URL? = nil
        var categoryRaw: String? = nil
        var phone: String? = nil
        var isPublicToilet: Bool = false
    }

    // MARK: - The road

    /// How far along the road (miles) the nearest point to `coordinate` lies,
    /// however far off the road it is; nil when the road has no points.
    static func milesAlong(of coordinate: CLLocationCoordinate2D, route: PlannedRoute) -> Double? {
        let here = Candidate(
            name: "", latitude: coordinate.latitude, longitude: coordinate.longitude,
            detail: nil, warning: nil, icon: .sight)
        return corridor([here], flat: route.flatCoordinates, maxOff: 100_000).first?.milesAlong
    }

    private static func corridor(
        _ candidates: [Candidate], flat: [Double], maxOff: Double = maxOffMiles
    ) -> [AlongPlace] {
        guard !candidates.isEmpty else { return [] }
        var pairs = flat.count / 2
        var road = flat
        if pairs > maxCorridorPoints {
            let step = (pairs + maxCorridorPoints - 1) / maxCorridorPoints
            var thin: [Double] = []
            var i = 0
            while i < pairs {
                thin.append(flat[2 * i])
                thin.append(flat[2 * i + 1])
                i += step
            }
            // The last point always stays, so the along-distance reaches the end.
            thin.append(flat[flat.count - 2])
            thin.append(flat[flat.count - 1])
            road = thin
            pairs = thin.count / 2
        }
        var cand: [Double] = []
        for c in candidates {
            cand.append(c.latitude)
            cand.append(c.longitude)
        }
        let answer = Array(
            road.lent { r in
                cand.lent { c in
                    flows_places_corridor(r, Int64(pairs), c, Int64(candidates.count), maxOff)
                }
            })
        var out: [AlongPlace] = []
        var i = 0
        while i + 2 < answer.count {
            defer { i += 3 }
            let idx = Int(answer[i])
            guard idx >= 0, idx < candidates.count else { continue }
            let c = candidates[idx]
            out.append(
                AlongPlace(
                    id: "\(c.latitude.fixed(5)),\(c.longitude.fixed(5)),\(c.name)",
                    name: c.name,
                    coordinate: CLLocationCoordinate2D(latitude: c.latitude, longitude: c.longitude),
                    milesFromRoute: answer[i + 1], milesAlong: answer[i + 2],
                    detail: c.detail, warning: c.warning, icon: c.icon, facing: c.facing,
                    website: c.website, categoryRaw: c.categoryRaw, phone: c.phone,
                    isPublicToilet: c.isPublicToilet))
        }
        return out
    }

    // MARK: - MapKit kinds

    private struct Hit: Sendable {
        let name: String
        let latitude: Double
        let longitude: Double
        var website: URL? = nil
        var categoryRaw: String? = nil
        var phone: String? = nil
    }

    /// What a map row says when it is a pay scale and not a state weigh station.
    static let payScaleText = "Pay scale at a truck stop"

    private static func mapKitCandidates(
        _ kind: PlaceKind, route: PlannedRoute, totalMiles: Double,
        miles: ClosedRange<Double>? = nil,
        progress: (([Candidate]) -> Void)?
    ) async -> [Candidate]? {
        let query: String
        let icon: PlaceIcon
        switch kind {
        case .fuel: (query, icon) = ("gas station", .fuel)
        case .food: (query, icon) = ("restaurant", .food)
        case .hotels: (query, icon) = ("hotel", .bed)
        case .weighStations: (query, icon) = ("weigh station", .scale)
        default: (query, icon) = ("tourist attraction", .sight)
        }
        // Tourist hits are kept only when they are real sights (D-K); the map
        // is not asked by category, since that hid state parks.
        return await mapKitSearch(
            query: query, icon: icon, route: route, totalMiles: totalMiles,
            attractionsOnly: kind == .tourist, payScaleNote: kind == .weighStations,
            miles: miles, progress: progress)
    }

    /// One words search repeated from the start of the road to its end, each
    /// stop looking about 11 miles around itself.
    private static func mapKitSearch(
        query: String, icon: PlaceIcon, route: PlannedRoute, totalMiles: Double,
        attractionsOnly: Bool, payScaleNote: Bool,
        miles: ClosedRange<Double>? = nil,
        progress: (([Candidate]) -> Void)? = nil
    ) async -> [Candidate]? {
        var centers: [CLLocationCoordinate2D] = []
        // Every centre from the start to the end; a very long route widens
        // the step instead of dropping its far end.
        // A stretch is asked from its own start to its own end.
        let first = max(0, min(miles?.lowerBound ?? 0, totalMiles))
        let last = max(first, min(miles?.upperBound ?? totalMiles, totalMiles))
        let step = max(searchStepMiles, (last - first) / Double(maxSearchCenters - 1))
        var mile = first
        while mile < last {
            if let p = route.point(atMile: mile) { centers.append(p.coordinate) }
            mile += step
        }
        if let end = route.point(atMile: last) { centers.append(end.coordinate) }
        guard !centers.isEmpty else { return [] }
        var hits: [Hit] = []
        var answered = false
        var missed = 0
        for (n, center) in centers.enumerated() {
            // A list the driver has left stops asking: its waits end at once
            // when it is cancelled, and the asks that follow would use up the
            // searches the list now showing needs.
            if Task.isCancelled { return nil }
            let lat = center.latitude
            let lon = center.longitude
            var found: [Hit]?
            var attempt = 0
            while true {
                let result = await Deadline.race(Deadline.searchSeconds) { () -> SearchResult? in
                    await searchHere(query, lat: lat, lon: lon, attractionsOnly: attractionsOnly)
                }
                switch result {
                case .hits(let h)?:
                    found = h
                case .throttled?:
                    // MapKit limits searches per minute: wait and ask again,
                    // and say so in the log instead of dropping the stretch.
                    placesLog.notice(
                        "search \(n + 1)/\(centers.count) throttled (attempt \(attempt + 1))")
                    if attempt < throttleRetries {
                        attempt += 1
                        try? await Task.sleep(for: throttleWait)
                        continue
                    }
                case .failed(let why)?:
                    placesLog.error("search \(n + 1)/\(centers.count) failed: \(why)")
                case nil:
                    placesLog.error(
                        "search \(n + 1)/\(centers.count) timed out after \(Deadline.searchSeconds) s")
                }
                break
            }
            if let found {
                answered = true
                hits.append(contentsOf: found)
                if !found.isEmpty, n + 1 < centers.count {
                    progress?(candidates(hits, icon: icon, payScaleNote: payScaleNote))
                }
            } else {
                missed += 1
            }
        }
        if missed > 0 {
            placesLog.error("\(missed) of \(centers.count) search stops gave no answer; the list has gaps")
        }
        guard answered else { return nil }
        return candidates(hits, icon: icon, payScaleNote: payScaleNote)
    }

    /// The map's hits as candidates, each place once.
    private static func candidates(_ hits: [Hit], icon: PlaceIcon, payScaleNote: Bool) -> [Candidate] {
        var seen = Set<String>()
        return hits.compactMap { h in
            let key = "\(h.name.lowercased())|\((h.latitude * 200).rounded())|\((h.longitude * 200).rounded())"
            guard seen.insert(key).inserted else { return nil }
            let lower = h.name.lowercased()
            let detail =
                payScaleNote && (lower.contains("cat scale") || lower.contains("scale"))
                ? payScaleText : nil
            return Candidate(
                name: h.name, latitude: h.latitude, longitude: h.longitude,
                detail: detail, warning: nil, icon: icon,
                website: h.website, categoryRaw: h.categoryRaw, phone: h.phone,
                // A map row in the restroom category, or one named for restrooms or toilets.
                isPublicToilet: h.categoryRaw == MKPointOfInterestCategory.restroom.rawValue
                    || h.name.lowercased().contains("restroom") || h.name.lowercased().contains("toilet"))
        }
    }

    private enum SearchResult: Sendable {
        case hits([Hit])
        case throttled
        case failed(String)
    }

    private nonisolated static func searchHere(
        _ query: String, lat: Double, lon: Double, attractionsOnly: Bool
    ) async -> SearchResult {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        request.resultTypes = .pointOfInterest
        // Without this the map treats the region as a hint and answers with the
        // places nearest the phone for every stop, so only the start of the road
        // ever had results.
        if #available(iOS 18.0, macOS 15.0, *) {
            request.regionPriority = .required
        }
        request.region = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: lat, longitude: lon),
            latitudinalMeters: searchRadiusMeters * 2, longitudinalMeters: searchRadiusMeters * 2)
        let response: MKLocalSearch.Response
        do {
            response = try await MKLocalSearch(request: request).start()
        } catch let error as MKError where error.code == .loadingThrottled {
            return .throttled
        } catch {
            return .failed("\(error)")
        }
        return .hits(
            response.mapItems.compactMap { item in
                guard let name = item.name, !name.isEmpty else { return nil }
                if attractionsOnly && !POIService.isAttraction(item) { return nil }
                let c = item.placemark.coordinate
                guard CLLocationCoordinate2DIsValid(c) else { return nil }
                return Hit(
                    name: name, latitude: c.latitude, longitude: c.longitude,
                    website: item.url, categoryRaw: item.pointOfInterestCategory?.rawValue,
                    phone: item.phoneNumber)
            })
    }

    // MARK: - Overpass kinds

    private struct Row {
        let name: String
        let tags: String
        let lat: Double
        let lon: Double
        let detail: String?
        var facing: String? = nil
    }

    /// `complete` is false when the map did not answer and only the rows known
    /// at once (federal, bundled truck stops) are in `rows`.
    private struct Found {
        let rows: [Candidate]
        let complete: Bool
    }

    /// The 1,505 bundled truck stops (Pilot, Flying J, Love's, TA, Petro),
    /// loaded once.
    private static let truckStopTable = ShowerAvailability.LocationTable.loadBundled()

    /// Name pattern of the chains that run truck stops with showers and parking.
    private static let truckStopNames =
        "Pilot|Flying J|Love|Petro|TravelCenters|TA Travel|Sapp Bros|Iowa 80|Little America"
    /// Gym chains where member showers are the standard in every club (owner
    /// 2026-11-16); rest_filter.rs has the last word.
    private static let gymCategory = MKPointOfInterestCategory.fitnessCenter.rawValue

    /// Showers come from three places asked together: the bundled truck
    /// stops (known at once), the phone's own map for gyms (a few seconds),
    /// and OpenStreetMap's shower tags (slow, sometimes no answer). Each is
    /// shown as it comes in, so the first rows do not wait for the slowest.
    private static func showerCandidates(
        route: PlannedRoute, flat: [Double], totalMiles: Double,
        early: @escaping ([Candidate]) -> Void
    ) async -> Found? {
        async let mapRows = overpassCandidates(.showers, flat: flat) { _ in }
        let table = candidates(
            from: tableRows(.showers, flat: flat) + recreationRows(.showers, flat: flat),
            kind: .showers)
        if !table.isEmpty { early(table) }
        let hits = await mapKitSearch(
            query: "gym", icon: .gym, route: route, totalMiles: totalMiles,
            attractionsOnly: false, payScaleNote: false,
            progress: { soFar in
                let gyms = showerGyms(soFar)
                if !gyms.isEmpty { early(table + gyms) }
            })
        let gyms = showerGyms(hits ?? [])
        if !gyms.isEmpty { early(table + gyms) }
        let found = await mapRows
        var rows = found?.rows ?? table
        for g in gyms where !rows.contains(where: { near($0, g) }) { rows.append(g) }
        if found == nil && hits == nil { return nil }
        return Found(rows: rows, complete: hits != nil && (found?.complete ?? false))
    }

    /// The map's gym hits that are clubs of a chain where showers are the
    /// standard (rest_filter.rs decides), as members-only shower places.
    private static func showerGyms(_ hits: [Candidate]) -> [Candidate] {
        let clubs = hits.filter { $0.categoryRaw == gymCategory }
        let kept = candidates(
            from: clubs.map {
                Row(
                    name: $0.name, tags: "leisure=fitness_centre", lat: $0.latitude,
                    lon: $0.longitude, detail: nil)
            }, kind: .showers)
        return kept.map { k in
            var out = k
            if let hit = clubs.first(where: { near($0, k) && $0.name == k.name }) {
                out.website = hit.website
                out.phone = hit.phone
            }
            return out
        }
    }
    /// Buc-ee's is a rest stop only: no overnight parking, no driver showers.
    private static let bucees = "Buc-ee"

    /// The kind's word for the filter in rest_filter.rs.
    private static func wantTag(_ kind: PlaceKind) -> String? {
        switch kind {
        case .showers: "want=shower"
        case .truckParking: "want=parking"
        case .weighStations: "want=weigh"
        case .visitorCenters: "want=visitor"
        case .campgrounds: "want=camp"
        default: nil
        }
    }

    private static func overpassCandidates(
        _ kind: PlaceKind, flat: [Double], early: ([Candidate]) -> Void
    ) async -> Found? {
        // A thin copy of the road for the query: at most about 60 points.
        let pairs = flat.count / 2
        let step = max(1, pairs / 60)
        var pts: [String] = []
        var i = 0
        while i < pairs {
            pts.append("\(flat[2 * i].fixed(4)),\(flat[2 * i + 1].fixed(4))")
            i += step
        }
        pts.append("\(flat[flat.count - 2].fixed(4)),\(flat[flat.count - 1].fixed(4))")
        let line = pts.joined(separator: ",")
        let radius = Int(maxOffMiles * metersPerMile)
        let around = "(around:\(radius),\(line))"
        let stops =
            "nwr[\"amenity\"=\"fuel\"][\"name\"~\"\(truckStopNames)\",i]\(around);"
            + "nwr[\"amenity\"=\"fuel\"][\"brand\"~\"\(truckStopNames)\",i]\(around);"
        let body: String
        switch kind {
        case .showers:
            // Real shower tags, and truck stops that have showers; pools, bath
            // houses and spas are dropped in rest_filter.rs.
            // Gyms come from the phone's own map search (showerCandidates):
            // asking this map for them by name along a whole road ran out of
            // time and the list came back empty.
            body =
                "nwr[\"amenity\"=\"shower\"]\(around);nwr[\"shower\"=\"yes\"]\(around);" + stops
        case .rest:
            body =
                "nwr[\"highway\"=\"rest_area\"]\(around);nwr[\"highway\"=\"services\"]\(around);"
                + "nwr[\"amenity\"=\"toilets\"]\(around);"
                // Travel centers with public restrooms (Love's, Buc-ee's) and free
                // truck parking where a rig or a family can stop and stretch.
                + stops
                + "nwr[\"amenity\"=\"fuel\"][\"name\"~\"\(bucees)\",i]\(around);"
                + "nwr[\"amenity\"=\"fuel\"][\"brand\"~\"\(bucees)\",i]\(around);"
                + "nwr[\"amenity\"=\"parking\"][\"hgv\"~\"yes|designated\"][\"fee\"!=\"yes\"]\(around);"
        case .weighStations:
            body = "nwr[\"amenity\"=\"weighbridge\"]\(around);nwr[\"highway\"=\"weigh_station\"]\(around);"
        default:
            body =
                "nwr[\"amenity\"=\"parking\"][\"hgv\"~\"yes|designated\"]\(around);"
                + "nwr[\"amenity\"=\"parking\"][\"parking\"=\"truck\"]\(around);" + stops
        }
        let query = "[out:json][timeout:25];(\(body));out center 400;"
        // The federal survey adds its public rest areas to rest stops and
        // truck parking, and the bundled truck-stop table adds truck stops to
        // truck parking and showers; each is known at once, while the map's
        // own rows take up to a minute on the mirror ladder, so they are
        // handed over first.
        var known: [Row] = []
        if kind == .rest || kind == .truckParking { known += federalRows(flat: flat) }
        if kind == .showers || kind == .truckParking { known += tableRows(kind, flat: flat) }
        // Federal campgrounds whose sites list showers (campers only).
        if kind == .showers { known += recreationRows(.showers, flat: flat) }
        if !known.isEmpty {
            early(candidates(from: known, kind: kind))
        }
        guard let elements = await LiveHazardFeedFetcher.overpassElements(post: query) else {
            if known.isEmpty { return nil }
            placesLog.error("map rows unavailable; the list holds the known rows only")
            return Found(rows: candidates(from: known, kind: kind), complete: false)
        }

        var rows: [Row] = []
        for e in elements {
            let tags = e["tags"] as? [String: String] ?? [:]
            var lat = e["lat"] as? Double
            var lon = e["lon"] as? Double
            if lat == nil, let center = e["center"] as? [String: Double] {
                lat = center["lat"]
                lon = center["lon"]
            }
            guard let lat, let lon else { continue }
            let joined = tags.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }
                .joined(separator: ";")
            rows.append(Row(name: tags["name"] ?? "", tags: joined, lat: lat, lon: lon, detail: nil))
        }
        let mapped = rows
        for s in known
        where !mapped.contains(where: {
            // The same place already found on the map (within about 200 m) is not listed twice.
            abs($0.lat - s.lat) < 0.002 && abs($0.lon - s.lon) < 0.002
        }) {
            rows.append(s)
        }
        return Found(rows: candidates(from: rows, kind: kind), complete: true)
    }

    /// The bundled truck stops near the road, as rows to filter. Showers
    /// leave out the ones the table or a driver says have none.
    private static func tableRows(_ kind: PlaceKind, flat: [Double]) -> [Row] {
        let lats = stride(from: 0, to: flat.count, by: 2).map { flat[$0] }
        let lons = stride(from: 1, to: flat.count, by: 2).map { flat[$0] }
        guard let south = lats.min(), let north = lats.max(), let west = lons.min(),
            let east = lons.max()
        else { return [] }
        let margin = 0.2
        var out: [Row] = []
        for e in truckStopTable.entries
        where e.lat >= south - margin && e.lat <= north + margin
            && e.lon >= west - margin && e.lon <= east + margin
        {
            if kind == .showers {
                // Pilot, Flying J, Love's, TA and Petro stay unless the table or a
                // driver says no; any other stop needs the table to say yes (D-N).
                if e.shower == "no" || ShowerAvailability.isDisproved(lat: e.lat, lon: e.lon) {
                    continue
                }
                if !Self.isMajorTruckBrand(e.brand), e.shower != "yes" { continue }
            }
            let name = "\(e.brand) truck stop"
            out.append(
                Row(
                    name: name, tags: "amenity=fuel;brand=\(e.brand)", lat: e.lat, lon: e.lon,
                    detail: nil))
        }
        return out
    }

    /// Pilot, Flying J, Love's, TA and Petro travel centres.
    private static func isMajorTruckBrand(_ brand: String) -> Bool {
        let b = brand.lowercased()
        let words = b.split { !$0.isLetter }.map(String.init)
        return words.contains("pilot") || words.contains("petro") || words.contains("ta")
            || words.contains("loves") || b.contains("love's") || b.contains("flying j")
            || b.contains("sapp bros") || b.contains("iowa 80") || b.contains("little america")
            || b.contains("travelcenters") || b.contains("travel centers of america")
    }

    /// The federal survey's rows near the road, as rows to filter.
    private static func federalRows(flat: [Double]) -> [Row] {
        let lats = stride(from: 0, to: flat.count, by: 2).map { flat[$0] }
        let lons = stride(from: 1, to: flat.count, by: 2).map { flat[$0] }
        guard let south = lats.min(), let north = lats.max(), let west = lons.min(),
            let east = lons.max()
        else { return [] }
        let margin = 0.2
        return FederalTruckParking.within(
            minLatitude: south - margin, maxLatitude: north + margin,
            minLongitude: west - margin, maxLongitude: east + margin
        ).map { s in
            Row(
                name: s.name, tags: "source=federal", lat: s.latitude, lon: s.longitude,
                detail: s.detail.isEmpty ? nil : s.detail, facing: s.route)
        }
    }

    /// The federal campgrounds or visitor centers near the road (RIDB table),
    /// as rows to filter. For showers: only the campgrounds that list them.
    private static func recreationRows(_ kind: PlaceKind, flat: [Double]) -> [Row] {
        let lats = stride(from: 0, to: flat.count, by: 2).map { flat[$0] }
        let lons = stride(from: 1, to: flat.count, by: 2).map { flat[$0] }
        guard let south = lats.min(), let north = lats.max(), let west = lons.min(),
            let east = lons.max()
        else { return [] }
        let margin = 0.2
        return FederalRecreation.within(
            minLatitude: south - margin, maxLatitude: north + margin,
            minLongitude: west - margin, maxLongitude: east + margin
        ).compactMap { p in
            switch kind {
            case .visitorCenters:
                guard !p.isCampground else { return nil }
                return Row(
                    name: p.name, tags: "tourism=information;information=office;source=ridb",
                    lat: p.latitude, lon: p.longitude, detail: nil)
            case .campgrounds, .showers:
                guard p.isCampground, kind == .campgrounds || p.showers else { return nil }
                return Row(
                    name: p.name,
                    tags: "tourism=camp_site;source=ridb" + (p.showers ? ";shower=yes" : ""),
                    lat: p.latitude, lon: p.longitude, detail: nil)
            default:
                return nil
            }
        }
    }

    /// The map's own category for a campground or an RV park, as the tag
    /// rest_filter.rs reads.
    private static let campCategories: [String: String] = [
        MKPointOfInterestCategory.campground.rawValue: "tourism=camp_site;source=map",
        // The RV park category by its own name: the constant needs iOS 18.
        "MKPOICategoryRVPark": "tourism=caravan_site;source=map",
    ]

    /// Visitor centers or campgrounds: the federal table (known at once),
    /// then the phone's own map from the start of the road to its end.
    /// rest_filter.rs decides which map rows are the real thing.
    private static func recreationCandidates(
        _ kind: PlaceKind, route: PlannedRoute, flat: [Double], totalMiles: Double,
        early: @escaping ([Candidate]) -> Void
    ) async -> Found? {
        let camps = kind == .campgrounds
        let table = candidates(from: recreationRows(kind, flat: flat), kind: kind)
        if !table.isEmpty { early(table) }
        // The table's name stays; the map's row for the same place adds its
        // phone and web page. Map rows the table lacks follow.
        let merged: ([Candidate]) -> [Candidate] = { hits in
            let rows = hits.map {
                Row(
                    name: $0.name, tags: camps ? campCategories[$0.categoryRaw ?? ""] ?? "" : "",
                    lat: $0.latitude, lon: $0.longitude, detail: nil)
            }
            let kept = candidates(from: rows, kind: kind).map { k in
                var out = k
                if let hit = hits.first(where: { near($0, k) && $0.name == k.name }) {
                    out.website = hit.website
                    out.phone = hit.phone
                }
                return out
            }
            var out = table.map { t in
                var row = t
                if let twin = kept.first(where: { near($0, t) }) {
                    row.website = twin.website
                    row.phone = twin.phone
                }
                return row
            }
            for k in kept where !table.contains(where: { near($0, k) }) { out.append(k) }
            return out
        }
        let hits = await mapKitSearch(
            query: camps ? "campground" : "visitor center", icon: camps ? .camp : .visitor,
            route: route, totalMiles: totalMiles, attractionsOnly: false, payScaleNote: false,
            progress: { soFar in
                let rows = merged(soFar)
                if rows.count > table.count { early(rows) }
            })
        guard let hits else {
            if table.isEmpty { return nil }
            placesLog.error("map rows unavailable; the list holds the federal rows only")
            return Found(rows: table, complete: false)
        }
        return Found(rows: merged(hits), complete: true)
    }

    /// The rows that are rest stops, truck parking, showers or weigh stations, as places.
    private static func candidates(from rows: [Row], kind: PlaceKind) -> [Candidate] {
        guard !rows.isEmpty else { return [] }
        let want = wantTag(kind)
        let names = RustTextColumn(rows.map(\.name))
        let tagColumn = RustTextColumn(
            rows.map { row in
                guard let want else { return row.tags }
                return row.tags.isEmpty ? want : "\(row.tags);\(want)"
            })
        let verdict = Array(
            names.with { n, nl, _ in
                tagColumn.with { t, tl, _ in
                    flows_rest_filter(n, nl, t, tl, Int64(rows.count))
                }
            })
        guard verdict.count >= rows.count * 3 else { return [] }
        var out: [Candidate] = []
        for (idx, row) in rows.enumerated() {
            guard verdict[3 * idx] >= 1 else { continue }
            let restKind = Int(verdict[3 * idx + 1])
            let note = Int(verdict[3 * idx + 2])
            let icon: PlaceIcon
            let fallback: String
            switch restKind {
            case 5: (icon, fallback) = (.shower, "Showers")
            case 6:
                (icon, fallback) =
                    kind == .showers ? (.shower, "Truck stop with showers") : (.truck, "Truck stop")
            case 7: (icon, fallback) = (.scale, "Weigh station")
            case 8: (icon, fallback) = (.gym, "Gym with showers")
            case 9: (icon, fallback) = (.visitor, "Visitor center")
            case 10: (icon, fallback) = (.camp, "Campground")
            default:
                switch kind {
                case .showers: (icon, fallback) = (.shower, "Showers")
                case .truckParking: (icon, fallback) = (.truck, "Truck parking")
                case .weighStations: (icon, fallback) = (.scale, "Weigh station")
                default:
                    switch restKind {
                    case 1: (icon, fallback) = (.store, "Service plaza")
                    case 2: (icon, fallback) = (.restroom, "Public restroom")
                    default: (icon, fallback) = (.restroom, "Rest area")
                    }
                }
            }
            let warning: String?
            var detail = row.detail
            switch note {
            case 1: warning = "Ask in the store"
            case 2: warning = "Check that it is open"
            case 3: warning = "Restrooms only"
            case 4:
                // On the Showers list the row warns; on the Campgrounds list
                // every row is for campers, so it only says showers are there.
                if kind == .campgrounds {
                    warning = nil
                    detail = detail ?? "Has showers"
                } else {
                    warning = "Campers only"
                }
            default: warning = restKind == 8 ? "Members only" : nil
            }
            out.append(
                Candidate(
                    name: row.name.isEmpty ? fallback : row.name,
                    latitude: row.lat, longitude: row.lon,
                    detail: detail, warning: warning, icon: icon, facing: row.facing,
                    isPublicToilet: restKind == 2 && kind == .rest))
        }
        return out
    }
}
