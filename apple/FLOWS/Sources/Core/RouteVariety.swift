// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import FlowsBridge
import Foundation
import MapKit

/// Three legal drive routes (T3), the always-on traffic rule (P2), the draw
/// order (T2) and a point at a mile of the road. The rules live in
/// rust/flows-core/src/route_variety.rs; this is the Swift side's door.
enum RouteVariety {
    /// Routes shown at most, routes wanted, and the search's budget.
    static let want = 3
    static let showCap = 5

    /// Back to front: every route but the chosen one, then the chosen one
    /// last so it draws on top.
    static func drawOrder(count: Int, selected: Int) -> [Int] {
        guard count > 0 else { return [] }
        return Array(flows_rv_draw_order(Int64(count), Int64(selected))).map { Int($0) }
    }

    /// Which of `routes` a driver may be offered: the vehicle's clearance,
    /// grade and weight limits, "No highways" when asked, and the always-on
    /// traffic rule. Unknown data never excludes a route. One answer per
    /// route, in order.
    static func legal(
        _ routes: [PlannedRoute], limits: FilterLimits, avoidHighways: Bool
    ) -> [Bool] {
        guard !routes.isEmpty else { return [] }
        var facts: [Double] = []
        facts.reserveCapacity(routes.count * 8)
        for r in routes {
            facts.append(r.clearancesMeters?.min() ?? .nan)
            facts.append(r.maxGradePercent ?? .nan)
            facts.append(r.weightLimitsLbs?.min() ?? .nan)
            facts.append(r.hasHighways ? 1 : 0)
            facts.append(r.hasTolls ? 1 : 0)
            facts.append(r.congestionRatio)
            facts.append(r.eta)
            facts.append(r.distanceMeters)
        }
        let bounds: [Double] = [
            limits.vehicleHeightMeters, limits.clearanceMarginMeters,
            limits.rigWeightLbs ?? .nan, limits.maxGradePercent,
            avoidHighways ? 1 : 0, 0,
        ]
        let answer = facts.lent { f in
            bounds.lent { l in flows_rv_legal(f, Int64(routes.count), l) }
        }
        let flags = Array(answer)
        return routes.indices.map { $0 < flags.count && flags[$0] != 0 }
    }

    /// What the search does next: `.enough`, `.nextFlavour`, `.detour`, or
    /// stops with a reason.
    enum Step: Equatable {
        case enough, nextFlavour, detour
        case searchedOut, budgetSpent
    }

    static func next(legalCount: Int, extraUsed: Int, flavoursLeft: Int, dryStreak: Int) -> Step {
        switch flows_rv_next(
            Int64(legalCount), Int64(extraUsed), Int64(flavoursLeft), Int64(dryStreak))
        {
        case 0: return .enough
        case 1: return .nextFlavour
        case 2: return .detour
        case 101: return .budgetSpent
        default: return .searchedOut
        }
    }

    /// A point to push the road through, sideways of the midpoint; nil when
    /// the trip is too short to detour.
    static func via(
        from: CLLocationCoordinate2D, to: CLLocationCoordinate2D, attempt: Int, seed: Int
    ) -> CLLocationCoordinate2D? {
        let v = Array(
            flows_rv_via(
                from.latitude, from.longitude, to.latitude, to.longitude,
                Int64(attempt), Int64(seed)))
        guard v.count >= 2, v[0].isFinite, v[1].isFinite else { return nil }
        return CLLocationCoordinate2D(latitude: v[0], longitude: v[1])
    }

    /// A point beside the windy stretch to push a road through, so it goes
    /// around the wind; nil when the rule gives none (no windy point, or the
    /// tries are used up). The rule is Rust's (`route_variety::wind_via`).
    static func windVia(
        from: CLLocationCoordinate2D, to: CLLocationCoordinate2D,
        windy: [CLLocationCoordinate2D], attempt: Int
    ) -> CLLocationCoordinate2D? {
        // Nothing windy: nothing to send across.
        guard !windy.isEmpty else { return nil }
        let flat = windy.flatMap { [$0.latitude, $0.longitude] }
        let v = Array(
            flat.lent {
                flows_rv_wind_via(
                    from.latitude, from.longitude, to.latitude, to.longitude, $0, Int64(attempt))
            })
        guard v.count >= 2, v[0].isFinite, v[1].isFinite else { return nil }
        return CLLocationCoordinate2D(latitude: v[0], longitude: v[1])
    }

    /// The tries the wind search makes (`route_variety::WIND_TRIES`).
    static let windTries = 4

    /// One sentence on why fewer than three drive routes are shown; nil when
    /// there are enough.
    static func reason(shown: Int, step: Step) -> String? {
        guard shown < want else { return nil }
        switch step {
        case .searchedOut:
            return shown == 1
                ? "Only one road fits your vehicle here."
                : "Only \(shown) roads fit your vehicle here."
        case .budgetSpent:
            return "Found \(shown) that fit your vehicle. Searching further took too long."
        default:
            return shown == 1
                ? "Only one road was found." : "Only \(shown) roads were found."
        }
    }
}

/// One line of printed directions.
struct PrintStep: Equatable, Sendable {
    let text: String
    let miles: Double
}

extension PlannedRoute {
    /// The lines to draw for this road, in order (head, then any tail).
    var drawPolylines: [MKPolyline] {
        var lines = [route.polyline]
        lines.append(contentsOf: tails.map { $0.route.polyline })
        return lines
    }

    /// The steps of the directions, head then tail: each step's points and
    /// its words. The words name the road a step is on, which is how the
    /// bridge table tells a bridge the road crosses from one it runs under.
    var directionSteps: [(points: [CLLocationCoordinate2D], words: String)] {
        ([route] + tails.map(\.route)).flatMap(\.steps).map {
            (points: $0.polyline.coordinateList, words: $0.instructions)
        }
    }

    /// Every point of the road, lat then lon, head then tail.
    var flatCoordinates: [Double] {
        var out: [Double] = []
        for line in drawPolylines {
            for c in line.coordinateList {
                out.append(c.latitude)
                out.append(c.longitude)
            }
        }
        return out
    }

    /// The road's own words for each step, exactly as MapKit wrote them
    /// (no speech rewrite). Steps with no words are left out.
    var printableSteps: [PrintStep] {
        var steps: [PrintStep] = []
        var all = route.steps
        for t in tails { all += t.route.steps }
        for s in all where !s.instructions.isEmpty {
            steps.append(PrintStep(text: s.instructions, miles: s.distance / 1609.344))
        }
        return steps
    }

    /// The point `mile` miles along the road and the way it faces there;
    /// nil when the mile is off the road.
    func point(atMile mile: Double) -> (coordinate: CLLocationCoordinate2D, bearingDegrees: Double)? {
        let flat = flatCoordinates
        guard flat.count >= 4, mile.isFinite else { return nil }
        let v = Array(flat.lent { flows_rv_point_at_mile($0, Int64(flat.count / 2), mile) })
        guard v.count >= 3, v[0].isFinite, v[1].isFinite else { return nil }
        return (CLLocationCoordinate2D(latitude: v[0], longitude: v[1]), v[2].isFinite ? v[2] : 0)
    }
}

extension PlannedRoute {
    /// The whole road as one line: the head, then the tail when the road is
    /// a detour of two requests. The attribute and weather passes read this.
    var fullPolyline: MKPolyline {
        guard !tails.isEmpty else { return route.polyline }
        return MapLines.line(drawPolylines.flatMap { $0.coordinateList })
    }
}

extension RouteService {
    /// Seconds the detour search may take in all.
    nonisolated static let detourBudgetSeconds = 8.0

    /// T3: when fewer than three roads are on offer, ask for more by pushing
    /// the road through a point beside the middle of the trip (two requests
    /// joined into one road). Only roads of a sane length join the pool. The
    /// answer carries one plain sentence when still fewer than three.
    func addDetours(
        to pool: [PlannedRoute], from: CLLocationCoordinate2D, fromName: String,
        to: CLLocationCoordinate2D, toName: String,
        legal: (([PlannedRoute]) -> [Bool])? = nil
    ) async -> (routes: [PlannedRoute], notice: String?) {
        var all = pool
        guard let fastest = pool.map(\.eta).min() else { return (pool, nil) }
        // Roads that pass the driver's filters count, not every road found.
        func legalCount(_ roads: [PlannedRoute]) -> Int {
            legal.map { $0(roads).filter { $0 }.count } ?? roads.count
        }
        var seen = Set(all.map { Self.dedupeKey($0.route) + "|\($0.tails.count)" })
        var extra = 0
        var dry = 0
        var attempt = 0
        let began = Date()
        var step = RouteVariety.next(legalCount: legalCount(all), extraUsed: 0, flavoursLeft: 0, dryStreak: 0)
        while step == .detour {
            if Date().timeIntervalSince(began) >= Self.detourBudgetSeconds {
                step = .budgetSpent
                break
            }
            guard let via = RouteVariety.via(from: from, to: to, attempt: attempt, seed: 0) else {
                step = .searchedOut
                break
            }
            attempt += 1
            extra += 1
            if let joined = await detour(
                from: from, via: via, to: to, fromName: fromName, toName: toName),
                joined.eta <= fastest * 1.6,
                // A detour whose point lies on a road already on offer comes
                // back as that same road: the list showed "88 min, 80 mi via
                // I-94 E" twice, both marked Shortest.
                !all.contains(where: {
                    Self.sameRoad(
                        meters: joined.distanceMeters, seconds: joined.eta,
                        asMeters: $0.distanceMeters, seconds: $0.eta)
                }),
                seen.insert(Self.dedupeKey(joined.route) + "|1").inserted
            {
                all.append(joined)
                dry = 0
            } else {
                dry += 1
            }
            step = RouteVariety.next(
                legalCount: legalCount(all), extraUsed: extra, flavoursLeft: 0, dryStreak: dry)
        }
        FlowsDiag.log(.info, "plan", "detours: \(all.count - pool.count) added, \(extra) asked")
        let notice = RouteVariety.reason(shown: all.count, step: step)
        return (all.sorted { $0.eta < $1.eta }, notice)
    }

    /// No high winds is on and every road found is windy: ask for roads that
    /// go around the windy stretch, each through a point beside it (left,
    /// right, then further out). Only new roads of a sane length come back
    /// (at most twice the fastest); the caller scores them, and the calm
    /// ones pass the filter.
    func windDetours(
        pool: [PlannedRoute], windy: [CLLocationCoordinate2D],
        from: CLLocationCoordinate2D, fromName: String,
        to: CLLocationCoordinate2D, toName: String
    ) async -> [PlannedRoute] {
        guard let fastest = pool.map(\.eta).min() else { return [] }
        var found: [PlannedRoute] = []
        let began = Date()
        for attempt in 0..<RouteVariety.windTries {
            guard Date().timeIntervalSince(began) < Self.detourBudgetSeconds * 2,
                let via = RouteVariety.windVia(from: from, to: to, windy: windy, attempt: attempt)
            else { break }
            guard
                var joined = await detour(
                    from: from, via: via, to: to, fromName: fromName, toName: toName),
                joined.eta <= fastest * 2,
                !(pool + found).contains(where: {
                    Self.sameRoad(
                        meters: joined.distanceMeters, seconds: joined.eta,
                        asMeters: $0.distanceMeters, seconds: $0.eta)
                })
            else { continue }
            joined.aroundWind = true
            found.append(joined)
        }
        FlowsDiag.log(.info, "plan", "wind detours: \(found.count) found")
        return found
    }

    /// No road is calm: one road that takes local roads only through the
    /// windy stretch and the fast road before and after it (owner,
    /// 2026-11-17). Up to three requests joined in driving order; a stretch
    /// that starts at the trip's start, or ends at its end, has no fast part
    /// on that side. nil when a part does not answer.
    func localThroughWind(
        stretch: (start: CLLocationCoordinate2D, end: CLLocationCoordinate2D),
        from: CLLocationCoordinate2D, fromName: String,
        to: CLLocationCoordinate2D, toName: String
    ) async -> PlannedRoute? {
        func near(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Bool {
            CLLocation(latitude: a.latitude, longitude: a.longitude)
                .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude)) < 2_000
        }
        guard !near(stretch.start, stretch.end) else { return nil }
        @Sendable func request(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D, local: Bool)
            -> MKDirections.Request
        {
            let r = MKDirections.Request()
            r.source = MKMapItem(placemark: MKPlacemark(coordinate: a))
            r.destination = MKMapItem(placemark: MKPlacemark(coordinate: b))
            r.transportType = .automobile
            r.departureDate = Date()
            if local { r.highwayPreference = .avoid }
            return r
        }
        var hops: [(a: CLLocationCoordinate2D, b: CLLocationCoordinate2D, local: Bool)] = []
        let headStart = near(from, stretch.start) ? from : stretch.start
        let tailEnd = near(stretch.end, to) ? to : stretch.end
        if !near(from, headStart) { hops.append((from, headStart, false)) }
        hops.append((headStart, tailEnd, true))
        if !near(tailEnd, to) { hops.append((tailEnd, to, false)) }
        var answers: [SharedMapRoute?] = Array(repeating: nil, count: hops.count)
        await withTaskGroup(of: (Int, SharedMapRoute?).self) { group in
            for (i, hop) in hops.enumerated() {
                group.addTask {
                    let got = await Self.calculate(
                        { request(hop.a, hop.b, local: hop.local) },
                        seconds: Deadline.otherDirectionsSeconds)
                    return (i, got?.first)
                }
            }
            for await (i, answer) in group { answers[i] = answer }
        }
        let parts = answers.compactMap { $0 }
        guard parts.count == hops.count, let head = parts.first else { return nil }
        var joined = PlannedRoute(
            route: head.route, sourceName: fromName, destinationName: toName, planKind: .standard)
        joined.tails = Array(parts.dropFirst())
        joined.windLocal = true
        return joined
    }

    /// Two roads as long as each other (within a quarter mile) and as slow
    /// (within two minutes) are one road to the driver: the cards for them
    /// read the same.
    nonisolated static func sameRoad(
        meters a: Double, seconds etaA: TimeInterval,
        asMeters b: Double, seconds etaB: TimeInterval
    ) -> Bool {
        abs(a - b) <= 400 && abs(etaA - etaB) <= 120
    }

    /// Two requests, start to the point and the point to the end, run
    /// together and joined. nil when either does not answer.
    private func detour(
        from: CLLocationCoordinate2D, via: CLLocationCoordinate2D, to: CLLocationCoordinate2D,
        fromName: String, toName: String
    ) async -> PlannedRoute? {
        @Sendable func request(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D)
            -> MKDirections.Request
        {
            let r = MKDirections.Request()
            r.source = MKMapItem(placemark: MKPlacemark(coordinate: a))
            r.destination = MKMapItem(placemark: MKPlacemark(coordinate: b))
            r.transportType = .automobile
            r.departureDate = Date()
            return r
        }
        async let first = Self.calculate(
            { request(from, via) }, seconds: Deadline.otherDirectionsSeconds)
        async let second = Self.calculate(
            { request(via, to) }, seconds: Deadline.otherDirectionsSeconds)
        guard let head = await first?.first, let rest = await second?.first else { return nil }
        var joined = PlannedRoute(
            route: head.route, sourceName: fromName, destinationName: toName, planKind: .standard)
        joined.tail = rest
        return joined
    }

    /// The most stops FLOWS plans through on the route screen.
    static let maxPlannedStops = 5

    /// One stop on the way (the one-stop case of `planThrough`).
    func planVia(
        from: CLLocationCoordinate2D, fromName: String,
        via: CLLocationCoordinate2D, to: CLLocationCoordinate2D, toName: String
    ) async throws -> [PlannedRoute] {
        try await planThrough(
            from: from, fromName: fromName, via: [(via, "Stop")], to: to, toName: toName)
    }

    /// The stops the driver asked for on the way, in driving order: every
    /// hop (start to the first stop, stop to stop, last stop to the end) is
    /// asked with alternates, all at once, then joined hop by hop (best with
    /// best, up to three roads) as head and tails. Throws when any hop has no
    /// road, so a stop with no road to it never plans silently without it.
    func planThrough(
        from: CLLocationCoordinate2D, fromName: String,
        via: [(coordinate: CLLocationCoordinate2D, name: String)],
        to: CLLocationCoordinate2D, toName: String
    ) async throws -> [PlannedRoute] {
        guard !via.isEmpty, via.count <= Self.maxPlannedStops else { throw RouteError.noRoute }
        isPlanning = true
        defer { isPlanning = false }
        @Sendable func request(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D)
            -> MKDirections.Request
        {
            let r = MKDirections.Request()
            r.source = MKMapItem(placemark: MKPlacemark(coordinate: a))
            r.destination = MKMapItem(placemark: MKPlacemark(coordinate: b))
            r.transportType = .automobile
            r.requestsAlternateRoutes = true
            r.departureDate = Date()
            return r
        }
        let points = [from] + via.map(\.coordinate) + [to]
        var hops: [[SharedMapRoute]?] = Array(repeating: nil, count: points.count - 1)
        await withTaskGroup(of: (Int, [SharedMapRoute]?).self) { group in
            for i in 0..<(points.count - 1) {
                let a = points[i]
                let b = points[i + 1]
                group.addTask {
                    (i, await Self.calculate({ request(a, b) }, seconds: Deadline.otherDirectionsSeconds))
                }
            }
            for await (i, answer) in group { hops[i] = answer }
        }
        var answered: [[SharedMapRoute]] = []
        for hop in hops {
            guard let hop else { throw RouteError.tookTooLong }
            answered.append(hop)
        }
        let pairs = min(answered.map(\.count).min() ?? 0, RouteVariety.want)
        guard pairs > 0 else { throw RouteError.noRoute }
        return (0..<pairs).map { i in
            var joined = PlannedRoute(
                route: answered[0][i].route, sourceName: fromName, destinationName: toName,
                planKind: .standard)
            joined.tails = answered.dropFirst().map { $0[i] }
            joined.stopsAtJoints = true
            return joined
        }
    }

    /// "Stop near La Crosse" for a point the driver tapped on the map: the
    /// nearest town by reverse geocoding, under a time limit. Without an
    /// answer the name is "Stop on the way", never a pair of numbers.
    func stopName(near coordinate: CLLocationCoordinate2D) async -> String {
        let found = await Deadline.race(Deadline.geocodeSeconds) { () -> String? in
            // A fresh geocoder per call, as `geocode` does.
            let marks = try? await CLGeocoder().reverseGeocodeLocation(
                CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude))
            guard let pm = marks?.first else { return nil }
            return pm.locality ?? pm.subAdministrativeArea ?? pm.administrativeArea
        }
        if let town = found ?? nil, !town.isEmpty { return "Stop near \(town)" }
        return "Stop on the way"
    }
}
