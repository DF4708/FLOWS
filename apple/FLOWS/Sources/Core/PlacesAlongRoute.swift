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
}

enum PlaceIcon: Equatable, Sendable {
    case restroom, truck, store, fuel, food, bed, scale, shower, sight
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

    static func == (a: AlongPlace, b: AlongPlace) -> Bool { a.id == b.id }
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
    /// `early` is called once, before the map's rows arrive, with the federal
    /// rows already known (rest stops and truck parking only); the answer
    /// that is returned holds both.
    static func list(
        _ kind: PlaceKind, route: PlannedRoute, refresh: Bool = false, spread: Bool = true,
        early: ((PlaceList) -> Void)? = nil
    ) async -> PlaceList {
        let key = "\(route.id.uuidString)/\(kind)"
        if !refresh, let hit = cache[key] { return answer(hit, spread: spread) }
        let flat = route.flatCoordinates
        guard flat.count >= 4 else { return .failed("This route has no road to look along.") }
        let total = route.distanceMeters / metersPerMile
        let candidates: [Candidate]?
        var complete = true
        switch kind {
        case .showers, .rest, .truckParking:
            let found = await overpassCandidates(kind, flat: flat) { first in
                guard let early else { return }
                early(
                    answer(
                        sideChecked(corridor(first, flat: flat), route: route), spread: spread))
            }
            candidates = found?.rows
            complete = found?.complete ?? true
        default:
            candidates = await mapKitCandidates(kind, route: route, totalMiles: total)
        }
        guard let candidates else {
            return .failed("Could not look for places right now. Check your connection and try again.")
        }
        let places = sideChecked(corridor(candidates, flat: flat), route: route)
        // A list missing the map's rows is shown but not remembered.
        if complete { cache[key] = places }
        return answer(places, spread: spread)
    }

    /// The federal rows name the road and way they serve. A row for the other
    /// way of a divided road is dropped; one the text and road cannot settle
    /// stays, marked.
    static func sideChecked(_ places: [AlongPlace], route: PlannedRoute) -> [AlongPlace] {
        places.compactMap { p in
            guard let facing = p.facing else { return p }
            let bearing = route.point(atMile: p.milesAlong)?.bearingDegrees ?? .nan
            switch RoadSide.classify(route: facing, bearing: bearing) {
            case .same: return p
            case .opposite: return nil
            case .unclear:
                return AlongPlace(
                    id: p.id, name: p.name, coordinate: p.coordinate,
                    milesFromRoute: p.milesFromRoute, milesAlong: p.milesAlong,
                    detail: p.detail, warning: RoadSide.unclearNote, icon: p.icon, facing: facing)
            }
        }
    }

    private static func answer(_ places: [AlongPlace], spread: Bool) -> PlaceList {
        var rows = places
        if spread {
            let kept = PlaceSpread.keep(
                along: places.map(\.milesAlong), off: places.map(\.milesFromRoute))
            rows = kept.map { places[$0] }
        }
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
                    detail: c.detail, warning: c.warning, icon: c.icon, facing: c.facing))
        }
        return out
    }

    // MARK: - MapKit kinds

    private struct Hit: Sendable {
        let name: String
        let latitude: Double
        let longitude: Double
    }

    private static func mapKitCandidates(
        _ kind: PlaceKind, route: PlannedRoute, totalMiles: Double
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
        var centers: [CLLocationCoordinate2D] = []
        // Every centre from the start to the end; a very long route widens
        // the step instead of dropping its far end.
        let step = max(searchStepMiles, totalMiles / Double(maxSearchCenters - 1))
        var mile = 0.0
        while mile < totalMiles {
            if let p = route.point(atMile: mile) { centers.append(p.coordinate) }
            mile += step
        }
        if let end = route.point(atMile: totalMiles) { centers.append(end.coordinate) }
        guard !centers.isEmpty else { return [] }
        var hits: [Hit] = []
        var answered = false
        var missed = 0
        for (n, center) in centers.enumerated() {
            let lat = center.latitude
            let lon = center.longitude
            var found: [Hit]?
            var attempt = 0
            while true {
                let result = await Deadline.race(Deadline.searchSeconds) { () -> SearchResult? in
                    await search(query, lat: lat, lon: lon)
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
            } else {
                missed += 1
            }
        }
        if missed > 0 {
            placesLog.error("\(missed) of \(centers.count) search stops gave no answer; the list has gaps")
        }
        guard answered else { return nil }
        var seen = Set<String>()
        return hits.compactMap { h in
            let key = "\(h.name.lowercased())|\((h.latitude * 200).rounded())|\((h.longitude * 200).rounded())"
            guard seen.insert(key).inserted else { return nil }
            return Candidate(
                name: h.name, latitude: h.latitude, longitude: h.longitude,
                detail: nil, warning: nil, icon: icon)
        }
    }

    private enum SearchResult: Sendable {
        case hits([Hit])
        case throttled
        case failed(String)
    }

    private nonisolated static func search(_ query: String, lat: Double, lon: Double) async
        -> SearchResult
    {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        request.resultTypes = .pointOfInterest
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
                let c = item.placemark.coordinate
                guard CLLocationCoordinate2DIsValid(c) else { return nil }
                return Hit(name: name, latitude: c.latitude, longitude: c.longitude)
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

    /// `complete` is false when the map did not answer and only the federal
    /// rows are in `rows`.
    private struct Found {
        let rows: [Candidate]
        let complete: Bool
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
        let body: String
        switch kind {
        case .showers:
            body = "nwr[\"amenity\"=\"shower\"]\(around);nwr[\"shower\"=\"yes\"]\(around);"
        case .rest:
            body =
                "nwr[\"highway\"=\"rest_area\"]\(around);nwr[\"highway\"=\"services\"]\(around);"
                + "nwr[\"amenity\"=\"toilets\"]\(around);"
        default:
            body =
                "nwr[\"amenity\"=\"parking\"][\"hgv\"~\"yes|designated\"]\(around);"
                + "nwr[\"amenity\"=\"parking\"][\"parking\"=\"truck\"]\(around);"
        }
        let query = "[out:json][timeout:25];(\(body));out center 200;"
        // The federal survey adds its public rest areas to rest stops and
        // truck parking; each row says "Check that it is open" (rest_filter.rs).
        // They are known at once, while the map's own rows take up to a
        // minute on the mirror ladder, so they are handed over first.
        let federal = (kind == .rest || kind == .truckParking) ? federalRows(flat: flat) : []
        if !federal.isEmpty {
            early(candidates(from: federal, kind: kind))
        }
        guard let elements = await LiveHazardFeedFetcher.overpassElements(post: query) else {
            if federal.isEmpty { return nil }
            placesLog.error("map rows unavailable; the list holds the federal rows only")
            return Found(rows: candidates(from: federal, kind: kind), complete: false)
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
        for s in federal where !mapped.contains(where: {
            // The same place already found on the map (within about 200 m) is not listed twice.
            abs($0.lat - s.lat) < 0.002 && abs($0.lon - s.lon) < 0.002
        }) {
            rows.append(s)
        }
        return Found(rows: candidates(from: rows, kind: kind), complete: true)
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

    /// The rows that are rest stops, truck parking or showers, as places.
    private static func candidates(from rows: [Row], kind: PlaceKind) -> [Candidate] {
        guard !rows.isEmpty else { return [] }
        let names = RustTextColumn(rows.map(\.name))
        let tagColumn = RustTextColumn(rows.map(\.tags))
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
            switch kind {
            case .showers: (icon, fallback) = (.shower, "Showers")
            case .truckParking: (icon, fallback) = (.truck, "Truck parking")
            default:
                switch restKind {
                case 1: (icon, fallback) = (.store, "Service plaza")
                case 2: (icon, fallback) = (.restroom, "Restrooms")
                default: (icon, fallback) = (.restroom, "Rest area")
                }
            }
            let warning: String?
            switch note {
            case 1: warning = "Ask in the store"
            case 2: warning = "Check that it is open"
            case 3: warning = "Restrooms only"
            default: warning = nil
            }
            out.append(
                Candidate(
                    name: row.name.isEmpty ? fallback : row.name,
                    latitude: row.lat, longitude: row.lon,
                    detail: row.detail, warning: warning, icon: icon, facing: row.facing))
        }
        return out
    }
}
