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

/// Physical route attributes from public data sources — what unlocks the
/// trucker filters that used to be "no data" placeholders:
///   * Mountain grades — USGS EPQS point elevations sampled along the route
///     → max sustained grade %.
///   * Low bridges — OpenStreetMap Overpass `maxheight` ways near the
///     corridor → count of clearances below the 13'6" standard trailer.
///   * Bridge weight — `maxweight` ways from the SAME Overpass sweep →
///     posted limits compared against the driver's vehicle + towing weight.
///   * Flood exposure — FEMA NFHL flood-zone lookups (regulatory/historical
///     floodplain, which encodes localized elevation) — combined by the
///     filter with the live QPF/flood field and active flood alerts.
/// All fetches are best-effort with timeouts; nil = unknown → a filter never
/// excludes a route on missing data.
enum RouteAttributes {

    /// Max sustained grade (%) between consecutive elevation samples.
    /// Pure — unit-tested in FLOWSTests.
    static func maxGradePercent(
        elevations: [Double?], spacingMeters: Double
    ) -> Double? {
        // rust/flows-core tags_and_replies.rs. A placeholder sits behind a
        // zero count: the bridge never sees an empty buffer.
        let values = elevations.isEmpty ? [0] : elevations.map { $0 ?? 0 }
        let present: [UInt8] = elevations.isEmpty ? [0] : elevations.map { $0 == nil ? 0 : 1 }
        let grade = values.lent { v in
            present.lent { p in
                flows_tags_max_grade_percent(v, p, Int64(elevations.count), spacingMeters)
            }
        }
        return grade.has ? grade.value : nil
    }

    /// Parse an OSM `maxheight` tag into meters. Formats seen in the wild:
    /// "4.1", "4.1 m", "13'6\"", "13 ft", "3,5 m". Only a TRAILING metric unit
    /// is stripped, longest first: stripping every "m" once dropped a real
    /// low bridge, so a tall vehicle could be routed under it
    /// (rust/flows-core tags_and_replies.rs). Pure — unit-tested.
    static func clearanceMeters(fromOSM tag: String) -> Double? {
        let meters = flows_tags_clearance_meters(tag)
        return meters.has ? meters.value : nil
    }

    /// 13'6" — the standard US trailer clearance threshold.
    private static let constants = Array(flows_tags_route_constants())
    static let lowClearanceThresholdMeters = constants[0]

    /// Parse an OSM `maxweight` tag into POUNDS. The OSM default unit is
    /// metric tonnes; formats seen in the wild: "7.5", "7.5 t", "3,5",
    /// "10000 lbs", "5 st" (US short tons), "3500 kg". US mappers write "10
    /// tons" meaning SHORT tons, so a bare ton is 2,000 lb: reading it as
    /// metric was ~10% too permissive on a safety filter
    /// (rust/flows-core tags_and_replies.rs). Pure — unit-tested.
    static func weightLimitLbs(fromOSM tag: String) -> Double? {
        let pounds = flows_tags_weight_limit_lbs(tag)
        return pounds.has ? pounds.value : nil
    }

    /// Posted limits at or above 100,000 lb don't restrict anything FLOWS
    /// models (the US federal interstate max is 80,000 lb) — ignored as
    /// "no practical limit", like clearances above 5.5 m.
    static let weightLimitCapLbs = constants[1]

    /// FEMA flood zones starting with A or V are the regulatory high-risk
    /// (1%-annual-chance) floodplain.
    static func isHighRiskFloodZone(_ zone: String) -> Bool {
        flows_tags_is_high_risk_flood_zone(zone)
    }
}

/// A posted limit OpenStreetMap puts on one way: its value (meters of
/// clearance or pounds), the way's line and its tags — which together decide
/// whether it restricts a route (`RouteAttributes.onRoute`).
struct PostedLimit {
    let value: Double
    let line: [CLLocationCoordinate2D]
    let tags: [String: String]
}

extension RouteAttributes {
    /// Which posted limits restrict the route along `route`: a public road
    /// the route drives along — not a garage, a parking aisle, a private
    /// drive, or a road crossing under or over it (rust/flows-core
    /// tags_and_replies.rs `limits_on_route`). A garage bar beside the last
    /// street of a downtown trip used to fail every route for a truck.
    static func onRoute(_ limits: [PostedLimit], route: [CLLocationCoordinate2D]) -> [Bool] {
        // The bridge never sees an empty buffer: no limits or no route line
        // answers here.
        guard !limits.isEmpty else { return [] }
        guard route.count > 1 else { return limits.map { _ in false } }
        let counts = limits.map { Int64($0.line.count) }
        var wayLats = limits.flatMap { $0.line.map(\.latitude) }
        var wayLons = limits.flatMap { $0.line.map(\.longitude) }
        if wayLats.isEmpty {
            wayLats = [0]
            wayLons = [0]
        }  // counts are all 0
        let tagTexts = limits.map { limit in
            limit.tags.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }
                .joined(separator: "\u{1F}")
        }
        let tags = RustTextColumn(tagTexts)
        let mask = route.map(\.latitude).lent { rla in
            route.map(\.longitude).lent { rlo in
                counts.lent { c in
                    wayLats.lent { wla in
                        wayLons.lent { wlo in
                            tags.with { joined, lens, _ in
                                Array(flows_tags_limits_on_route(rla, rlo, c, wla, wlo, joined, lens))
                            }
                        }
                    }
                }
            }
        }
        // The bridge answers one flag per limit; anything else counts them all.
        guard mask.count == limits.count else { return limits.map { _ in true } }
        return mask.map { $0 != 0 }
    }

    /// The stretches of `route` that run on a toll road, as (start, end)
    /// meters along it, and a rough dollar figure for them
    /// (rust/flows-core tags_and_replies.rs `toll_stretches`,
    /// `toll_estimate_usd`). `tolls` are the corridor's toll ways; only the
    /// public roads the route drives along count, and a divided road's two
    /// sides count once. The dollars are an ESTIMATE from a flat per-mile
    /// figure, labeled so on the card.
    static func tollStretches(_ tolls: [PostedLimit], route: [CLLocationCoordinate2D])
        -> (stretches: [(start: Double, end: Double)], usd: Double)
    {
        let kept = zip(tolls, onRoute(tolls, route: route)).filter(\.1).map(\.0)
            .filter { !$0.line.isEmpty }
        // The bridge never sees an empty buffer.
        guard !kept.isEmpty, route.count > 1 else { return ([], 0) }
        let counts = kept.map { Int64($0.line.count) }
        let wayLats = kept.flatMap { $0.line.map(\.latitude) }
        let wayLons = kept.flatMap { $0.line.map(\.longitude) }
        let flat = route.map(\.latitude).lent { rla in
            route.map(\.longitude).lent { rlo in
                counts.lent { c in
                    wayLats.lent { wla in
                        wayLons.lent { wlo in
                            Array(flows_tags_toll_stretches(rla, rlo, c, wla, wlo))
                        }
                    }
                }
            }
        }
        guard flat.count >= 2, flat.count % 2 == 0 else { return ([], 0) }
        return tollAnswer(flat)
    }

    /// Meters along `route` to each stop where the driver is inspected: the
    /// border-control posts standing on the road, one figure per border
    /// (rust/flows-core tags_and_replies.rs `inspection_stops`).
    static func inspectionStops(_ posts: [PostedLimit], route: [CLLocationCoordinate2D]) -> [Double] {
        let points = posts.compactMap(\.line.first)
        // The bridge never sees an empty buffer.
        guard !points.isEmpty, route.count > 1 else { return [] }
        return route.map(\.latitude).lent { rla in
            route.map(\.longitude).lent { rlo in
                points.map(\.latitude).lent { pla in
                    points.map(\.longitude).lent { plo in
                        Array(flows_tags_inspection_stops(rla, rlo, pla, plo))
                    }
                }
            }
        }
    }

    private static func tollAnswer(_ flat: [Double])
        -> (stretches: [(start: Double, end: Double)], usd: Double)
    {
        let usd = flat.lent { flows_tags_toll_estimate_usd($0) }
        let pairs = stride(from: 0, to: flat.count, by: 2).map { (start: flat[$0], end: flat[$0 + 1]) }
        return (pairs, usd)
    }
}

/// Network side: cached, capped, best-effort fetchers for the attributes.
actor RouteAttributeFetcher {
    static let shared = RouteAttributeFetcher()

    // Elevation and FEMA zone membership are static facts, so entries never
    // go stale — but "bounded by corridors driven this session" is a weaker
    // bound than it sounds at a 0.01° key (a heavy replanning session
    // reaches five figures), so both carry the same overflow cap as
    // restrictionCache below. Undated caches → dropHalf.
    private var elevationCache: [String: Double?] = [:]
    private var floodZoneCache: [String: Bool?] = [:]  // key -> high-risk?
    private var restrictionCache:
        [String:
            (
                fetched: Date,
                clearances: [PostedLimit],
                weights: [PostedLimit],
                tolls: [PostedLimit],
                posts: [PostedLimit]
            )] = [:]
    /// The exact boxes each cached answer looked at (south, west, north,
    /// east, flat), so a road almost the same as one already checked (the
    /// same trip through an added stop) is answered from what is held.
    private var restrictionBoxes: [String: [Double]] = [:]

    /// The limits held by every fresh answer, each once.
    private static func merged(_ lists: [[PostedLimit]]) -> [PostedLimit] {
        var seen = Set<String>()
        var out: [PostedLimit] = []
        for limit in lists.joined() {
            let first = limit.line.first
            let id =
                "\(limit.value)|\(first?.latitude ?? 0)|\(first?.longitude ?? 0)|\(limit.line.count)"
            if seen.insert(id).inserted { out.append(limit) }
        }
        return out
    }

    private func key(_ c: CLLocationCoordinate2D) -> String {
        "\(Int((c.latitude * 100).rounded()))|\(Int((c.longitude * 100).rounded()))"
    }

    /// One live fetch per rounded coordinate: grade sampling and the flood
    /// waterline probe hit the same cells from concurrent route hydrations,
    /// and each miss used to spawn its own EPQS/NFHL request through the
    /// actor's reentrancy window.
    private var elevationInFlight: [String: Task<Double?, Never>] = [:]
    private var floodZoneInFlight: [String: Task<Bool?, Never>] = [:]

    /// BATCHED elevations, order-aligned with `points` — ONE Open-Meteo
    /// request per 100 points (keyless, already an app provider for
    /// air-quality; Copernicus GLO-90 DEM) with the per-point EPQS fetcher
    /// as the fallback for anything the batch can't answer. A route's
    /// attribute pass asked EPQS ~105 separate questions; this asks 1-2.
    /// Bonus: GLO-90 is continent-wide, so grades now resolve on Canadian
    /// and Mexican corridors where EPQS has no coverage. Grade sampling at
    /// ≥1.2 km spacing is insensitive to the DEMs' vertical-accuracy
    /// difference (a few m RMSE over ≥1.2 km is <0.4% grade). Same
    /// contracts as elevation(at:): per-cell cache, failures never cached.
    func elevations(at points: [CLLocationCoordinate2D]) async -> [Double?] {
        var out = [Double?](repeating: nil, count: points.count)
        var missing: [(Int, CLLocationCoordinate2D)] = []
        for (i, p) in points.enumerated() {
            if let cached = elevationCache[key(p)] {
                out[i] = cached
            } else {
                missing.append((i, p))
            }
        }
        guard !missing.isEmpty else { return out }
        var start = 0
        while start < missing.count {
            let chunk = Array(missing[start..<min(start + 100, missing.count)])
            start += chunk.count
            let lats = chunk.map { $0.1.latitude.fixed(5) }.joined(separator: ",")
            let lons = chunk.map { $0.1.longitude.fixed(5) }.joined(separator: ",")
            guard
                let url = URL(
                    string:
                        "https://api.open-meteo.com/v1/elevation?latitude=\(lats)&longitude=\(lons)"),
                let (data, resp) = try? await ThrottledNet.fetch(url),
                (resp as? HTTPURLResponse)?.statusCode == 200,
                let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                let elevs = json["elevation"] as? [Double], elevs.count == chunk.count
            else {
                FlowsDiag.logThrottled(
                    key: "elev.batchFail", .warn, "elevation",
                    "Open-Meteo batch failed — \(chunk.count) points riding per-point EPQS")
                continue  // whole chunk rides the EPQS fallback below
            }
            for (j, (i, p)) in chunk.enumerated() {
                out[i] = elevs[j]
                elevationCache[key(p)] = elevs[j]
            }
        }
        if elevationCache.count > 4000 { CacheEviction.dropHalf(&elevationCache) }
        // Anything the batch couldn't answer: the per-point EPQS path, with
        // its own cache/coalescing/no-failure-caching semantics.
        await withTaskGroup(of: (Int, Double?).self) { group in
            for (i, p) in missing where out[i] == nil {
                group.addTask { (i, await self.elevation(at: p)) }
            }
            for await (i, v) in group { out[i] = v }
        }
        return out
    }

    /// USGS EPQS point elevation (meters); nil on failure/no-coverage.
    /// Failures are NOT cached — an outage tonight must not read as
    /// "no elevation here" forever once the service recovers. (Dead-host
    /// fan-outs are contained by ThrottledNet's per-host breaker.)
    func elevation(at c: CLLocationCoordinate2D) async -> Double? {
        let k = key(c)
        if let cached = elevationCache[k] { return cached }
        if let running = elevationInFlight[k] { return await running.value }
        let lat = c.latitude
        let lon = c.longitude
        let task = Task<Double?, Never> {
            guard
                let url = URL(
                    string:
                        "https://epqs.nationalmap.gov/v1/json?x=\(lon.fixed(5))&y=\(lat.fixed(5))&wkid=4326&units=Meters&includeDate=false"
                ),
                let (data, resp) = try? await ThrottledNet.fetch(url),
                (resp as? HTTPURLResponse)?.statusCode == 200,
                let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else { return nil }
            if let v = json["value"] as? Double { return v }
            if let s = json["value"] as? String { return Double(s) }
            return nil
        }
        elevationInFlight[k] = task
        let value = await task.value
        elevationInFlight[k] = nil
        guard let value else { return nil }
        elevationCache[k] = value
        if elevationCache.count > 4000 { CacheEviction.dropHalf(&elevationCache) }
        return value
    }

    /// FEMA NFHL: is the point inside a high-risk (A*/V*) flood zone?
    /// nil on failure (unknown ≠ safe ≠ risky).
    func highRiskFloodZone(at c: CLLocationCoordinate2D) async -> Bool? {
        let k = key(c)
        if let cached = floodZoneCache[k] { return cached }
        if let running = floodZoneInFlight[k] { return await running.value }
        let lat = c.latitude
        let lon = c.longitude
        let task = Task<Bool?, Never> {
            let urlString =
                "https://hazards.fema.gov/arcgis/rest/services/public/NFHL/MapServer/28/query"
                + "?geometry=\(lon.fixed(5)),\(lat.fixed(5))"
                + "&geometryType=esriGeometryPoint&inSR=4326&spatialRel=esriSpatialRelIntersects"
                + "&outFields=FLD_ZONE&returnGeometry=false&f=json"
            guard let url = URL(string: urlString),
                let (data, resp) = try? await ThrottledNet.fetch(url),
                (resp as? HTTPURLResponse)?.statusCode == 200,
                let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                let features = json["features"] as? [[String: Any]]
            else { return nil }
            let zones = features.compactMap {
                ($0["attributes"] as? [String: Any])?["FLD_ZONE"] as? String
            }
            return zones.contains(where: RouteAttributes.isHighRiskFloodZone)
        }
        floodZoneInFlight[k] = task
        let result = await task.value
        floodZoneInFlight[k] = nil
        // Cache real answers (true/false), never failures — a FEMA hiccup
        // must not pin "unknown" on this cell for the app's lifetime.
        if result != nil {
            floodZoneCache[k] = result
            if floodZoneCache.count > 4000 { CacheEviction.dropHalf(&floodZoneCache) }
        }
        return result
    }

    /// OSM Overpass: posted clearances (meters, below 5.5 m) AND posted
    /// weight limits (pounds, below the relevance cap) inside the corridor
    /// bounding boxes — clearances feed the vehicle-height slider, weight
    /// limits the bridge-weight check. Both tags ride ONE query so the
    /// second check adds no Overpass load (the instances are strictly
    /// rate-limited). nil on failure/rate-limit.
    /// Each way's whole line and tags ride along so the caller keeps only
    /// limits on roads the route drives (RouteAttributes.onRoute) — the
    /// ±3 km corridor boxes also catch parking garages, driveways and roads
    /// crossing under or over the route (a 6 ft garage bar was failing whole
    /// interstates like I-65, and every route into downtown Milwaukee).
    /// The corridor's TOLL ROADS (`toll=yes` on a road) ride the same query:
    /// their lines say which stretches of the route cost a toll
    /// (`RouteAttributes.tollStretches`). Their `value` is unused (0).
    /// So do the corridor's INSPECTION POSTS (`barrier=border_control`
    /// points: country borders and other posts where drivers stop to be
    /// checked), each a one-point line (`RouteAttributes.inspectionStops`).
    func postedRestrictions(inBoxes boxes: [(s: Double, w: Double, n: Double, e: Double)])
        async -> (
            clearances: [PostedLimit], weights: [PostedLimit], tolls: [PostedLimit],
            posts: [PostedLimit]
        )?
    {
        guard !boxes.isEmpty else { return ([], [], [], []) }
        // Bridges are static infrastructure — re-scoring the same route (same
        // corridor boxes) must not re-query Overpass, which is strictly
        // rate-limited. Key on the rounded boxes; only successes are cached
        // (a failure must stay retryable), on a long TTL that still stretches
        // on a strained device.
        let cacheKey = boxes.map { "\($0.s.fixed(2)),\($0.w.fixed(2)),\($0.n.fixed(2)),\($0.e.fixed(2))" }
            .joined(separator: ";")
        if let c = restrictionCache[cacheKey],
            Date().timeIntervalSince(c.fetched) < AdaptiveTuning.shared.ttl(6 * 3600)
        {
            return (c.clearances, c.weights, c.tolls, c.posts)
        }
        // Adding a stop bends the road a little, so its boxes are new but
        // lie inside boxes already looked at. Then the held answers are the
        // answer: more limits than these boxes hold is harmless (the caller
        // keeps only limits on roads the route drives), and "covered" is
        // exact, never a guess (flows_core::box_cover).
        let ttl = AdaptiveTuning.shared.ttl(6 * 3600)
        let fresh = restrictionCache.filter { Date().timeIntervalSince($0.value.fetched) < ttl }
        let have = fresh.keys.flatMap { restrictionBoxes[$0] ?? [] }
        let need = boxes.flatMap { [$0.s, $0.w, $0.n, $0.e] }
        if !have.isEmpty, need.lent({ n in have.lent { h in flows_geo_boxes_cover(n, h) } }) {
            let held = Array(fresh.values)
            return (
                Self.merged(held.map(\.clearances)), Self.merged(held.map(\.weights)),
                Self.merged(held.map(\.tolls)), Self.merged(held.map(\.posts))
            )
        }
        let clauses = boxes.map {
            let bbox = "\($0.s.fixed(4)),\($0.w.fixed(4)),\($0.n.fixed(4)),\($0.e.fixed(4))"
            return "way[\"maxheight\"](\(bbox));way[\"maxweight\"](\(bbox));"
                + "way[\"toll\"=\"yes\"][\"highway\"](\(bbox));"
                + "node[\"barrier\"=\"border_control\"](\(bbox));"
        }.joined()
        let query = "[out:json][timeout:10];(\(clauses));out geom tags;"
        // Through the shared mirror ladder — the main instance rate-limits
        // under load, which used to leave the route card in "Bridges:
        // checking…" forever. This query POSTs route corridor coordinates,
        // which is why that endpoint set is limited to trusted EU operators.
        // (This function carried a private copy of the ladder's loop; it
        // now calls the ladder.)
        guard let elements = await LiveHazardFeedFetcher.overpassElements(post: query)
        else { return nil }
        var clearanceHits: [PostedLimit] = []
        var weightHits: [PostedLimit] = []
        var tollHits: [PostedLimit] = []
        var postHits: [PostedLimit] = []
        for el in elements {
            guard let rawTags = el["tags"] as? [String: Any] else { continue }
            let tags = rawTags.compactMapValues { $0 as? String }
            // An inspection post is a point, not a road: a border-control
            // booth where drivers stop to be checked.
            if tags["barrier"] == "border_control",
                let lat = el["lat"] as? Double, let lon = el["lon"] as? Double
            {
                postHits.append(
                    PostedLimit(
                        value: 0, line: [CLLocationCoordinate2D(latitude: lat, longitude: lon)],
                        tags: tags))
                continue
            }
            let line: [CLLocationCoordinate2D] = (el["geometry"] as? [[String: Any]] ?? [])
                .compactMap { node in
                    guard let lat = node["lat"] as? Double, let lon = node["lon"] as? Double
                    else { return nil }
                    return CLLocationCoordinate2D(latitude: lat, longitude: lon)
                }
            if let mh = tags["maxheight"],
                let m = RouteAttributes.clearanceMeters(fromOSM: mh), m < 5.5
            {
                clearanceHits.append(PostedLimit(value: m, line: line, tags: tags))
            }
            if let mw = tags["maxweight"],
                let lbs = RouteAttributes.weightLimitLbs(fromOSM: mw),
                lbs < RouteAttributes.weightLimitCapLbs
            {
                weightHits.append(PostedLimit(value: lbs, line: line, tags: tags))
            }
            if tags["toll"] == "yes", tags["highway"] != nil {
                tollHits.append(PostedLimit(value: 0, line: line, tags: tags))
            }
        }
        restrictionCache[cacheKey] = (Date(), clearanceHits, weightHits, tollHits, postHits)
        restrictionBoxes[cacheKey] = need
        if restrictionCache.count > 60 {
            CacheEviction.dropOldestHalf(&restrictionCache) { $0.fetched }
            restrictionBoxes = restrictionBoxes.filter { restrictionCache[$0.key] != nil }
        }
        return (clearanceHits, weightHits, tollHits, postHits)
    }
}
