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

/// LIVE, KEYLESS North-America-wide sources for the risk families the WI
/// export couldn't cover on its own — important safety information, so each
/// family now has a real feed (all probed live before shipping):
///   * fire     — NOAA HMS satellite fire hotspots (GOES; US+CA+MX) PLUS the
///                interagency WFIGS active-perimeter polygons (you're IN or
///                near a mapped fire, not just downwind of a hotspot).
///   * qpf_flood— live NWS/NWPS river gauges: real observed flood category
///                (action/minor/moderate/major) on top of precip probability.
///   * air      — Open-Meteo air quality (US AQI / PM2.5, global grid)
///   * radiation— Open-Meteo UV index PLUS NOAA SWPC space weather (the solar
///                radiation-storm S-scale and geomagnetic G-scale) — the
///                geophysical end the UV number can't see. Radiological
///                EMERGENCIES additionally arrive as CAP alerts.
///   * seismic  — USGS earthquake feed (M3+, bounded to NA)
///   * volcanic — USGS HANS elevated-volcano alert levels (US live status,
///                joined to a NA/Central-America volcano coordinate table).
///   * avalanche— Avalanche.org (US danger polygons) + Avalanche Canada
///                (per-region bulletins) EAWS 1–5 danger ratings.
///   * tropical — NHC active-storm positions + intensity.
///   * tsunami  — NWS Tsunami Warning Centers (NTWC + PTWC) CAP feeds.
///   * convective— SPC Day-1 categorical severe-weather outlook polygons.
/// The score MAPPINGS are pure (HazardFeedScores) and pinned by FLOWSTests;
/// this actor does the fetching/caching.
/// The live feeds' scores, computed in rust/flows-core (hazard_feeds.rs) and
/// called through rust/flows-bridge. Points cross as parallel latitude and
/// longitude lists, rings as one flat pair with their lengths in front, and
/// text as a joined list; an empty feed never crosses — it scores 0 here, as
/// the original did. Pinned to the original by
/// rust/flows-bridge/tests/fixtures/swift_hazard_feeds_oracle.tsv.
enum HazardFeedScores {
    typealias Point = CLLocationCoordinate2D

    /// US AQI → 0…1 risk (EPA category edges: 50/100/150/200/300).
    static func airScore(usAQI: Double) -> Double { flows_hazard_air_score(usAQI) }

    /// UV index → 0…1 (WHO bands: 3 moderate, 6 high, 8 very high, 11 extreme).
    static func uvScore(index: Double) -> Double { flows_hazard_uv_score(index) }

    /// Fire hotspots near a point → 0…1: the strongest nearby detection by
    /// distance (30 km reach) and radiative power — never a noisy-OR, which a
    /// swarm of correlated pixels saturated.
    static func fireScore(
        hotspots: [(lat: Double, lon: Double, frp: Double)],
        at point: Point
    ) -> Double {
        guard !hotspots.isEmpty else { return 0 }
        return three(hotspots.map { $0.lat }, hotspots.map { $0.lon }, hotspots.map { $0.frp }) {
            flows_hazard_fire_score($0, $1, $2, point.latitude, point.longitude)
        }
    }

    /// Recent quakes near a point → 0…1: magnitude past M3, decayed by
    /// distance (150 km) and age (24 h).
    static func seismicScore(
        quakes: [(lat: Double, lon: Double, magnitude: Double, ageHours: Double)],
        at point: Point
    ) -> Double {
        guard !quakes.isEmpty else { return 0 }
        let ages = quakes.map { $0.ageHours }
        return three(quakes.map { $0.lat }, quakes.map { $0.lon }, quakes.map { $0.magnitude }) { la, lo, mag in
            ages.lent { flows_hazard_seismic_score(la, lo, mag, $0, point.latitude, point.longitude) }
        }
    }

    /// Ray-cast point-in-polygon (ring is a closed lon/lat outline). Raw
    /// longitude arithmetic, so a ring straddling the antimeridian would test
    /// wrong — every feed's polygons are queried within a NA bounding box.
    static func pointInPolygon(_ p: Point, _ ring: [Point]) -> Bool {
        guard ring.count >= 3 else { return false }
        return two(ring.map { $0.latitude }, ring.map { $0.longitude }) {
            flows_hazard_point_in_polygon($0, $1, p.latitude, p.longitude)
        }
    }

    /// Active fire perimeters near a point → 0…1: inside a mapped fire is 1.0;
    /// a 12 km buffer ramps down for the smoke/evacuation fringe, measured to
    /// the nearest EDGE.
    static func firePerimeterScore(perimeters: [[Point]], at point: Point) -> Double {
        guard !perimeters.isEmpty else { return 0 }
        let flat = flatten(perimeters)
        return flat.lens.lent { lens in
            two(flat.lats, flat.lons) {
                flows_hazard_fire_perimeter_score(lens, $0, $1, point.latitude, point.longitude)
            }
        }
    }

    /// Meters from a point to the nearest of some rings: 0 inside one, else
    /// to the nearest EDGE. nil when no ring has three points. A warning
    /// area is reached at its edge, not at the check point inside it.
    static func metersToRings(_ rings: [[Point]], from point: Point) -> Double? {
        let usable = rings.filter { $0.count >= 3 }
        guard !usable.isEmpty else { return nil }
        let flat = flatten(usable)
        let d = flat.lens.lent { lens in
            two(flat.lats, flat.lons) { flows_hazard_meters_to_rings(lens, $0, $1, point.latitude, point.longitude) }
        }
        return d.isFinite ? d : nil
    }

    /// NWPS observed flood category → 0…1.
    static func floodCategoryScore(_ category: String) -> Double { flows_hazard_flood_category_score(category) }

    /// Nearest gauge at/above flood stage within ~20 km → category × proximity.
    static func floodGaugeScore(
        gauges: [(lat: Double, lon: Double, category: String)],
        at point: Point
    ) -> Double {
        guard !gauges.isEmpty else { return 0 }
        return two(gauges.map { $0.lat }, gauges.map { $0.lon }) {
            flows_hazard_flood_gauge_score($0, $1, joined(gauges.map { $0.category }), point.latitude, point.longitude)
        }
    }

    /// Flood gauges laid out once for many points (route scoring reads the
    /// same gauges at every corridor sample). Only gauges at or above flood
    /// stage are kept: the scorer skips every gauge whose category scores
    /// zero or not-a-number, so the answers are the same as the plain list's.
    struct PreparedGauges: Sendable {
        let lats: [Double]
        let lons: [Double]
        let categories: String

        init(_ gauges: [(lat: Double, lon: Double, category: String)]) {
            let flooding = gauges.filter { HazardFeedScores.floodCategoryScore($0.category) > 0 }
            lats = flooding.map { $0.lat }
            lons = flooding.map { $0.lon }
            categories = HazardFeedScores.joined(flooding.map { $0.category })
        }
    }

    /// Points laid out once for many queries (closures, mapped water).
    struct PreparedPoints: Sendable {
        let lats: [Double]
        let lons: [Double]

        init(_ points: [(lat: Double, lon: Double)]) {
            lats = points.map { $0.lat }
            lons = points.map { $0.lon }
        }

        init(_ points: [Point]) {
            lats = points.map { $0.latitude }
            lons = points.map { $0.longitude }
        }
    }

    /// `floodGaugeScore(gauges:at:)` over gauges laid out once.
    static func floodGaugeScore(prepared gauges: PreparedGauges, at point: Point) -> Double {
        guard !gauges.lats.isEmpty else { return 0 }
        return two(gauges.lats, gauges.lons) {
            flows_hazard_flood_gauge_score($0, $1, gauges.categories, point.latitude, point.longitude)
        }
    }

    /// `waterProximityScore(waterPoints:at:)` over points laid out once.
    static func waterProximityScore(prepared water: PreparedPoints, at point: Point) -> Double {
        guard !water.lats.isEmpty else { return 0 }
        return two(water.lats, water.lons) {
            flows_hazard_water_proximity_score($0, $1, point.latitude, point.longitude)
        }
    }

    /// Whether a route DRIVES a road its state reports fully closed — a
    /// flooded road among them: runs along the closed line, the way it is
    /// closed (hazard_feeds.rs `route_runs_along_closure`). Crossing a closed
    /// street, or the open carriageway beside a closed one, is not through
    /// it. FLOWS never offers such a route.
    static func routeThroughClosure(
        _ route: [CLLocationCoordinate2D],
        closures: [LiveHazardFeedFetcher.ClosedRoad]
    ) -> Bool {
        let roads = closures.filter { !$0.line.isEmpty }
        // swift-bridge must never see an empty buffer.
        guard !route.isEmpty, !roads.isEmpty else { return false }
        let rLats = route.map(\.latitude)
        let rLons = route.map(\.longitude)
        let cLats = roads.flatMap { $0.line.map(\.lat) }
        let cLons = roads.flatMap { $0.line.map(\.lon) }
        let lens = roads.map { Int64($0.line.count) }
        let directed = roads.map { UInt8($0.directed ? 1 : 0) }
        return two(rLats, rLons) { ra, ro in
            two(cLats, cLons) { ca, co in
                lens.lent { l in
                    directed.lent { d in
                        flows_hazard_route_through_closure(ra, ro, ca, co, l, d)
                    }
                }
            }
        }
    }

    /// `closureScore(closures:at:)` over closures laid out once.
    static func closureScore(prepared closures: PreparedPoints, at point: Point) -> Double {
        guard !closures.lats.isEmpty else { return 0 }
        return two(closures.lats, closures.lons) {
            flows_hazard_closure_score($0, $1, point.latitude, point.longitude)
        }
    }

    /// Topographic flood evidence: 1 at a corridor sample with mapped water
    /// nearby, tapering to 0 by ~6 km.
    static func waterProximityScore(waterPoints: [Point], at point: Point) -> Double {
        guard !waterPoints.isEmpty else { return 0 }
        return two(waterPoints.map { $0.latitude }, waterPoints.map { $0.longitude }) {
            flows_hazard_water_proximity_score($0, $1, point.latitude, point.longitude)
        }
    }

    /// A single NOAA space-weather scale (0…5) → 0…1.
    static func spaceWeatherScore(scale: Int) -> Double { flows_hazard_space_weather_score(Int64(scale)) }

    /// Radiation-family contribution from space weather: the S scale at full
    /// weight, the G scale weighted toward the poles.
    static func radiationSpaceWeatherScore(sScale: Int, gScale: Int, latitude: Double) -> Double {
        flows_hazard_radiation_space_weather_score(Int64(sScale), Int64(gScale), latitude)
    }

    /// USGS volcano alert level → 0…1 (ADVISORY green, WATCH yellow, WARNING red).
    static func volcanoAlertScore(_ level: String) -> Double { flows_hazard_volcano_alert_score(level) }

    /// Nearest elevated volcano within ~80 km → level × proximity.
    static func volcanicScore(
        volcanoes: [(lat: Double, lon: Double, level: String)],
        at point: Point
    ) -> Double {
        guard !volcanoes.isEmpty else { return 0 }
        return two(volcanoes.map { $0.lat }, volcanoes.map { $0.lon }) {
            flows_hazard_volcanic_score($0, $1, joined(volcanoes.map { $0.level }), point.latitude, point.longitude)
        }
    }

    /// EAWS danger rating → 0…1 (3 = yellow, 4 = red).
    static func avalancheRatingScore(_ rating: Int) -> Double { flows_hazard_avalanche_rating_score(Int64(rating)) }

    /// Danger rating of the forecast zone the point falls inside → 0…1.
    static func avalancheScore(
        zones: [(rings: [[Point]], rating: Int)],
        at point: Point
    ) -> Double {
        guard !zones.isEmpty else { return 0 }
        let counts = zones.map { Int64($0.rings.count) }
        let ratings = zones.map { Int64($0.rating) }
        let flat = flatten(zones.flatMap { $0.rings })
        return counts.lent { zc in
            ratings.lent { rt in
                flat.lens.lent { lens in
                    two(flat.lats, flat.lons) {
                        flows_hazard_avalanche_score(zc, rt, lens, $0, $1, point.latitude, point.longitude)
                    }
                }
            }
        }
    }

    /// Max sustained wind (knots) → 0…1, banded to driving danger.
    static func tropicalIntensityScore(maxWindKt: Double) -> Double { flows_hazard_tropical_intensity_score(maxWindKt) }

    /// Nearest active storm, with a hazard radius that grows with intensity.
    static func tropicalScore(
        storms: [(lat: Double, lon: Double, maxWindKt: Double)],
        at point: Point
    ) -> Double {
        guard !storms.isEmpty else { return 0 }
        return three(storms.map { $0.lat }, storms.map { $0.lon }, storms.map { $0.maxWindKt }) {
            flows_hazard_tropical_score($0, $1, $2, point.latitude, point.longitude)
        }
    }

    /// Tsunami product level word → 0…1 (watch yellow, advisory high yellow, warning red).
    static func tsunamiLevelScore(_ level: String) -> Double { flows_hazard_tsunami_level_score(level) }

    /// Active tsunami warning/watch near the event epicenter → level × proximity.
    static func tsunamiScore(
        events: [(lat: Double, lon: Double, level: String)],
        at point: Point
    ) -> Double {
        guard !events.isEmpty else { return 0 }
        return two(events.map { $0.lat }, events.map { $0.lon }) {
            flows_hazard_tsunami_score($0, $1, joined(events.map { $0.level }), point.latitude, point.longitude)
        }
    }

    /// SPC categorical outlook `dn` code → 0…1 (SLGT yellow, MDT/HIGH red).
    static func spcCategoricalScore(dn: Int) -> Double { flows_hazard_spc_categorical_score(Int64(dn)) }

    /// Highest score among outlook polygons the point falls inside.
    static func outlookScore(
        zones: [(rings: [[Point]], score: Double)],
        at point: Point
    ) -> Double {
        guard !zones.isEmpty else { return 0 }
        let counts = zones.map { Int64($0.rings.count) }
        let scores = zones.map { $0.score }
        let flat = flatten(zones.flatMap { $0.rings })
        return counts.lent { zc in
            scores.lent { sc in
                flat.lens.lent { lens in
                    two(flat.lats, flat.lons) {
                        flows_hazard_outlook_score(zc, sc, lens, $0, $1, point.latitude, point.longitude)
                    }
                }
            }
        }
    }

    /// DOT-reported road closure near a point → 0…1: 1.0 within 300 m of a
    /// full closure, ramping to 0 at 2 km.
    static func closureScore(closures: [(lat: Double, lon: Double)], at point: Point) -> Double {
        guard !closures.isEmpty else { return 0 }
        return two(closures.map { $0.lat }, closures.map { $0.lon }) {
            flows_hazard_closure_score($0, $1, point.latitude, point.longitude)
        }
    }

    // MARK: crossing helpers

    /// Rings as the bridge reads them: lengths in front, then one flat pair
    /// of lists. A ring list with no points at all carries one placeholder
    /// point the lengths never reach, because an empty buffer must not cross.
    static func flatten(_ rings: [[Point]]) -> (lens: [Int64], lats: [Double], lons: [Double]) {
        var lats: [Double] = []
        var lons: [Double] = []
        for ring in rings {
            for c in ring {
                lats.append(c.latitude)
                lons.append(c.longitude)
            }
        }
        if lats.isEmpty {
            lats = [0]
            lons = [0]
        }
        return (rings.isEmpty ? [0] : rings.map { Int64($0.count) }, lats, lons)
    }

    /// Text lists cross joined by U+001F.
    static func joined(_ texts: [String]) -> String { texts.joined(separator: "\u{1F}") }

    static func two<R>(
        _ a: [Double], _ b: [Double],
        _ body: (RustLoan<Double>, RustLoan<Double>) -> R
    ) -> R {
        a.lent { x in b.lent { y in body(x, y) } }
    }

    static func three<R>(
        _ a: [Double], _ b: [Double], _ c: [Double],
        _ body: (RustLoan<Double>, RustLoan<Double>, RustLoan<Double>) -> R
    ) -> R {
        a.lent { x in b.lent { y in c.lent { z in body(x, y, z) } } }
    }
}

/// Which Overpass mirror answered last. The ladder starts there, so one
/// dead host is not waited on again by every lookup (seen 2026-11-16: two
/// of three hosts down made each answer seventeen seconds late).
actor OverpassLadder {
    static let shared = OverpassLadder()
    private var first = 0

    /// The mirrors in the order to try them: the last good one first.
    func order(_ count: Int) -> [Int] {
        guard count > 0 else { return [] }
        return (0..<count).map { ($0 + first) % count }
    }

    func answered(_ index: Int) { first = index }
}

/// Fetch + cache layer for the live feeds (viewport-scoped, polite TTLs).
actor LiveHazardFeedFetcher {
    static let shared = LiveHazardFeedFetcher()

    /// The refresh of one feed that is under way, so callers that arrive
    /// while it runs wait for it instead of each fetching the same file: the
    /// alternates of one plan scored together asked every global feed once
    /// apiece on a cold start.
    private final class Flight<T: Sendable> {
        var task: Task<T, Never>?
    }

    private func joined<T: Sendable>(
        _ flight: Flight<T>, _ work: @escaping @Sendable () async -> T
    ) async -> T {
        if let running = flight.task { return await running.value }
        let task = Task { await work() }
        flight.task = task
        let out = await task.value
        flight.task = nil
        return out
    }

    /// A failed refresh waits this long before the next try, so a feed that
    /// is down costs its timeout once, not on every plan and sweep. Stale
    /// data (or nothing) is what the feed answers meanwhile, as before.
    private static let retryAfterFailure: TimeInterval = 90

    /// The fetched-at stamp that puts the next try `retryAfterFailure` from
    /// now, whatever the feed's own TTL. `ttl` is the base the freshness
    /// check stretches (AdaptiveTuning), so the same stretch is taken here:
    /// on the base alone, Low Power or a warm phone made a feed that failed
    /// once wait half an hour, not 90 seconds.
    private static func failedStamp(ttl: TimeInterval) -> Date {
        Date().addingTimeInterval(-max(AdaptiveTuning.shared.ttl(ttl) - retryAfterFailure, 0))
    }

    // MARK: fire — NOAA HMS hotspots (one NA-wide file, 30-min TTL)

    private var fireHotspots: [(lat: Double, lon: Double, frp: Double)] = []
    private var fireFetched = Date.distantPast
    private var fireInFlight: Task<[(lat: Double, lon: Double, frp: Double)], Never>?

    func hotspots() async -> [(lat: Double, lon: Double, frp: Double)] {
        if Date().timeIntervalSince(fireFetched) < AdaptiveTuning.shared.ttl(1800) { return fireHotspots }
        if let inFlight = fireInFlight { return await inFlight.value }
        let task = Task<[(lat: Double, lon: Double, frp: Double)], Never> {
            // Today's file plus the part of yesterday's inside the last 24
            // hours. Today's file alone used to win as soon as it held one
            // row: just after UTC midnight (evening in the US) that dropped
            // every fire seen that afternoon.
            var utc = Calendar(identifier: .gregorian)
            utc.timeZone = TimeZone(identifier: "UTC") ?? .current
            let nowParts = utc.dateComponents([.hour, .minute], from: Date())
            let nowHHMM = (nowParts.hour ?? 0) * 100 + (nowParts.minute ?? 0)
            var merged: [(Double, Double, Double)] = []
            var gotToday = false
            let fmt = DateFormatter()
            fmt.dateFormat = "yyyyMMdd"
            fmt.timeZone = TimeZone(identifier: "UTC")
            let ymFmt = DateFormatter()
            ymFmt.dateFormat = "yyyy/MM"
            ymFmt.timeZone = TimeZone(identifier: "UTC")
            for (index, dayOffset) in [0.0, -86_400].enumerated() {
                let day = Date().addingTimeInterval(dayOffset)
                let url =
                    "https://satepsanone.nesdis.noaa.gov/pub/FIRE/web/HMS/"
                    + "Fire_Points/Text/\(ymFmt.string(from: day))/hms_fire\(fmt.string(from: day)).txt"
                guard let u = URL(string: url),
                    let (data, resp) = try? await ThrottledNet.fetch(u),
                    (resp as? HTTPURLResponse)?.statusCode == 200,
                    let text = String(data: data, encoding: .utf8)
                else { continue }
                var out: [(Double, Double, Double)] = []
                for line in text.split(separator: "\n").dropFirst() {
                    let cols = line.split(separator: ",").map {
                        $0.trimmingCharacters(in: .whitespaces)
                    }
                    guard cols.count >= 8, let lon = Double(cols[0]),
                        let lat = Double(cols[1]), let frp = Double(cols[7])
                    else { continue }
                    // Column 3 is the UTC time seen, HHMM. With today's file in
                    // hand, yesterday's rows older than 24 hours are left out.
                    if index == 1, gotToday, let seen = Int(cols[3]), seen < nowHHMM { continue }
                    out.append((lat, lon, frp))
                }
                if index == 0 { gotToday = true }
                merged += out
            }
            return merged
        }
        fireInFlight = task
        let result = await task.value
        if !result.isEmpty || fireHotspots.isEmpty {
            fireHotspots = result
            fireFetched =
                result.isEmpty
                ? Date().addingTimeInterval(-1800 + 300) : Date()  // 5-min retry on failure
        }
        fireInFlight = nil
        return fireHotspots
    }

    // MARK: seismic — USGS M3+ last 24 h over NA (5-min TTL)

    private var quakes: [(lat: Double, lon: Double, magnitude: Double, ageHours: Double)] = []
    private var quakesFetched = Date.distantPast

    func recentQuakes() async -> [(lat: Double, lon: Double, magnitude: Double, ageHours: Double)] {
        await joined(recentQuakesFlight) { await self.loadRecentQuakes() }
    }
    private let recentQuakesFlight = Flight<[(lat: Double, lon: Double, magnitude: Double, ageHours: Double)]>()

    private func loadRecentQuakes() async -> [(lat: Double, lon: Double, magnitude: Double, ageHours: Double)] {
        if Date().timeIntervalSince(quakesFetched) < AdaptiveTuning.shared.ttl(300) { return quakes }
        let url =
            "https://earthquake.usgs.gov/fdsnws/event/1/query?format=geojson"
            + "&starttime=\(ISO8601DateFormatter().string(from: Date().addingTimeInterval(-86_400)))"
            + "&minmagnitude=3&minlatitude=14&maxlatitude=72"
            + "&minlongitude=-170&maxlongitude=-50&limit=200"
        guard let u = URL(string: url),
            let (data, resp) = try? await ThrottledNet.fetch(u),
            (resp as? HTTPURLResponse)?.statusCode == 200,
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let features = json["features"] as? [[String: Any]]
        else {
            quakesFetched = Self.failedStamp(ttl: 300)
            return quakes
        }
        let now = Date().timeIntervalSince1970 * 1000
        quakes = features.compactMap { f in
            guard let geo = f["geometry"] as? [String: Any],
                let coords = geo["coordinates"] as? [Double], coords.count >= 2,
                let props = f["properties"] as? [String: Any],
                let mag = props["mag"] as? Double,
                let t = props["time"] as? Double
            else { return nil }
            return (coords[1], coords[0], mag, (now - t) / 3_600_000)
        }
        quakesFetched = Date()
        return quakes
    }

    // MARK: space weather — NOAA SWPC scales (R/S/G), 30-min TTL

    private var spaceWx: (r: Int, s: Int, g: Int) = (0, 0, 0)
    private var spaceWxFetched = Date.distantPast

    /// Current NOAA space-weather scales: radio blackout (R), solar radiation
    /// storm (S), geomagnetic storm (G), each 0…5. One small global JSON.
    func spaceWeather() async -> (r: Int, s: Int, g: Int) {
        await joined(spaceWeatherFlight) { await self.loadSpaceWeather() }
    }
    private let spaceWeatherFlight = Flight<(r: Int, s: Int, g: Int)>()

    private func loadSpaceWeather() async -> (r: Int, s: Int, g: Int) {
        if Date().timeIntervalSince(spaceWxFetched) < AdaptiveTuning.shared.ttl(1800) { return spaceWx }
        guard let u = URL(string: "https://services.swpc.noaa.gov/products/noaa-scales.json"),
            let (data, resp) = try? await ThrottledNet.fetch(u),
            (resp as? HTTPURLResponse)?.statusCode == 200,
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let now = json["0"] as? [String: Any]
        else {
            spaceWxFetched = Self.failedStamp(ttl: 1800)
            return spaceWx
        }
        func scale(_ k: String) -> Int {
            guard let blk = now[k] as? [String: Any],
                let s = blk["Scale"] as? String, let v = Int(s)
            else { return 0 }
            return v
        }
        spaceWx = (scale("R"), scale("S"), scale("G"))
        spaceWxFetched = Date()
        return spaceWx
    }

    // MARK: fire perimeters — WFIGS interagency active polygons, viewport TTL

    /// A box widened outward to the quarter-degree grid, with its cache key.
    static func gridBox(_ minLat: Double, _ minLon: Double, _ maxLat: Double, _ maxLon: Double)
        -> (key: String, minLat: Double, minLon: Double, maxLat: Double, maxLon: Double)
    {
        let a = (minLat * 4).rounded(.down)
        let b = (minLon * 4).rounded(.down)
        let c = (maxLat * 4).rounded(.up)
        let d = (maxLon * 4).rounded(.up)
        return ("\(Int(a))|\(Int(b))|\(Int(c))|\(Int(d))", a / 4, b / 4, c / 4, d / 4)
    }

    private var firePerimCache: [String: (Date, [[CLLocationCoordinate2D]])] = [:]

    /// Active-fire perimeter outlines intersecting a bbox (30-min TTL). Outer
    /// rings only — the score cares about being inside/near, not holes.
    func firePerimeters(
        minLat: Double, minLon: Double, maxLat: Double, maxLon: Double
    ) async -> [[CLLocationCoordinate2D]] {
        // The box is widened to the quarter-degree grid, and that same box is
        // both the cache key and the query. The key used to be rounded while
        // the query used the exact box, so a nearby view could be answered
        // from a box that did not cover it.
        let (key, minLat, minLon, maxLat, maxLon) = Self.gridBox(minLat, minLon, maxLat, maxLon)
        if let c = firePerimCache[key], Date().timeIntervalSince(c.0) < AdaptiveTuning.shared.ttl(1800) { return c.1 }
        // Stale perimeters to fall back on if this refresh fails — a fire
        // does not vanish because one ArcGIS request timed out. Captured
        // before any eviction below.
        let stale = firePerimCache[key]?.1
        let base =
            "https://services3.arcgis.com/T4QMspbfLg3qTGWY/arcgis/rest/services/"
            + "WFIGS_Interagency_Perimeters_Current/FeatureServer/0/query"
        var comps = URLComponents(string: base)
        comps?.queryItems = [
            .init(name: "where", value: "1=1"),
            .init(name: "geometry", value: "\(minLon),\(minLat),\(maxLon),\(maxLat)"),
            .init(name: "geometryType", value: "esriGeometryEnvelope"),
            .init(name: "inSR", value: "4326"),
            .init(name: "spatialRel", value: "esriSpatialRelIntersects"),
            .init(name: "outFields", value: "poly_IncidentName"),
            .init(name: "returnGeometry", value: "true"),
            .init(name: "outSR", value: "4326"),
            .init(name: "f", value: "geojson"),
            // 500, not 60: a fire-season bbox on the West Coast holds more
            // than 60 perimeters, and the one on the route could be cut.
            .init(name: "resultRecordCount", value: "500"),
        ]
        var rings: [[CLLocationCoordinate2D]] = []
        if let u = comps?.url,
            let (data, resp) = try? await ThrottledNet.fetch(u),
            (resp as? HTTPURLResponse)?.statusCode == 200,
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let features = json["features"] as? [[String: Any]]
        {
            func ring(_ raw: [[Double]]) -> [CLLocationCoordinate2D] {
                raw.compactMap {
                    $0.count >= 2
                        ? CLLocationCoordinate2D(latitude: $0[1], longitude: $0[0]) : nil
                }
            }
            for f in features {
                guard let geo = f["geometry"] as? [String: Any],
                    let type = geo["type"] as? String
                else { continue }
                if type == "Polygon", let coords = geo["coordinates"] as? [[[Double]]],
                    let outer = coords.first
                {
                    rings.append(ring(outer))
                } else if type == "MultiPolygon",
                    let polys = geo["coordinates"] as? [[[[Double]]]]
                {
                    for poly in polys where poly.first != nil { rings.append(ring(poly[0])) }
                }
            }
            firePerimCache[key] = (Date(), rings)
            if firePerimCache.count > 40 { CacheEviction.dropOldestHalf(&firePerimCache) { $0.0 } }
            return rings
        }
        // Fetch failed: keep the still-active perimeters rather than
        // reporting "no fire", and hold off the retry a little (the entry
        // is dated so it expires `retryAfterFailure` from now).
        firePerimCache[key] = (Self.failedStamp(ttl: 1800), stale ?? rings)
        return stale ?? rings
    }

    // MARK: flood — NWS/NWPS river gauges at flood stage, viewport TTL

    private var floodCache: [String: (Date, [(lat: Double, lon: Double, category: String)])] = [:]

    /// River gauges in a bbox with their observed flood category (15-min TTL).
    func floodGauges(
        minLat: Double, minLon: Double, maxLat: Double, maxLon: Double
    ) async -> [(lat: Double, lon: Double, category: String)] {
        let (key, minLat, minLon, maxLat, maxLon) = Self.gridBox(minLat, minLon, maxLat, maxLon)
        if let c = floodCache[key], Date().timeIntervalSince(c.0) < AdaptiveTuning.shared.ttl(900) { return c.1 }
        // A gauge at major flood stage is a Red-capable realized primary;
        // keep the last-known readings if this refresh fails.
        let stale = floodCache[key]?.1
        let url =
            "https://api.water.noaa.gov/nwps/v1/gauges?bbox.xmin=\(minLon)"
            + "&bbox.ymin=\(minLat)&bbox.xmax=\(maxLon)&bbox.ymax=\(maxLat)&srid=EPSG_4326"
        var out: [(lat: Double, lon: Double, category: String)] = []
        if let u = URL(string: url),
            let (data, resp) = try? await ThrottledNet.fetch(u),
            (resp as? HTTPURLResponse)?.statusCode == 200,
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let gauges = json["gauges"] as? [[String: Any]]
        {
            for g in gauges {
                guard let lat = g["latitude"] as? Double,
                    let lon = g["longitude"] as? Double,
                    let status = g["status"] as? [String: Any],
                    let obs = status["observed"] as? [String: Any],
                    let cat = obs["floodCategory"] as? String
                else { continue }
                out.append((lat, lon, cat))
            }
            floodCache[key] = (Date(), out)
            if floodCache.count > 40 { CacheEviction.dropOldestHalf(&floodCache) { $0.0 } }
            return out
        }
        floodCache[key] = (Self.failedStamp(ttl: 900), stale ?? out)
        return stale ?? out
    }

    // MARK: hydrography — USGS NHD rivers/lakes proximity (keyless), 24-h TTL

    private var waterCache: [String: (Date, Bool)] = [:]

    /// Of the given corridor sample points, which sit within ~800 m of a mapped
    /// USGS NHD river (flowline) or lake (waterbody)? Static hydrography barely
    /// changes, so a 24-h per-cell cache keeps this to a handful of requests.
    /// This is the TOPOGRAPHIC evidence (rivers/lakes) the flood model gates on,
    /// alongside FEMA zones and live gauges.
    ///
    /// CONCURRENT with a hard deadline: the first cut ran up to 24 lookups
    /// SEQUENTIALLY, which froze route scoring for 30+ seconds whenever the
    /// USGS server was slow. Uncached points now query in parallel and
    /// anything past the deadline resolves as "no evidence" this pass (the
    /// cache fills on later passes; missing evidence only means no flood BUMP,
    /// never missing safety data).
    func waterProximity(near points: [CLLocationCoordinate2D])
        async -> [CLLocationCoordinate2D]
    {
        var out: [CLLocationCoordinate2D] = []
        var uncached: [(String, CLLocationCoordinate2D)] = []
        for p in points {
            let key = "\(Int(p.latitude * 50))|\(Int(p.longitude * 50))"  // ~2 km cells
            if let c = waterCache[key], Date().timeIntervalSince(c.0) < 86_400 {
                if c.1 { out.append(p) }
            } else {
                uncached.append((key, p))
            }
        }
        if !uncached.isEmpty {
            let results = await withTaskGroup(
                of: (String, CLLocationCoordinate2D, Bool?)?.self
            ) { group in
                for (key, p) in uncached {
                    group.addTask { (key, p, await Self.nhdWaterNear(p)) }
                }
                // Deadline watchdog: after 6 s, take what's landed.
                group.addTask {
                    try? await Task.sleep(nanoseconds: 6_000_000_000)
                    return nil
                }
                var done: [(String, CLLocationCoordinate2D, Bool?)] = []
                for await r in group {
                    guard let r else {
                        group.cancelAll()
                        break
                    }  // deadline
                    done.append(r)
                    if done.count == uncached.count {
                        group.cancelAll()
                        break
                    }
                }
                return done
            }
            for (key, p, near) in results {
                // nil = the NHD lookup itself failed — never cache a failure
                // as "no water nearby" (24 h TTL would suppress the flood
                // amplifier beside a real river); the next scoring pass retries.
                guard let near else { continue }
                waterCache[key] = (Date(), near)
                if near { out.append(p) }
            }
        }
        if waterCache.count > 400 { CacheEviction.dropOldestHalf(&waterCache) { $0.0 } }
        return out
    }

    /// One keyless NHD count query: is a river (layer 4) or lake (layer 10)
    /// within 800 m? Small-scale layers keep the query fast at corridor zoom.
    /// nil = the count query failed (unknown); false = NHD confirmed nothing
    /// within range. Callers must not cache nil.
    private static func nhdWaterNear(_ p: CLLocationCoordinate2D) async -> Bool? {
        func count(layer: Int, meters: Int) async -> Int? {
            let base = "https://hydro.nationalmap.gov/arcgis/rest/services/nhd/MapServer/\(layer)/query"
            let q =
                "?geometry=\(p.longitude),\(p.latitude)&geometryType=esriGeometryPoint"
                + "&inSR=4326&spatialRel=esriSpatialRelIntersects&distance=\(meters)"
                + "&units=esriSRUnit_Meter&returnCountOnly=true&f=json"
            guard let u = URL(string: base + q),
                let (data, resp) = try? await ThrottledNet.fetch(u),
                (resp as? HTTPURLResponse)?.statusCode == 200,
                let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                let n = json["count"] as? Int
            else { return nil }
            return n
        }
        guard let rivers = await count(layer: 4, meters: 500) else { return nil }
        if rivers > 0 { return true }  // river/stream
        guard let lakes = await count(layer: 10, meters: 800) else { return nil }
        return lakes > 0  // lake/reservoir
    }

    // MARK: volcanic — USGS HANS elevated volcanoes (US live status), 30-min TTL

    /// Coordinates for the NA + Central-America + Caribbean volcanoes that
    /// realistically go elevated. HANS supplies live US alert LEVELS but not
    /// coordinates, so we join by name; non-US status arrives via CAP alerts.
    private static let volcanoCoords: [String: (Double, Double)] = [
        "kilauea": (19.421, -155.287), "mauna loa": (19.475, -155.608),
        "great sitkin": (52.076, -176.130), "shishaldin": (54.756, -163.970),
        "pavlof": (55.417, -161.894), "cleveland": (52.825, -169.944),
        "veniaminof": (56.170, -159.389), "trident": (58.236, -155.100),
        "mount st. helens": (46.200, -122.180), "mount rainier": (46.853, -121.760),
        "mount hood": (45.374, -121.696), "mount shasta": (41.409, -122.193),
        "lassen volcanic center": (40.492, -121.508), "redoubt": (60.485, -152.742),
        "augustine": (59.363, -153.430), "spurr": (61.299, -152.251),
        "iliamna": (60.032, -153.090), "makushin": (53.891, -166.925),
        "akutan": (54.134, -165.986), "popocatepetl": (19.023, -98.622),
        "colima": (19.514, -103.620), "fuego": (14.473, -90.880),
        "pacaya": (14.382, -90.601), "santa maria": (14.756, -91.552),
        "poas": (10.200, -84.233), "turrialba": (10.025, -83.767),
        "arenal": (10.463, -84.703), "masaya": (11.984, -86.161),
        "soufriere hills": (16.720, -62.180),
    ]

    private var volcanoes: [(lat: Double, lon: Double, level: String)] = []
    private var volcanoesFetched = Date.distantPast

    func elevatedVolcanoes() async -> [(lat: Double, lon: Double, level: String)] {
        await joined(elevatedVolcanoesFlight) { await self.loadElevatedVolcanoes() }
    }
    private let elevatedVolcanoesFlight = Flight<[(lat: Double, lon: Double, level: String)]>()

    private func loadElevatedVolcanoes() async -> [(lat: Double, lon: Double, level: String)] {
        if Date().timeIntervalSince(volcanoesFetched) < AdaptiveTuning.shared.ttl(1800) { return volcanoes }
        guard
            let u = URL(
                string:
                    "https://volcanoes.usgs.gov/hans-public/api/volcano/getElevatedVolcanoes"),
            let (data, resp) = try? await ThrottledNet.fetch(u),
            (resp as? HTTPURLResponse)?.statusCode == 200,
            let rows = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
        else {
            volcanoesFetched = Self.failedStamp(ttl: 1800)
            return volcanoes
        }
        var out: [(lat: Double, lon: Double, level: String)] = []
        for row in rows {
            guard let name = (row["volcano_name"] as? String)?.lowercased(),
                let coord = Self.volcanoCoords[name],
                let level = row["alert_level"] as? String
            else { continue }
            out.append((coord.0, coord.1, level))
        }
        volcanoes = out
        volcanoesFetched = Date()
        return volcanoes
    }

    // MARK: avalanche — Avalanche.org (US polygons) + Avalanche Canada (bbox), 3-h TTL

    // Kept PER SOURCE: a US-feed success must not wipe stale Canadian zones
    // (and vice-versa), and an all-clear from a source that answered must be
    // able to clear that source's stale zones. Same doctrine as tsunami.
    private var avalancheZonesUS: [(rings: [[CLLocationCoordinate2D]], rating: Int)] = []
    private var avalancheZonesCA: [(rings: [[CLLocationCoordinate2D]], rating: Int)] = []
    private var avalancheFetched = Date.distantPast

    func avalanche() async -> [(rings: [[CLLocationCoordinate2D]], rating: Int)] {
        await joined(avalancheFlight) { await self.loadAvalanche() }
    }
    private let avalancheFlight = Flight<[(rings: [[CLLocationCoordinate2D]], rating: Int)]>()

    private func loadAvalanche() async -> [(rings: [[CLLocationCoordinate2D]], rating: Int)] {
        if Date().timeIntervalSince(avalancheFetched) < AdaptiveTuning.shared.ttl(10_800) {
            return avalancheZonesUS + avalancheZonesCA
        }
        var zones: [(rings: [[CLLocationCoordinate2D]], rating: Int)] = []
        var usOK = false
        // US — GeoJSON zones with danger_level 0…5.
        if let u = URL(string: "https://api.avalanche.org/v2/public/products/map-layer"),
            let (data, resp) = try? await ThrottledNet.fetch(u),
            (resp as? HTTPURLResponse)?.statusCode == 200,
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let features = json["features"] as? [[String: Any]]
        {
            for f in features {
                let props = f["properties"] as? [String: Any]
                let rating =
                    (props?["danger_level"] as? Int)
                    ?? Int((props?["danger_level"] as? Double) ?? 0)
                guard rating > 0, let geo = f["geometry"] as? [String: Any],
                    let type = geo["type"] as? String
                else { continue }
                var rings: [[CLLocationCoordinate2D]] = []
                if type == "Polygon", let c = geo["coordinates"] as? [[[Double]]],
                    let outer = c.first
                {
                    rings = [
                        outer.compactMap {
                            $0.count >= 2
                                ? CLLocationCoordinate2D(latitude: $0[1], longitude: $0[0]) : nil
                        }
                    ]
                } else if type == "MultiPolygon",
                    let polys = geo["coordinates"] as? [[[[Double]]]]
                {
                    rings = polys.compactMap {
                        $0.first?.compactMap { p in
                            p.count >= 2 ? CLLocationCoordinate2D(latitude: p[1], longitude: p[0]) : nil
                        }
                    }
                }
                if !rings.isEmpty { zones.append((rings, rating)) }
            }
            usOK = true
        }
        // US answered → replace its slot (empty = genuine all-clear); else keep stale.
        if usOK { avalancheZonesUS = zones }
        // Canada — per-region bulletins carry a bbox + banded danger ratings.
        var caZones: [(rings: [[CLLocationCoordinate2D]], rating: Int)] = []
        var caOK = false
        if let u = URL(string: "https://api.avalanche.ca/forecasts/en/products"),
            let (data, resp) = try? await ThrottledNet.fetch(u),
            (resp as? HTTPURLResponse)?.statusCode == 200,
            let products = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
        {
            for p in products {
                guard let area = p["area"] as? [String: Any],
                    let bbox = area["bbox"] as? [Double], bbox.count >= 4
                else { continue }
                let report = p["report"] as? [String: Any]
                let ratings = report?["dangerRatings"] as? [[String: Any]] ?? []
                var maxRating = 0
                for day in ratings {
                    guard let r = day["ratings"] as? [String: Any] else { continue }
                    for band in r.values {
                        guard let bd = band as? [String: Any],
                            let rate = bd["rating"] as? [String: Any],
                            let v = rate["value"] as? String,
                            let n = Int(v.prefix { $0.isNumber })
                        else { continue }
                        maxRating = max(maxRating, n)
                    }
                }
                guard maxRating > 0 else { continue }
                // Read the bbox POSITIONALLY with order-detection, not by sign.
                // Sign-partitioning silently dropped a whole zone whenever a value
                // landed on 0 or the four values didn't split 2-and-2 — a lethal BC
                // danger zone could read false-green. GeoJSON bbox is
                // [minLon,minLat,maxLon,maxLat]; some feeds emit lat-first. Canadian
                // lons are negative, lats positive — pick the ordering whose paired
                // slots at indices 0/2 are the negative (longitude) ones.
                let vals = Array(bbox.prefix(4))
                guard vals.count == 4 else { continue }
                let w: Double
                let e: Double
                let s: Double
                let n: Double
                if vals[0] < 0 && vals[2] < 0 {  // [lon, lat, lon, lat]
                    w = min(vals[0], vals[2])
                    e = max(vals[0], vals[2])
                    s = min(vals[1], vals[3])
                    n = max(vals[1], vals[3])
                } else {  // [lat, lon, lat, lon]
                    s = min(vals[0], vals[2])
                    n = max(vals[0], vals[2])
                    w = min(vals[1], vals[3])
                    e = max(vals[1], vals[3])
                }
                guard w < e, s < n else { continue }
                let ring = [
                    CLLocationCoordinate2D(latitude: s, longitude: w),
                    CLLocationCoordinate2D(latitude: n, longitude: w),
                    CLLocationCoordinate2D(latitude: n, longitude: e),
                    CLLocationCoordinate2D(latitude: s, longitude: e),
                ]
                caZones.append(([ring], maxRating))
            }
            caOK = true
        }
        if caOK { avalancheZonesCA = caZones }
        // Advance the TTL only if at least one source answered; otherwise
        // leave it expired so the next call retries both.
        if usOK || caOK { avalancheFetched = Date() }
        return avalancheZonesUS + avalancheZonesCA
    }

    // MARK: tropical — NHC active storms, 30-min TTL

    private var storms: [(lat: Double, lon: Double, maxWindKt: Double)] = []
    private var stormsFetched = Date.distantPast

    func tropicalStorms() async -> [(lat: Double, lon: Double, maxWindKt: Double)] {
        await joined(tropicalStormsFlight) { await self.loadTropicalStorms() }
    }
    private let tropicalStormsFlight = Flight<[(lat: Double, lon: Double, maxWindKt: Double)]>()

    private func loadTropicalStorms() async -> [(lat: Double, lon: Double, maxWindKt: Double)] {
        if Date().timeIntervalSince(stormsFetched) < AdaptiveTuning.shared.ttl(1800) { return storms }
        guard let u = URL(string: "https://www.nhc.noaa.gov/CurrentStorms.json"),
            let (data, resp) = try? await ThrottledNet.fetch(u),
            (resp as? HTTPURLResponse)?.statusCode == 200,
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let active = json["activeStorms"] as? [[String: Any]]
        else {
            stormsFetched = Self.failedStamp(ttl: 1800)
            return storms
        }
        storms = active.compactMap { s in
            guard let lat = s["latitudeNumeric"] as? Double,
                let lon = s["longitudeNumeric"] as? Double
            else { return nil }
            // "intensity" is a kt string ("65"); default to tropical-storm force.
            let kt =
                (s["intensity"] as? String).flatMap(Double.init)
                ?? (s["intensity"] as? Double) ?? 35
            return (lat, lon, kt)
        }
        stormsFetched = Date()
        return storms
    }

    // MARK: tsunami — NWS Tsunami Warning Centers (NTWC + PTWC) CAP/Atom, 10-min TTL

    // Events kept PER FEED (per warning center): one center's feed failing
    // must not wipe the other center's active warnings. Empty is the normal
    // all-clear, so failure is distinguished by success, never by isEmpty.
    private var tsunamisByFeed: [String: [(lat: Double, lon: Double, level: String)]] = [:]
    private var tsunamisFetched = Date.distantPast

    func tsunamiEvents() async -> [(lat: Double, lon: Double, level: String)] {
        await joined(tsunamiEventsFlight) { await self.loadTsunamiEvents() }
    }
    private let tsunamiEventsFlight = Flight<[(lat: Double, lon: Double, level: String)]>()

    private func loadTsunamiEvents() async -> [(lat: Double, lon: Double, level: String)] {
        if Date().timeIntervalSince(tsunamisFetched) < AdaptiveTuning.shared.ttl(600) {
            return tsunamisByFeed.values.flatMap { $0 }
        }
        var anyFeedSucceeded = false
        for feed in [
            "https://www.tsunami.gov/events/xml/PAAQAtom.xml",
            "https://www.tsunami.gov/events/xml/PHEBAtom.xml",
        ] {
            guard let u = URL(string: feed),
                let (data, resp) = try? await ThrottledNet.fetch(u),
                (resp as? HTTPURLResponse)?.statusCode == 200,
                let xml = String(data: data, encoding: .utf8)
            else { continue }
            anyFeedSucceeded = true
            var out: [(lat: Double, lon: Double, level: String)] = []
            // The product level ("Tsunami Warning/Watch/Advisory") appears in
            // a title at feed and/or entry level; scan the whole document for
            // the strongest word rather than trusting one title's position.
            // A cancellation still contains the word, so exclude it.
            func first(_ tag: String) -> String? {
                guard let s = xml.range(of: "<\(tag)>"),
                    let e = xml.range(of: "</\(tag)>", range: s.upperBound..<xml.endIndex)
                else { return nil }
                return String(xml[s.upperBound..<e.lowerBound])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
            // Classify PER <entry>, not per document: one "cancel" anywhere
            // was suppressing every event, and a "tsunami warning" in an
            // unrelated entry/title inflated all of them.
            for entry in xml.components(separatedBy: "<entry>").dropFirst() {
                let lower = entry.lowercased()
                guard !lower.contains("cancel") else { continue }
                let level: String
                if lower.contains("tsunami warning") {
                    level = "warning"
                } else if lower.contains("tsunami advisory") {
                    level = "advisory"
                } else if lower.contains("tsunami watch") {
                    level = "watch"
                } else {
                    continue
                }  // information/statement → no threat
                func entryTag(_ tag: String) -> String? {
                    guard let s0 = entry.range(of: "<\(tag)>"),
                        let e0 = entry.range(of: "</\(tag)>", range: s0.upperBound..<entry.endIndex)
                    else { return nil }
                    return String(entry[s0.upperBound..<e0.lowerBound])
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                }
                guard let latS = entryTag("geo:lat"), let lonS = entryTag("geo:long"),
                    let lat = Double(latS), let lon = Double(lonS)
                else { continue }
                out.append((lat, lon, level))
            }
            // This center's feed succeeded → replace ONLY its events (an
            // empty result here is a genuine all-clear for this center).
            tsunamisByFeed[feed] = out
        }
        if anyFeedSucceeded {
            tsunamisFetched = Date()
        } else {
            // Both centers unreachable: keep every prior warning, retry in 1 min.
            tsunamisFetched = Date().addingTimeInterval(-600 + 60)
        }
        return tsunamisByFeed.values.flatMap { $0 }
    }

    // MARK: convective — SPC Day-1 categorical outlook (US), 1-h TTL

    private var spcZones: [(rings: [[CLLocationCoordinate2D]], score: Double)] = []
    private var spcFetched = Date.distantPast

    /// SPC Day-1 categorical severe-weather outlook polygons (national, small).
    func convectiveOutlook() async -> [(rings: [[CLLocationCoordinate2D]], score: Double)] {
        await joined(convectiveOutlookFlight) { await self.loadConvectiveOutlook() }
    }
    private let convectiveOutlookFlight = Flight<[(rings: [[CLLocationCoordinate2D]], score: Double)]>()

    private func loadConvectiveOutlook() async -> [(rings: [[CLLocationCoordinate2D]], score: Double)] {
        if Date().timeIntervalSince(spcFetched) < AdaptiveTuning.shared.ttl(3600) { return spcZones }
        let url =
            "https://mapservices.weather.noaa.gov/vector/rest/services/outlooks/"
            + "SPC_wx_outlks/MapServer/1/query?where=1%3D1&outFields=dn"
            + "&returnGeometry=true&outSR=4326&f=geojson"
        guard let u = URL(string: url),
            let (data, resp) = try? await ThrottledNet.fetch(u),
            (resp as? HTTPURLResponse)?.statusCode == 200,
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let features = json["features"] as? [[String: Any]]
        else {
            spcFetched = Self.failedStamp(ttl: 3600)
            return spcZones
        }
        var zones: [(rings: [[CLLocationCoordinate2D]], score: Double)] = []
        for f in features {
            let props = f["properties"] as? [String: Any]
            let dn = (props?["dn"] as? Int) ?? Int((props?["dn"] as? Double) ?? 0)
            let score = HazardFeedScores.spcCategoricalScore(dn: dn)
            guard score > 0, let geo = f["geometry"] as? [String: Any],
                let type = geo["type"] as? String
            else { continue }
            var rings: [[CLLocationCoordinate2D]] = []
            if type == "Polygon", let c = geo["coordinates"] as? [[[Double]]],
                let outer = c.first
            {
                rings = [
                    outer.compactMap {
                        $0.count >= 2
                            ? CLLocationCoordinate2D(latitude: $0[1], longitude: $0[0]) : nil
                    }
                ]
            } else if type == "MultiPolygon",
                let polys = geo["coordinates"] as? [[[[Double]]]]
            {
                rings = polys.compactMap {
                    $0.first?.compactMap { p in
                        p.count >= 2 ? CLLocationCoordinate2D(latitude: p[1], longitude: p[0]) : nil
                    }
                }
            }
            if !rings.isEmpty { zones.append((rings, score)) }
        }
        // Reached only on a successful fetch (the guard above returns stale
        // on transport failure), so an empty result is a genuine all-clear:
        // replace unconditionally and stamp the TTL. The old `!zones.isEmpty`
        // gate left yesterday's MDT polygon on the map through a calm day and
        // never bumped the timestamp, refetching every call.
        spcZones = zones
        spcFetched = Date()
        return spcZones
    }

    // MARK: nearby speed limits — OSM maxspeed for the pursuit circle

    private var speedCache: [String: Double] = [:]

    /// Highest posted limit within ~2 km of a point (mph), for how fast a
    /// fleeing vehicle could plausibly travel. Default blends urban/highway.
    func maxSpeedMph(near point: CLLocationCoordinate2D) async -> Double {
        let key = "\(Int(point.latitude * 50))|\(Int(point.longitude * 50))"
        if let cached = speedCache[key] { return cached }
        let query =
            "[out:json][timeout:10];way[\"maxspeed\"](around:2000,"
            + "\(point.latitude),\(point.longitude));out tags 40;"
        var mph = PursuitReach.defaultSpeedMph
        var answered = false
        if let elements = await LiveHazardFeedFetcher.overpassElements(query) {
            answered = true
            var best = 0.0
            for el in elements {
                guard let tags = el["tags"] as? [String: Any],
                    let raw = tags["maxspeed"] as? String
                else { continue }
                let digits = raw.prefix { $0.isNumber }
                guard let value = Double(digits) else { continue }
                // "55 mph" vs bare km/h numbers.
                let asMph = raw.lowercased().contains("mph") ? value : value / 1.609344
                best = max(best, min(asMph, 80))
            }
            if best > 0 { mph = best }
        }
        // Only an answer is kept: the default stored for a failed lookup
        // stood for this cell for the rest of the session.
        if answered {
            speedCache[key] = mph
            if speedCache.count > 100 { CacheEviction.dropHalf(&speedCache) }
        }
        return mph
    }

    // MARK: posted limit on the road you're ON (the HUD speed sign)

    private var postedLimitCache: [String: Double?] = [:]

    /// The speed limit posted on the road AT this point (mph), or nil when
    /// OSM has no `maxspeed` there. Distinct from `maxSpeedMph(near:)`, which
    /// takes the fastest road within 2 km for the pursuit circle — a sign
    /// must show THIS street, so the radius is tight and the LOWEST nearby
    /// limit wins (a service road's 25 beside a 55 highway is the one you're
    /// most likely on when the match is ambiguous, and under-posting is the
    /// safe error).
    func postedLimitMph(at point: CLLocationCoordinate2D) async -> Double? {
        // ~11 m of latitude per key step: fine enough to change with the
        // block, coarse enough that a 1 Hz drive isn't a query per fix.
        let key = "\(Int(point.latitude * 10_000))|\(Int(point.longitude * 10_000))"
        if let cached = postedLimitCache[key] { return cached }
        // The mirror gets a ~20 m cell, not the fix: the vehicle's exact
        // position was leaving the phone several hundred times an hour. The
        // search radius grows by the cell's half-diagonal so the road under
        // the car is still inside it.
        let (qlat, qlon) = LiveHazardFeedFetcher.coarse(point)
        let query =
            "[out:json][timeout:10];way[\"maxspeed\"][\"highway\"]"
            + "(around:50,\(qlat),\(qlon));out tags 10;"
        var limit: Double?
        var elementsAnswered = false
        if let elements = await LiveHazardFeedFetcher.overpassElements(query) {
            elementsAnswered = true
            var best: Double?
            for el in elements {
                guard let tags = el["tags"] as? [String: Any],
                    let raw = tags["maxspeed"] as? String,
                    let mph = SpeedSign.parseMaxspeed(raw)
                else { continue }
                best = best.map { min($0, mph) } ?? mph
            }
            limit = best
        }
        // Only an answer is kept: a failed lookup cached as "no limit" left
        // the block without one for the rest of the drive (as lanes did).
        if elementsAnswered {
            postedLimitCache[key] = limit
            if postedLimitCache.count > 200 { CacheEviction.dropHalf(&postedLimitCache) }
        }
        return limit
    }

    // MARK: one Overpass call, three mirrors

    /// Overpass instances, tried in order. All EU-hosted and reputable: the
    /// main German instance, Kumi Systems (Austria), and OpenStreetMap
    /// France. Route coordinates go to these, so the set is deliberately
    /// limited to trusted operators.
    static let overpassEndpoints = [
        "https://overpass-api.de/api/interpreter",
        "https://overpass.kumi.systems/api/interpreter",
        "https://overpass.openstreetmap.fr/api/interpreter",
    ]

    /// Run an Overpass query and hand back its elements, falling down the
    /// mirror ladder until one answers.
    ///
    /// A single host is not enough. The main instance rate-limits under load
    /// and goes fully unreachable often enough that every feature behind it
    /// — posted limits, lane guidance, clearances, cameras — quietly stops
    /// working with no sign on screen. Observed while testing this: the
    /// German host refused the connection outright and Kumi returned 500,
    /// while the French mirror answered the identical query.
    /// A point snapped to a ~20 m grid (0.0002°), for queries that must not
    /// carry the exact fix. Callers widen their radius by ~15 m to cover it.
    nonisolated static func coarse(_ p: CLLocationCoordinate2D) -> (Double, Double) {
        ((p.latitude * 5_000).rounded() / 5_000, (p.longitude * 5_000).rounded() / 5_000)
    }

    nonisolated static func overpassElements(_ query: String) async
        -> [[String: Any]]?
    {
        for index in await OverpassLadder.shared.order(overpassEndpoints.count) {
            guard var comps = URLComponents(string: overpassEndpoints[index]) else { continue }
            comps.queryItems = [URLQueryItem(name: "data", value: query)]
            guard let u = comps.url,
                let (data, resp) = try? await ThrottledNet.fetch(u),
                (resp as? HTTPURLResponse)?.statusCode == 200,
                let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                // A server that ran out of time answers 200 with a remark and no
                // rows: that is no answer, so the next mirror is asked.
                json["remark"] == nil,
                let elements = json["elements"] as? [[String: Any]]
            else { continue }
            await OverpassLadder.shared.answered(index)
            return elements
        }
        return nil
    }

    /// POST variant, for a query too long to ride in a URL (a route's list
    /// of corridor boxes). Same ladder, same fallbacks. RouteAttributes used
    /// to carry its own private copy of this loop — which is exactly how a
    /// mirror change gets made in one place and missed in the other.
    nonisolated static func overpassElements(post query: String) async
        -> [[String: Any]]?
    {
        for index in await OverpassLadder.shared.order(overpassEndpoints.count) {
            guard let url = URL(string: overpassEndpoints[index]) else { continue }
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.timeoutInterval = 12
            request.httpBody = "data=\(query.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? query)"
                .data(using: .utf8)
            guard let (data, resp) = try? await ThrottledNet.fetch(request),
                (resp as? HTTPURLResponse)?.statusCode == 200,
                let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                // A server that ran out of time answers 200 with a remark and no
                // rows: that is no answer, so the next mirror is asked.
                json["remark"] == nil,
                let elements = json["elements"] as? [[String: Any]]
            else { continue }
            await OverpassLadder.shared.answered(index)
            return elements
        }
        return nil
    }

    // MARK: is the vehicle parked at a fuel station?

    private var fuelStationCache: [String: Bool] = [:]

    /// Is there a station of the right kind within `radiusMeters` of this
    /// point? OSM tags pumps as `amenity=fuel` and chargers as
    /// `amenity=charging_station`, with `fuel:diesel=yes` on the ones that
    /// sell diesel.
    ///
    /// This is what makes "did you just refuel?" honest. Asking after any
    /// four-minute stop asks after lunch, after a rest area, after a long
    /// light — and a question that is usually wrong gets dismissed without
    /// being read.
    func isAtFuelStation(
        near point: CLLocationCoordinate2D,
        electric: Bool, diesel: Bool,
        radiusMeters: Int = 90
    ) async -> Bool {
        let key =
            "\(Int(point.latitude * 20_000))|\(Int(point.longitude * 20_000))"
            + "|\(electric ? "e" : diesel ? "d" : "g")"
        if let cached = fuelStationCache[key] { return cached }
        let around = "(around:\(radiusMeters),\(point.latitude),\(point.longitude))"
        let clause =
            electric
            ? "node[\"amenity\"=\"charging_station\"]\(around);"
                + "way[\"amenity\"=\"charging_station\"]\(around);"
            : diesel
                ? "node[\"amenity\"=\"fuel\"][\"fuel:diesel\"=\"yes\"]\(around);"
                    + "way[\"amenity\"=\"fuel\"][\"fuel:diesel\"=\"yes\"]\(around);"
                    + "node[\"amenity\"=\"fuel\"]\(around);"
                : "node[\"amenity\"=\"fuel\"]\(around);"
                    + "way[\"amenity\"=\"fuel\"]\(around);"
        let query = "[out:json][timeout:12];(\(clause));out ids 1;"
        guard let elements = await LiveHazardFeedFetcher.overpassElements(query)
        else { return false }  // unknown ≠ yes: never ask on a failed lookup
        let found = !elements.isEmpty
        fuelStationCache[key] = found
        if fuelStationCache.count > 200 { CacheEviction.dropHalf(&fuelStationCache) }
        return found
    }

    // MARK: fixed enforcement cameras — the only speed-trap data we may use

    /// Cameras cached per ~1 km cell; they don't move, so this can be coarse
    /// and long-lived.
    private var cameraCache: [String: [EnforcementCameras.Camera]] = [:]

    /// Automated speed and red-light cameras within `radius` of a point.
    ///
    /// The same Overpass source as posted limits and lane guidance. Fixed
    /// installations only — see EnforcementCameras for why a parked officer
    /// with a radar gun is not, and cannot be, in here.
    ///
    /// nil means the lookup FAILED; an empty array means the lookup worked
    /// and there is nothing here. The caller needs the difference — blanking
    /// the map because Overpass was briefly unreachable would quietly drop
    /// cameras the driver is still approaching.
    func enforcementCameras(
        near point: CLLocationCoordinate2D,
        radiusMeters: Int = 4_000
    ) async
        -> [EnforcementCameras.Camera]?
    {
        // ~1 km cells: cameras are fixed, so a coarse key still hits.
        let key = "\(Int(point.latitude * 100))|\(Int(point.longitude * 100))|\(radiusMeters)"
        if let cached = cameraCache[key] { return cached }
        let around = "(around:\(radiusMeters),\(point.latitude),\(point.longitude))"
        let query =
            "[out:json][timeout:15];("
            + "node[\"highway\"=\"speed_camera\"]\(around);"
            + "node[\"enforcement\"]\(around);"
            + "node[\"traffic_signals\"=\"camera\"]\(around);"
            + ");out tags center 200;"
        guard let elements = await LiveHazardFeedFetcher.overpassElements(query)
        else { return nil }
        var found: [EnforcementCameras.Camera] = []
        for el in elements {
            guard let raw = el["tags"] as? [String: Any] else { continue }
            let tags = raw.compactMapValues { $0 as? String }
            guard let kind = EnforcementCameras.kind(fromTags: tags) else { continue }
            let center = el["center"] as? [String: Any]
            guard let lat = (center?["lat"] as? Double) ?? (el["lat"] as? Double),
                let lon = (center?["lon"] as? Double) ?? (el["lon"] as? Double)
            else { continue }
            let id = (el["id"] as? Int).map(String.init) ?? "\(lat),\(lon)"
            found.append(
                EnforcementCameras.Camera(
                    id: id,
                    coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon),
                    kind: kind,
                    limitMph: EnforcementCameras.limitMph(fromTags: tags)))
        }
        cameraCache[key] = found
        if cameraCache.count > 120 { CacheEviction.dropHalf(&cameraCache) }
        return found
    }

    // MARK: lane-level guidance — OSM turn:lanes at the maneuver

    private var laneCache: [String: [LaneData.Lane]] = [:]

    /// The tagged lanes on the road AT this point, left to right in the
    /// direction of travel. OpenStreetMap's `turn:lanes` is the keyless
    /// source of real lane-level guidance — the same Overpass endpoint this
    /// file already uses for clearances, weight limits and speed limits.
    /// Empty when the road isn't tagged, which is most minor streets.
    func turnLanes(at point: CLLocationCoordinate2D) async -> [LaneData.Lane] {
        let key = "\(Int(point.latitude * 10_000))|\(Int(point.longitude * 10_000))"
        if let cached = laneCache[key] { return cached }
        // Tight radius: lane tagging is per-approach, and the lanes of the
        // cross street are the wrong answer.
        let (qlat, qlon) = LiveHazardFeedFetcher.coarse(point)  // see postedLimitMph
        let query =
            "[out:json][timeout:10];way[\"turn:lanes\"][\"highway\"]"
            + "(around:45,\(qlat),\(qlon));out tags 5;"
        var lanes: [LaneData.Lane] = []
        // A FAILED fetch must not be cached. This used to fall through and
        // store the empty array whether or not the query came back, so one
        // cancellation or one unreachable mirror marked that interchange
        // "no lane tagging" for the life of the process — permanently, since
        // the cache is only ever evicted by size.
        guard let elements = await LiveHazardFeedFetcher.overpassElements(query)
        else { return [] }
        // Take the most detailed tagging nearby — a slip road with
        // one lane shouldn't outvote the mainline's five.
        for el in elements {
            guard let tags = el["tags"] as? [String: Any],
                let raw = tags["turn:lanes"] as? String
            else { continue }
            let parsed = LaneData.parse(turnLanes: raw)
            if parsed.count > lanes.count { lanes = parsed }
        }
        laneCache[key] = lanes
        if laneCache.count > 200 { CacheEviction.dropHalf(&laneCache) }
        return lanes
    }

    // MARK: highway exits ahead: OSM motorway_junction nodes

    private var junctionCache: [String: [CLLocationCoordinate2D]] = [:]

    /// The highway exits (OpenStreetMap `motorway_junction` nodes) in the box
    /// around these route points, for the lane reminder's gap between exits
    /// (LaneTiming). The box is widened outward to a hundredth of a degree,
    /// so the query names an area about a kilometre coarse and not the road
    /// being driven. nil when the lookup failed, which is not "no exits" and
    /// is not kept.
    func motorwayJunctions(around points: [CLLocationCoordinate2D]) async -> [CLLocationCoordinate2D]? {
        guard let first = points.first else { return [] }
        var south = first.latitude
        var north = first.latitude
        var west = first.longitude
        var east = first.longitude
        for p in points {
            south = min(south, p.latitude)
            north = max(north, p.latitude)
            west = min(west, p.longitude)
            east = max(east, p.longitude)
        }
        let s = Int((south * 100).rounded(.down))
        let n = Int((north * 100).rounded(.up))
        let w = Int((west * 100).rounded(.down))
        let e = Int((east * 100).rounded(.up))
        let key = "\(s)|\(w)|\(n)|\(e)"
        if let cached = junctionCache[key] { return cached }
        let query =
            "[out:json][timeout:10];node[\"highway\"=\"motorway_junction\"]"
            + "(\(Double(s) / 100),\(Double(w) / 100),\(Double(n) / 100),\(Double(e) / 100));out skel 600;"
        guard let elements = await LiveHazardFeedFetcher.overpassElements(query) else { return nil }
        let found = elements.compactMap { el -> CLLocationCoordinate2D? in
            guard let lat = el["lat"] as? Double, let lon = el["lon"] as? Double else { return nil }
            return CLLocationCoordinate2D(latitude: lat, longitude: lon)
        }
        junctionCache[key] = found
        if junctionCache.count > 40 { CacheEviction.dropHalf(&junctionCache) }
        return found
    }

    // MARK: air + UV — Open-Meteo per ~0.5° cell (30-min TTL)

    private struct AirCell {
        let aqi: Double?
        let uv: Double?
        let fetched: Date
    }
    private var airCells: [String: AirCell] = [:]
    private var airInFlight: [String: Task<(aqi: Double?, uv: Double?), Never>] = [:]

    func airAndUV(at point: CLLocationCoordinate2D) async -> (aqi: Double?, uv: Double?) {
        let key = "\(Int((point.latitude * 2).rounded()))|\(Int((point.longitude * 2).rounded()))"
        if let cell = airCells[key],
            Date().timeIntervalSince(cell.fetched) < AdaptiveTuning.shared.ttl(1800)
        {
            return (cell.aqi, cell.uv)
        }
        // Coalesce: a viewport sweep calls this for ~25 grid points that often
        // land in the same ~50 km cell — without this each would spawn its own
        // Open-Meteo request. Concurrent callers share one fetch.
        if let inFlight = airInFlight[key] { return await inFlight.value }
        let lat = point.latitude
        let lon = point.longitude
        // fetchHourlyNow is static (no instance state) so the child task
        // captures nothing — no self, no Sendable warning.
        let task = Task<(aqi: Double?, uv: Double?), Never> {
            // ONE pull: the air-quality API serves the UV index in the same
            // response as the US AQI. The UV used to be asked of the forecast
            // API in a second request, for the same place and the same hour.
            let both = await Self.fetchHourlyNow(
                "https://air-quality-api.open-meteo.com/v1/air-quality?latitude=\(lat)"
                    + "&longitude=\(lon)&hourly=us_aqi,uv_index&forecast_days=1",
                fields: ["us_aqi", "uv_index"])
            var uv = both["uv_index"]
            if uv == nil {
                // The second source only when the first gave no UV (a refused
                // request, or a gap in its model run).
                uv = await Self.fetchHourlyNow(
                    "https://api.open-meteo.com/v1/forecast?latitude=\(lat)"
                        + "&longitude=\(lon)&hourly=uv_index&forecast_days=1",
                    fields: ["uv_index"])["uv_index"]
            }
            return (both["us_aqi"], uv)
        }
        airInFlight[key] = task
        let (aqi, uv) = await task.value
        // Double-nil means both fetches failed, not "no air/UV data here"
        // (Open-Meteo coverage is global) — leave the cell uncached so the
        // next call retries instead of serving "clear" through a smoke plume
        // for the 30-min TTL.
        if aqi != nil || uv != nil {
            airCells[key] = AirCell(aqi: aqi, uv: uv, fetched: Date())
        }
        airInFlight[key] = nil
        if airCells.count > 200 { CacheEviction.dropOldestHalf(&airCells) { $0.fetched } }
        return (aqi, uv)
    }

    /// Current-hour value from an Open-Meteo hourly series. Static: no instance
    /// state, so concurrent callers need capture nothing.
    /// UTC calendar, built once — the hourly-series index needs it per fetch.
    private static let utcGregorian: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        return cal
    }()

    /// The current-hour value of each named field from ONE Open-Meteo hourly
    /// response. A field the answer lacks, or has no number for this hour, is
    /// absent from the result.
    private static func fetchHourlyNow(_ url: String, fields: [String]) async -> [String: Double] {
        guard let u = URL(string: url),
            let (data, resp) = try? await ThrottledNet.fetch(u),
            (resp as? HTTPURLResponse)?.statusCode == 200,
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return [:] }
        return currentHourValues(
            in: json, fields: fields,
            hourUTC: Self.utcGregorian.component(.hour, from: Date()))
    }

    /// Pure: each field's value at `hourUTC` from an hourly series that starts
    /// at 00:00 UTC (the index is the hour, held inside the series).
    nonisolated static func currentHourValues(
        in json: [String: Any], fields: [String], hourUTC: Int
    ) -> [String: Double] {
        guard let hourly = json["hourly"] as? [String: Any],
            let times = hourly["time"] as? [String]
        else { return [:] }
        var out: [String: Double] = [:]
        for field in fields {
            guard let values = hourly[field] as? [Any] else { continue }
            let idx = min(max(hourUTC, 0), values.count - 1, times.count - 1)
            if idx >= 0, let v = values[idx] as? Double, v.isFinite { out[field] = v }
        }
        return out
    }

    // MARK: road closures — FHWA Work Zone Data Exchange (open state feeds)

    /// The WZDx feed registry (data.transportation.gov, public Socrata JSON):
    /// which state DOTs publish open work-zone/closure feeds. 24-h TTL;
    /// feeds that require an API key are skipped (avoid-paid rule).
    private var wzdxRegistry: [(state: String, url: URL)] = []
    private var wzdxRegistryFetched = Date.distantPast
    /// Per-state closure points, 15-min TTL. Failures cache empty so a dead
    /// feed doesn't re-fetch every sweep.
    private var closureCache: [String: (Date, [ClosedRoad])] = [:]
    /// Feeds that have not given one real answer yet: their held list is
    /// empty because nothing was read, not because no road is closed.
    private var closureNeverAnswered: Set<String> = []

    /// Rough state bounding boxes (CONUS) — picks which feeds serve a viewport
    /// (also reused by PlacesStore to resolve a point's state shard).
    static let stateBBoxes: [String: (s: Double, w: Double, n: Double, e: Double)] = [
        "AL": (30.1, -88.5, 35.0, -84.9), "AZ": (31.3, -114.8, 37.0, -109.0),
        "AR": (33.0, -94.6, 36.5, -89.6), "CA": (32.5, -124.4, 42.0, -114.1),
        "CO": (37.0, -109.1, 41.0, -102.0), "CT": (41.0, -73.7, 42.1, -71.8),
        "DE": (38.5, -75.8, 39.8, -75.0), "FL": (24.5, -87.6, 31.0, -80.0),
        "GA": (30.4, -85.6, 35.0, -80.8), "ID": (42.0, -117.2, 49.0, -111.0),
        "IL": (37.0, -91.5, 42.5, -87.0), "IN": (37.8, -88.1, 41.8, -84.8),
        "IA": (40.4, -96.6, 43.5, -90.1), "KS": (37.0, -102.1, 40.0, -94.6),
        "KY": (36.5, -89.6, 39.1, -81.9), "LA": (28.9, -94.0, 33.0, -88.8),
        "ME": (43.1, -71.1, 47.5, -66.9), "MD": (37.9, -79.5, 39.7, -75.0),
        "MA": (41.2, -73.5, 42.9, -69.9), "MI": (41.7, -90.4, 48.3, -82.4),
        "MN": (43.5, -97.2, 49.4, -89.5), "MS": (30.2, -91.7, 35.0, -88.1),
        "MO": (36.0, -95.8, 40.6, -89.1), "MT": (44.4, -116.1, 49.0, -104.0),
        "NE": (40.0, -104.1, 43.0, -95.3), "NV": (35.0, -120.0, 42.0, -114.0),
        "NH": (42.7, -72.6, 45.3, -70.6), "NJ": (38.9, -75.6, 41.4, -73.9),
        "NM": (31.3, -109.1, 37.0, -103.0), "NY": (40.5, -79.8, 45.0, -71.9),
        "NC": (33.8, -84.3, 36.6, -75.5), "ND": (45.9, -104.1, 49.0, -96.6),
        "OH": (38.4, -84.8, 42.0, -80.5), "OK": (33.6, -103.0, 37.0, -94.4),
        "OR": (42.0, -124.6, 46.3, -116.5), "PA": (39.7, -80.5, 42.3, -74.7),
        "RI": (41.1, -71.9, 42.0, -71.1), "SC": (32.0, -83.4, 35.2, -78.5),
        "SD": (42.5, -104.1, 45.9, -96.4), "TN": (35.0, -90.3, 36.7, -81.6),
        "TX": (25.8, -106.6, 36.5, -93.5), "UT": (37.0, -114.1, 42.0, -109.0),
        "VT": (42.7, -73.4, 45.0, -71.5), "VA": (36.5, -83.7, 39.5, -75.2),
        "WA": (45.5, -124.8, 49.0, -116.9), "WV": (37.2, -82.6, 40.6, -77.7),
        "WI": (42.5, -92.9, 47.1, -86.2), "WY": (41.0, -111.1, 45.0, -104.0),
    ]

    /// The registry read in flight, shared by every caller that arrives
    /// while it loads.
    private var wzdxRegistryTask: Task<[(state: String, url: URL)], Never>?

    /// The state feed list, read once a day. A read that fails is tried
    /// again in five minutes: it used to count as the day's one attempt, and
    /// with no list no route was judged closed until tomorrow — a launch's
    /// first map sweep, cancelled by the camera flying to the driver, was
    /// enough. The read runs in its own task, so a caller that is cancelled
    /// (the sweep, a replan) leaves it to finish for the next one; callers
    /// that arrive meanwhile wait for it rather than reading an empty list.
    private func ensureWZDxRegistry() async {
        guard Date().timeIntervalSince(wzdxRegistryFetched) > 86_400 else { return }
        let task = wzdxRegistryTask ?? Task { await Self.fetchWZDxRegistry() }
        wzdxRegistryTask = task
        let out = await task.value
        wzdxRegistryTask = nil
        if out.isEmpty {
            // Keep any older list; ask again in five minutes.
            wzdxRegistryFetched = Date().addingTimeInterval(-86_400 + 300)
        } else {
            wzdxRegistry = out
            wzdxRegistryFetched = Date()
        }
    }

    private static func fetchWZDxRegistry() async -> [(state: String, url: URL)] {
        guard
            let u = URL(
                string:
                    "https://data.transportation.gov/resource/69qe-yiui.json?$limit=200"),
            let (data, resp) = try? await ThrottledNet.fetch(u),
            (resp as? HTTPURLResponse)?.statusCode == 200,
            let rows = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
        else { return [] }
        var out: [(String, URL)] = []
        for row in rows {
            // Field names in the registry have drifted across versions —
            // probe the plausible keys defensively.
            // The registry now writes the state out ("new york") and its
            // yes/no fields as true/false; older rows had "NY" and words.
            // Read both: with only the old shapes no feed was kept, and
            // every route said its closed roads could not be checked.
            // One row can serve several states ("New Hampshire, Vermont, Maine").
            let states = ((row["state"] as? String) ?? (row["issuingorganization"] as? String) ?? "")
                .split(separator: ",").compactMap { stateCode(String($0)) }
            let needsKey = flag(row["needapikey"]) ?? false
            let active = flag(row["active"]) ?? true
            let format = ((row["format"] as? String) ?? "geojson").lowercased()
            guard !states.isEmpty, !needsKey, active, format == "geojson",
                let urlStr = (row["url"] as? String)
                    ?? ((row["url"] as? [String: Any])?["url"] as? String),
                let url = URL(string: urlStr)
            else { continue }
            for state in states { out.append((state, url)) }
        }
        return out
    }

    /// A registry yes/no field: a JSON true/false, or the words older rows used.
    static func flag(_ value: Any?) -> Bool? {
        if let b = value as? Bool { return b }
        guard let s = (value as? String)?.lowercased() else { return nil }
        if ["true", "yes"].contains(s) { return true }
        if ["false", "no"].contains(s) { return false }
        return nil
    }

    /// A registry state field as its two letters: "NY", "ny" or "New York".
    /// Nil for anything that is not one of the states the boxes cover.
    static func stateCode(_ raw: String) -> String? {
        let s = raw.trimmingCharacters(in: .whitespaces)
        if s.count == 2 { return stateBBoxes[s.uppercased()] == nil ? nil : s.uppercased() }
        guard let code = stateNames[s.lowercased()], stateBBoxes[code] != nil else { return nil }
        return code
    }

    private static let stateNames: [String: String] = [
        "alabama": "AL", "arizona": "AZ", "arkansas": "AR", "california": "CA", "colorado": "CO",
        "connecticut": "CT", "delaware": "DE", "district of columbia": "DC", "florida": "FL",
        "georgia": "GA", "idaho": "ID", "illinois": "IL", "indiana": "IN", "iowa": "IA",
        "kansas": "KS", "kentucky": "KY", "louisiana": "LA", "maine": "ME", "maryland": "MD",
        "massachusetts": "MA", "michigan": "MI", "minnesota": "MN", "mississippi": "MS",
        "missouri": "MO", "montana": "MT", "nebraska": "NE", "nevada": "NV", "new hampshire": "NH",
        "new jersey": "NJ", "new mexico": "NM", "new york": "NY", "north carolina": "NC",
        "north dakota": "ND", "ohio": "OH", "oklahoma": "OK", "oregon": "OR", "pennsylvania": "PA",
        "rhode island": "RI", "south carolina": "SC", "south dakota": "SD", "tennessee": "TN",
        "texas": "TX", "utah": "UT", "vermont": "VT", "virginia": "VA", "washington": "WA",
        "west virginia": "WV", "wisconsin": "WI", "wyoming": "WY", "alaska": "AK", "hawaii": "HI",
    ]

    /// DOT-reported full closures inside a bbox: WZDx GeoJSON features whose
    /// vehicle_impact is all-lanes-closed. Feeds fetched per state, 15-min TTL,
    /// at most 3 states per call — closures are the realized "road is blocked"
    /// proof (uncleared snow, flood over road, work zone) that can band Red.
    func roadClosures(minLat: Double, minLon: Double, maxLat: Double, maxLon: Double)
        async -> [(lat: Double, lon: Double)]
    {
        Self.closurePoints(
            await closedRoads(minLat: minLat, minLon: minLon, maxLat: maxLat, maxLon: maxLon),
            minLat: minLat, minLon: minLon, maxLat: maxLat, maxLon: maxLon)
    }

    /// One state-reported full closure: the closed road's line (one point
    /// when the feed gave no line) and whether it names one direction of
    /// travel. WZDx draws a road event's line the way traffic drives it
    /// ("the first coordinate is the first point a road user encounters"),
    /// so with a direction named, the other carriageway is not closed.
    struct ClosedRoad: Sendable {
        let line: [(lat: Double, lon: Double)]
        let directed: Bool
    }

    /// What scoring and the map read a closure by: its first point and, on a
    /// longer line, its middle — once each, inside the box.
    static func closurePoints(
        _ roads: [ClosedRoad], minLat: Double, minLon: Double,
        maxLat: Double, maxLon: Double
    ) -> [(lat: Double, lon: Double)] {
        var out: [(lat: Double, lon: Double)] = []
        for road in roads {
            guard let first = road.line.first else { continue }
            out.append(first)
            if road.line.count > 2 { out.append(road.line[road.line.count / 2]) }
        }
        var seen = Set<String>()
        return out.filter { seen.insert("\($0.lat),\($0.lon)").inserted }.filter {
            $0.lat >= minLat && $0.lat <= maxLat && $0.lon >= minLon && $0.lon <= maxLon
        }
    }

    /// DOT-reported full closures touching a bbox, whole lines — what
    /// `HazardFeedScores.routeThroughClosure` judges a route by.
    ///
    /// `budget` is how many feeds one call may read fresh. A map sweep keeps
    /// it small; a route check passes enough for every state it crosses,
    /// since a feed past the budget with nothing held reads as "no closures".
    func closedRoads(
        minLat: Double, minLon: Double, maxLat: Double, maxLon: Double,
        budget: Int = 3
    )
        async -> [ClosedRoad]
    {
        await closedRoadsChecked(
            minLat: minLat, minLon: minLon, maxLat: maxLat,
            maxLon: maxLon, budget: budget
        ).roads
    }

    /// The same, with whether every feed for the box has answered at least
    /// once. `complete` false means some state's closures are unknown — the
    /// list is not "no closures" there, and a route card must say so.
    func closedRoadsChecked(
        minLat: Double, minLon: Double, maxLat: Double, maxLon: Double,
        budget: Int = 3
    )
        async -> (roads: [ClosedRoad], complete: Bool)
    {
        await ensureWZDxRegistry()
        guard !wzdxRegistry.isEmpty else { return ([], false) }
        var complete = true
        let states = Self.stateBBoxes.filter { _, b in
            b.s < maxLat && b.n > minLat && b.w < maxLon && b.e > minLon
        }.map(\.key)
        var out: [ClosedRoad] = []
        var fetched = 0
        for (state, url) in wzdxRegistry where states.contains(state) {
            // Cache per FEED (a state can publish several); the old per-state
            // key made later feeds always hit the first feed's fresh cache.
            let cacheKey = "\(state)|\(url.absoluteString.hashValue)"
            if let cached = closureCache[cacheKey],
                Date().timeIntervalSince(cached.0) < AdaptiveTuning.shared.ttl(900)
            {
                out.append(contentsOf: cached.1)
                if closureNeverAnswered.contains(cacheKey) { complete = false }
                continue
            }
            guard fetched < budget else {
                // Over this sweep's request budget: what the feed last said
                // still stands. Skipping it used to read as "no closures".
                if let cached = closureCache[cacheKey], !closureNeverAnswered.contains(cacheKey) {
                    out.append(contentsOf: cached.1)
                } else {
                    complete = false
                }
                continue
            }
            fetched += 1
            var roads: [ClosedRoad] = []
            var answered = false
            if let (data, resp) = try? await ThrottledNet.fetch(url),
                (resp as? HTTPURLResponse)?.statusCode == 200,
                let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                let features = json["features"] as? [[String: Any]]
            {
                answered = true
                for f in features {
                    guard let props = f["properties"] as? [String: Any] else { continue }
                    let impact = ((props["vehicle_impact"] as? String) ?? "").lowercased()
                    guard impact == "all-lanes-closed" else { continue }
                    guard let geom = f["geometry"] as? [String: Any],
                        let coords = geom["coordinates"]
                    else { continue }
                    // WZDx 4 keeps the direction in core_details, 3 in the
                    // properties themselves.
                    let core = props["core_details"] as? [String: Any]
                    let direction = ((core?["direction"] ?? props["direction"]) as? String ?? "")
                        .lowercased()
                    let directed = [
                        "northbound", "southbound", "eastbound", "westbound",
                        "inner-loop", "outer-loop",
                    ].contains(direction)
                    // LineString or MultiPoint [[lon,lat],…], or Point [lon,lat].
                    if let line = coords as? [[Double]] {
                        var points = line.prefix(5_000).compactMap { c -> (lat: Double, lon: Double)? in
                            c.count >= 2 ? (lat: c[1], lon: c[0]) : nil
                        }
                        // A MultiPoint is the closure's start and end
                        // (WZDx), not a line along the road: the straight
                        // hops between more points would leave it.
                        if (geom["type"] as? String) == "MultiPoint", points.count > 2,
                            let first = points.first, let last = points.last
                        {
                            points = [first, last]
                        }
                        if !points.isEmpty { roads.append(ClosedRoad(line: points, directed: directed)) }
                    } else if let pt = coords as? [Double], pt.count >= 2 {
                        roads.append(ClosedRoad(line: [(lat: pt[1], lon: pt[0])], directed: directed))
                    }
                }
            }
            // A caller cancelled mid-read (a camera move, a replan) learned
            // nothing: caching its empty answer said "no closures" for 15 min.
            if Task.isCancelled {
                complete = false
                break
            }
            if answered {
                closureCache[cacheKey] = (Date(), roads)
                closureNeverAnswered.remove(cacheKey)
            } else {
                if closureCache[cacheKey] == nil || closureNeverAnswered.contains(cacheKey) {
                    closureNeverAnswered.insert(cacheKey)
                    complete = false
                }
                // A feed that did not answer is not an empty feed: keep what
                // it last said and try again soon, rather than "no closures"
                // for the full 15 minutes.
                roads = closureCache[cacheKey]?.1 ?? []
                closureCache[cacheKey] = (Self.failedStamp(ttl: 900), roads)
            }
            if closureCache.count > 100 {
                CacheEviction.dropOldestHalf(&closureCache) { $0.0 }
                closureNeverAnswered.formIntersection(closureCache.keys)
            }
            out.append(contentsOf: roads)
        }
        let inside = out.filter { road in
            road.line.contains {
                $0.lat >= minLat && $0.lat <= maxLat && $0.lon >= minLon && $0.lon <= maxLon
            }
        }
        return (inside, complete)
    }
}

extension Calendar {
    fileprivate func with(_ mutate: (inout Calendar) -> Void) -> Calendar {
        var copy = self
        mutate(&copy)
        return copy
    }
}
