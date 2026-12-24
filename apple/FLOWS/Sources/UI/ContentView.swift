// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import Combine
import MapKit
import SwiftUI

/// Root view — one Apple Maps surface, mode-dependent chrome floated over it.
/// The same adaptive rules as the web app's responsive CSS, expressed in
/// size classes: compact width (iPhone) stacks panels top/bottom; regular
/// width (iPad, macOS) floats them in the corners like the desktop web UI.
extension BadgeClustering.Item where Kind == HazardKind {
    /// Stable identity for MapKit diffing: location + hazard kind.
    var stableID: String {
        "\(coordinate.latitude),\(coordinate.longitude),\(kind.name)"
    }
}

struct ContentView: View {
    @EnvironmentObject private var model: AppModel
    /// Places a Food search found: drawn as green stars (D-Q).
    @ObservedObject private var foodStars = FoodSearchStars.shared
    /// The walkthrough's "seen" flag (`Onboarding.seen`), watched so that
    /// "Redo Walkthrough" brings the walkthrough back at once.
    @AppStorage("flows.onboarding.seen") private var walkthroughSeen = false
    /// The tutorial covers the screen while it shows (H1).
    @ObservedObject private var tutorial = Tutorial.shared
    // Cold start frames CONUS instead of a blank void; the first GPS fix
    // narrows to the user's area (see onReceive below).
    @State private var camera: MapCameraPosition = .region(
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 39.5, longitude: -98.35),
            span: MKCoordinateSpan(latitudeDelta: 42, longitudeDelta: 60)))
    @State private var visibleRegion: MKCoordinateRegion?
    /// Navigation camera mode: follows GPS until the user pans; a re-center
    /// button restores following (Apple/Google Maps behavior).
    @State private var cameraFollows = true
    /// The clock that gives the map back its usual view: 10 seconds after
    /// the last map touch (owner rule 2026-11-14).
    @State private var idleReturnTask: Task<Void, Never>?
    @State private var frameTripTask: Task<Void, Never>?
    /// The list place the trip framing also holds; see `showFocusedMark`.
    @State private var framedPlaceID: String?
    /// The forward-facing chase view waits for the vehicle to actually MOVE:
    /// at GO the map holds a flat street-scale overview, and the first real
    /// motion (speed + course) pitches it into the heading-up chase — which
    /// then STAYS engaged through red lights (momentary stops must not flip
    /// the view back).
    @State private var chaseEngaged = false
    /// The last real course the chase saw, and when it last moved the camera:
    /// the camera eases toward that course and glides at the pace of the fixes.
    @State private var chaseCourse: Double?
    @State private var lastChaseAt: Date?
    /// Stable identity for the reach-circle tick: built inline, the publisher
    /// was recreated (and its 30 s countdown restarted) on every re-render —
    /// at ~1 Hz GPS ticks it never fired at all.
    @State private var redAlertTimer = Timer.publish(
        every: 30, tolerance: 5, on: .main, in: .common
    ).autoconnect()
    /// Last settled camera heading (deg). A pan during navigation KEEPS the
    /// camera's heading-up rotation — the marker must rotate relative to the
    /// world's rotation, not assume a panned camera is north-up.
    @State private var cameraHeading: Double = 0
    /// The camera's last reported distance. Re-deriving it from the visible
    /// span each fix (span × 111 km × 1.4) compounded a little every time
    /// the map re-centred, so a heading-up follow crept out over a drive.
    @State private var cameraDistance: Double = 0
    /// Fuel stations was opened in this Trip Options visit: its lines stay up.
    @State private var fuelLinesOn = false
    /// Where the vehicle marker is DRAWN. Slid toward each new fix rather
    /// than snapped to it — see VehicleTrack.
    @State private var drawnFix: CLLocationCoordinate2D?
    @State private var drawnHeading: Double?
    @State private var lastFixAt: Date?
    /// Pitch the chase camera last used, for picking the marker's aspect.
    @State private var cameraPitch: Double = 0
    /// What the CHASE just asked the camera for.
    ///
    /// `onMapCameraChange` only reports a settle, which is too late and too
    /// coarse to dress the vehicle marker: at GO the camera pitches forward
    /// immediately while the settle callback still says pitch 0, so the
    /// marker showed the roof view from behind the car. The chase knows the
    /// angle it just requested, so it records it and the marker uses that;
    /// a free pan falls back to the settled values.
    @State private var chaseAngle: (heading: Double, pitch: Double)?
    /// Set while THIS view moves the camera, so onMapCameraChange can tell
    /// our animations from the user's gestures.
    @State private var programmaticCameraMove = Date.distantPast
    @State private var didAutoCenterOnFix = false
    /// NA-wide planning-mode hazards from live NWS grid points (banded R
    /// equations). Refetched when the camera settles on a new area.
    @State private var viewportHazards: [ViewportHazard] = []
    @State private var viewportHazardKey = ""
    @State private var lastViewportRefresh = Date.distantPast
    /// Trailing-edge debounce task for the viewport sweep (so a settle that
    /// arrives early isn't dropped and lost until the next camera move).
    @State private var viewportSweepTask: Task<Void, Never>?
    /// A hazard sweep is out for the area on screen.
    @State private var viewportSweeping = false
    /// Cached clustered badges — recomputed only when `viewportHazards` changes,
    /// not on every view-body render (the clustering is O(n²)).
    @State private var clusteredBadgesCache: [BadgeClustering.Item<HazardKind>] = []
    /// The live warning each cached badge carries to its tap card, by the
    /// badge's `stableID` (see `refreshViewportBadgeEvents`).
    @State private var viewportBadgeEvents: [String: String] = [:]

    /// A precomputed risk-area polygon (a ZCTA ring or a hull blob) with its
    /// worst-band score — built once per sweep so the map body doesn't re-run the
    /// O(U²) `RiskBlob.clusters` + per-blob membership scans on every render.
    struct RiskAreaOverlay: Identifiable {
        let id: String
        let ring: [CLLocationCoordinate2D]
        let score: Double
        /// The area's dominant hazard kind — colors the TYPE stripes.
        let kind: HazardKind
        /// Alternating diagonal stripes clipped to the ring, drawn as
        /// MapPolyline segments (MapKit ignores pattern-image fills). The fill
        /// itself stays transparent: risk-level stripes and hazard-type stripes
        /// interleave — e.g. green/blue alternating = low risk / flood.
        let riskStripes: [[CLLocationCoordinate2D]]
        let typeStripes: [[CLLocationCoordinate2D]]
    }

    /// Scan-line hatch: diagonal (lat+lon = k) segments clipped to a polygon.
    /// Even–odd pairing of the edge intersections handles concave rings.
    /// Returns TWO interleaved stripe sets (alternate hatch lines), so the risk
    /// color and the hazard color can alternate across the same area.
    /// Hatch with the stripe count bounded by the ring's own height, and
    /// skipped entirely beyond state scale (they are sub-pixel there).
    private static func boundedHatch(
        _ ring: [CLLocationCoordinate2D], minSpacing: Double,
        region: MKCoordinateRegion?
    )
        -> (even: [[CLLocationCoordinate2D]], odd: [[CLLocationCoordinate2D]])
    {
        if let span = region?.span.latitudeDelta, span > 3 { return ([], []) }
        let lats = ring.map(\.latitude)
        let height = (lats.max() ?? 0) - (lats.min() ?? 0)
        return hatchLines(ring, spacingDeg: max(minSpacing, height / 12))
    }

    private static func hatchLines(
        _ ring: [CLLocationCoordinate2D],
        spacingDeg: Double
    )
        -> (even: [[CLLocationCoordinate2D]], odd: [[CLLocationCoordinate2D]])
    {
        guard ring.count >= 3 else { return ([], []) }
        let ks = ring.map { $0.latitude + $0.longitude }
        guard let lo = ks.min(), let hi = ks.max(), hi > lo else { return ([], []) }
        var even: [[CLLocationCoordinate2D]] = []
        var odd: [[CLLocationCoordinate2D]] = []
        var k = lo + spacingDeg
        var line = 0
        while k < hi {
            var hits: [CLLocationCoordinate2D] = []
            for i in 0..<ring.count {
                let a = ring[i]
                let b = ring[(i + 1) % ring.count]
                let ka = a.latitude + a.longitude
                let kb = b.latitude + b.longitude
                // Half-open (<= vs >), not a strict sign test: a vertex lying
                // EXACTLY on the scan line must count as one crossing, not
                // zero from both incident edges — an odd hit count shifts the
                // even-odd pairing and paints stripes outside a concave ring.
                if (ka <= k) != (kb <= k) {
                    let t = (k - ka) / (kb - ka)
                    hits.append(
                        CLLocationCoordinate2D(
                            latitude: a.latitude + t * (b.latitude - a.latitude),
                            longitude: a.longitude + t * (b.longitude - a.longitude)))
                }
            }
            hits.sort { $0.longitude < $1.longitude }
            var j = 0
            while j + 1 < hits.count {
                if line % 2 == 0 { even.append([hits[j], hits[j + 1]]) } else { odd.append([hits[j], hits[j + 1]]) }
                j += 2
            }
            k += spacingDeg
            line += 1
        }
        return (even, odd)
    }
    @State private var zctaOverlays: [RiskAreaOverlay] = []
    @State private var blobOverlays: [RiskAreaOverlay] = []

    /// Recompute the ZCTA + blob risk-area overlays from the current
    /// `viewportHazards` and `zctaRings`. Called once per sweep (and once when the
    /// ZCTA rings resolve), NOT per render — this holds the O(U²) clustering and
    /// the O(K·E) worst-scans off the hot map-render path.
    /// `ringsResolved` says whether this sweep has already looked up the ZIP
    /// boundaries for its points; until it has, a point new to the map
    /// inside the US box has no blob (RiskAreaFallback.blobWaits).
    private func rebuildRiskOverlays(ringsResolved: Bool) {
        let elevated = viewportHazards.filter {
            $0.realized >= model.riskDisplayFloor
        }
        let worstAll = elevated.map { $0.realized }.max() ?? 0.25
        let fallbackKind =
            elevated.max(by: { $0.realized < $1.realized })?.kind
            ?? HazardStyle.kind(forFamily: "environmental")
        // Each ZIP ring takes ITS OWN worst hazard (nearest its centroid) — that
        // drives both the risk-level stripe (score) and the hazard-type stripe.
        zctaOverlays = zctaRings.keys.sorted().compactMap { code in
            guard let ring = zctaRings[code] else { return nil }
            let c = RiskAreaFallback.centroid(of: ring)
            // The ring's WORST hazard, which is what the stripes claim to
            // show — the code used to take the merely NEAREST one, so a mild
            // reading beside the centroid could name a ZIP that had something
            // far worse inside it. Points inside the ring are the ring's own;
            // if none fell inside, fall back to the nearest.
            let inside = elevated.filter {
                HazardFeedScores.pointInPolygon($0.coordinate, ring)
            }
            let near =
                inside.max(by: { $0.realized < $1.realized })
                ?? elevated.map { ($0, POIRanking.meters($0.coordinate, c)) }
                .min(by: { $0.1 < $1.1 })?.0
            // Every stripe is its own MapPolyline, re-diffed on every model
            // publish; forty rings at a fixed 0.012° spacing put hundreds of
            // overlays on the map and made the planning screen crawl on a
            // large Mac window. Bound it: ~6 stripes per list per ring, and
            // none at all beyond state scale, where they are invisible.
            let hatch = Self.boundedHatch(ring, minSpacing: 0.012, region: visibleRegion)
            return RiskAreaOverlay(
                id: code, ring: ring,
                score: near?.realized ?? worstAll,
                kind: near?.kind ?? fallbackKind,
                riskStripes: hatch.even, typeStripes: hatch.odd)
        }
        // Hull blobs are the FALLBACK area, never an overlapping duplicate:
        // a point inside a resolved ZCTA ring is covered by that ring; a US
        // point merely NEAR a ring (within a sample radius) is part of the same
        // risk area — drawing a hull on top of the ZIP boundary painted the
        // "multiple overlapping risks" the map must not show. Blobs remain for
        // Canada/Mexico and for US points whose ZIP truly hasn't resolved.
        let ringCentroids = zctaRings.values.map { RiskAreaFallback.centroid(of: $0) }
        let unresolved = elevated.filter { pt in
            if zctaRings.values.contains(where: {
                HazardFeedScores.pointInPolygon(pt.coordinate, $0)
            }) {
                return false
            }
            let inCONUS = RiskAreaFallback.inZIPBox(pt.coordinate)
            if inCONUS,
                ringCentroids.contains(where: {
                    POIRanking.meters($0, pt.coordinate) < viewportHazardRadius * 2
                })
            {
                return false
            }  // same risk area as an already-drawn ZIP
            // Inside the US a hull blob is a PLACEHOLDER for a ZIP boundary
            // that hasn't resolved yet. Drawing it means a big rough box
            // appears and then visibly snaps into the real outline a moment
            // later — the "large risk boxes before they settle" flicker.
            // Wait for the boundary instead; outside CONUS the blob is the
            // permanent answer, so it still draws immediately. (This keyed
            // off the ZIP-score bundle being parsed, which is true seconds
            // after launch, so every later sweep still flashed boxes.) Only
            // a point new to the map waits: the rough box also takes in
            // Toronto and the Great Lakes, and a blob the last lookups kept
            // blinked out at every re-sweep while it waited again.
            if RiskAreaFallback.blobWaits(
                at: pt.coordinate, lookupsDone: ringsResolved,
                placedBefore: zipPlacedPoints.contains(pt.id))
            {
                return false
            }
            return true
        }
        if ringsResolved { zipPlacedPoints = Set(elevated.map(\.id)) }
        // No ZIP under these points — open water, Canada, Mexico: a CIRCLE
        // around each group of neighbouring points, never a box. (A padded
        // hull of one point was a square: "squares over the water".)
        let groups = RiskBlob.clusters(
            unresolved.map(\.coordinate),
            adjacencyMeters: viewportHazardRadius * 3)
        blobOverlays = groups.map { group in
            let members = elevated.filter { pt in
                group.contains(where: {
                    $0.latitude == pt.coordinate.latitude
                        && $0.longitude == pt.coordinate.longitude
                })
            }
            let worstMember = members.max(by: { $0.realized < $1.realized })
            let center = CLLocationCoordinate2D(
                latitude: group.map(\.latitude).reduce(0, +) / Double(max(group.count, 1)),
                longitude: group.map(\.longitude).reduce(0, +) / Double(max(group.count, 1)))
            let reach = group.map { POIRanking.meters($0, center) }.max() ?? 0
            let ring = RiskAreaFallback.circleRing(
                center: center,
                radiusMeters: reach + viewportHazardRadius)
            let hatch = Self.boundedHatch(ring, minSpacing: 0.02, region: visibleRegion)
            // Named by where it stands, so the map keeps the same circle
            // from sweep to sweep instead of redrawing it under a new id.
            return RiskAreaOverlay(
                id: "circle-\(center.latitude.fixed(3))|\(center.longitude.fixed(3))",
                ring: ring,
                score: worstMember?.realized ?? 0.25,
                kind: worstMember?.kind ?? fallbackKind,
                riskStripes: hatch.even, typeStripes: hatch.odd)
        }
        rebuildViewportBadges()
    }

    /// One icon per risky area — every ZIP, and every circle off the ZIP
    /// map, whose risk reaches the icon floor — thinned so the screen never
    /// crowds (BadgeClustering.declutter): worst first, none nearer than a
    /// sixth of the visible map to one already placed. Zooming in leaves
    /// room for more. Each icon stands inside its own area.
    private func rebuildViewportBadges() {
        let candidates = (zctaOverlays + blobOverlays)
            .filter { $0.score >= model.riskIconFloor }
            .map {
                BadgeClustering.Item(
                    coordinate: RiskAreaFallback.iconAnchor(of: $0.ring),
                    kind: $0.kind, score: $0.score)
            }
        clusteredBadgesCache = BadgeClustering.declutter(
            candidates,
            minSeparationMeters: badgeSpacingMeters)
        refreshViewportBadgeEvents()
    }

    /// How far apart the map's icons stand: a sixth of the shorter side of
    /// the visible map.
    private var badgeSpacingMeters: CLLocationDistance {
        guard let r = visibleRegion else { return 30_000 }
        let tall = r.span.latitudeDelta * 111_320
        let wide = r.span.longitudeDelta * 111_320 * cos(r.center.latitude * .pi / 180)
        return max(min(tall, wide) / 6, 400)
    }
    struct ViewportHazard: Identifiable {
        /// Stable id from the grid coordinate, so MapKit diffs overlays by
        /// LOCATION across refreshes instead of by array index — an index key
        /// remapped every non-deterministic sweep, smearing/ghosting circles.
        var id: String { "\(coordinate.latitude),\(coordinate.longitude)" }
        let coordinate: CLLocationCoordinate2D
        let kind: HazardKind
        let score: Double
        /// Live per-family scores at this grid point (banded R equations) —
        /// what makes the Map Filter families work ACROSS North America,
        /// not just where the WI export has ZIPs. Merges rain PROBABILITY into
        /// the Flood/Storm filters (a predictive overlay), so it is NOT what the
        /// band keys off — `bandInput` is.
        var familyScores: [String: Double] = [:]
        /// The driving-safety realized/predictor split the risk BAND keys off:
        /// realized primaries (impassable road / direct traversal danger) vs.
        /// predictors (precip probability, forecast winter, wind, heat…). Built
        /// per point in the viewport sweep from live gauges/outlooks/perimeters.
        var bandInput: [String: Double] = [:]
        /// The live NWS/ECCC event in force at this point, if one named it.
        var alertEvent: String? = nil
        /// When this reading was taken, so a point the grid no longer
        /// samples (after a pan) ages out instead of staying forever.
        var sampledAt = Date()
        /// The point's REALIZED risk under the primary/secondary model
        /// (`RiskEquations.realizedRisk`): primary hazards can reach Red;
        /// secondary predictors amplify a realized primary but are capped below
        /// Red on their own. Keys off `bandInput`, so precip PROBABILITY and a
        /// forecast of snow can no longer read as a life-threatening primary.
        var realized: Double { RiskEquations.realizedRisk(bandInput) }
    }
    private var viewportHazardRadius: CLLocationDistance {
        guard let span = visibleRegion?.span.latitudeDelta else { return 20_000 }
        return max(min(span * 111_000 / 9, 60_000), 8_000)
    }
    /// How often the planning sweep re-samples a map left where it is.
    private static let viewportResweepSeconds: Double = 300
    /// How long the grid waits for the slow feeds before it draws a first
    /// pass without them, in tenths of a second.
    private static let viewportFeedWaitTenths = 15
    /// Tapped risk symbol → summary card state.
    struct HazardTapInfo: Identifiable {
        let id = UUID()
        let kind: HazardKind
        let coordinate: CLLocationCoordinate2D
        let score: Double?
        var sourceURL: URL? = nil
        /// The live warning that put this badge here, when there is one.
        var event: String? = nil
        /// A tap on the long-term risk map (20 years of storm records), not
        /// on today's weather — the card says which.
        var longTerm = false
    }
    @State private var hazardInfo: HazardTapInfo?
    /// How much the open card's score moves at its place ("σ"), looked up
    /// once when the card opens; nil when it is not known.
    @State private var hazardSigma: (card: UUID, value: Double?)?
    /// The record families shown on the map as this hazard.
    private func recordFamilies(kindName: String) -> [String] {
        model.riskField.families.filter { HazardStyle.kind(forFamily: $0).name == kindName }
    }
    /// A place on the map itself the driver tapped (Apple's own points of
    /// interest), waiting on "Add it to your trip?".
    @State private var pickedRaw: AnyHashable?

    /// The tapped place, from the selection the map holds.
    private var pickedFeature: MapFeature? {
        if #available(iOS 18.0, macOS 15.0, *) {
            return (pickedRaw as? MapSelection<Int>)?.feature
        }
        return nil
    }

    /// The map's selection: Apple's own places only (FLOWS's pins and
    /// badges are buttons of their own).
    @available(iOS 18.0, macOS 15.0, *)
    private var featureSelection: Binding<MapSelection<Int>?> {
        Binding(
            get: { pickedRaw as? MapSelection<Int> },
            set: { pickedRaw = $0.map(AnyHashable.init) })
    }
    /// What adding a tapped place did — shown for a few seconds.
    /// The map key steps aside while any chrome would sit on it
    /// (ChromeOverlapReporter decides).
    /// How much of the map the driving chrome really covers, measured.
    @State private var chromeCover = ChromeCoverBox()
    /// The window's safe-area insets, for turning chrome frames into cover.
    @State private var safeInsets = EdgeInsets()
    @State private var redAlertTick = 0
    /// Demo/gallery hooks (FLOWS_DEMO env: "gallery" | "redalert" | "chrome" | "drive").
    @State private var showDemoGalleryRoot = false
    /// Real ZIP (ZCTA) rings for elevated US risk points — Census TIGERweb.
    @State private var zctaRings: [String: [CLLocationCoordinate2D]] = [:]
    /// The elevated sweep points (`ViewportHazard.id`) the last finished
    /// ZIP lookups placed: each sits in a ZIP outline, or is a blob for good
    /// (outside every ZIP, past the lookup cap, or its lookup failed).
    @State private var zipPlacedPoints: Set<String> = []
    /// The ZIP each elevated sweep point was last found in (point id → ZIP),
    /// so a lookup past the per-sweep cap, or one still loading, keeps the
    /// outline it had instead of blinking it off the map.
    @State private var zipOfPoint: [String: String] = [:]

    /// Cached (see `clusteredBadgesCache`) so the O(n²) clustering runs once per
    /// sweep, not on every view-body evaluation (camera ticks, timers, gestures).
    private var clusteredViewportBadges: [BadgeClustering.Item<HazardKind>] {
        clusteredBadgesCache
    }

    #if os(iOS)
        @Environment(\.horizontalSizeClass) private var sizeClass
        private var isCompact: Bool { sizeClass == .compact }
    #else
        private let isCompact = false
    #endif

    /// Golden-ratio metrics from the live window (see GoldenScale) — set by
    /// the GeometryReader below and pushed into the environment for every
    /// child, so all chrome sizes as a proportion of THIS window.
    @State private var golden = GoldenScale()
    /// Where every floating window goes (WindowLayout does the math).
    @StateObject private var registry = WindowRegistry()
    /// Which left-menu screen is up, and the Plan Trip answer (P1, P3).
    @StateObject private var stageModel = PlannerStageModel()

    /// The map key (the Risk window) shows unless the driver tucked it. The
    /// window registry gives it room, or turns it into its icon when there is
    /// none, so no size test lives here.
    private var legendHasRoom: Bool {
        !model.collapsedPanels.contains("legend") && legendWouldHaveRoom
    }

    /// Whether this screen has a map key to bring back from the tray.
    private var legendWouldHaveRoom: Bool { model.mode != .navigating }

    var body: some View {
        GeometryReader { geo in
            mainStack
                .environment(\.golden, GoldenScale(size: geo.size))
                // The same unit for the size helpers (`GoldenLive`).
                .onChange(of: geo.size, initial: true) { _, size in
                    GoldenLive.shared.set(GoldenScale(size: size))
                }
                .environmentObject(registry)
                .environmentObject(stageModel)
                .onChange(of: model.mode == .choosing) { _, now in
                    if !now { stageModel.tripEnded() }
                }
                // Before the stage handler: leaving the Fuel stations list
                // checks the plan while it is still drawn.
                .onChange(of: stageModel.option) { old, new in
                    syncFuelPlan(leftFuel: old == .fuel && new != .fuel)
                    if old == .food || new == .food { refreshOvals() }
                }
                .onChange(of: stageModel.stage) { _, _ in
                    refreshOvals()
                    syncFuelPlan()
                    frameTripSoon()
                }
                .onChange(of: model.highlightedRouteID) { _, _ in frameTripSoon() }
                .onChange(of: foodStars.focusID) { _, id in showFocusedMark(id) }
                .onChange(of: foodStars.places.isEmpty) { _, empty in
                    if empty, framedPlaceID != nil {
                        framedPlaceID = nil
                        frameTripSoon()
                    }
                }
                // The windows moved while a road is being chosen (the route
                // menu came up, a side window opened or tucked): the road is
                // framed again in the part they leave free. The first plan
                // framed it before the menu had its place, and the road ran
                // under the menu.
                .onChange(of: tripFrameKey) { _, key in
                    guard key != nil, idleReturnTask == nil, model.poi.touristDetail == nil
                    else { return }
                    frameTripSoon()
                }
                .onChange(of: model.mealTimingOn) { _, _ in refreshOvals() }
                .onChange(of: stageModel.routeID) { _, _ in
                    refreshOvals()
                    syncFuelPlan()
                }
                .onChange(of: model.plannedStops.map(\.id)) { _, _ in syncFuelPlan() }
                // Trip Options is only ever open for a road that is still
                // offered. A stop added or taken off plans the roads again:
                // the options stay open on the best of the new roads.
                .onChange(of: model.routeChoices.map(\.id)) { _, ids in
                    if stageModel.stage == .tripOptions,
                        stageModel.routeID.map({ !ids.contains($0) }) ?? true
                    {
                        if !ids.isEmpty, Set(ids) == model.stopReplanRouteIDs {
                            let best = model.highlightedRouteID
                            stageModel.routeID = best.flatMap { ids.contains($0) ? $0 : nil } ?? ids[0]
                        } else {
                            stageModel.backToRoutes()
                        }
                    }
                }
                // A filter can hide a road after the driver picked it (map data
                // that arrives late, a check that fails closed). Its options
                // close then: their GO must not start a road no longer offered.
                .onChange(of: stageModel.stage == .tripOptions ? model.filteredChoices.map(\.id) : []) { _, _ in
                    if stageModel.stage == .tripOptions, let id = stageModel.routeID,
                        model.routeChoices.contains(where: { $0.id == id }), !model.isOffered(id)
                    {
                        stageModel.backToRoutes()
                    }
                }
                // Under the walkthrough the map and planner are covered, so a
                // screen reader must not reach them either.
                .accessibilityHidden((!walkthroughSeen && model.onboarded) || tutorial.showing)
                .overlay {
                    // The walkthrough shows again after "Redo Walkthrough".
                    // The very first run shows it through WelcomeCard.
                    if !walkthroughSeen && model.onboarded {
                        WalkthroughView()
                    } else if tutorial.showing {
                        TutorialView()
                    }
                }
                .onChange(of: geo.size, initial: true) { _, size in
                    golden = GoldenScale(size: size)
                    // The chrome origin is the safe rect, so no extra insets.
                    registry.setScreen(size, safe: EdgeInsets())
                }
                .onChange(of: geo.safeAreaInsets, initial: true) { _, insets in
                    safeInsets = insets
                }
        }
        #if FLOWS_SWEEP
            .sweepSized()
            .sweepHost(model: model, registry: registry, stage: stageModel)
            .demoTripHost(model: model, stage: stageModel)
        #endif
    }

    /// Whether a detail card is open: a tapped hazard, a tourist stop or the
    /// towing limits. (The crash check-in has a row of its own in each
    /// chrome, never inside the cards' scroll.)
    private var hasDetailCards: Bool {
        model.poi.touristDetail != nil || hazardInfo != nil
            || towingInDetailColumn || pickedFeature != nil
    }

    /// While driving, Towing shows in the drive bar's own window, right above
    /// the bar (NavigationHUD.cardsContent); only the planning screens keep it
    /// in the detail column.
    private var towingInDetailColumn: Bool {
        model.showTowingCard && model.mode != .navigating
    }

    /// The detail cards, stacked in one column with the most urgent last, so
    /// it sits nearest the driver's eye above the bar. The chrome that places
    /// the column registers it (and lets it scroll) as one region.
    ///
    /// These were four independent layers once, then one slot with a guessed
    /// bottom clearance — bottomClear planning, bottomClear × 2.6 driving —
    /// which still put them on the planner, the route list, the HUD's radio
    /// and music cards and the drive bar whenever the guess missed. The
    /// chrome now places this column inside its own bottom stack, above the
    /// planner, the route list or the drive bar, so there is nothing to guess.
    private var detailCards: some View {
        VStack(spacing: GoldenLive.gap(8)) {
            if let stop = model.poi.touristDetail {
                TouristStopCard(stop: stop) { model.poi.touristDetail = nil }
                    // A new card per stop: the last stop's late answers
                    // (its stars, its "added" note) landed on this one.
                    .id(stop.id)
                    .frame(maxWidth: isCompact ? .infinity : golden.cardMax)
            }
            if let info = hazardInfo {
                hazardCard(info)
            }
            if towingInDetailColumn {
                TowingCard()
            }
            if let feature = pickedFeature {
                placeCard(feature)
            }
        }
    }

    /// A place the driver tapped on the map itself (Apple's own points of
    /// interest — a Starbucks, a park): "Add it to your trip?" — yes makes
    /// it a stop (or, with no trip yet, the destination).
    private func placeCard(_ feature: MapFeature) -> some View {
        // The two buttons stand beside the words on every screen; a long
        // name takes a second line. Under the words they left a blank band
        // beside the name and another beside the buttons (owner, 2026-11-16:
        // a pop-up with blank space is shrunk).
        // The box is no wider than its words and buttons need, on a golden
        // cut of its place.
        GoldenHug {
            HStack(spacing: GoldenLive.gap(10)) {
                placeCardWords(feature)
                Spacer(minLength: 4)
                placeCardButtons(feature)
            }
            .floatingCard()
        }
        .frame(maxWidth: isCompact ? .infinity : golden.cardMax)
    }

    @ViewBuilder private func placeCardWords(_ feature: MapFeature) -> some View {
        Image(systemName: "mappin.circle.fill")
            .scaledFont(size: 22, weight: .bold)
            .foregroundStyle(Theme.cta)
        VStack(alignment: .leading, spacing: 2) {
            Text(feature.title ?? "This place")
                .scaledFont(size: 15, weight: .bold)
                .lineLimit(2)
            // The Add button says it already (owner, 2026-11-16): no
            // "Add it to your trip?" line under the name.
            if model.mode == .planning {
                Text("Make it your destination?")
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)
            }
            // Open or closed and until when, and the number to call
            // (owner, 2026-11-14), when they are known. Only a business:
            // a town's name on the map ("Crystal Lake") brought back the
            // hours and number of some shop of that name.
            if feature.kind == .pointOfInterest {
                PlaceFactsLookup(
                    name: feature.title ?? "", coordinate: feature.coordinate, asksMap: true,
                    holdsLine: true
                )
                .scaledFont(.caption)
            }
        }
    }

    @ViewBuilder private func placeCardButtons(_ feature: MapFeature) -> some View {
        Button(model.mode == .planning ? "Go there" : "Add") {
            Task {
                let item = Self.mapItem(for: feature)
                pickedRaw = nil
                model.showPlaceNote(await model.addToTrip(item))
            }
        }
        .scaledFont(size: 14, weight: .heavy)
        .buttonStyle(.plain)
        .goldenPadding(.horizontal, 14)
        .goldenFrame(minHeight: 36)
        .background(Theme.cta)
        .foregroundStyle(Theme.onCTA)
        .clipShape(Capsule())
        Button("No") { pickedRaw = nil }
            .scaledFont(size: 14, weight: .bold)
            .buttonStyle(.plain)
            .goldenPadding(.horizontal, 12)
            .goldenFrame(minHeight: 36)
            .background(Theme.fill(0.06))
            .clipShape(Capsule())
    }

    /// A tapped map place as a stop: its name, its point and its kind (a
    /// fuel stop added this way still counts as a fill-up on arrival).
    private static func mapItem(for feature: MapFeature) -> MKMapItem {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: feature.coordinate))
        item.name = feature.title
        item.pointOfInterestCategory = feature.pointOfInterestCategory
        return item
    }

    private var mainStack: some View {
        ZStack {
            mapLayer
            // Every menu, card and banner, the tucked-menu icons and the
            // instruments live INSIDE the chrome's own stacks. The icon tray,
            // the planning alert banner, the bottom card slot and the Mac
            // settings panel used to be separate layers here, each placed by
            // a guessed offset, and any two could land on each other. A stack
            // cannot overlap its own rows.
            chromeLayer
        }
        .coordinateSpace(.named("chrome"))
        .overlayPreferenceValue(ChromeFramesKey.self) { anchors in
            GeometryReader { proxy in
                ChromeOverlapReporter(
                    frames: anchors.map { ChromeFrame(id: $0.key, rect: proxy[$0.value]) }
                        .sorted { $0.id < $1.id },
                    size: proxy.size,
                    insets: safeInsets,
                    cover: chromeCover)
            }
        }
        .sheet(isPresented: $model.showVehicleEditor) {
            VehicleEditorSheet(
                original: model.vehicle.profile,
                heightFeet: model.vehicleHeightFeet
            )
            .environmentObject(model)
            // Inside the sheet: it is presented into its own environment
            // root, and a preferredColorScheme on the PRESENTER never
            // reaches it — Settings opened bright white in a dark cab.
            .preferredColorScheme(model.resolvedColorScheme)
        }
        // A sheet is presented into its own environment root and does
        // NOT inherit the presenter's appearance — say it again here or
        // settings opens bright white in a dark cab.
        .presentationColorScheme(model.resolvedColorScheme)
        // Light by day, dark by night, on the sun at the driver's own
        // position — see DaylightClock. Settings can pin either one.
        .preferredColorScheme(model.resolvedColorScheme)
        .onAppear {
            model.refreshDaylight()
            // A week away means fuel stops happened that the app never saw.
            model.checkStaleFuelGauge()
        }
        .onReceive(model.navigation.$guidance) { guidance in
            // Navigation camera: chase the GPS fix at the engine's altitude —
            // but never fight the user; a manual pan pauses following until
            // re-center is tapped. The forward-facing pitch waits for the
            // vehicle to START MOVING: parked at GO the map holds a flat
            // overview, and the first motion with a real course engages the
            // heading-up chase, which then survives red lights.
            guard model.mode == .navigating, cameraFollows, let g = guidance,
                let coord = model.location.coordinate
            else { return }
            let wasEngaged = chaseEngaged
            if !chaseEngaged, model.location.speed > 1.2,
                model.location.course >= 0
            {
                chaseEngaged = true
            }
            // Course is -1 (unknown) when stopped: the chase keeps the last
            // course it had. Falling to 0 swung the pitched view north-up
            // at every red light the chase is meant to survive.
            if model.location.course >= 0 { chaseCourse = model.location.course }
            let course = chaseCourse ?? chaseAngle?.heading ?? 0
            // The camera swings round AFTER the vehicle: a turn shows the
            // vehicle's side until the camera is behind it again (owner,
            // 2026-11-20). The first chase frame takes the course outright.
            let heading: Double =
                !chaseEngaged
                ? 0
                : wasEngaged
                    ? VehicleTrack.easedHeading(
                        from: chaseAngle?.heading ?? course, to: course,
                        fraction: VehicleTrack.cameraCatchUp)
                    : course
            let distance = model.cameraAltitude(
                auto: chaseEngaged ? g.cameraAltitude : g.cameraAltitude * 1.4)
            // Keep the vehicle in the middle of the map the driver can SEE,
            // not the middle of the map behind the chrome. The offset moves
            // the aim point only — the zoom is untouched, so a banner opening
            // or closing never changes it.
            let pitch: Double = chaseEngaged ? (model.show3DMap ? 66 : 55) : 0
            chaseAngle = (heading, pitch)
            // Glide at the pace of the fixes, the same linear slide the
            // marker takes, so the map moves smoothly under a still vehicle
            // instead of starting and stopping each second (owner,
            // 2026-11-20: "smooth rather than hopping").
            let now = Date()
            let gap = lastChaseAt.map { now.timeIntervalSince($0) } ?? 1
            lastChaseAt = now
            moveCamera(
                glide: wasEngaged ? VehicleTrack.slideSeconds(gap: gap) : nil,
                .camera(
                    MapCamera(
                        centerCoordinate: CameraZoom.chaseCenter(
                            vehicle: coord, headingDegrees: heading,
                            distanceMeters: distance,
                            topCover: chromeTopFraction, bottomCover: chromeBottomFraction),
                        distance: distance,
                        heading: heading,
                        pitch: pitch)))
        }
        // FLIGHT camera: with the plane option chosen, the map follows the
        // traveler by phase — airport-close like walking (before takeoff and
        // on approach), continent-wide at cruise (CameraZoom.flightAltitude).
        // It engages only while actually MOVING, so browsing the choices
        // never fights the camera; a pan pauses it, and picking the plane
        // card again resumes.
        .onReceive(model.location.$latest.compactMap { $0 }) { fix in
            guard model.mode != .navigating, cameraFollows else { return }
            // Flying: the phase camera owns the view.
            if fix.speed > 0.7, let camera = flightCamera(for: fix) {
                moveCamera(.camera(camera))
                return
            }
            // Otherwise: once the device is actually MOVING, turn the map to
            // face the direction of travel, the same as during a guided
            // drive. Parked, it stays north-up — a heading from a standing
            // GPS fix is noise, and a map that spins at the curb is worse
            // than one that doesn't move. Planning only: while comparing
            // routes the map holds the whole-route framing a card asked for.
            guard model.mode == .planning else { return }
            guard fix.speed > 2.2, fix.course >= 0,
                let region = visibleRegion
            else { return }
            let distance =
                cameraDistance > 0
                ? cameraDistance
                : max(region.span.latitudeDelta * 111_000 * 1.4, 1_200)
            moveCamera(
                .camera(
                    MapCamera(
                        centerCoordinate: fix.coordinate,
                        distance: distance,
                        heading: fix.course,
                        pitch: 0)))
        }
        .onChange(of: model.transitItinerary?.mode) { _, mode in
            if mode == "Plane" { cameraFollows = true }
        }
        .onReceive(model.location.$latest.compactMap { $0 }) { fix in
            // First fix in planning mode: settle from CONUS onto the user.
            guard !didAutoCenterOnFix, model.mode == .planning else { return }
            didAutoCenterOnFix = true
            moveCamera(
                .region(
                    MKCoordinateRegion(
                        center: fix.coordinate,
                        latitudinalMeters: 120_000, longitudinalMeters: 120_000)))
        }
        .onChange(of: model.poi.touristDetail?.id) { old, new in
            // The tourist card closed on the route screen: the map goes back
            // to the whole route (D-K).
            guard old != nil, new == nil, model.mode == .choosing else { return }
            frameTrip()
        }
        .onChange(of: model.poi.selected?.id) { _, _ in
            // POI quick action: zoom OUT to show both the vehicle and the
            // selected hit so the driver sees where it is relative to them.
            guard let selected = model.poi.selected else { return }
            // On the route screen the first tourist stop is picked for the
            // list, not by the rider: the map keeps the whole route in view
            // until a stop is tapped (its card opens with the tap).
            if model.mode == .choosing, model.poi.touristDetail == nil { return }
            var rect = MKMapRect(
                origin: MKMapPoint(selected.item.placemark.coordinate),
                size: MKMapSize(width: 1, height: 1))
            if let me = model.location.coordinate {
                rect = rect.union(
                    MKMapRect(
                        origin: MKMapPoint(me), size: MKMapSize(width: 1, height: 1)))
            }
            // While DRIVING with follow on, nothing but the driver or the
            // guidance chase moves the camera. A stop appearing in a list —
            // which is what opening or closing an alert does — must not
            // yank the map out from under the vehicle or change its zoom.
            guard !(model.mode == .navigating && cameraFollows) else { return }
            cameraFollows = false  // let the driver inspect; re-center restores
            moveCamera(
                .rect(
                    rect.insetBy(
                        dx: -rect.width * 0.4 - 3000,
                        dy: -rect.height * 0.4 - 3000)))
        }
        #if os(iOS)
            // iOS keeps the system sheet while planning (it owns swipe-down
            // dismissal). While driving, Settings is a window of the drive
            // screen, held under the live directions: a dragged system sheet
            // rode up over them (owner: nothing covers the directions).
            .sheet(
                isPresented: Binding(
                    get: { model.showSettings && model.mode != .navigating },
                    set: { model.showSettings = $0 })
            ) {
                SettingsSheet()
                .environmentObject(model)
                // Inside the sheet: it is presented into its own environment
                // root, and a preferredColorScheme on the PRESENTER never
                // reaches it — Settings opened bright white in a dark cab.
                .preferredColorScheme(model.resolvedColorScheme)
            }
            // A sheet is presented into its own environment root and does
            // NOT inherit the presenter's appearance — say it again here or
            // settings opens bright white in a dark cab.
            .presentationColorScheme(model.resolvedColorScheme)
        #endif
        .onAppear {
            // No fix yet (a Mac, usually): open on the best-known position
            // at city scale instead of the whole continent, where the risk
            // sweep draws nothing. The first real fix narrows further.
            if model.location.coordinate == nil, let p = model.bestKnownPosition {
                camera = .region(
                    MKCoordinateRegion(
                        center: p.coordinate, latitudinalMeters: 80_000, longitudinalMeters: 80_000))
            }
        }
        .task(id: model.mode) {
            // The planning sweep keys on the VIEWPORT, so a parked driver
            // watching the map never saw a warning issued after the last
            // pan. While planning, re-sweep on a clock too.
            guard model.mode != .navigating else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Self.viewportResweepSeconds))
                guard !Task.isCancelled, model.mode != .navigating,
                    let region = visibleRegion
                else { continue }
                viewportHazardKey = ""
                refreshViewportHazards(region)
            }
        }
        .onChange(of: model.mode) { previous, mode in
            switch mode {
            case .navigating:
                // The planning-map hazard sweep is over: it kept fetching and
                // committing badges for the old viewport after GO.
                viewportSweepTask?.cancel()
                viewportHazardKey = ""
                // Selection flips the map from corridor-scale to street-scale
                // IMMEDIATELY (Apple/Google Maps behavior): zoom to the GPS
                // fix — or the route start when there is no fix yet. The view
                // stays a flat overview until the vehicle starts moving; the
                // guidance chase pitches it forward-facing then.
                cameraFollows = true
                chaseEngaged = false
                chaseCourse = nil
                lastChaseAt = nil
                let target =
                    model.location.coordinate
                    ?? model.navigation.route.flatMap { firstCoordinate(of: $0) }
                guard let target else { return }
                moveCamera(
                    .camera(
                        MapCamera(
                            centerCoordinate: target,
                            distance: 1_260,
                            heading: 0,
                            pitch: 0)))
            case .planning where previous == .navigating:
                // Ending a trip: zoom back out to the corridor (or the user)
                // instead of stranding the camera at street level.
                if let rect = model.lastRouteRect.flatMap(CameraZoom.usableRect) {
                    moveCamera(
                        .rect(
                            rect.insetBy(
                                dx: -rect.width * 0.2,
                                dy: -rect.height * 0.2)))
                } else if let me = model.location.coordinate {
                    moveCamera(
                        .region(
                            MKCoordinateRegion(
                                center: me, latitudinalMeters: 120_000, longitudinalMeters: 120_000)))
                }
            default:
                break
            }
        }
        .onChange(of: model.routeFilters) { _, _ in
            model.ensureHighlightValid()
        }
        // The height, grade and weight sliders hide routes too, not only
        // the filter chips — and, like the chips, they look for a road that
        // fits when they have hidden every one.
        .onChange(of: model.filterLimits) { _, _ in
            model.limitsChanged()
        }
        .onChange(of: model.recenterRequested) { _, requested in
            guard requested else { return }
            model.recenterRequested = false
            cameraFollows = true
            if model.mode != .navigating, let coord = model.location.coordinate {
                // Planning: back over the driver at the height the map was
                // at (no farther out than the first-fix view), flat and
                // north-up like the planning follow; moving, the next fix
                // turns it to the direction of travel.
                moveCamera(
                    .camera(
                        MapCamera(
                            centerCoordinate: coord,
                            distance: min(cameraDistance > 0 ? cameraDistance : 168_000, 168_000),
                            heading: 0,
                            pitch: 0)))
            } else if let coord = model.location.coordinate {
                // Same rule as the chase: pitched heading-up only once the
                // vehicle has moved; re-centering while parked stays flat.
                moveCamera(
                    .camera(
                        MapCamera(
                            centerCoordinate: coord,
                            distance: model.cameraAltitude(
                                auto: model.navigation.guidance?.cameraAltitude ?? 900),
                            heading: !chaseEngaged
                                ? 0
                                : model.location.course >= 0
                                    ? model.location.course
                                    : chaseAngle?.heading ?? 0,  // as the chase, above
                            pitch: chaseEngaged ? (model.show3DMap ? 66 : 55) : 0)))
            }
        }
        .sheet(isPresented: $showDemoGalleryRoot) {
            DemoAlertsView()
                .environmentObject(model)
                // Inside the sheet: it is presented into its own environment
                // root, and a preferredColorScheme on the PRESENTER never
                // reaches it — Settings opened bright white in a dark cab.
                .preferredColorScheme(model.resolvedColorScheme)
        }
        // A sheet is presented into its own environment root and does
        // NOT inherit the presenter's appearance — say it again here or
        // settings opens bright white in a dark cab.
        .presentationColorScheme(model.resolvedColorScheme)
        .onAppear {
            switch ProcessInfo.processInfo.environment["FLOWS_DEMO"] {
            case "gallery":
                showDemoGalleryRoot = true
            case "redalert":
                let madison = CLLocationCoordinate2D(latitude: 43.0731, longitude: -89.4012)
                moveCamera(
                    .region(
                        MKCoordinateRegion(
                            center: madison, latitudinalMeters: 120_000, longitudinalMeters: 120_000)))
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    model.demoRedAlert(near: madison)
                }
            case "chrome":
                // The layout check: a red alert, a hazard card, the towing
                // card and a tucked map-key icon all at once, so a
                // screenshot (and the [layout] journal lines) show whether
                // any menu covers another on this device.
                let madison = CLLocationCoordinate2D(latitude: 43.0731, longitude: -89.4012)
                moveCamera(
                    .region(
                        MKCoordinateRegion(
                            center: madison, latitudinalMeters: 120_000, longitudinalMeters: 120_000)))
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    model.demoRedAlert(near: madison)
                    model.showTowingCard = true
                    if let kind = HazardStyle.legendKinds.first {
                        hazardInfo = HazardTapInfo(kind: kind, coordinate: madison, score: 0.62)
                    }
                    _ = model.collapsedPanels.insert("legend")
                }
            case "drive", "crash":
                // "crash" shows only the check-in card (the tutorial's picture).
                let crashOnly = ProcessInfo.processInfo.environment["FLOWS_DEMO"] == "crash"
                // The same check while driving: plan Madison to Milwaukee,
                // start the first route, then open the radio, the towing
                // card and a hazard card together above the drive bar.
                let madison = CLLocationCoordinate2D(latitude: 43.0731, longitude: -89.4012)
                let milwaukee = CLLocationCoordinate2D(latitude: 43.0389, longitude: -87.9065)
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(2))
                    guard
                        let routes = try? await model.plan(
                            from: madison, fromName: "Madison", to: milwaukee, toName: "Milwaukee"),
                        let first = routes.first
                    else { return }
                    model.select(route: first)
                    try? await Task.sleep(for: .seconds(1))
                    if crashOnly {
                        model.crash.showCheckInForLayoutDemo()
                        return
                    }
                    _ = model.collapsedPanels.insert("fuel")
                    model.showTowingCard = true
                    model.showRadioCardRequested = true
                    model.crash.showCheckInForLayoutDemo()
                    if let kind = HazardStyle.legendKinds.first {
                        hazardInfo = HazardTapInfo(kind: kind, coordinate: madison, score: 0.62)
                    }
                }
            default:
                break
            }
        }
    }

    /// Readings no sweep could renew (continent zoom, every fetch failed)
    /// must not stand as current: past two sweep periods they leave the map.
    private func ageOutViewportHazards() {
        let now = Date()
        let fresh = viewportHazards.filter {
            now.timeIntervalSince($0.sampledAt) < 2 * Self.viewportResweepSeconds
        }
        guard fresh.count != viewportHazards.count else { return }
        viewportHazards = fresh
        let ids = Set(fresh.map(\.id))
        zipOfPoint = zipOfPoint.filter { ids.contains($0.key) }
        let codes = Set(zipOfPoint.values)
        zctaRings = zctaRings.filter { codes.contains($0.key) }
        rebuildRiskOverlays(ringsResolved: true)
    }

    /// Live NWS conditions on a 4×4 grid over the visible region, scored by
    /// the banded equations — hazard shapes anywhere in North America the
    /// NWS covers. Skipped while navigating (corridor buffer rule), at
    /// continent zoom (too coarse to mean anything), and when the camera
    /// hasn't really moved (debounce key).
    private func refreshViewportHazards(_ region: MKCoordinateRegion) {
        guard model.mode != .navigating, model.showWeatherLayer else { return }
        // A state or two, not a continent. Nothing is read out here, so what
        // is on the map must still grow old.
        guard region.span.latitudeDelta < 12 else {
            ageOutViewportHazards()
            return
        }
        let key =
            "\(Int(region.center.latitude * 8))|\(Int(region.center.longitude * 8))|\(Int(region.span.latitudeDelta * 4))"
        guard key != viewportHazardKey else { return }
        // Commit the key now so the same viewport won't re-trigger, then run the
        // sweep on the TRAILING edge of the debounce window. The old code DROPPED
        // a settle that arrived early — and since onMapCameraChange(.onEnd) won't
        // fire again until the map moves, a panned-to region could show stale/no
        // hazards indefinitely. Now the last settle always gets its sweep. The
        // interval widens on weak/hot/low-power devices.
        viewportHazardKey = key
        let debounceWait = max(
            0,
            AdaptiveTuning.shared.debounceSeconds
                - Date().timeIntervalSince(lastViewportRefresh))
        viewportSweepTask?.cancel()
        // Low priority: nobody waits on the sweep, and fitting the camera to
        // new routes starts one just as their scoring does. Its requests
        // queued in line with the scoring's and GO unlocked that much later.
        viewportSweepTask = Task { @MainActor in
            await ThrottledNet.$lowPriority.withValue(true) {
                if debounceWait > 0 { try? await Task.sleep(for: .seconds(debounceWait)) }
                guard !Task.isCancelled, viewportHazardKey == key else { return }
                lastViewportRefresh = Date()
                // The map says it is still looking: an area just panned to read
                // as clear while its sweep was out. A superseded sweep leaves
                // the flag to the one that replaced it.
                viewportSweeping = true
                defer { if viewportHazardKey == key || viewportHazardKey.isEmpty { viewportSweeping = false } }
                // Live NA-wide feeds for the families weather points can't cover:
                // satellite fire hotspots + recent quakes (viewport-wide), AQI +
                // UV per grid cell (fetched inside the loop below).
                let minLat = region.center.latitude - region.span.latitudeDelta / 2
                let maxLat = region.center.latitude + region.span.latitudeDelta / 2
                let minLon = region.center.longitude - region.span.longitudeDelta / 2
                let maxLon = region.center.longitude + region.span.longitudeDelta / 2
                // These feeds can take many seconds on a slow link, and the grid
                // used to wait for the last of them: an area just panned to
                // stayed blank though its forecast and warnings were in hand.
                // They now run to one side. If they are not all in shortly, a
                // first pass draws what the forecast and the warnings alone
                // show, and the full pass follows. The first pass only ADDS: a
                // point that looks quiet without the feeds is left as it was,
                // never cleared, and the legend keeps saying "Checking this
                // area…" until the full pass lands.
                let feeds = Task { @MainActor in
                    async let hotspotsTask = LiveHazardFeedFetcher.shared.hotspots()
                    async let quakesTask = LiveHazardFeedFetcher.shared.recentQuakes()
                    // New primary feeds (all keyless, probed live): interagency active
                    // fire perimeters, NWS river-gauge flood categories, NOAA space
                    // weather. Each blends into an existing family below.
                    async let perimTask = LiveHazardFeedFetcher.shared.firePerimeters(
                        minLat: minLat, minLon: minLon, maxLat: maxLat, maxLon: maxLon)
                    async let floodTask = LiveHazardFeedFetcher.shared.floodGauges(
                        minLat: minLat, minLon: minLon, maxLat: maxLat, maxLon: maxLon)
                    async let spaceTask = LiveHazardFeedFetcher.shared.spaceWeather()
                    // New acute families (national feeds, probed live): volcanoes,
                    // avalanche zones, tropical storms, tsunami alerts.
                    async let volcanoTask = LiveHazardFeedFetcher.shared.elevatedVolcanoes()
                    async let avalancheTask = LiveHazardFeedFetcher.shared.avalanche()
                    async let stormTask = LiveHazardFeedFetcher.shared.tropicalStorms()
                    async let tsunamiTask = LiveHazardFeedFetcher.shared.tsunamiEvents()
                    async let spcTask = LiveHazardFeedFetcher.shared.convectiveOutlook()
                    // DOT road closures (WZDx open feeds) — realized blocked-road proof.
                    async let closureTask = LiveHazardFeedFetcher.shared.roadClosures(
                        minLat: region.center.latitude - region.span.latitudeDelta / 2,
                        minLon: region.center.longitude - region.span.longitudeDelta / 2,
                        maxLat: region.center.latitude + region.span.latitudeDelta / 2,
                        maxLon: region.center.longitude + region.span.longitudeDelta / 2)
                    return (
                        hotspots: await hotspotsTask, quakes: await quakesTask,
                        perimeters: await perimTask, floodGauges: await floodTask,
                        space: await spaceTask, volcanoes: await volcanoTask,
                        avalancheZones: await avalancheTask, storms: await stormTask,
                        tsunamis: await tsunamiTask, spcZones: await spcTask,
                        closures: await closureTask
                    )
                }
                // Every way out of this sweep stops them: a sweep the next pan
                // replaced used to leave all eleven requests running in the
                // background lane, in the new sweep's way. Stopping the ones
                // that are already in does nothing.
                defer { feeds.cancel() }
                let feedsIn = SweepFlag()
                Task { @MainActor in
                    _ = await feeds.value
                    feedsIn.done = true
                }
                var waited = 0
                while !feedsIn.done, waited < Self.viewportFeedWaitTenths, !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(100))
                    waited += 1
                }
                if Task.isCancelled {
                    feeds.cancel()
                    return
                }
                for early in (feedsIn.done ? [false] : [true, false]) {
                    // One snapshot, scored per point by HazardFeedScores.live — the
                    // same function the route scorer uses, so map and route agree.
                    let liveSnapshot: LiveHazardSnapshot
                    // Laid out once for every grid point below, not once per point.
                    let preparedGauges: HazardFeedScores.PreparedGauges
                    let preparedClosures: HazardFeedScores.PreparedPoints
                    if early {
                        liveSnapshot = LiveHazardSnapshot(
                            hotspots: [], perimeters: [], quakes: [], space: (r: 0, s: 0, g: 0),
                            volcanoes: [], avalancheZones: [], storms: [],
                            tsunamis: [], spcZones: [])
                        preparedGauges = HazardFeedScores.PreparedGauges([])
                        preparedClosures = HazardFeedScores.PreparedPoints([(lat: Double, lon: Double)]())
                    } else {
                        let all = await withTaskCancellationHandler {
                            await feeds.value
                        } onCancel: {
                            feeds.cancel()
                        }
                        if Task.isCancelled { return }
                        liveSnapshot = LiveHazardSnapshot(
                            hotspots: all.hotspots, perimeters: all.perimeters, quakes: all.quakes,
                            space: all.space, volcanoes: all.volcanoes,
                            avalancheZones: all.avalancheZones, storms: all.storms,
                            tsunamis: all.tsunamis, spcZones: all.spcZones)
                        preparedGauges = HazardFeedScores.PreparedGauges(all.floodGauges)
                        preparedClosures = HazardFeedScores.PreparedPoints(all.closures)
                    }
                    var found: [ViewportHazard] = []
                    // Every grid point whose conditions came back, quiet or not: a
                    // re-sampled point replaces what was there, so a hazard that has
                    // cleared leaves the map.
                    var sampled: [CLLocationCoordinate2D] = []
                    // N×N grid (5×5 on capable devices, 4×4 / 3×3 on weaker, hot, or
                    // Low-Power ones) — fewer sample points is fewer requests AND less
                    // CPU per sweep. Floor is BELOW the green cut so the driver SEES
                    // weather across North America, not only what already scores.
                    // Deep zoom (span < 1° ≈ city scale) earns one extra grid step —
                    // local conditions resolve finer exactly where the driver is
                    // looking, without raising the wide-view request budget.
                    let base = AdaptiveTuning.shared.viewportGridSpan
                    let n = region.span.latitudeDelta < 1.0 ? min(base + 1, 6) : base
                    // Points fixed to the MAP, edge to edge (RiskAreaFallback.lattice):
                    // a grid centred on the camera slid with every pan, read new
                    // spots each sweep, and risk areas came and went though the
                    // weather had not changed.
                    let gridPts = RiskAreaFallback.lattice(
                        centerLatitude: region.center.latitude, centerLongitude: region.center.longitude,
                        spanLatitude: region.span.latitudeDelta, spanLongitude: region.span.longitudeDelta,
                        perSide: n)
                    // REALIZED NWS alerts across the viewport (one sweep, zero arrival
                    // offsets = active right now): a grid point inside a Tornado /
                    // Flash-Flood / Tsunami WARNING carries that realized primary into
                    // its band input — the map can band Red on proof, not just routes.
                    let alertSweep = await model.alerts.corridorRisk(
                        at: gridPts,
                        arrivalOffsets: RiskTiming.arrivalOffsets(
                            sampleCount: gridPts.count, totalTravelSeconds: 0))
                    // Each task reports its point once the conditions fetch succeeds
                    // (nil when it failed), with the hazard there if one registers.
                    await withTaskGroup(of: (CLLocationCoordinate2D, ViewportHazard?)?.self) { group in
                        for (idx, gridPt) in gridPts.enumerated() {
                            let alertEvent =
                                idx < alertSweep.samples.count
                                ? alertSweep.samples[idx].worstEvent : nil
                            let alertSeverity =
                                idx < alertSweep.samples.count
                                ? alertSweep.samples[idx].risk : 0
                            do {
                                let lat = gridPt.latitude
                                let lon = gridPt.longitude
                                group.addTask {
                                    let pt = CLLocationCoordinate2D(latitude: lat, longitude: lon)
                                    guard let c = await NWSForecastFetcher.shared.conditions(at: pt)
                                    else { return nil }
                                    let score = c.forecastScore(latitude: lat, longitude: lon, elevationMeters: nil)
                                    // No answer from the live scorer: the point is unknown, not clear.
                                    guard let scored = HazardFeedScores.liveChecked(at: pt, snapshot: liveSnapshot)
                                    else { return nil }
                                    let (aqi, uv) = await LiveHazardFeedFetcher.shared.airAndUV(at: pt)
                                    // Space weather comes from the snapshot; UV and air are per point.
                                    let live = ViewportPointRules.Live(
                                        fire: scored.fire, seismic: scored.seismic, volcanic: scored.volcanic,
                                        avalanche: scored.avalanche, tropical: scored.tropical,
                                        tsunami: scored.tsunami, convective: scored.convective,
                                        spaceRadiation: scored.spaceRadiation,
                                        floodRealized: HazardFeedScores.floodGaugeScore(
                                            prepared: preparedGauges, at: pt),
                                        air: aqi.map { HazardFeedScores.airScore(usAQI: $0) },
                                        uv: uv.map { HazardFeedScores.uvScore(index: $0) } ?? 0)
                                    // What shows, what the band is fed and what names the
                                    // badge are ViewportPointRules; this closure only
                                    // gathers the readings and turns the name into a kind.
                                    guard
                                        let shown = ViewportPointRules.displayFamilies(
                                            score: score,
                                            forecast: Self.familyScores(c, latitude: lat, longitude: lon),
                                            live: live)
                                    else { return (pt, nil) }
                                    // DOT-reported closure = PROOF the road is blocked.
                                    // Looked up only for a point that shows.
                                    let closed = HazardFeedScores.closureScore(prepared: preparedClosures, at: pt)
                                    let point = ViewportPointRules.point(
                                        families: shown, live: live,
                                        precipRisk: c.popPercent.map(RiskEquations.popRisk(pct:)) ?? 0,
                                        alertFamily: alertEvent.flatMap { RiskEquations.alertFamily($0) },
                                        alertSeverity: alertSeverity, closed: closed)
                                    let families = point.families
                                    let bandInput = point.bandInput
                                    let kind: HazardKind
                                    switch point.icon {
                                    case .family(let family): kind = HazardStyle.kind(forFamily: family)
                                    case .rainChance: kind = HazardStyle.rain
                                    case .closure: kind = HazardStyle.closure
                                    case .alert:
                                        kind =
                                            alertEvent.map { HazardStyle.kind(forEvent: $0) }
                                            ?? Self.dominantKind(c, latitude: lat, longitude: lon)
                                    case .forecast: kind = Self.dominantKind(c, latitude: lat, longitude: lon)
                                    }
                                    return (
                                        pt,
                                        ViewportHazard(
                                            coordinate: pt,
                                            kind: kind,
                                            score: score,
                                            familyScores: families,
                                            bandInput: bandInput,
                                            alertEvent: alertEvent)
                                    )
                                }
                            }
                        }
                        let shownNow: [String: Double] =
                            early
                            ? Dictionary(
                                viewportHazards.map {
                                    (
                                        "\(Int($0.coordinate.latitude * 50))|\(Int($0.coordinate.longitude * 50))",
                                        $0.realized
                                    )
                                }, uniquingKeysWith: max)
                            : [:]
                        for await result in group {
                            guard let (pt, hz) = result else { continue }
                            // The first pass only adds (see above), and never puts a
                            // lower reading over one the full feeds gave last time.
                            if early {
                                guard let hz else { continue }
                                let spot = "\(Int(pt.latitude * 50))|\(Int(pt.longitude * 50))"
                                if let shown = shownNow[spot], shown >= hz.realized { continue }
                            }
                            sampled.append(pt)
                            if let hz { found.append(hz) }
                        }
                    }
                    if Task.isCancelled { return }  // superseded sweep: stop before committing
                    // The alert lookup failed: its zeros are "not known", not "no
                    // warning". A point shown under a warning keeps that reading
                    // (until it ages out) instead of dropping to the forecast alone.
                    if !alertSweep.complete {
                        func spot(_ c: CLLocationCoordinate2D) -> String {
                            "\(Int(c.latitude * 50))|\(Int(c.longitude * 50))"
                        }
                        let warned = Set(
                            viewportHazards.filter { $0.alertEvent != nil }
                                .map { spot($0.coordinate) })
                        if !warned.isEmpty {
                            sampled.removeAll { warned.contains(spot($0)) }
                            found.removeAll { warned.contains(spot($0.coordinate)) }
                        }
                    }
                    // No conditions at all means the fetches failed (offline, NWS
                    // outage) — un-pin the debounce key so the next camera settle
                    // retries instead of showing stale/empty hazards forever. A sweep
                    // that came back all quiet goes on, and clears the map.
                    if sampled.isEmpty {
                        if early { continue }
                        viewportHazardKey = ""
                        ageOutViewportHazards()
                        return
                    }
                    // Ring fetching below walks this — found PLUS the kept carryover
                    // points, so a rain point surviving from the last sweep keeps its
                    // ZIP ring (and its centered badge) instead of aging out.
                    var merged = found
                    if viewportHazardKey == key {
                        // Merge, don't replace: the new sweep's box is offset from
                        // the old one, and wholesale replacement blinked away icons
                        // (rain) that were still inside the visible region.
                        // A point this sweep read replaces the old one even when it
                        // came back quiet — keyed on `found` alone, a cleared hazard
                        // stayed for as long as the view did. A point it tried and
                        // failed keeps its old reading; one the grid no longer covers
                        // (after a pan) keeps it until a re-sweep would have renewed it.
                        func gridKey(_ c: CLLocationCoordinate2D) -> String {
                            "\(Int(c.latitude * 50))|\(Int(c.longitude * 50))"
                        }
                        let readKeys = Set(sampled.map(gridKey))
                        let triedKeys = Set(gridPts.map(gridKey))
                        let now = Date()
                        let kept = viewportHazards.filter { hz in
                            let key = gridKey(hz.coordinate)
                            guard !readKeys.contains(key) else { return false }
                            guard
                                triedKeys.contains(key)
                                    || now.timeIntervalSince(hz.sampledAt) < Self.viewportResweepSeconds
                            else { return false }
                            let r = region
                            return abs(hz.coordinate.latitude - r.center.latitude) < r.span.latitudeDelta / 2
                                && abs(hz.coordinate.longitude - r.center.longitude) < r.span.longitudeDelta / 2
                        }
                        viewportHazards = found + kept
                        // Each reading is one more example of how this place's
                        // score moves (the "σ" on the risk card): the day's
                        // highest per ZIP and hazard, in the records file.
                        var familiesByKind: [String: [String]] = [:]
                        for hz in found {
                            let name = hz.kind.name
                            let families = familiesByKind[name] ?? recordFamilies(kindName: name)
                            familiesByKind[name] = families
                            model.riskField.noteReading(
                                kindName: name, families: families, at: hz.coordinate, score: hz.score, now: now)
                        }
                        merged = viewportHazards
                        // Once per sweep, not per render: the areas and their icons
                        // (one per area, from the areas themselves). This sweep's ZIP
                        // outlines are looked up below, so no placeholder circles yet
                        // for US points new to the map.
                        let sp = flowsSignposter.beginInterval("badge-sweep")
                        rebuildRiskOverlays(ringsResolved: false)
                        flowsSignposter.endInterval("badge-sweep", sp)
                    }
                    // Real ZIP borders for elevated US points (Census TIGERweb) —
                    // the overlay outlines the actual affected ZCTA, sized by the
                    // risk's true footprint, not a synthetic shape.
                    // MERGE rather than replace: ZCTA rings stay pinned to their
                    // ZIPs across grid refreshes instead of shifting with resampling
                    // (the "cold areas keep moving" complaint). Rings whose ZIP no
                    // longer has any elevated point age out.
                    var rings = zctaRings
                    var liveCodes = Set<String>()
                    var placed = zipOfPoint
                    var lookups = 0
                    // Every elevated point gets a real ZIP boundary (ZCTAFetcher caches
                    // by cell, and the lattice re-reads the same points, so repeat
                    // sweeps are nearly free) — risk areas draw as actual ZIP shapes,
                    // with circles only where there is no ZIP. Same floor as the
                    // icons: striped AREAS are the map's loudest element and must not
                    // paint for clear-band scores.
                    let ranked =
                        merged
                        .filter({ $0.realized >= model.riskDisplayFloor })
                        .sorted(by: { $0.realized > $1.realized })
                    // Worst first, at most 48 lookups a sweep; past the cap, a
                    // point an earlier sweep placed keeps its ZIP rather than
                    // dropping it — the "ZIPs come and go" flicker.
                    var wanted: [(id: String, at: CLLocationCoordinate2D)] = []
                    for hz in ranked where lookups < 48 {
                        if rings[placed[hz.id] ?? ""] == nil || placed[hz.id] == nil {
                            lookups += 1
                            wanted.append((hz.id, hz.coordinate))
                        }
                    }
                    // Six at a time: one after another, a storm region new to the
                    // map stayed blank for up to 48 round trips.
                    var next = 0
                    while next < wanted.count {
                        if Task.isCancelled { return }  // superseded: skip remaining fetches
                        let batch = wanted[next..<min(next + 6, wanted.count)]
                        next += 6
                        await withTaskGroup(of: (String, ZCTAFetcher.ZCTA?).self) { group in
                            for point in batch {
                                let id = point.id
                                let at = point.at
                                group.addTask { (id, await ZCTAFetcher.shared.zcta(containing: at)) }
                            }
                            for await (id, z) in group {
                                guard let z else { continue }
                                rings[z.code] = z.ring
                                placed[id] = z.code
                            }
                        }
                    }
                    // A lookup still loading (or failed) keeps what the last one
                    // found.
                    for hz in ranked {
                        if let code = placed[hz.id], rings[code] != nil { liveCodes.insert(code) }
                    }
                    rings = rings.filter { liveCodes.contains($0.key) }
                    if viewportHazardKey == key {
                        zctaRings = rings
                        // Only points still on the map are remembered.
                        let onMap = Set(merged.map(\.id))
                        zipOfPoint = placed.filter { onMap.contains($0.key) }
                        // The areas, and one icon per area from them.
                        rebuildRiskOverlays(ringsResolved: true)
                    }
                }
            }
        }
    }

    /// The live warning each planning badge carries to its tap card, found
    /// once per sweep. Clustering moves a badge to its points' weighted
    /// centre and the snap moves it again to its ZIP's centre, so no sweep
    /// point sits exactly under it — the old lookup by coordinate almost
    /// never matched, and the card fell back to climatology while a warning
    /// was in force. A warning point joins the nearest badge of the kind the
    /// warning itself names, within the clustering radius.
    private func refreshViewportBadgeEvents() {
        let warned = viewportHazards.compactMap { hz in
            hz.alertEvent.map {
                (
                    item: BadgeClustering.Item(
                        coordinate: hz.coordinate,
                        kind: HazardStyle.kind(forEvent: $0),
                        score: hz.realized),
                    label: $0
                )
            }
        }
        let events = BadgeClustering.labels(
            for: clusteredBadgesCache, from: warned,
            radiusMeters: viewportHazardRadius * 2.5)
        var byID: [String: String] = [:]
        for (badge, event) in zip(clusteredBadgesCache, events) {
            if let event { byID[badge.stableID] = event }
        }
        viewportBadgeEvents = byID
    }

    /// Live family scores from the ported equations — the NA-wide backing
    /// for the Map Filter families. Fire/air/radiation/seismic have no live
    /// point proxy (those stay export-only and say so in Settings).
    nonisolated private static func familyScores(
        _ c: ForecastConditions, latitude: Double, longitude: Double
    ) -> [String: Double] {
        // Display families for the Map Filters (shared decomposition with the
        // route scorer): the forecast predictors, with precip probability shown
        // as the Flood family (a predictive overlay) plus the blended
        // environmental composite. The BAND keys off `bandInput` instead.
        var out = c.predictorFamilies(latitude: latitude, longitude: longitude, elevationMeters: nil)
        out["qpf_flood"] = out.removeValue(forKey: "precip") ?? 0
        out["environmental"] = c.forecastScore(latitude: latitude, longitude: longitude, elevationMeters: nil)
        // SEASONAL-NORMAL gate for MAP PRESENTATION, applied across the board:
        // between the regional+seasonal average min and max (±σ) is "normal"
        // conditions — nothing draws. Temperature AND wind only present when
        // they exceed that window (ordinary wind was dominating the map once
        // temperature was gated). Route scoring is untouched (it reads
        // predictorFamilies directly).
        let norms = ClimateProfiles.seasonalNorms(
            week: SeasonalRiskModel.week(), latitude: latitude, longitude: longitude)
        let tempBeyond =
            c.temperatureF.map {
                ClimateProfiles.temperatureBeyondNormal(tempF: $0, norms: norms)
            } ?? false
        if !tempBeyond {
            out["heat"] = 0
            out["cold"] = 0
        }
        let windBeyond =
            c.windMph.map {
                ClimateProfiles.windBeyondNormal(windMph: $0, norms: norms)
            } ?? false
        if !windBeyond { out["wind"] = 0 }
        return out
    }

    /// Which hazard drives these conditions — heat/cold vs wind vs rain.
    nonisolated private static func dominantKind(
        _ c: ForecastConditions, latitude: Double, longitude: Double
    ) -> HazardKind {
        let band = ClimateProfiles.profile(latitude: latitude, longitude: longitude)
        let t =
            c.temperatureF.map {
                RiskEquations.temperatureRisk(
                    tempF: $0, comfortLowF: band.comfortLowF,
                    comfortHighF: band.comfortHighF,
                    recordLowF: band.recordLowF,
                    recordHighF: band.recordHighF)
            } ?? 0
        let w = c.windMph.map(RiskEquations.windRisk(mph:)) ?? 0
        let p = c.popPercent.map(RiskEquations.popRisk(pct:)) ?? 0
        // Every icon honors the seasonal-normal gate: heat/cold and WIND only
        // claim the symbol when beyond the regional+seasonal window; an
        // ordinary breezy or warm day falls through to precipitation.
        let norms = ClimateProfiles.seasonalNorms(
            week: SeasonalRiskModel.week(), latitude: latitude, longitude: longitude)
        let tempBeyond =
            c.temperatureF.map {
                ClimateProfiles.temperatureBeyondNormal(tempF: $0, norms: norms)
            } ?? false
        let windBeyond =
            c.windMph.map {
                ClimateProfiles.windBeyondNormal(windMph: $0, norms: norms)
            } ?? false
        if t >= w && t >= p && tempBeyond {
            let hot = (c.temperatureF ?? 70) > band.comfortHighF
            return hot ? HazardStyle.heat : HazardStyle.cold
        }
        if w >= p && windBeyond { return HazardStyle.wind }
        // Precipitation PROBABILITY is the fall-through — label it rain
        // chance, not flood: PoP is a predictor; "Flood" is reserved for
        // realized water (gauges, flood warnings, the qpf_flood family).
        return HazardStyle.rain
    }

    /// The traveler's map marker: mode-appropriate icon in a colored puck.
    /// On a transit itinerary the icon FOLLOWS THE LEG the traveler is on —
    /// walker on the station walk, train/bus once aboard (nearest-leg by GPS),
    /// so arriving at the station naturally transitions the icon.
    private var travelerMarker: some View {
        let other: (String, Color)? = {
            if let itin = model.transitItinerary {
                let rail =
                    itin.mode.lowercased().contains("rail")
                    || itin.mode.lowercased().contains("amtrak")
                let rideSymbol =
                    itin.mode == "Plane"
                    ? "airplane"
                    : itin.mode == "Ship"
                        ? "ferry.fill"
                        : rail ? "tram.fill" : "bus.fill"
                guard let here = model.location.coordinate,
                    let leg = Self.nearestLeg(of: itin, to: here)
                else {
                    return (rideSymbol, .purple)
                }
                return switch leg.kind {
                case .walk: ("figure.walk", .green)
                case .drive: ("car.fill", .blue)  // park-and-ride, a rental, or a hailed ride
                // A city bus or train to or from the main ride shows its own
                // vehicle, not the train's or the plane's.
                case .ride:
                    (
                        leg.local ? TransitPlanning.vehicleSymbol(leg.vehicle) : rideSymbol,
                        .purple
                    )
                }
            }
            if model.walkingMode { return ("figure.walk", .green) }
            return nil
        }()
        if let other {
            return VehicleMapIcon(symbol: other.0, color: other.1)
        }
        // The driver's own vehicle, drawn from the angle the camera is
        // actually looking from: the roof flat on the map, the back when
        // following behind, a side in a turn, the front when the camera
        // faces it. Flat art swapped per aspect, not a 3D model, which is
        // all a marker this size needs to read as having a direction.
        //
        // Only a live drive draws the vehicle alone and swaps its views;
        // every other screen keeps the round marker as it was (owner,
        // 2026-11-16).
        let camPitchNow = chaseAngle?.pitch ?? cameraPitch
        // Route picking and trip planning show the plain round icon of the
        // vehicle type, the same from every camera angle; the drawn views
        // belong to the live drive only (owner, 2026-11-19).
        guard model.mode == .navigating else {
            return VehicleMapIcon(
                symbol: model.vehicleShape.symbol(.side),
                color: Self.markerColor(model.vehicleColorName))
        }
        //
        // The angle the CHASE just set, when it owns the camera; otherwise
        // the last settled one from a free pan. The heading is the marker's
        // OWN smoothed one: a raw course reading would jitter on GPS noise
        // the smoothing exists to absorb. Every turn of the art is the
        // heading MINUS the camera's, because a heading-up camera already
        // turns the world to the course.
        let camHeading = chaseAngle?.heading ?? cameraHeading
        let moving = model.mode == .navigating && drawnHeading != nil
        let drawing = VehicleAspect.drawing(
            pitchDegrees: camPitchNow,
            relativeBearing: moving ? camHeading - (drawnHeading ?? camHeading) : 0,
            following: cameraFollows && chaseAngle != nil)
        let art = model.vehicleShape.art(drawing)
        return VehicleMapIcon(
            symbol: art.symbol,
            color: Self.markerColor(model.vehicleColorName),
            rotation: .degrees(art.turnDegrees),
            puck: false,
            mirrored: art.mirrored)
    }

    /// Which itinerary leg the traveler is currently ON: nearest leg polyline
    /// to the GPS fix (sampled every ~10th vertex — 3 legs, render-cheap).
    nonisolated private static func nearestLeg(
        of itin: TransitItinerary, to here: CLLocationCoordinate2D
    ) -> TransitLeg? {
        var best: (TransitLeg, Double)?
        for leg in itin.legs {
            guard let poly = leg.polyline else { continue }
            let n = poly.pointCount
            guard n > 0 else { continue }
            // Read only the ~24 vertices the sample touches — this copied
            // every leg's whole polyline on each render to look at one in
            // twenty-four of it.
            var d = Double.greatestFiniteMagnitude
            var i = 0
            while i < n, let one = poly.coordinate(at: i) {
                d = min(d, POIRanking.meters(one, here))
                i += max(n / 24, 1)
            }
            if best == nil || d < best!.1 { best = (leg, d) }
        }
        return best?.0
    }

    /// The routes drawn gray under the highlighted one: those the choices
    /// list still offers. A route a filter hid is not an option, so the map
    /// no longer draws it as one. Judged as the cards are (on foot, only No
    /// highways).
    private var grayAlternates: [PlannedRoute] {
        RouteFilter.offered(
            model.passableChoices, judged: model.judgingFilters,
            limits: model.judgingLimits
        )
        .filter { $0.id != model.highlightedRouteID }
    }

    /// The part of the window no window covers while a road is being chosen:
    /// right of the left menu, left of the right column's windows and icons.
    private var freeMapArea: CGRect { registry.freeMapArea(golden.size) }

    /// Show the whole chosen road in the part of the map no window covers.
    private func frameTrip() {
        guard model.mode == .choosing, model.transitItinerary == nil,
            let route = model.routeChoices.first(where: { $0.id == model.highlightedRouteID }),
            let rect = CameraZoom.usableRect(framedBounds(route))
        else { return }
        if registry.windowClass == .phone {
            // Upright phone: the free part is the band between the trip
            // strip at the top and the windows stacked up from the bottom.
            // On its side: the part right of the menu and left of the icons
            // (with no framing there, a turn left the road behind the menu).
            // The map runs under the safe edges, so its own size is the safe
            // size plus them. (The shifted framing left the trip's start
            // under the island.)
            let band = freeMapArea
            guard band.height > GoldenLive.gap(48), band.width > GoldenLive.gap(48) else { return }
            let free = CGRect(
                x: safeInsets.leading + band.minX, y: safeInsets.top + band.minY, width: band.width,
                height: band.height)
            let whole = CGSize(
                width: golden.size.width + safeInsets.leading + safeInsets.trailing,
                height: golden.size.height + safeInsets.top + safeInsets.bottom)
            moveCamera(.rect(CameraZoom.rectShowing(rect, inside: free, of: whole)))
            return
        }
        moveCamera(.rect(CameraZoom.rectShowing(rect, inside: freeMapArea, of: golden.size)))
    }

    /// The road, widened to hold the list place the driver pressed when its
    /// mark was outside the map (owner, 2026-11-15: a pressed option is
    /// highlighted on the route, so it has to be in view).
    private func framedBounds(_ route: PlannedRoute) -> MKMapRect {
        let road = route.fullPolyline.boundingMapRect
        guard let id = framedPlaceID, let place = foodStars.places.first(where: { $0.id == id })
        else { return road }
        return road.union(MKMapRect(origin: MKMapPoint(place.coordinate), size: MKMapSize(width: 1, height: 1)))
    }

    /// A list row or a map mark was pointed at. A mark the map does not show
    /// is brought into view with the road; one already in view moves nothing.
    private func showFocusedMark(_ id: String?) {
        guard model.mode == .choosing, let id,
            let place = foodStars.places.first(where: { $0.id == id }),
            let region = visibleRegion, region.span.latitudeDelta > 0, region.span.longitudeDelta > 0
        else { return }
        // Where the mark stands in the window, as a share of the map shown.
        let x = (place.coordinate.longitude - region.center.longitude) / region.span.longitudeDelta + 0.5
        let y = (region.center.latitude - place.coordinate.latitude) / region.span.latitudeDelta + 0.5
        let at = CGPoint(x: x * golden.size.width, y: y * golden.size.height)
        let free = registry.windowClass == .phone ? CGRect(origin: .zero, size: golden.size) : freeMapArea
        if free.insetBy(dx: GoldenLive.gap(24), dy: GoldenLive.gap(24)).contains(at) { return }
        framedPlaceID = id
        frameTrip()
    }

    /// The windows take their new places first; then the trip is framed
    /// between them.
    private func frameTripSoon() {
        frameTripTask?.cancel()
        frameTripTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            frameTrip()
        }
    }

    /// The free part of the map while a road is being chosen; nil otherwise.
    private var tripFrameKey: CGRect? {
        model.mode == .choosing ? freeMapArea : nil
    }

    /// Camera moves WE initiate, stamped so gesture detection can ignore them.
    /// `glide` moves at an even pace for that many seconds (the following
    /// chase); otherwise the move eases in and out.
    private func moveCamera(glide: TimeInterval? = nil, _ position: MapCameraPosition) {
        programmaticCameraMove = Date()
        let animation: Animation =
            glide.map { .linear(duration: $0) } ?? .easeInOut(duration: 0.8)
        withAnimation(animation) { camera = position }
    }

    /// The flight-phase camera for an active plane itinerary: altitude from
    /// the distance to the NEAREST airport (the flight arc's endpoints) —
    /// walking-close on the ground and on approach, continent-wide at cruise.
    private func flightCamera(for fix: CLLocation) -> MapCamera? {
        guard model.transitItinerary?.mode == "Plane",
            let poly = model.transitItinerary?.mainRide?.polyline,
            poly.pointCount >= 2,
            let board = poly.coordinate(at: 0),
            let alight = poly.coordinate(at: poly.pointCount - 1)
        else { return nil }
        let nearest = min(
            POIRanking.meters(board, fix.coordinate),
            POIRanking.meters(alight, fix.coordinate))
        return MapCamera(
            centerCoordinate: fix.coordinate,
            distance: CameraZoom.flightAltitude(metersToNearestAirport: nearest),
            heading: fix.course >= 0 ? fix.course : 0,
            pitch: 0)
    }

    private var mapLayer: some View {
        mapContent
            // The red-alert reach-circle tick only exists while a red alert
            // with a coordinate is actually showing — the old unconditional
            // publisher woke the main thread every 30 s for the app's whole
            // lifetime to serve a state that is almost never active. The
            // timer rides a clear overlay so the Map's identity is stable;
            // 5 s tolerance lets firings coalesce with other wakeups.
            .overlay {
                if model.imminentWarning?.incidentCoordinate != nil {
                    Color.clear
                        .allowsHitTesting(false)
                        .onReceive(redAlertTimer) { _ in
                            redAlertTick += 1  // grow the reach circle
                        }
                }
            }
    }

    @Namespace private var mapScope

    /// The fuel lines of the road picked in Trip Options: up only while Fuel
    /// stations is open (owner, 2026-11-20), redrawn as stations are added.
    /// Leaving the list with too few stations says so (P9).
    private func syncFuelPlan(leftFuel: Bool = false) {
        guard model.mode == .choosing else { return }
        if leftFuel { model.warnShortFuelPlan() }
        fuelLinesOn = stageModel.stage == .tripOptions && stageModel.option == .fuel
        model.fuelPlanRouteID = fuelLinesOn ? stageModel.routeID : nil
        model.recomputeFuelPlan()
    }

    private func refreshOvals() {
        stageModel.refreshOvals(
            route: model.routeChoices.first { $0.id == stageModel.routeID },
            timed: model.mealTimingOn)
    }

    /// The west and east ends of the road the meal ovals sit on.
    private var ovalRoadWestEast: ClosedRange<Double>? {
        guard let route = model.routeChoices.first(where: { $0.id == stageModel.routeID }) else {
            return nil
        }
        let rect = route.fullPolyline.boundingMapRect
        guard !rect.isNull, rect.size.width > 0 else { return nil }
        let west = MKMapPoint(x: rect.minX, y: rect.midY).coordinate.longitude
        let east = MKMapPoint(x: rect.maxX, y: rect.midY).coordinate.longitude
        return west < east ? west...east : nil
    }

    /// Everything drawn on the map, in drawing order (first is lowest).
    @MapContentBuilder
    private var mapLayers: some MapContent {
        if stageModel.stage == .tripOptions, !stageModel.ovals.isEmpty {
            MealOvalsLayer(ovals: stageModel.ovals, westEast: ovalRoadWestEast)
        }
        if let plan = model.fuelPlan, !plan.points.isEmpty {
            FuelLinesLayer(points: plan.points, cameraDistance: cameraDistance)
        }
        // OFFLINE LIFELINE: the recorded breadcrumb trail — the way you
        // came, drawable with zero network. Orange dashes, newest at the
        // vehicle; follow it backward to walk out the way you came in.
        if model.breadcrumbs.showTrail, model.breadcrumbs.points.count >= 2 {
            MapPolyline(coordinates: model.breadcrumbs.points)
                .stroke(
                    Color.orange.opacity(0.95),
                    style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: [8, 6]))
        }
        // OFFLINE LIFELINE, the other half: the ROAD AHEAD, saved to disk
        // for trips between towns. With no signal Apple can't route, but
        // this line already knows the way — so it draws whenever the
        // network is gone and nothing live is on the map.
        if model.breadcrumbs.isOffline, model.navigation.route == nil,
            let here = model.location.coordinate,
            let saved = model.corridors.nearest(to: here),
            saved.coordinates.count >= 2
        {
            MapPolyline(coordinates: saved.coordinates)
                .stroke(
                    Color.purple.opacity(0.9),
                    style: StrokeStyle(lineWidth: 5, lineCap: .round, dash: [14, 8]))
            if let end = saved.destination {
                Annotation(saved.destinationName, coordinate: end) {
                    // Fixed glyph in a fixed disc (see travelerMarker).
                    Image(systemName: "flag.checkered")
                        .goldenFont(size: 14, weight: .bold)
                        .foregroundStyle(.white)
                        .goldenFrame(width: 30, height: 30)
                        .background(Color.purple)
                        .clipShape(Circle())
                        .overlay(Circle().stroke(.white, lineWidth: 2))
                        .shadow(radius: 3)
                }
            }
        }
        // Mode-aware "you are here": a simplified vehicle icon at the
        // precise GPS position — car when driving, walker in walking mode,
        // tram/bus when a transit itinerary is active. Rotates with the
        // course while navigating so the car points down the road.
        if let here = model.location.coordinate {
            Annotation("", coordinate: drawnFix ?? here) {
                travelerMarker
            }
            // Fuel-reach ring: ONLY once the tank is 75%+ empty — the
            // blue circle is how far the remaining fuel can take you,
            // shrinking toward the car as the tank approaches empty.
            if model.mode == .navigating, !model.walkingMode,
                let frac = model.vehicle.displayedFuelFraction, frac <= 0.25,
                let rangeMiles = model.vehicle.expectedRangeMiles, rangeMiles > 0
            {
                MapCircle(center: here, radius: rangeMiles * 1609.344)
                    .foregroundStyle(Color.blue.opacity(0.06))
                    .stroke(Color.blue.opacity(0.55), lineWidth: 2)
            }
        } else {
            UserAnnotation()
        }

        // RED ALERT incident: symbol at the described location, ringed by
        // how far a vehicle could have driven since the incident at the
        // speeds nearby roads allow — the circle GROWS with time.
        // The reach circle is about a thing that MOVES — a fleeing
        // vehicle as much as a spreading hazard — so a lookout alert
        // draws it too.
        if let warning = model.imminentWarning,
            warning.action == .shelter || warning.action == .lookout,
            let incident = warning.incidentCoordinate
        {
            let _ = redAlertTick  // re-evaluate as time passes
            let elapsed = Date().timeIntervalSince(warning.onset ?? Date())
            let radius = PursuitReach.radiusMeters(
                elapsedSeconds: elapsed, speedMph: warning.reachSpeedMph)
            MapCircle(center: incident, radius: radius)
                .foregroundStyle(Theme.riskRed.opacity(0.12))
                .stroke(Theme.riskRed.opacity(0.7), lineWidth: 2)
            Annotation("", coordinate: incident) {
                ZStack {
                    Circle().fill(Theme.riskRed).goldenFrame(width: 34, height: 34)
                    // Fixed glyph in a fixed disc (see travelerMarker).
                    Image(
                        systemName: warning.vehicleEntity?.kind.symbol
                            ?? "exclamationmark.octagon.fill"
                    )
                    .goldenFont(size: 16, weight: .bold)
                    .foregroundStyle(.white)
                }
                .overlay(Circle().stroke(.white, lineWidth: 2))
                .shadow(radius: 3)
            }
        }

        // Dispatch calls heard on the local feed and transcribed on this
        // device — small pins, the size of the vehicle marker, that fade
        // out on their own. Colour by kind: blue police, red medical,
        // orange fire.
        ForEach(model.visibleScannerIncidents) { incident in
            Annotation("", coordinate: incident.coordinate) {
                ScannerIncidentPin(incident: incident)
            }
        }

        // Fixed automated enforcement: speed and red-light cameras, from
        // OpenStreetMap. Permanent, publicly signed installations — the
        // only enforcement FLOWS can lawfully carry (see
        // EnforcementCameras for why a parked patrol car is not here).
        ForEach(model.enforcementCameras) { camera in
            Annotation("", coordinate: camera.coordinate) {
                ZStack {
                    Circle().fill(Color.black.opacity(0.85))
                        .goldenFrame(width: 26, height: 26)
                    // Fixed glyph in a fixed disc (see travelerMarker).
                    Image(systemName: camera.kind.symbol)
                        .goldenFont(size: 12, weight: .bold)
                        .foregroundStyle(Theme.onDark)
                }
                .overlay(Circle().stroke(Theme.riskYellow, lineWidth: 2))
                .shadow(radius: 2)
                .help(camera.kind.title)
            }
        }

        // The web app's ZIP risk choropleth, family-filtered by the Map
        // Filter — drawn first, under everything. Only ZIPs at Green or
        // worse: a Clear ZIP has nothing to show, and it was drawn (in the
        // old blue) because the floor sat below the Green cut.
        // Owner, 2026-10-01: with the pale Clear ZIPs gone the rest read as
        // washed out — at 0.15 + 0.25 × score a Green ZIP was a quarter
        // strength and neighbours of one band merged into a single wash. Now
        // ~0.4 for Green rising to ~0.6 for Red, each ZIP with a thin edge in
        // its own colour.
        ForEach(choroplethZIPs) { zip in
            let color = FlowsCore.riskBand(score: zip.score).color
            MapPolygon(coordinates: zip.ring)
                .foregroundStyle(color.opacity(0.28 + 0.32 * zip.score))
                .stroke(color.opacity(0.7), lineWidth: 1)
        }

        // ONE normalized layer (per request): everything folds into the
        // NORMALIZED ENVIRONMENTAL score — live NWS/ECCC/SMN conditions,
        // fire, air, UV, seismic — as band-tinted circles + one tappable
        // symbol per area. No family picker, no striped sublayers.
        if model.showRiskField, model.mode != .navigating {
            // Contiguous OUTLINES of affected areas (adjacent elevated
            // grid points cluster → hull polygon), not circles.
            // Continuous field everywhere (like WI's choropleth): every
            // grid point tints faintly by band; ZCTA rings + badges key
            // off genuinely elevated scores.
            // Risk-area overlays — real ZCTA ZIP rings (US) + hull blobs
            // (Canada/Mexico + still-loading) — are precomputed once per sweep
            // in rebuildRiskOverlays(); the map body only DRAWS them, so the
            // O(U²) clustering + O(K·E) worst-scans no longer run per render.
            // Two-color risk areas: a solid RISK-LEVEL base (green/yellow/red)
            // with the dominant HAZARD-TYPE as diagonal stripes on top — e.g.
            // a green area striped blue = low risk, flood. Border = risk color.
            // TRANSPARENT fill; the area reads through two alternating
            // stripe sets — risk-level color (green/yellow/red) and hazard-
            // type color (blue flood, orange fire, …). Border = risk color.
            ForEach(zctaOverlays) { ov in
                let risk = HazardStyle.riskLevelColor(FlowsCore.riskBand(score: ov.score))
                MapPolygon(coordinates: ov.ring)
                    .foregroundStyle(risk.opacity(0.12))
                    .stroke(risk.opacity(0.9), lineWidth: 2)
                ForEach(Array(ov.riskStripes.enumerated()), id: \.offset) { _, seg in
                    MapPolyline(coordinates: seg)
                        .stroke(risk.opacity(0.85), lineWidth: 3)
                }
                ForEach(Array(ov.typeStripes.enumerated()), id: \.offset) { _, seg in
                    MapPolyline(coordinates: seg)
                        .stroke(ov.kind.color.opacity(0.85), lineWidth: 3)
                }
            }
            ForEach(blobOverlays) { ov in
                let risk = HazardStyle.riskLevelColor(FlowsCore.riskBand(score: ov.score))
                MapPolygon(coordinates: ov.ring)
                    .foregroundStyle(risk.opacity(0.12))
                    .stroke(risk.opacity(0.85), lineWidth: 2)
                ForEach(Array(ov.riskStripes.enumerated()), id: \.offset) { _, seg in
                    MapPolyline(coordinates: seg)
                        .stroke(risk.opacity(0.8), lineWidth: 3)
                }
                ForEach(Array(ov.typeStripes.enumerated()), id: \.offset) { _, seg in
                    MapPolyline(coordinates: seg)
                        .stroke(ov.kind.color.opacity(0.8), lineWidth: 3)
                }
            }
            // Stable LOCATION+kind identity — positional ids remapped every
            // non-deterministic sweep and ghosted badges (same bug class as
            // ViewportHazard.id).
            ForEach(clusteredViewportBadges, id: \.stableID) { hz in
                Annotation("", coordinate: hz.coordinate) {
                    viewportHazardBadge(hz)
                }
            }
        }

        if model.mode == .choosing {
            // Risk field first (under everything): the actual NWS alert
            // polygons along the highlighted corridor, severity-tinted —
            // the corridor-scoped analog of the web app's ZIP choropleth.
            if let hl = model.routeChoices.first(where: { $0.id == model.highlightedRouteID }) {
                alertPolygonOverlay(hl)
                corridorHazardShapes(hl)
            }
            // ALL offered alternates side by side: gray underlays, then
            // the highlighted route on top in per-segment risk-band colors
            // so the risk being accepted is visible on the map itself.
            //
            // ...unless the traveller is looking at a train, bus or plane.
            // Someone who has chosen not to drive should not have to pick
            // their itinerary out from under the driving routes they just
            // rejected — the drawn lines are the trip being considered, and
            // a highway they are not on is not it. The weather layers above
            // stay: the storm is over that ground whichever way you cross
            // it, and it is the reason this app exists.
            if model.transitItinerary == nil {
                // T2: grey roads first, the chosen one last, in the order the
                // engine gives, so a new choice always lands on top.
                // In Trip Options the road is already picked: it is drawn
                // alone, with no grey road beside or over it (owner).
                let drawn =
                    (stageModel.stage == .tripOptions ? [] : grayAlternates)
                    + (model.routeChoices.first { $0.id == model.highlightedRouteID }.map { [$0] } ?? [])
                // Every grey road first, then the selected one, always last.
                // A grey road is drawn only where it leaves the chosen one:
                // the chosen road is see-through, and grey under it dulled it.
                let picked = drawn.first { $0.id == model.highlightedRouteID }
                ForEach(drawn.filter { $0.id != model.highlightedRouteID }) { route in
                    let runs = GreyRuns.of(route, picked: picked)
                    ForEach(runs.indices, id: \.self) { i in
                        MapPolyline(points: runs[i])
                            .stroke(Color.gray.opacity(0.35), lineWidth: 5)
                            .mapOverlayLevel(level: .aboveRoads)
                    }
                }
                ForEach(drawn.filter { $0.id == model.highlightedRouteID }) { route in
                    riskStrokedRoute(route, level: .aboveLabels, opacity: Self.choosingRouteOpacity)
                    if model.show3DMap { steepGradeMarkers(route) }
                    tollMarkers(route)
                }
            }
            // Public-transit itinerary drawn IN FLOWS: walk legs (real
            // MapKit geometry) solid green; a park-and-ride access leg
            // solid blue (it's a drive); the ride leg follows the road
            // corridor (MKDirections .automobile, straight connector only if
            // unroutable) dashed purple. Final green leg is the no-car last mile.
            if let itin = model.transitItinerary {
                ForEach(itin.legs) { leg in
                    if let poly = leg.polyline {
                        let color: Color =
                            switch leg.kind {
                            case .walk: .green
                            case .drive: .blue
                            case .ride: .purple
                            }
                        MapPolyline(poly)
                            .stroke(
                                color,
                                style: StrokeStyle(
                                    lineWidth: leg.kind == .ride ? 4 : 5,
                                    lineCap: .round,
                                    dash: leg.kind == .ride ? [10, 8] : []))
                    }
                }
            }
        } else if model.mode == .navigating, let route = model.navigation.route {
            alertPolygonOverlay(route)
            corridorHazardShapes(route)
            // Appended-stop continuation: the rest of the trip after the
            // stop, dashed, under the leg being driven.
            if let next = model.upcomingLeg {
                // In its own risk colours, lighter and dashed: the way
                // on, not the leg being driven. (It was a plain blue.)
                if next.weatherScored, !next.riskSegments.isEmpty {
                    ForEach(next.riskSegments) { seg in
                        MapPolyline(coordinates: seg.coordinates)
                            .stroke(
                                FlowsCore.riskBand(score: seg.risk).color.opacity(0.6),
                                style: StrokeStyle(
                                    lineWidth: 5, lineCap: .round,
                                    dash: [8, 6]))
                    }
                } else {
                    MapPolyline(next.route.polyline)
                        .stroke(
                            (next.weatherScored ? next.riskBand.color : Color.gray).opacity(0.6),
                            style: StrokeStyle(lineWidth: 5, dash: [8, 6]))
                }
            }
            if let lead = Self.leadIn(
                vehicle: model.location.coordinate, routeStart: firstCoordinate(of: route),
                alongMeters: model.navigation.guidance?.alongMeters ?? 0)
            {
                MapPolyline(coordinates: lead)
                    .stroke(
                        Self.driveGreen.opacity(Self.drivingRouteOpacity),
                        style: StrokeStyle(lineWidth: 6, lineCap: .round, dash: [2, 10]))
            }
            riskStrokedRoute(route, opacity: Self.drivingRouteOpacity, bold: true)
            trafficOverlay(route)
            if model.show3DMap { steepGradeMarkers(route) }
            tollMarkers(route)
            // Long walking estimate: the accurate Apple pedestrian path for
            // the stretch right ahead, drawn (bright green, solid) over the
            // big-picture road route — real sidewalks locally, road-based
            // direction overall.
            if route.isWalkingEstimate, model.walkingRefinedPath.count >= 2 {
                MapPolyline(coordinates: model.walkingRefinedPath)
                    .stroke(
                        Color.green,
                        style: StrokeStyle(lineWidth: 6, lineCap: .round))
            }
        }

        ForEach(model.poi.results) { ranked in
            // Annotation, not Marker: Marker swallows taps, which left
            // tourist stars (and every other stop pin) dead to clicks.
            Annotation(
                BrandMark.displayName(ranked.item.name ?? "Stop"),
                coordinate: ranked.item.placemark.coordinate
            ) {
                poiPin(ranked)
            }
        }

        // A place already added to the trip is drawn once, as its pinned mark.
        ForEach(spacedListPlaces) { place in
            Annotation(BrandMark.displayName(place.name), coordinate: place.coordinate) {
                listMark(place, kind: foodStars.kind)
            }
        }

        // Stops added to the trip stay pinned on the road in their own colour,
        // whichever list is open (owner 2026-11-15).
        ForEach(model.plannedStops) { stop in
            Annotation(BrandMark.displayName(stop.name), coordinate: stop.item.placemark.coordinate) {
                addedMark(stop)
            }
        }
        // The same marks on the drive: the stops being driven to stay pinned
        // until the trip ends.
        if model.mode == .navigating {
            ForEach(model.drivePins) { stop in
                Annotation(BrandMark.displayName(stop.name), coordinate: stop.item.placemark.coordinate) {
                    addedMark(stop)
                }
            }
        }
    }

    /// The open list's marks, thinned so they never pile up on the map
    /// (owner 2026-11-20): the list arrives best first (StopRanking: Buc-ee's
    /// and truck stops like Love's first, then the least time off the road,
    /// picks and stars), and a mark is drawn only when no better one stands
    /// within a tenth of the visible map. Zooming in leaves room for more.
    /// The lit place always shows; the list rows stay complete.
    private var spacedListPlaces: [AlongPlace] {
        let open = foodStars.places.filter { addedStop(for: $0) == nil }
        guard open.count > 1 else { return open }
        let top = Double(open.count + 1)
        let items = open.enumerated().map { i, place in
            BadgeClustering.Item(
                coordinate: place.coordinate, kind: place.id,
                score: foodStars.lit(place.id) ? top : Double(open.count - i))
        }
        let kept = Set(
            BadgeClustering.declutter(items, minSeparationMeters: badgeSpacingMeters * 0.6).map(\.kind))
        return open.filter { kept.contains($0.id) }
    }

    /// The added stop a list place stands for, when it is on the trip.
    private func addedStop(for place: AlongPlace) -> AppModel.PlannedStop? {
        model.plannedStopIndex(name: place.name, coordinate: place.coordinate)
            .map { model.plannedStops[$0] }
    }

    /// The row of the open list an added stop came from, when that list shows it.
    private func listPlace(for stop: AppModel.PlannedStop) -> AlongPlace? {
        let c = stop.item.placemark.coordinate
        return foodStars.places.first {
            $0.name == stop.name && abs($0.coordinate.latitude - c.latitude) < 0.0005
                && abs($0.coordinate.longitude - c.longitude) < 0.0005
        }
    }

    /// The disc every list and added mark shares; a lit one is larger with a
    /// bright ring so it stands out among its neighbours.
    private func markDisc(symbol: String, color: Color, lit: Bool) -> some View {
        Image(systemName: symbol)
            .goldenFont(size: lit ? 17 : 13, weight: .bold)
            .foregroundStyle(Color.white)
            .goldenFrame(width: lit ? 38 : 28, height: lit ? 38 : 28)
            .background(color)
            .clipShape(Circle())
            .overlay(Circle().stroke(lit ? Color.yellow : .white, lineWidth: lit ? 3 : 1.5))
            .shadow(radius: lit ? 5 : 2)
            .animation(.easeOut(duration: 0.15), value: lit)
    }

    /// A stop added to the trip: pressing it lights its row when its list is open.
    private func addedMark(_ stop: AppModel.PlannedStop) -> some View {
        let place = listPlace(for: stop)
        let lit = place.map { foodStars.lit($0.id) } ?? false
        return Button {
            if let place { foodStars.pressedOnMap(place.id) }
        } label: {
            markDisc(symbol: stop.symbol, color: AddedStopMark.color, lit: lit)
        }
        .buttonStyle(.plain)
        .onHover { inside in
            guard let place else { return }
            if inside {
                foodStars.hoverID = place.id
            } else if foodStars.hoverID == place.id {
                foodStars.hoverID = nil
            }
        }
        .accessibilityLabel("On your trip: \(BrandMark.displayName(stop.name))")
    }

    /// One mark for a place in the open Trip Options list. Tourist stops and
    /// Food wear the green star (poiPin's look); the other lists wear their
    /// own picture on the same green disc. Pressing a mark lights it and
    /// brings its row into view; a tourist star also opens its card.
    private func listMark(_ place: AlongPlace, kind: PlaceKind) -> some View {
        let star = kind == .tourist || kind == .food
        let symbol =
            star
            ? POIService.Kind.tourist.symbol
            : (place.isPublicToilet ? "toilet.fill" : PlaceListView.symbol(place.icon))
        return Button {
            foodStars.pressedOnMap(place.id)
            guard kind == .tourist else { return }
            let ranked = place.ranked
            model.poi.choose(ranked)
            model.poi.touristDetail = ranked
            hazardInfo = nil  // shares the bottom-center slot
        } label: {
            markDisc(symbol: symbol, color: Self.pinColor(.tourist), lit: foodStars.lit(place.id))
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside {
                foodStars.hoverID = place.id
            } else if foodStars.hoverID == place.id {
                foodStars.hoverID = nil
            }
        }
        .accessibilityLabel("\(PlaceListView.markWord(kind)): \(BrandMark.displayName(place.name))")
    }

    private var mapContent: some View {
        // interactionModes is an INITIALIZER parameter on SwiftUI's Map, not
        // a modifier. Stated explicitly rather than left to the default so
        // pinch-to-zoom, two-finger rotate, two-finger pitch and drag-to-pan
        // can't be narrowed by accident later.
        // The reader turns a tap's screen point into a map coordinate, so a
        // tap on a coloured ZIP opens its card like tapping its icon does.
        MapReader { proxy in
            Group {
                // Apple's own places on the map (a Starbucks, a park) are
                // tappable where the system lets an app see them: "Add it to
                // your trip?". Older systems keep the plain map.
                if #available(iOS 18.0, macOS 15.0, *) {
                    Map(
                        position: $camera, interactionModes: .all,
                        selection: featureSelection, scope: mapScope
                    ) { mapLayers }
                } else {
                    Map(position: $camera, interactionModes: .all, scope: mapScope) { mapLayers }
                }
            }
            // Apple's traffic layer is exactly the "live conditions" underlay the
            // web app approximates with 511 feeds — free, continent-wide.
            .mapStyle(
                .standard(
                    elevation: model.show3DMap ? .realistic : .flat,
                    showsTraffic: true)
            )
            // Terrain relief only READS at an angle: toggling 3D on pitches the
            // camera over the current view (flat country still looks flat — the
            // Rockies don't). Toggling off levels it back.
            // Corridor ZIP areas follow the active route (highlight in choosing,
            // the driven route in navigation) and refresh when hydration lands.
            .task(
                id:
                    "\(model.highlightedRouteID?.uuidString ?? "")|\(model.navigation.route?.id.uuidString ?? "")|\(model.routeChoices.filter(\.weatherScored).count)|\(model.routeMetadataVersion)"
            ) {
                let active =
                    model.mode == .navigating
                    ? model.navigation.route
                    : model.routeChoices.first(where: { $0.id == model.highlightedRouteID })
                if let active, active.weatherScored {
                    await rebuildCorridorAreas(for: active)
                }
            }
            .onChange(of: model.show3DMap) { _, on in
                guard let region = visibleRegion else { return }
                let distance =
                    cameraDistance > 0
                    ? cameraDistance
                    : max(region.span.latitudeDelta * 111_000 * 1.4, 1_200)
                moveCamera(
                    .camera(
                        MapCamera(
                            centerCoordinate: region.center,
                            distance: distance, heading: 0,
                            pitch: on ? 55 : 0)))
            }
            // MapKit's own compass lives top-right, where the phone's status
            // icons cover it — the built-ins stay off. While driving the
            // directions banner carries a compass instead (NavigationHUD);
            // a north-up planning map has nothing to report.
            .mapControls {}
            .mapScope(mapScope)
            // A drag is DEFINITIVE user intent: stop chasing GPS immediately.
            // (The old stamp-window heuristic never fired at 1 Hz guidance —
            // every settle looked programmatic and the map fought every pan.)
            // Applies to the flight-phase follow too — panning while a plane
            // itinerary is chosen pauses it; picking the plane card resumes.
            .simultaneousGesture(
                DragGesture(minimumDistance: 8).onChanged { _ in
                    noteMapTouch()
                    releaseCameraToUser()
                }
            )
            // Pinch and two-finger rotate are user intent too, and neither one
            // is a drag. Without these the automatic zoom kept overriding a
            // pinch: the settle-window backstop can't tell them apart, because
            // guidance moves the camera about once a second, so every gesture
            // landed inside the "we just moved it ourselves" window.
            .simultaneousGesture(
                MagnifyGesture().onChanged { _ in
                    noteMapTouch()
                    releaseCameraToUser()
                }
            )
            .simultaneousGesture(
                RotateGesture().onChanged { _ in
                    noteMapTouch()
                    releaseCameraToUser()
                }
            )
            // Click-off dismiss: a click/tap on the MAP closes any open floating
            // panel or menu (settings, fuel/food/store menus, stop list, slider
            // card, towing card). Annotation buttons (risk symbols, gas-price
            // pins) and the chrome cards sit deeper in the hierarchy, so their
            // own taps win and this never fires for them — selections still work.
            // A tap INSIDE a coloured risk area opens that area's card instead.
            .onTapGesture(coordinateSpace: .local) { point in
                if let tapped = proxy.convert(point, from: .local),
                    let info = riskAreaInfo(at: tapped)
                {
                    hazardInfo = info
                    model.poi.touristDetail = nil  // shares the bottom-center slot
                    return
                }
                if stageModel.addingStop, let tapped = proxy.convert(point, from: .local) {
                    stageModel.placeStop(at: tapped, model: model)
                    return
                }
                hazardInfo = nil
                model.dismissFloatingPanels()
            }
            // `.onEnd` is LOAD-BEARING for the ZIP overlay: RiskFieldService's
            // zips(in:) memo holds only ~8 region keys, so a stable region during
            // a pan keeps it hitting. `.continuous` would make every frame a memo
            // miss running a full grid select (at continental zoom, a sort of all
            // ~33k entries per frame).
            .onReceive(model.location.$latest.compactMap { $0 }) { fix in
                // Slide to the new fix instead of teleporting. A large step is
                // the GPS correcting itself (leaving a tunnel), and animating
                // across that would draw the car through buildings — so that
                // one snaps.
                let now = Date()
                let gap = lastFixAt.map { now.timeIntervalSince($0) } ?? 1
                lastFixAt = now
                // Ease toward the new course rather than snapping to it. GPS
                // course steps in whole degrees and jumps at a turn, so a marker
                // pinned straight to it flicks round; easing the short way makes
                // the turn read as a turn. (Crossing north eases 10°, not 350° —
                // VehicleTrack.easedHeading.)
                // Stopped while the camera follows: the marker finishes its turn
                // to the course the camera holds. Left frozen part way, a stop
                // just after a turn kept the side view up at the light.
                let reported = VehicleTrack.heading(
                    courseDegrees: fix.course,
                    speedMps: max(fix.speed, 0),
                    previous: drawnHeading,
                    heldCourse: cameraFollows && chaseEngaged ? chaseCourse : nil)
                // Written only when they move: a write redraws the map's layers,
                // and standing at a light sends the same fix each second.
                let heading: Double?
                if let reported, let current = drawnHeading {
                    heading = VehicleTrack.easedHeading(
                        from: current,
                        to: reported,
                        fraction: VehicleTrack.markerCatchUp)
                } else {
                    heading = reported
                }
                if heading.map({ h in drawnHeading.map { abs($0 - h) > 0.05 } ?? true })
                    ?? (drawnHeading != nil)
                {
                    drawnHeading = heading
                }
                guard let previous = drawnFix else {
                    drawnFix = fix.coordinate
                    return
                }
                if CLLocation(latitude: previous.latitude, longitude: previous.longitude)
                    .distance(from: fix) < 0.3
                {
                    return
                }
                if VehicleTrack.shouldAnimate(from: previous, to: fix.coordinate) {
                    withAnimation(.linear(duration: VehicleTrack.slideSeconds(gap: gap))) {
                        drawnFix = fix.coordinate
                    }
                } else {
                    drawnFix = fix.coordinate
                }
            }
            .onMapCameraChange(frequency: .onEnd) { context in
                visibleRegion = context.region
                cameraDistance = context.camera.distance
                cameraHeading = context.camera.heading
                cameraPitch = context.camera.pitch
                refreshViewportHazards(context.region)

                // A camera settle we didn't initiate while navigating = the user
                // panned/zoomed. Stop chasing GPS until they re-center. The
                // window is generous: the GO jump (state-wide choices view down
                // to street level) can take MapKit well past the animation's
                // nominal 0.8 s, and a settle just outside a tight window read
                // as a user pan — killing the chase before the trip even moved.
                // Real pans are caught by the drag gesture above; this backstop
                // only needs to catch stationary pinches.
                // A scroll-wheel zoom is no gesture: it only shows here.
                if Date().timeIntervalSince(programmaticCameraMove) > 4.0 { noteMapTouch() }
                if model.mode == .navigating, cameraFollows,
                    Date().timeIntervalSince(programmaticCameraMove) > 4.0
                {
                    cameraFollows = false
                }
            }
            .ignoresSafeArea()
        }
        .ignoresSafeArea()
    }

    /// One drawn ZIP of the long-term risk map (the choropleth).
    struct ChoroplethZIP: Identifiable {
        let id: Int
        let ring: [CLLocationCoordinate2D]
        let score: Double
        let entry: RiskFieldService.ZipEntry
    }

    /// The long-term risk map's ZIPs on screen: Green or worse only. The
    /// field's selection is memoised by region, so the map body and a tap's
    /// lookup read the same list.
    private var choroplethZIPs: [ChoroplethZIP] {
        guard model.showRiskField, model.riskField.loaded, model.mode != .navigating,
            let region = visibleRegion,
            // Family index hoisted above the loop — it was re-resolved
            // once per rendered ZIP (up to 220 per frame).
            let fi = model.riskField.familyIndex(model.overlayFamily)
        else { return [] }
        return model.riskField.zips(in: region, family: model.overlayFamily, limit: 220)
            .compactMap { entry in
                guard let ring = entry.ring, fi < entry.scores.count,
                    entry.scores[fi] >= model.riskDisplayFloor
                else { return nil }
                return ChoroplethZIP(
                    id: entry.id, ring: ring, score: entry.scores[fi],
                    entry: entry)
            }
    }

    /// The card for a tap inside a coloured area, the same card its icon
    /// opens: a live risk area first (a ZIP or a circle off the ZIP map),
    /// then a route's warning or ZIP area, then the long-term ZIP map. Nil
    /// when the tap is on plain map.
    private func riskAreaInfo(at c: CLLocationCoordinate2D) -> HazardTapInfo? {
        if sweepLayersShown,
            let ov = (zctaOverlays + blobOverlays)
                .filter({ RiskAreaFallback.contains($0.ring, c) })
                .max(by: { $0.score < $1.score })
        {
            // The live warning in force in this area, when one is.
            let event =
                viewportHazards
                .filter { $0.alertEvent != nil && RiskAreaFallback.contains(ov.ring, $0.coordinate) }
                .max(by: { $0.realized < $1.realized })?.alertEvent
            return HazardTapInfo(kind: ov.kind, coordinate: c, score: ov.score, event: event)
        }
        if let route = activeRouteForAreas, corridorAreaRouteID == route.id,
            let area = (alertAreas + corridorAreasToDraw)
                .first(where: { RiskAreaFallback.contains($0.ring, c) })
        {
            return HazardTapInfo(
                kind: area.kind, coordinate: c, score: area.score,
                event: area.event)
        }
        if let hit = choroplethZIPs.first(where: { RiskAreaFallback.contains($0.ring, c) }) {
            let families = Dictionary(
                zip(model.riskField.families, hit.entry.scores),
                uniquingKeysWith: { a, _ in a })
            let kind =
                HazardStyle.dominantFamily(families.filter { $0.key != "environmental" })
                .map(HazardStyle.kind(forFamily:)) ?? HazardStyle.kind(forFamily: "environmental")
            return HazardTapInfo(
                kind: kind, coordinate: hit.entry.centroid, score: hit.score,
                longTerm: true)
        }
        return nil
    }

    /// The route whose warning and ZIP areas are on the map: the one being
    /// driven, or the highlighted choice.
    private var activeRouteForAreas: PlannedRoute? {
        model.mode == .navigating
            ? model.navigation.route
            : model.mode == .choosing
                ? model.routeChoices.first(where: { $0.id == model.highlightedRouteID }) : nil
    }

    /// The driver's chosen marker colour, by name so the setting survives
    /// as a word rather than a packed number.
    static func markerColor(_ name: String) -> Color {
        switch name {
        case "red": return .red
        case "green": return .green
        case "orange": return .orange
        case "purple": return .purple
        case "yellow": return .yellow
        case "gray": return .gray
        case "black": return .black
        default: return .blue
        }
    }

    /// Share of the window the top chrome covers while driving: the
    /// directions banner, plus the instrument cluster when it's up.
    private var chromeTopFraction: Double {
        // Measured from the chrome actually on screen (ChromeOverlapReporter).
        // The guesses below stand in only until the first layout reports;
        // they counted the instruments while walking, and none of the
        // offers, prompts or chips that also sit up there.
        if let measured = chromeCover.value.top { return measured }
        var f = 0.16  // directions banner
        if model.vehicle.profile != nil,
            !model.collapsedPanels.contains("fuel")
        {
            f += 0.10
        }
        if model.imminentWarning != nil { f += 0.12 }
        return f
    }

    /// …and the drive bar at the bottom, with any card open above it.
    private var chromeBottomFraction: Double { chromeCover.value.bottom ?? 0.22 }

    /// Hand the camera to the driver: any deliberate gesture — drag, pinch,
    /// rotate — stops the automatic zoom and heading-up chase until the
    /// re-center button gives it back. A map that fights your fingers is
    /// worse than one that never moved on its own.
    /// How long the map waits after the last touch before it goes back to
    /// its usual view.
    static let idleReturnSeconds = 10.0

    /// The driver touched the map. Ten seconds after the LAST touch the map
    /// goes back to its usual view: the whole road between the windows
    /// while a road is being chosen, the close view of the vehicle while
    /// driving. Plain planning has no road to show and stays put.
    private func noteMapTouch() {
        guard model.mode == .navigating || model.mode == .choosing else { return }
        idleReturnTask?.cancel()
        idleReturnTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(Self.idleReturnSeconds))
            guard !Task.isCancelled else { return }
            idleReturnTask = nil
            switch model.mode {
            case .navigating:
                if !cameraFollows { model.recenterRequested = true }
            case .choosing:
                frameTrip()
            default:
                break
            }
        }
    }

    private func releaseCameraToUser() {
        guard cameraFollows else { return }
        chaseAngle = nil  // the driver owns the angle now
        // No mode guard. The follow camera also runs while PLANNING (a
        // passenger scouting the route in a moving car), and gating the
        // release on .navigating meant those drags did nothing at all: the
        // next GPS fix snapped the map straight back, once a second, and the
        // map could not be read while the car was moving.
        cameraFollows = false
    }

    /// One tappable stop pin. Tapping mirrors tapping the stop's list row —
    /// it becomes the selection (row highlights + scrolls into view, map
    /// zooms), and a tourist star also opens its detail card.
    private func poiPin(_ ranked: POIService.RankedPOI) -> some View {
        let isSelected = ranked.id == model.poi.selected?.id
        let kind = model.poi.activeKind
        return Button {
            model.poi.choose(ranked)
            if kind == .tourist {
                model.poi.touristDetail = ranked
                hazardInfo = nil  // shares the bottom-center slot
            }
        } label: {
            VStack(spacing: 2) {
                // Fixed glyph in a fixed disc (see travelerMarker), in the
                // stop kind's own colour — a fuel stop reads as fuel at a
                // glance (it was a grey disc, or a bare price).
                Image(systemName: kind?.symbol ?? "mappin")
                    .goldenFont(size: 13, weight: .bold)
                    .foregroundStyle(isSelected ? Theme.onCTA : Color.white)
                    .goldenFrame(width: 28, height: 28)
                    .background(isSelected ? Theme.cta : Self.pinColor(kind))
                    .clipShape(Circle())
                    .overlay(Circle().stroke(.white, lineWidth: 1.5))
                    .shadow(radius: 2)
                // A fuel stop's real posted price under its pin — never the
                // state-average estimate, which is the same everywhere.
                if kind == .gas, ranked.isLivePrice, let price = ranked.pricePerUnit {
                    Text(String("$\(price.fixed(2))"))
                        .goldenFont(size: 11, weight: .heavy).monospacedDigit()
                        .goldenPadding(.horizontal, 5)
                        .goldenPadding(.vertical, 2)
                        .background(Theme.cardBackground)
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(Self.pinColor(kind), lineWidth: 1))
                }
            }
        }
        .buttonStyle(.plain)
    }

    /// A stop pin's colour by its kind.
    static func pinColor(_ kind: POIService.Kind?) -> Color {
        switch kind {
        case .gas: return .orange
        case .food: return Color(red: 0.85, green: 0.25, blue: 0.2)
        case .stores: return .purple
        case .tourist: return Theme.riskGreen
        case .rest, .truckParking: return .brown
        case .hotel: return .indigo
        case .medical: return .red
        case .shelter: return .teal
        case .gyms: return .pink
        case .parking: return .blue
        case .shower: return .cyan
        case .weighStation: return .gray
        case nil: return .gray
        }
    }

    /// NWS alert polygons intersecting a route's corridor — striped in the
    /// hazard's color with its symbol at the centroid ("tornado symbol in
    /// the center of the shape"), drawn under the route lines.
    @MapContentBuilder
    private func alertPolygonOverlay(_ route: PlannedRoute) -> some MapContent {
        // An expired warning leaves with its banner and the line's colour,
        // even between live scores (the map redraws every fix).
        // The warning's area as the ZIPs it covers (a circle over water),
        // never its own polygon: the owner asked for ZIP-bound areas, and
        // a storm warning's four-cornered box read as a stray square.
        // Areas of an expired warning leave with it.
        let live = Set(route.alertPolygons.filter { !$0.hasExpired(at: Date()) }.map(\.id))
        if corridorAreaRouteID == route.id {
            ForEach(alertAreas.filter { $0.alertID.map(live.contains) ?? false }) { area in
                // Solid tint + stroke (MapKit ignores ImagePaint pattern fills).
                MapPolygon(coordinates: area.ring)
                    .foregroundStyle(area.kind.color.opacity(0.22))
                    .stroke(area.kind.color.opacity(0.85), lineWidth: 2)
            }
        }
        ForEach(route.alertPolygons.filter { !$0.hasExpired(at: Date()) }) { poly in
            let kind = HazardStyle.kind(forEvent: poly.event)
            // The area always draws — it is the warning's footprint. Its
            // SYMBOL follows the icon floor, so an advisory the two-tier
            // model caps into the green band outlines its area without a
            // warning icon standing on it.
            let center = RiskAreaFallback.iconAnchor(of: poly.coordinates)
            if Self.alertBadgeScore(poly) >= model.riskIconFloor {
                Annotation("", coordinate: center) {
                    alertPolygonBadge(poly, kind: kind, at: center)
                }
            }
        }
    }

    /// An alert polygon's badge, which names its warning on the tap card.
    /// (Its own function: a four-argument badge call inside the map builder
    /// timed the compiler out.)
    /// An alert polygon's banded score: through the two-tier model, never the
    /// raw CAP number — a predictor-family advisory (wind, heat) at severity
    /// 0.9 is capped below Red by the model, but banded raw it drew a red
    /// badge the route itself would never show.
    static func alertBadgeScore(_ poly: WeatherAlertService.AlertPolygon) -> Double {
        RiskEquations.alertFamily(poly.event)
            .map { RiskEquations.realizedRisk([$0: poly.severity]) } ?? poly.severity
    }

    private func alertPolygonBadge(
        _ poly: WeatherAlertService.AlertPolygon,
        kind: HazardKind,
        at center: CLLocationCoordinate2D
    ) -> some View {
        let score = Self.alertBadgeScore(poly)
        return hazardBadge(kind, at: center, score: score, event: poly.event)
    }

    /// Hazard shapes along the WHOLE corridor: many NWS alerts are
    /// zone-referenced with no polygon geometry, and the ZIP field only
    /// covers states the R engine scores — so every risky corridor sample
    /// also gets a striped circle in its hazard's pattern. Overlaps stack.
    @MapContentBuilder
    private func corridorHazardShapes(_ route: PlannedRoute) -> some MapContent {
        // Display floor sits BELOW the green band cut: the driver asked to
        // SEE all weather along the route, not only what already scores.
        // Symbols are held to the higher icon floor (nearly yellow), so a
        // quiet green stretch draws its area without a warning over it.
        let risky = route.riskSamples.filter { $0.risk >= model.riskDisplayFloor }
        let worthASymbol = risky.filter { $0.risk >= model.riskIconFloor }
        // REAL ZIP boundaries for the affected areas (fetched per route);
        // a circle only remains for samples whose ZCTA hasn't resolved.
        if corridorAreaRouteID == route.id {
            ForEach(corridorAreasToDraw) { area in
                MapPolygon(coordinates: area.ring)
                    .foregroundStyle(area.kind.color.opacity(0.20))
                    .stroke(area.kind.color.opacity(0.75), lineWidth: 2)
            }
        }
        // ONE symbol at the center of each contiguous risk area — clustered
        // once per route change (rebuildCorridorAreas), never per frame; falls
        // back to a live cluster only until that first rebuild lands.
        let clustered =
            corridorAreaRouteID == route.id
            ? corridorBadges
            : BadgeClustering.cluster(
                worthASymbol.map {
                    BadgeClustering.Item(
                        coordinate: $0.coordinate,
                        kind: corridorKind($0), score: $0.risk)
                },
                minSeparationMeters: 80_000)
        // The live cluster's warnings too: which badges give way to the
        // sweep's depends on them.
        let events =
            corridorAreaRouteID == route.id
            ? corridorBadgeEvents : corridorEvents(for: clustered, from: worthASymbol)
        let badges = corridorBadgesToDraw(clustered, events: events)
        ForEach(badges, id: \.stableID) { badge in
            Annotation("", coordinate: badge.coordinate) {
                corridorBadge(badge, event: events[badge.stableID])
            }
        }
    }

    /// Whether the planning sweep's own ZIP areas and badges are on the map
    /// (planning and choosing, with the risk layer on).
    private var sweepLayersShown: Bool {
        model.showRiskField && model.mode != .navigating
    }

    /// The route's ZIP areas, less any ZIP the planning sweep already draws:
    /// one area gets one outline, never a striped one AND a tinted one.
    private var corridorAreasToDraw: [CorridorHazardArea] {
        guard sweepLayersShown else { return corridorAreas }
        return corridorAreas.filter { zctaRings[$0.id] == nil }
    }

    /// The route's badges, less any the planning sweep already shows
    /// (BadgeClustering.unshown): one of the same kind within the sweep's own
    /// merge distance, and one that names nothing beyond the sweep's symbol
    /// wherever the sweep draws. That is the unnamed triangle, or a watch or
    /// advisory, which never names the sweep's badges either. A warning of
    /// danger in progress, or one the risk model doesn't score (an
    /// evacuation), keeps its symbol: the sweep's grid can miss its area. A
    /// warning gives way only to a sweep badge of its kind that names it.
    private func corridorBadgesToDraw(
        _ badges: [BadgeClustering.Item<HazardKind>], events: [String: String]
    ) -> [BadgeClustering.Item<HazardKind>] {
        guard sweepLayersShown else { return badges }
        return BadgeClustering.unshown(
            badges, shown: clusteredViewportBadges,
            areas: zctaOverlays.map(\.ring) + blobOverlays.map(\.ring),
            mergeMeters: viewportHazardRadius * 2.5,
            minor: { badge in
                guard let event = events[badge.stableID] else {
                    return badge.kind == HazardStyle.generic
                }
                if BadgeClustering.isWarning(event) { return false }
                return RiskEquations.alertFamily(event)
                    .map { RiskEquations.secondaryFamilies.contains($0) } ?? false
            },
            sameHazard: { badge, shown in
                // A warning's symbol gives way only to one that names it:
                // its tap card must still say the warning is in force.
                BadgeClustering.sameHazard(
                    badgeEvent: events[badge.stableID],
                    shownEvent: viewportBadgeEvents[shown.stableID])
            })
    }

    /// A corridor badge, which names the live warning its samples carry on
    /// the tap card. (Its own function for the same compiler reason as
    /// `alertPolygonBadge`.)
    private func corridorBadge(
        _ badge: BadgeClustering.Item<HazardKind>,
        event: String?
    ) -> some View {
        hazardBadge(badge.kind, at: badge.coordinate, score: badge.score, event: event)
    }

    private func corridorKind(_ sample: RiskSample) -> HazardKind {
        sample.worstEvent.map(HazardStyle.kind(forEvent:))
            ?? HazardStyle.kind(forFamily: "environmental")
    }

    /// Symbol size follows the zoom: closing in on a storm grows its badge,
    /// zooming out to the continent shrinks it — so a single symbol reads as
    /// anchored to the risk area's central weight at any camera height.
    private var badgeSize: CGFloat {
        let span = visibleRegion?.span.latitudeDelta ?? 6
        return CGFloat(min(44, max(16, 26 * pow(5.0 / max(span, 0.05), 0.28))))
    }

    /// A viewport-sweep badge: carries the live warning that named it, so
    /// the tap card can say which alert is in force rather than only the
    /// climatology. (Its own overload so the map builder's type inference
    /// stays cheap — a four-argument call there timed the compiler out.)
    private func viewportHazardBadge(_ item: BadgeClustering.Item<HazardKind>) -> some View {
        // Matched once per sweep (refreshViewportBadgeEvents); a badge no
        // warning reaches falls back to climatology.
        hazardBadge(
            item.kind, at: item.coordinate, score: item.score,
            event: viewportBadgeEvents[item.stableID])
    }

    /// Tapping a risk symbol opens its summary card ("what is this flood
    /// icon telling me here?"). Badges without a coordinate are decorative.
    private func hazardBadge(
        _ kind: HazardKind, at coordinate: CLLocationCoordinate2D? = nil, score: Double? = nil,
        event: String? = nil
    ) -> some View {
        let size = badgeSize
        return Button {
            if let coordinate {
                hazardInfo = HazardTapInfo(
                    kind: kind, coordinate: coordinate, score: score,
                    event: event)
                model.poi.touristDetail = nil  // shares the bottom-center slot
            }
        } label: {
            Image(systemName: kind.symbol)
                .font(.system(size: size * 0.5, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(kind.color.opacity(0.9))
                .clipShape(Circle())
                .overlay(Circle().stroke(.white, lineWidth: 1.5))
                .shadow(radius: 2)
        }
        .buttonStyle(.plain)
        .allowsHitTesting(coordinate != nil)
    }

    /// The tapped symbol's story: hazard type, band, the R engine's hazard
    /// summary for that ZIP (or the active alert event), where it is.
    /// The tapped-hazard card. Anchoring belongs to `bottomCardSlot` — this
    /// only says what the card IS.
    private func hazardCard(_ info: HazardTapInfo) -> some View {
        let fieldSummary = model.riskField.summary(at: info.coordinate) {
            HazardStyle.kind(forFamily: $0).name == info.kind.name
        }
        let band = info.score.map { FlowsCore.riskBand(score: $0) }
        // The last card's spread is never shown on this one.
        let sigma = hazardSigma?.card == info.id ? hazardSigma?.value : nil
        // The hazard's colour runs down the card's left side as a banner
        // with the icon in its middle (owner, 2026-11-17), flush with the
        // card's edge. The words start past it.
        let banner = (40 * golden.unit).rounded()
        return Group {
            HStack(alignment: .top, spacing: GoldenLive.gap(10)) {
                Color.clear.frame(width: max(banner - golden.padCard, 0), height: 1)
                VStack(alignment: .leading, spacing: 2) {
                    // The title, the number and the X share the top line, the
                    // X in the corner. Everything under them runs the card's
                    // whole width: the X used to hold a blank column down the
                    // right side (owner, 2026-11-17).
                    HStack(alignment: .top, spacing: GoldenLive.gap(6)) {
                        Text(info.kind.cardTitle)
                            .scaledFont(size: 15, weight: .bold)
                        if let band, let score = info.score {
                            // The number, not the colour's name (owner,
                            // 2026-11-17): "47% | σ2%", in the band's colour.
                            Text(verbatim: RiskSpread.badge(score: score, sigma: sigma))
                                .accessibilityLabel(RiskSpread.spoken(score: score, sigma: sigma))
                                .scaledFont(.caption, weight: .heavy)
                                .lineLimit(1)
                                .fixedSize()
                                .goldenPadding(.horizontal, 8)
                                .goldenPadding(.vertical, 2)
                                .background((band == .clear ? Color.secondary : band.color).opacity(0.15))
                                .foregroundStyle(band == .clear ? Color.secondary : band.color)
                                .clipShape(Capsule())
                        }
                        Spacer(minLength: 4)
                        // Closes the card. It used to shrink to a round icon
                        // that stayed at the top right of the screen (owner,
                        // 2026-11-17).
                        Button {
                            hazardInfo = nil
                        } label: {
                            CloseGlyph()
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Close")
                    }
                    hazardSummary(info, fieldSummary: fieldSummary, band: band)
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if info.longTerm {
                        Text(
                            "This ZIP's long-term risk, from 20 years of storm "
                                + "records — not today's weather."
                        )
                        .scaledFont(.caption2)
                        .foregroundStyle(.secondary)
                    }
                    // Expert actions, SCALED to the band — mild elevation
                    // gets proportionate advice (NWS/CDC/FEMA guidance).
                    ForEach(
                        RiskAdvice.actions(
                            kindName: info.kind.name,
                            band: band ?? .green), id: \.self
                    ) { line in
                        Label(line, systemImage: "checkmark.circle")
                            .scaledFont(.caption2)
                            .foregroundStyle(.primary.opacity(0.85))
                    }
                    // The issuing agency's page for THIS location — a
                    // specific alert link when one is active, else the
                    // official point-forecast/hazards page.
                    if let url = info.sourceURL
                        ?? RiskAdvice.officialURL(
                            latitude: info.coordinate.latitude,
                            longitude: info.coordinate.longitude)
                    {
                        Link("Official warning page →", destination: url)
                            .scaledFont(.caption, weight: .bold)
                    }
                }
            }
            .floatingCard()
            .overlay {
                // Clipped to the card's own corners, so the banner's left
                // side is the card's rounded edge.
                HStack(spacing: 0) {
                    info.kind.color
                        .frame(width: banner)
                        .overlay {
                            Image(systemName: info.kind.symbol)
                                .scaledFont(size: 22, weight: .bold)
                                .foregroundStyle(.white)
                        }
                    Spacer(minLength: 0)
                }
                .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .task(id: info.id) {
                let value = model.riskField.spread(
                    kindName: info.kind.name,
                    families: recordFamilies(kindName: info.kind.name),
                    at: info.coordinate)
                hazardSigma = (info.id, value)
            }
            .frame(maxWidth: isCompact ? .infinity : max(golden.sideColumn, WindowLayout.cardLeastWidth * golden.unit))
        }
    }

    /// The card's one line of words: the warning in force, else the ZIP's own
    /// summary, else a plain line. The plain line no longer sends the driver
    /// to look for official warnings, since FLOWS shows those itself, and a
    /// low-risk place gets a milder line (owner, 2026-11-17). "could" is in
    /// italics: it is the word that matters.
    private func hazardSummary(_ info: HazardTapInfo, fieldSummary: String?, band: RiskBand?) -> Text {
        if let event = info.event { return Text(verbatim: "\(event) is in effect here.") }
        if let fieldSummary { return Text(verbatim: fieldSummary) }
        if band == .clear || band == .green {
            return Text("Risk here is low. Conditions ") + Text("could").italic()
                + Text(" still make driving harder.")
        }
        return Text("Conditions here ") + Text("could").italic()
            + Text(" make driving harder. Drive with care.")
    }

    /// Corridor hazard areas as REAL ZIP boundaries: risky corridor samples
    /// resolve to their containing ZCTA rings (fetched once per highlighted
    /// route, cached by the fetcher) — the map shows the actual affected ZIP,
    /// not an 18 km circle. Samples whose ZIP hasn't resolved keep the circle
    /// as a fallback.
    struct CorridorHazardArea: Identifiable {
        let id: String
        let ring: [CLLocationCoordinate2D]
        let kind: HazardKind
        /// What the area's tap card shows: its risk, and the warning in
        /// force there.
        var score: Double? = nil
        var event: String? = nil
        /// The warning this area draws (`AlertPolygon.id`); nil for a ZIP
        /// the route's own check points found.
        var alertID: UUID? = nil
    }
    @State private var corridorAreas: [CorridorHazardArea] = []
    /// The route's live warnings, each drawn as the ZIPs it covers.
    @State private var alertAreas: [CorridorHazardArea] = []
    @State private var corridorAreaRouteID: UUID?
    @State private var corridorBadges: [BadgeClustering.Item<HazardKind>] = []
    /// The live warning each corridor badge names on its tap card, by the
    /// badge's `stableID`.
    @State private var corridorBadgeEvents: [String: String] = [:]

    private func rebuildCorridorAreas(for route: PlannedRoute) async {
        // Index space = the FILTERED list, matching the renderer's enumeration.
        let risky = route.riskSamples.filter { $0.risk >= model.riskDisplayFloor }
        var areas: [CorridorHazardArea] = []
        var seenCodes: Set<String> = []
        for sample in risky.prefix(20) {
            guard let z = await ZCTAFetcher.shared.zcta(containing: sample.coordinate)
            else { continue }
            if Task.isCancelled { return }  // a newer route superseded this run
            guard seenCodes.insert(z.code).inserted else { continue }
            areas.append(
                CorridorHazardArea(
                    id: z.code, ring: z.ring, kind: corridorKind(sample),
                    score: sample.risk, event: sample.worstEvent))
        }
        guard !Task.isCancelled else { return }
        corridorAreas = areas
        // Each live warning on the route, drawn by the ZIPs it covers: a few
        // points spread inside its polygon, each looked up. One that finds
        // no ZIP at all (a lake or marine warning, or past the ZIP map) is a
        // circle the size of the warning.
        var warned: [CorridorHazardArea] = []
        for poly in route.alertPolygons.filter({ !$0.hasExpired(at: Date()) }).prefix(8) {
            let kind = HazardStyle.kind(forEvent: poly.event)
            let score = Self.alertBadgeScore(poly)
            var codes: Set<String> = []
            for p in RiskAreaFallback.interiorSamples(of: poly.coordinates) {
                guard let z = await ZCTAFetcher.shared.zcta(containing: p) else { continue }
                if Task.isCancelled { return }
                guard codes.insert(z.code).inserted else { continue }
                warned.append(
                    CorridorHazardArea(
                        id: "\(poly.id.uuidString)|\(z.code)", ring: z.ring, kind: kind,
                        score: score, event: poly.event, alertID: poly.id))
            }
            if codes.isEmpty {
                let c = RiskAreaFallback.centroid(of: poly.coordinates)
                let reach = poly.coordinates.map { POIRanking.meters($0, c) }.max() ?? 10_000
                warned.append(
                    CorridorHazardArea(
                        id: "\(poly.id.uuidString)|circle",
                        ring: RiskAreaFallback.circleRing(center: c, radiusMeters: reach),
                        kind: kind, score: score, event: poly.event, alertID: poly.id))
            }
        }
        guard !Task.isCancelled else { return }
        alertAreas = warned
        // Badge clustering moved OFF the render path: computed once per route
        // change here instead of inside mapContent on every frame.
        // Symbols only for stretches at the icon floor (nearly yellow or
        // worse); the areas above come from the lower display floor.
        let worthASymbol = risky.filter { $0.risk >= model.riskIconFloor }
        corridorBadges = BadgeClustering.cluster(
            worthASymbol.map {
                BadgeClustering.Item(
                    coordinate: $0.coordinate,
                    kind: corridorKind($0), score: $0.risk)
            },
            minSeparationMeters: 80_000)
        corridorBadgeEvents = corridorEvents(for: corridorBadges, from: worthASymbol)
        corridorAreaRouteID = route.id
    }

    /// The live warning each corridor badge names on its tap card, by
    /// `stableID`. The badge sits at its samples' centroid, so each warned
    /// sample joins the nearest badge of its kind (BadgeClustering.labels).
    private func corridorEvents(
        for badges: [BadgeClustering.Item<HazardKind>],
        from risky: [RiskSample]
    ) -> [String: String] {
        let warned = risky.compactMap { sample in
            sample.worstEvent.map {
                (
                    item: BadgeClustering.Item(
                        coordinate: sample.coordinate,
                        kind: corridorKind(sample), score: sample.risk),
                    label: $0
                )
            }
        }
        var events: [String: String] = [:]
        for (badge, event) in zip(
            badges,
            BadgeClustering.labels(
                for: badges, from: warned, radiusMeters: 80_000))
        {
            if let event { events[badge.stableID] = event }
        }
        return events
    }

    /// STEEP-GRADE markers along the active route when 3D terrain is on: our
    /// EPQS grade table knows exact road steepness that MapKit's terrain mesh
    /// only hints at — ≥6% stretches get an angled badge with the real number
    /// at the stretch's midpoint. (MapKit's mesh itself isn't deformable.)
    /// Midpoints are precomputed at grade hydration — resolving each against
    /// the full polyline here re-walked it per marker per frame.
    @MapContentBuilder
    private func steepGradeMarkers(_ route: PlannedRoute) -> some MapContent {
        ForEach(Array(route.steepMarkers.enumerated()), id: \.offset) { _, m in
            Annotation("", coordinate: m.coordinate) {
                Label(
                    String("\(abs(m.gradePercent).fixed(0))%"),
                    systemImage: m.gradePercent > 0
                        ? "arrow.up.right" : "arrow.down.right"
                )
                .scaledFont(size: 10, weight: .heavy)
                .goldenPadding(.horizontal, 6).goldenPadding(.vertical, 3)
                // Neutral ink: an orange or red sign on the road read as
                // a risk colour, and the road's only colour is its risk.
                .background(Color.black.opacity(0.78))
                .foregroundStyle(.white)
                .clipShape(Capsule())
                .shadow(radius: 2)
            }
        }
    }

    /// A blue toll mark where each toll stretch of the road starts (owner,
    /// 2026-11-14). Blue is not a risk colour, so it never reads as a hazard.
    @MapContentBuilder
    private func tollMarkers(_ route: PlannedRoute) -> some MapContent {
        // A toll booth and a border post can stand at one spot (a border
        // tunnel): the two marks then sit side by side, not one on the other.
        let shared: (CLLocationCoordinate2D, [CLLocationCoordinate2D]) -> Bool = { at, others in
            let here = CLLocation(latitude: at.latitude, longitude: at.longitude)
            return others.contains {
                CLLocation(latitude: $0.latitude, longitude: $0.longitude).distance(from: here) < 400
            }
        }
        ForEach(Array(route.tollMarks.enumerated()), id: \.offset) { _, at in
            Annotation(
                "", coordinate: at,
                anchor: shared(at, route.inspectionMarks) ? .trailing : .center
            ) {
                Image(systemName: "dollarsign")
                    .scaledFont(size: 11, weight: .heavy)
                    .foregroundStyle(.white)
                    .goldenFrame(width: 20, height: 20)
                    .background(Color.blue)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(.white, lineWidth: 1.5))
                    .shadow(radius: 2)
                    .accessibilityLabel("Toll road starts here")
            }
        }
        // A red border mark where the driver stops to be inspected (owner,
        // 2026-11-14): a country border's control post on this road.
        ForEach(Array(route.inspectionMarks.enumerated()), id: \.offset) { _, at in
            Annotation(
                "", coordinate: at,
                anchor: shared(at, route.tollMarks) ? .leading : .center
            ) {
                Image(systemName: "hand.raised.fill")
                    .scaledFont(size: 10, weight: .heavy)
                    .foregroundStyle(.white)
                    .goldenFrame(width: 22, height: 22)
                    .background(Color.red)
                    .clipShape(RoundedRectangle(cornerRadius: GoldenLive.gap(5)))
                    .overlay(RoundedRectangle(cornerRadius: GoldenLive.gap(5)).stroke(.white, lineWidth: 1.5))
                    .shadow(radius: 2)
                    .accessibilityLabel("Border check: stop for inspection")
            }
        }
        // A round yellow bridge mark exactly where a bridge stands that the
        // records cannot answer for (owner, 2026-11-17), while a bridge
        // filter is on. Yellow: not known, which is not the same as unsafe.
        let unchecked = model.filterLimits.uncheckedBridges(
            route, height: model.routeFilters.contains(.lowBridges),
            weight: model.routeFilters.contains(.bridgeWeight))
        ForEach(Array(unchecked.prefix(80).enumerated()), id: \.offset) { _, at in
            Annotation("", coordinate: at, anchor: .center) {
                BridgeGlyph()
                    .stroke(.black, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                    .padding(GoldenLive.gap(4))
                    .goldenFrame(width: 22, height: 22)
                    .background(Theme.riskYellow)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(.white, lineWidth: 1.5))
                    .shadow(radius: 2)
                    .accessibilityLabel("Bridge not checked: no height or weight on record")
            }
        }
    }

    /// The drawn route is see-through enough for Apple's traffic colours to show
    /// through it, and still reads in its risk colour.
    private static let routeOpacity = 0.65
    /// While a road is being chosen the map shows a whole state: the chosen
    /// road is drawn nearly solid so its risk colour reads on green land.
    private static let choosingRouteOpacity = 0.92
    /// While driving the road to drive is bold (owner, 2026-11-14): nearly
    /// solid, wider, and a Clear stretch is a strong green, not the pale one.
    private static let drivingRouteOpacity = 0.9
    private static let driveGreen = Color(red: 0.10, green: 0.74, blue: 0.30)

    private static func routeColor(_ band: RiskBand, bold: Bool) -> Color {
        bold && band == .clear ? driveGreen : band.color
    }

    /// The road line starts where the road is, which can be a block from
    /// where the vehicle stands (a car park, a driveway). Until the vehicle
    /// is on the line, a dashed green lead joins the two.
    static func leadIn(
        vehicle: CLLocationCoordinate2D?, routeStart: CLLocationCoordinate2D?,
        alongMeters: CLLocationDistance
    ) -> [CLLocationCoordinate2D]? {
        guard let vehicle, let routeStart, alongMeters < 30 else { return nil }
        let gap = CLLocation(latitude: vehicle.latitude, longitude: vehicle.longitude)
            .distance(from: CLLocation(latitude: routeStart.latitude, longitude: routeStart.longitude))
        return gap > 12 && gap < 800 ? [vehicle, routeStart] : nil
    }

    /// The slow stretch of the road ahead, coloured over the route line the
    /// way a traffic layer would: orange as the road slows, red in the jam,
    /// dark red where it is nearly stopped. Nothing when there is no jam.
    /// The line is as wide as the route line and sits above it.
    @MapContentBuilder
    private func trafficOverlay(_ route: PlannedRoute) -> some MapContent {
        if let stretch = model.trafficStretch {
            let line = route.fullPolyline.coordinateList
            ForEach(Array(stretch.pieces(along: line).enumerated()), id: \.offset) { _, piece in
                MapPolyline(coordinates: piece.coordinates)
                    .stroke(
                        Self.trafficColor(piece.band),
                        style: StrokeStyle(lineWidth: 9, lineCap: .round, lineJoin: .round)
                    )
                    .mapOverlayLevel(level: .aboveLabels)
            }
        }
    }

    private static func trafficColor(_ band: TrafficStretch.Band) -> Color {
        switch band {
        case .leadIn: return Color(red: 1.0, green: 0.58, blue: 0.0)
        case .jam: return Color(red: 0.88, green: 0.12, blue: 0.10)
        case .standstill: return Color(red: 0.52, green: 0.02, blue: 0.08)
        }
    }

    /// A route drawn as risk-band-colored corridor segments once its weather
    /// has hydrated; a single band-colored stroke before that.
    @MapContentBuilder
    private func riskStrokedRoute(
        _ route: PlannedRoute, level: MKOverlayLevel = .aboveRoads,
        opacity: Double = ContentView.routeOpacity,
        bold: Bool = false
    ) -> some MapContent {
        // No full-length white casing underlay: MapKit does not guarantee
        // stable z-order between sibling polylines across content updates,
        // and the casing intermittently re-stacked ON TOP of the colored
        // segments — the "route flashes to white" bug. Round line caps give
        // the segments enough contrast on their own.
        // While choosing, the road sits above the labels, so a dark edge one
        // level down (above the roads) can never surface over it. Without the
        // edge a Clear road is pale green on green land and cannot be seen.
        if level == .aboveLabels {
            ForEach(Array(route.drawPolylines.enumerated()), id: \.offset) { _, line in
                MapPolyline(line)
                    .stroke(
                        Color(red: 0.08, green: 0.26, blue: 0.17).opacity(0.6),
                        style: StrokeStyle(lineWidth: 10, lineCap: .round, lineJoin: .round)
                    )
                    .mapOverlayLevel(level: .aboveRoads)
            }
        }
        if route.weatherScored && !route.riskSegments.isEmpty {
            // The segments alone, each in its own band. A full-length
            // understroke in the calmest band once hid seams between them,
            // but MapKit keeps no z-order between sibling lines and it
            // surfaced OVER them: the "blue line laid over the route" (Clear
            // was blue then). Adjacent segments share their end points, and
            // round caps close any seam.
            ForEach(route.riskSegments) { seg in
                MapPolyline(coordinates: seg.coordinates)
                    .stroke(
                        Self.routeColor(FlowsCore.riskBand(score: seg.risk), bold: bold).opacity(opacity),
                        style: StrokeStyle(lineWidth: bold ? 9 : 7, lineCap: .round)
                    )
                    .mapOverlayLevel(level: level)
            }
        } else {
            // Not checked yet (or the check failed) is dark slate, darker than the
            // pale grey alternates so it stands out, and never the pale green of a
            // route that was checked and found clear.
            MapPolyline(route.fullPolyline)
                .stroke(
                    (route.weatherScored ? Self.routeColor(route.riskBand, bold: bold) : Color(white: 0.28))
                        .opacity(opacity),
                    lineWidth: bold ? 9 : 7
                )
                .mapOverlayLevel(level: level)
        }
    }

    private func firstCoordinate(of route: PlannedRoute) -> CLLocationCoordinate2D? {
        let poly = route.route.polyline
        guard poly.pointCount > 0 else { return nil }
        return poly.coordinate(at: 0)
    }

    @ViewBuilder
    private var chromeLayer: some View {
        switch model.mode {
        case .planning, .choosing:
            PlanningChrome(
                isCompact: isCompact, camera: $camera,
                detailCards: hasDetailCards ? AnyView(detailCards) : nil,
                showsRecenter: model.mode == .planning && !cameraFollows
                    && model.location.coordinate != nil,
                showsLegend: legendHasRoom,
                legendChecking: viewportSweeping
            )
            .environment(\.mapKeyComesBack, legendWouldHaveRoom)
        case .navigating:
            NavigationHUD(
                isCompact: isCompact,
                detailCards: hasDetailCards ? AnyView(detailCards) : nil
            )
            .environment(\.mapKeyComesBack, legendWouldHaveRoom)
        }
    }

}

/// Planning-mode chrome: planner card + route choices, placed per platform.
/// While choosing, the planner collapses to a compact trip pill so the map
/// and the route list get the space.

/// First-launch vehicle prompt: range tracking needs to know the truck.
///
/// A standalone view because it is stacked directly above the planner in
/// BOTH layouts — a nag card has no business covering the road ahead, and
/// letting the planner's own stack place it beats guessing a bottom padding
/// that lands mid-map on a tablet.
/// The stretches of a grey road that are not on the chosen road, worked out
/// once for each pair of roads.
@MainActor
private enum GreyRuns {
    private static var kept: [String: [[MKMapPoint]]] = [:]

    static func of(_ route: PlannedRoute, picked: PlannedRoute?) -> [[MKMapPoint]] {
        let line = points(route.fullPolyline)
        guard let picked else { return line.count >= 2 ? [line] : [] }
        let key = "\(route.id.uuidString)|\(picked.id.uuidString)"
        if let runs = kept[key] { return runs }
        // 40 meters: two roads on the same pavement, either side of a divider.
        let apart = 40 * MKMapPointsPerMeterAtLatitude(line.first?.coordinate.latitude ?? 0)
        let runs = CameraZoom.runsApart(line, from: points(picked.fullPolyline), apart: apart)
        if kept.count > 40 { kept.removeAll() }
        kept[key] = runs
        return runs
    }

    private static func points(_ line: MKPolyline) -> [MKMapPoint] {
        (0..<line.pointCount).compactMap { line.coordinate(at: $0).map { MKMapPoint($0) } }
    }
}

private struct VehicleOnboardingCard: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.golden) private var golden

    private var blurb: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Add your vehicle")
                .scaledFont(size: 14, weight: .bold)
            Text(
                "Track range from mpg + tank size + how you drive, and "
                    + "get fuel stops before you need them."
            )
            .scaledFont(.caption)
            .foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var addButton: some View {
        Button("Add vehicle") { model.showVehicleEditor = true }
            .scaledFont(size: 13, weight: .heavy)
            .buttonStyle(.plain)
            .goldenPadding(.horizontal, 12)
            .goldenFrame(minHeight: 34)
            .background(Theme.cta)
            .foregroundStyle(Theme.onCTA)
            .clipShape(Capsule())
    }

    private var dismiss: some View {
        Button {
            model.vehicleOnboardingDismissed = true
        } label: {
            CloseGlyph().foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Dismiss the vehicle prompt")
    }

    var body: some View {
        // One row where there is room, two where there isn't. Sharing the
        // planner's column on a tablet is narrower than the full width this
        // card used to get at the top, and four things abreast in that
        // column wrapped "Add your / vehicle" down the middle.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: GoldenLive.gap(10)) {
                Image(systemName: "car.fill").scaledFont(size: 20)
                blurb
                addButton
                dismiss
            }
            VStack(alignment: .leading, spacing: GoldenLive.gap(8)) {
                HStack(spacing: GoldenLive.gap(10)) {
                    Image(systemName: "car.fill").scaledFont(size: 20)
                    blurb
                    Spacer(minLength: 0)
                    dismiss
                }
                addButton.frame(maxWidth: .infinity)
            }
        }
        .floatingCard()
    }
}

/// What the planning and route screens want open, in one value the registry
/// is synced from.
struct PlanningSync: Equatable {
    var state: WindowState
    var open: [WindowSlot]
    var icons: Int
    var column: [ColumnEntry] = []
}

/// One round icon in the strip.
enum StripIcon: Identifiable, Equatable {
    case gear
    case recenter
    case tucked(CollapsedPanelTray.PanelBadge)
    case noRoom(WindowSlot)

    var id: String {
        switch self {
        case .gear: "gear"
        case .recenter: "recenter"
        case .tucked(let badge): "tucked." + badge.id
        case .noRoom(let slot): "noroom." + slot.rawValue
        }
    }
}

/// A round icon of the strip, drawn by the planning and the driving chrome.
struct StripIconView: View {
    @EnvironmentObject private var model: AppModel
    let icon: StripIcon
    /// A window with no room asked for: open it, tucking others away.
    let makeRoom: (WindowSlot) -> Void
    /// A tucked window was brought back by hand (its panel id).
    var broughtBack: (String) -> Void = { _ in }

    private func noRoomBadge(_ slot: WindowSlot) -> (symbol: String, name: String) {
        switch slot {
        case .tripPill: ("arrow.triangle.turn.up.right.circle.fill", "Trip")
        case .risk: ("list.bullet.rectangle", "Map key")
        case .vehicleLimits: ("slider.horizontal.3", "Vehicle limits")
        case .cards: ("rectangle.stack.fill", "Menu")
        case .rest: ("bed.double.fill", "Rest")
        case .instruments: ("gauge.with.dots.needle.bottom.50percent", "Fuel")
        default: ("info.circle.fill", "Details")
        }
    }

    var body: some View {
        switch icon {
        case .gear:
            SettingsGear()
        case .recenter:
            PlanningRecenterButton()
        case .tucked(let badge):
            let restore = {
                withAnimation(.easeInOut(duration: 0.2)) {
                    CollapsedPanelTray.restore(badge.id, model: model)
                    broughtBack(badge.id)
                }
            }
            if badge.id == "rest" {
                RestBedIcon(action: restore)
            } else {
                TrayBadgeButton(symbol: badge.symbol, name: badge.name, action: restore)
            }
        case .noRoom(let slot):
            let badge = noRoomBadge(slot)
            TrayBadgeButton(symbol: badge.symbol, name: badge.name) { makeRoom(slot) }
        }
    }
}

/// Planning and route chrome. The window registry places every window; this
/// view only says which are open and draws each one at its frame, with the
/// round icons in the strip at the right edge.
private struct PlanningChrome: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var registry: WindowRegistry
    @Environment(\.golden) private var golden
    @Environment(\.mapKeyComesBack) private var mapKeyComesBack
    let isCompact: Bool
    @Binding var camera: MapCameraPosition
    /// The open detail cards (a tapped hazard, a tourist stop, the towing
    /// limits), drawn in the info card window.
    let detailCards: AnyView?
    /// The map was panned off the driver while planning: offer the way
    /// back (the drive bar has its own re-center while driving).
    var showsRecenter = false
    /// The map key, on the route screen.
    var showsLegend = false
    /// A hazard sweep is out for the area on screen (the key says so).
    var legendChecking = false
    @State private var roadRoomTask: Task<Void, Never>?

    private var choosing: Bool { model.mode == .choosing }
    @EnvironmentObject private var stageModel: PlannerStageModel

    private func tucked(_ id: String) -> Bool { model.collapsedPanels.contains(id) }

    /// A limit filter is on, so there is a Vehicle limits window to show.
    private var limitsApply: Bool {
        model.routeFilters.contains(.lowBridges) || model.routeFilters.contains(.mountainGrades)
            || model.routeFilters.contains(.bridgeWeight)
    }

    /// The Vehicle limits window and its icon belong to picking a route: Trip
    /// Options never shows them, not even when adding a stop re-plans the
    /// trip (owner, 2026-11-20: it popped up over Trip Options).
    private var limitsShown: Bool { limitsApply && stageModel.stage != .tripOptions }

    /// A red alert is up: the vehicle prompt waits.
    private var redAlertUp: Bool {
        model.imminentWarning?.action.isRed == true
    }

    /// The first-launch vehicle prompt waits while a card the driver opened
    /// or a red alert needs the room.
    private var showsNag: Bool {
        !choosing && model.needsVehicleOnboarding && detailCards == nil && !redAlertUp
    }

    private var showsInfo: Bool { detailCards != nil || showsNag }

    private var settingsOpen: Bool {
        #if os(macOS)
            model.showSettings
        #else
            false
        #endif
    }

    /// The windows that want to be open, in the order a phone keeps the last
    /// of (the trip pill, until the driver opens something else).
    private var wanted: [WindowSlot] {
        var slots: [WindowSlot] = []
        if !tucked(choosing ? "routes" : "planner") { slots.append(.leftMenu) }
        // Settings open (Mac): every other right-side window and icon hides
        // until it closes (owner).
        // The map key shows on the main screen too (bottom-left, as at 3efb08a).
        if !choosing, !settingsOpen, showsLegend { slots.append(.risk) }
        if choosing, !settingsOpen {
            if showsLegend { slots.append(.risk) }
            if limitsShown, !tucked("sliders") { slots.append(.vehicleLimits) }
            if !tucked("summary") { slots.append(.tripPill) }
        }
        if showsInfo { slots.append(.infoCard) }
        if settingsOpen { slots.append(.settings) }
        return slots
    }

    /// The main menu of a screen: the trip planner, or the route list (which
    /// is also the Trip Options window).
    private static let mainMenuIDs = ["planner", "routes"]

    /// The route list's icon says "Trip Options" while that is what it opens.
    private func named(_ badge: CollapsedPanelTray.PanelBadge) -> CollapsedPanelTray.PanelBadge {
        guard badge.id == "routes", stageModel.stage == .tripOptions else { return badge }
        return CollapsedPanelTray.PanelBadge(id: badge.id, symbol: "checklist", name: "Trip Options")
    }

    /// The icons that are always there or are tucked windows, in strip order:
    /// the gear, the Vehicle limits icon, the way back to the driver, then
    /// the other tucked windows. Windows with no room add theirs after.
    private var baseIcons: [StripIcon] {
        let badges = CollapsedPanelTray.visible(model, mapKeyComesBack: mapKeyComesBack)
            .filter { limitsShown || $0.id != "sliders" }
        var icons: [StripIcon] = [.gear]
        // The tucked main menu comes first under the gear (owner: at the top
        // right like the rest, never at the foot of the column).
        for badge in badges where Self.mainMenuIDs.contains(badge.id) { icons.append(.tucked(named(badge))) }
        if let limits = badges.first(where: { $0.id == "sliders" }) { icons.append(.tucked(limits)) }
        if showsRecenter { icons.append(.recenter) }
        for badge in badges where badge.id != "sliders" && !Self.mainMenuIDs.contains(badge.id) {
            icons.append(.tucked(badge))
        }
        return icons
    }

    /// Mac and iPad: every right-side item in its one fixed order (gear,
    /// Vehicle limits, the way back, Map key, Trip, details, then the other
    /// tucked windows). An open window stands where its icon would be.
    private var entries: [(icon: StripIcon, slot: WindowSlot?)] {
        let badges = CollapsedPanelTray.visible(model, mapKeyComesBack: mapKeyComesBack)
            .filter { limitsShown || $0.id != "sliders" }
        if settingsOpen { return [(.gear, .settings)] }
        let open = Set(wanted)
        func badge(_ id: String) -> CollapsedPanelTray.PanelBadge? { badges.first { $0.id == id } }
        var out: [(icon: StripIcon, slot: WindowSlot?)] = [(.gear, .settings)]
        for b in badges where Self.mainMenuIDs.contains(b.id) { out.append((.tucked(named(b)), nil)) }
        for (slot, id) in [(WindowSlot.vehicleLimits, "sliders")] {
            if open.contains(slot) {
                out.append((.noRoom(slot), slot))
            } else if let b = badge(id) {
                out.append((.tucked(b), nil))
            }
        }
        if showsRecenter { out.append((.recenter, nil)) }
        for (slot, id) in [(WindowSlot.risk, "legend"), (.tripPill, "summary")] {
            if open.contains(slot) {
                out.append((.noRoom(slot), slot))
            } else if let b = badge(id) {
                out.append((.tucked(b), nil))
            }
        }
        if open.contains(.infoCard) { out.append((.noRoom(.infoCard), .infoCard)) }
        for b in badges where !(["sliders", "legend", "summary"] + Self.mainMenuIDs).contains(b.id) {
            out.append((.tucked(b), nil))
        }
        return out
    }

    private var columnKeys: [ColumnEntry] {
        registry.windowClass == .phone
            ? [] : entries.map { ColumnEntry(key: $0.icon.id, slot: $0.slot) }
    }

    private var syncValue: PlanningSync {
        PlanningSync(
            state: choosing ? (stageModel.stage == .tripOptions ? .tripOptions : .routes) : .planning,
            open: wanted, icons: baseIcons.count, column: columnKeys)
    }

    // MARK: room for the road (owner, 2026-11-14)

    /// What the road-room watch depends on: the screen, the windows that are
    /// open and whether the road is short of room.
    private struct RoadRoomKey: Equatable {
        var choosing: Bool
        var tight: Bool
        var open: [WindowSlot]
    }

    private var roadRoomKey: RoadRoomKey {
        RoadRoomKey(
            choosing: choosing, tight: choosing && registry.routeRoomIsTight(golden.size),
            open: registry.open)
    }

    /// How long a side window waits before it steps aside for the road.
    private static let sideWindowSeconds = 2.0

    /// "Keep the route visible by shrinking menus not currently being
    /// interacted with if necessary (timed delay for that step's main
    /// window)". While a road is being chosen and it has too little room,
    /// the side windows nobody is using tuck into their icons first. If the
    /// road is still short of room, the main window (the route list, Trip
    /// Options) follows once it has gone untouched for ten seconds. Each
    /// comes back from its icon, and all of them when this screen is left.
    private func watchRoadRoom() {
        roadRoomTask?.cancel()
        guard choosing, !model.routeChoices.isEmpty, registry.routeRoomIsTight(golden.size)
        else { return }
        let started = Date()
        roadRoomTask = Task { @MainActor in
            let side: [(String, WindowSlot)] = [
                ("legend", .risk), ("summary", .tripPill), ("sliders", .vehicleLimits),
            ]
            let mainWait = ContentView.idleReturnSeconds
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, choosing, registry.routeRoomIsTight(golden.size) else { return }
                let waited = Date().timeIntervalSince(started)
                guard waited >= Self.sideWindowSeconds else { continue }
                let idleSide = side.filter {
                    registry.frame(for: $0.1) != nil
                        && !registry.inUse($0.1, within: Self.sideWindowSeconds)
                        && !model.handOpenedPanels.contains($0.0)
                }
                if !idleSide.isEmpty {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        for (id, _) in idleSide { model.autoTuck(id) }
                    }
                    // The windows changed: the watch starts again by itself.
                    return
                }
                // A side window in use keeps the main one where it is.
                if side.contains(where: { registry.frame(for: $0.1) != nil }) { continue }
                if waited >= mainWait, registry.frame(for: .leftMenu) != nil,
                    !registry.inUse(.leftMenu, within: mainWait),
                    !model.handOpenedPanels.contains("routes")
                {
                    withAnimation(.easeInOut(duration: 0.2)) { model.autoTuck("routes") }
                    return
                }
            }
        }
    }

    /// A window with no room asks for it: the cards that can be tucked make
    /// way (on a phone the last one opened is the one kept).
    private func makeRoom(_ slot: WindowSlot) {
        withAnimation(.easeInOut(duration: 0.2)) {
            registry.openWindow(slot)
            for (id, own) in [("sliders", WindowSlot.vehicleLimits), ("legend", .risk), ("summary", .tripPill)]
            where own == slot {
                model.noteHandOpened(id)
            }
            if registry.windowClass != .phone {
                for (id, other) in [("sliders", WindowSlot.vehicleLimits), ("legend", .risk), ("summary", .tripPill)]
                where other != slot {
                    _ = model.collapsedPanels.insert(id)
                }
            }
            if slot == .risk || slot == .vehicleLimits { oneMenuAtATime(slot == .risk ? "legend" : "sliders") }
        }
    }

    /// A small screen shows one menu at a time (owner, third post): the one
    /// just brought back stays, and the route list or planner and the map
    /// key or Vehicle limits make way for each other. The trip bar is one
    /// line and stays with either.
    private func oneMenuAtATime(_ id: String) {
        guard phonePortrait else { return }
        let side = ["legend", "sliders"]
        if Self.mainMenuIDs.contains(id) {
            model.tuckToMakeWay(side)
        } else if side.contains(id) {
            model.tuckToMakeWay([choosing ? "routes" : "planner"])
        }
    }

    /// The banners band: the offline pill and a red alert (a red alert
    /// matters while planning too). The band scrolls at a third of the
    /// screen, so the planner still has room to type.
    private var bannerContent: some View {
        VStack(spacing: GoldenLive.gap(8)) {
            if OfflinePill.shows(model.breadcrumbs) {
                OfflinePill()
            }
            // Its X tucks it into the tray; the warning is still in force and
            // comes back from there.
            if let warning = model.imminentWarning, !model.imminentWarningTucked {
                ImminentBannerView(
                    warning: warning, isCompact: isCompact,
                    onDismiss: { model.tuckImminentWarning() },
                    onShelterDelay: nil, onFindRest: nil)
            }
            if let note = model.placeNote {
                PlaceNoteChip(note: note)
            }
        }
    }

    private var phonePortrait: Bool {
        registry.windowClass == .phone && golden.size.width <= golden.size.height
    }

    /// Changes each time the planner or the route list comes up on a phone
    /// held upright; ends in "up" while one of them is on screen.
    private var mainMenuUpKey: String {
        let main = choosing ? "routes" : "planner"
        let up = phonePortrait && model.mode != .navigating && !model.collapsedPanels.contains(main)
        return "\(main) \(up ? "up" : "down")"
    }

    var body: some View {
        let phone = registry.windowClass == .phone
        let icons = phone ? baseIcons + registry.collapsedSlots.map { StripIcon.noRoom($0) } : []
        let column = phone ? [] : entries
        ZStack {
            Color.clear
            WindowBox(slot: .banners, probe: true) { bannerContent }
            // Pop-ups and the crash check-in share the pop-up band; the crash wins.
            PopupHost()
            WindowBox(
                slot: .leftMenu, measured: false,
                alignment: phonePortrait || (!phone && !choosing) ? .bottom : .top
            ) {
                if choosing {
                    RouteChoicesView(camera: $camera)
                } else {
                    PlannerPanel(camera: $camera)
                }
            }
            WindowBox(slot: .infoCard) {
                VStack(spacing: GoldenLive.gap(8)) {
                    if let detailCards {
                        detailCards
                    }
                    if showsNag {
                        VehicleOnboardingCard()
                    }
                }
            }
            WindowBox(slot: .vehicleLimits) { FilterSlidersCard() }
            WindowBox(slot: .tripPill) { TripSummaryPill() }
            WindowBox(slot: .risk) {
                LegendCard(
                    isCompact: isCompact, inStack: true, checking: legendChecking,
                    fillWidth: registry.frame(for: .risk)?.width)
            }
            #if os(macOS)
                WindowBox(slot: .settings, measured: false) { SettingsWindowBody() }
            #endif
            ForEach(Array(icons.enumerated()), id: \.element.id) { index, icon in
                if registry.iconFrames.indices.contains(index) {
                    let frame = registry.iconFrames[index]
                    StripIconView(icon: icon, makeRoom: makeRoom, broughtBack: oneMenuAtATime)
                        .chromeRegion("icon." + icon.id)
                        .position(x: frame.midX, y: frame.midY)
                }
            }
            ForEach(column, id: \.icon.id) { entry in
                if let frame = registry.entryIcon(entry.icon.id) {
                    StripIconView(icon: entry.icon, makeRoom: makeRoom)
                        .chromeRegion("icon." + entry.icon.id)
                        .position(x: frame.midX, y: frame.midY)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: syncValue, initial: true) { _, value in
            registry.sync(state: value.state, open: value.open, icons: value.icons, column: value.column)
        }
        .onChange(of: roadRoomKey, initial: true) { _, _ in watchRoadRoom() }
        .onChange(of: choosing) { _, now in
            if !now { model.restoreAutoTucked() }
        }
        // One menu at a time on a phone also when a menu comes up by itself
        // (launch, the routes arriving, a trip ending): the planner or the
        // route list is the one, and the map key waits in its icon.
        .onChange(of: mainMenuUpKey, initial: true) { _, key in
            guard key.hasSuffix("up") else { return }
            model.tuckToMakeWay(["legend", "sliders"])
        }
        .onDisappear { roadRoomTask?.cancel() }
        // A click on the map used to hide the limits card until a filter was
        // touched; now it tucks into its icon like the card's own X does.
        .onChange(of: model.filterCardsHidden, initial: true) { _, hidden in
            guard hidden else { return }
            if choosing, limitsApply { _ = model.collapsedPanels.insert("sliders") }
            model.filterCardsHidden = false
        }
    }
}

/// No network: routing can't help, but the breadcrumb trail can. The pill
/// names the situation and offers the way back — the recorded trail draws
/// entirely offline (MapKit shows recently-cached tiles). It sits in the
/// chrome's top stack, under the gear row or the directions window; it used
/// to hang from the map's physical top, under the status bar, the gear and
/// the directions window.
/// What adding a tapped map place did, for a few seconds, in the top band.
struct PlaceNoteChip: View {
    let note: String

    var body: some View {
        Label(note, systemImage: "checkmark.circle.fill")
            .scaledFont(size: 15, weight: .semibold)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .goldenPadding(.horizontal, 12)
            .goldenPadding(.vertical, 8)
            .background(Theme.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: GoldenLive.gap(16), style: .continuous))
            .shadow(color: Theme.cardShadow, radius: 8, y: 3)
    }
}

struct OfflinePill: View {
    @EnvironmentObject private var model: AppModel

    /// Offline, or the trail is still drawn after the signal came back:
    /// the pill is the trail's only switch, so it stays until the trail is
    /// hidden. (Turning the trail off on reconnect would drop a hiker's way
    /// out at every passing bar of signal.)
    @MainActor
    static func shows(_ trail: BreadcrumbTrail) -> Bool {
        trail.isOffline || (trail.showTrail && trail.points.count >= 2)
    }

    var body: some View {
        let offline = model.breadcrumbs.isOffline
        HStack(spacing: GoldenLive.gap(8)) {
            Image(systemName: offline ? "wifi.slash" : "wifi")
            Text(
                offline
                    ? "No signal — FLOWS can't find new routes right now."
                    : "Signal is back."
            )
            .scaledFont(size: 15, weight: .semibold)
            if model.breadcrumbs.points.count >= 2 {
                Button(
                    model.breadcrumbs.showTrail
                        ? "Hide my trail"
                        : "Find my way back (\((model.breadcrumbs.wayBack().meters / 1609.344).fixed(1)) mi trail)"
                ) {
                    model.breadcrumbs.showTrail.toggle()
                }
                .scaledFont(size: 15, weight: .bold)
                .buttonStyle(.plain)
                .foregroundStyle(.blue)
            }
        }
        .goldenPadding(.horizontal, 14).goldenPadding(.vertical, 8)
        .background(.ultraThinMaterial)
        .clipShape(Capsule())
    }
}

/// Settings in its registry window (the Mac always; a phone or iPad while
/// driving): the slot gives the size, the sheet scrolls inside it.
struct SettingsWindowBody: View {
    var body: some View {
        SettingsSheet()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(background)
            .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
            .shadow(color: Theme.cardShadow, radius: 18, y: 6)
    }

    /// Solid over the moving map on a phone, so the small words stay easy
    /// to read.
    private var background: Color {
        #if os(macOS)
            Theme.cardBackground
        #else
            Theme.cardBackgroundSolid
        #endif
    }
}

/// Set on the main actor when the sweep's slow feeds have all come in.
@MainActor
final class SweepFlag {
    var done = false
}

/// Reference box for the measured chrome cover: the camera reads it when a
/// guidance update arrives, and writing it must not redraw the map.
final class ChromeCoverBox {
    var value = ChromeCover()
}

/// Watches every registered piece of chrome (`chromeRegion`). It writes any
/// overlap to the journal as a [layout] line, tells the map key to step
/// aside while something would sit on it, and measures how much of the
/// window the driving chrome covers so the camera centres the vehicle in the
/// map the driver can see. FLOWS_LAYOUT_DEBUG=1 outlines every region.
private struct ChromeOverlapReporter: View {
    let frames: [ChromeFrame]
    let size: CGSize
    let insets: EdgeInsets
    let cover: ChromeCoverBox

    private static let outlines =
        ProcessInfo.processInfo.environment["FLOWS_LAYOUT_DEBUG"] != nil

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            if Self.outlines {
                ForEach(frames, id: \.id) { frame in
                    Rectangle()
                        .stroke(Color.purple, lineWidth: 1)
                        .frame(width: frame.rect.width, height: frame.rect.height)
                        .overlay(alignment: .topLeading) {
                            Text(frame.id)
                                .goldenFont(size: 8, weight: .bold)
                                .foregroundStyle(.purple)
                        }
                        .offset(x: frame.rect.minX, y: frame.rect.minY)
                }
            }
        }
        .allowsHitTesting(false)
        // The window's size and safe area feed the camera's cover too: a
        // change that moved no registered frame used to leave the cover
        // measured against the old window.
        .onChange(of: Inputs(frames: frames, size: size, insets: insets), initial: true) { _, inputs in
            evaluate(inputs.frames)
        }
    }

    private struct Inputs: Equatable {
        let frames: [ChromeFrame]
        let size: CGSize
        let insets: EdgeInsets
    }

    private func evaluate(_ frames: [ChromeFrame]) {
        let overlaps = ChromeLayout.overlaps(frames)
        // Settings is the one window allowed to cover another.
        for (a, b, shared) in overlaps where a != "window.settings" && b != "window.settings" {
            FlowsDiag.logThrottled(
                key: "layout.\(a).\(b)", interval: 60, .warn, "layout",
                "\(a) overlaps \(b) by \(Int(shared.width))x\(Int(shared.height)) pt "
                    + "in a \(Int(size.width))x\(Int(size.height)) window")
        }
        #if FLOWS_SWEEP
            SweepState.shared.frames = Dictionary(
                frames.map { ($0.id, $0.rect) }, uniquingKeysWith: { first, _ in first })
            SweepState.shared.frameStamp &+= 1
        #endif
        cover.value = ChromeLayout.cover(
            top: frames.filter { $0.id.hasPrefix("top.") }.map(\.rect),
            bottom: frames.filter { $0.id.hasPrefix("bottom.") }.map(\.rect),
            height: size.height, insetTop: insets.top, insetBottom: insets.bottom)
    }
}

/// Right-hand sliders that appear with the Low bridges / Mountain grades /
/// Bridge weight filters: set YOUR vehicle's height, comfortable max grade,
/// and the weights the bridge-weight check compares against.
struct FilterSlidersCard: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.golden) private var golden
    // Each slider folds under its own title to make the window shorter
    // (owner, 2026-11-14). All open until the driver folds one.
    @AppStorage("flows.limits.fold.height") private var heightFolded = false
    @AppStorage("flows.limits.fold.grade") private var gradeFolded = false
    @AppStorage("flows.limits.fold.vehicleWeight") private var vehicleWeightFolded = false
    @AppStorage("flows.limits.fold.towWeight") private var towWeightFolded = false
    @AppStorage("flows.limits.fold.routes") private var routesFolded = false
    #if os(iOS)
        @Environment(\.horizontalSizeClass) private var sizeClass
        private var isCompact: Bool { sizeClass == .compact }
    #else
        private let isCompact = false
    #endif

    var body: some View {
        // The window box scrolls the card when the slot is shorter than it.
        if model.routeFilters.contains(.lowBridges) || model.routeFilters.contains(.mountainGrades)
            || model.routeFilters.contains(.bridgeWeight)
        {
            Group {
                // Tight rows: this card, the Risk legend and the trip pill must
                // all show without scrolling (owner, 2026-11-14).
                VStack(alignment: .leading, spacing: GoldenLive.gap(6)) {
                    HStack {
                        Text("Vehicle limits")
                            .scaledFont(size: 15, weight: .bold)
                            .lineLimit(1)
                        Spacer()
                        // X = minimize into the round limits icon at the right.
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                _ = model.collapsedPanels.insert("sliders")
                            }
                        } label: {
                            CloseGlyph()
                        }
                        .buttonStyle(.plain)
                        .help("Tuck the limits card away")
                    }
                    if model.routeFilters.contains(.lowBridges) {
                        VStack(alignment: .leading, spacing: 2) {
                            foldTitle(
                                "Vehicle height: " + FilterLimits.feetAndInches(feet: model.vehicleHeightFeet),
                                folded: $heightFolded)
                            if !heightFolded {
                                // The red line is how tall the vehicle itself stands:
                                // left of it, a bridge FLOWS calls safe would hit.
                                LimitSlider(
                                    value: $model.vehicleHeightFeet,
                                    range: VehicleSpecs.heightSliderFloorFeet...16, step: 0.25,
                                    most: model.vehicleStandsFeet)
                                // Spell out the effect: height + 2 ft margin.
                                Text(
                                    "Avoiding posted clearances of "
                                        + FilterLimits.feetAndInches(feet: model.rigHeightFeet + 2)
                                        + " or lower ("
                                        + (model.rigHeightFeet > model.vehicleHeightFeet
                                            ? "your trailer's height" : "your height")
                                        + " + 2 ft margin)."
                                )
                                .scaledFont(size: 9)
                                .foregroundStyle(.secondary)
                            }
                        }
                    }
                    if model.routeFilters.contains(.mountainGrades) {
                        VStack(alignment: .leading, spacing: 2) {
                            // Degrees, the unit a driver towing heavy thinks in —
                            // 14° ≈ a 25% grade. Percent shown for the data-minded.
                            foldTitle(
                                String(
                                    "Max grade: \(model.maxGradeDegrees.fixed(1))° (\(FilterLimits.degreesToPercent(model.maxGradeDegrees).fixed(0))%)"
                                ),
                                folded: $gradeFolded)
                            if !gradeFolded {
                                // The red line is the steepest road the maker's
                                // figures advise for this vehicle.
                                LimitSlider(
                                    value: $model.maxGradeDegrees,
                                    range: 2...WalkthroughVehiclePage.steepestDegrees, step: 0.5,
                                    most: model.vehicleDefaultMaxGradeDegrees)
                                Text("Routes must stay flatter than this.")
                                    .scaledFont(size: 9)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    if model.routeFilters.contains(.bridgeWeight) {
                        VStack(alignment: .leading, spacing: 2) {
                            // The SAME weights the towing card uses — change
                            // either place and both follow.
                            foldTitle(vehicleWeightLabel, folded: $vehicleWeightFolded) {
                                if model.towVehicleWeightLbs > 0 {
                                    Button("Clear") { model.towVehicleWeightLbs = 0 }
                                        .scaledFont(.caption2)
                                        .buttonStyle(.plain)
                                        .foregroundStyle(.blue)
                                }
                            }
                            if !vehicleWeightFolded {
                                // The same moving red lines as the Towing card:
                                // the most this scale may read, given the other.
                                LimitSlider(
                                    value: $model.towVehicleWeightLbs,
                                    range: model.vehicleWeightSliderFloor...model.vehicleWeightSliderTop, step: 100,
                                    most: model.towingVehicleMostLbs)
                            }
                            foldTitle(
                                String("Towing weight: \(model.towTrailerWeightLbs.fixed(0)) lb"),
                                folded: $towWeightFolded)
                            if !towWeightFolded {
                                LimitSlider(
                                    value: $model.towTrailerWeightLbs,
                                    range: 0...model.trailerWeightSliderTop, step: 100,
                                    most: model.towingTrailerMostLbs)
                            }
                            // Spell out the effect: the whole rig vs posted limits.
                            if let rig = model.filterLimits.rigWeightLbs {
                                // With no vehicle weight and no rating to stand
                                // in, the rig is the trailer alone — say so.
                                let vehicleCounted =
                                    model.towVehicleWeightLbs > 0
                                    || model.towingRatings.gvwrLbs != nil
                                Text(
                                    String(
                                        "Avoiding roads and bridges with "
                                            + "weight signs under \(rig.fixed(0)) lb (\(vehicleCounted ? "your vehicle + what you tow" : "what you tow — set your vehicle's weight too"))."
                                    )
                                )
                                .scaledFont(size: 9)
                                .foregroundStyle(.secondary)
                            } else {
                                Text(
                                    "Set your weights so routes can be checked "
                                        + "against posted weight signs."
                                )
                                .scaledFont(size: 9)
                                .foregroundStyle(.secondary)
                            }
                        }
                    }
                    // Per-route verdicts against YOUR limits — moving a slider
                    // shows its effect here immediately, and excluded routes
                    // drop from the list.
                    if !model.routeChoices.isEmpty {
                        Divider()
                        foldTitle("Your routes", folded: $routesFolded)
                        if !routesFolded {
                            VStack(alignment: .leading, spacing: GoldenLive.gap(3)) {
                                ForEach(model.routeChoices.prefix(4)) { r in
                                    routeVerdictRow(r)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, golden.padCard)
                .padding(.vertical, max(golden.padCard - 4, 6))
            }
            .collapsibleMenu("sliders")
            .frame(maxWidth: .infinity)
            .background(Theme.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: GoldenLive.gap(12), style: .continuous))
            .shadow(color: Theme.cardShadow, radius: 8, y: 3)
        }
    }
}

extension FilterSlidersCard {
    /// A slider's title with a "v" at its right that folds the slider away
    /// (it points right while folded). The whole row is the button.
    fileprivate func foldTitle(_ title: String, folded: Binding<Bool>) -> some View {
        foldTitle(title, folded: folded) { EmptyView() }
    }

    fileprivate func foldTitle<Extra: View>(
        _ title: String, folded: Binding<Bool>, @ViewBuilder extra: () -> Extra
    ) -> some View {
        HStack(spacing: GoldenLive.gap(6)) {
            Text(title)
                .scaledFont(.caption, weight: .semibold)
            extra()
            Spacer(minLength: 4)
            Image(systemName: folded.wrappedValue ? "chevron.right" : "chevron.down")
                .scaledFont(.caption, weight: .bold)
                .foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(.easeInOut(duration: 0.15)) { folded.wrappedValue.toggle() }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(folded.wrappedValue ? "Opens this part" : "Folds this part away")
    }

    /// "Not set" says what the check then does: nothing — or, once a
    /// trailer weight is entered, count the vehicle at its max rating
    /// (AppModel.filterLimits). "No roads excluded" was false by then.
    fileprivate var vehicleWeightLabel: String {
        if model.towVehicleWeightLbs > 0 {
            return "Vehicle weight: \(model.towVehicleWeightLbs.fixed(0)) lb"
        }
        guard model.towTrailerWeightLbs > 0 else {
            return "Vehicle weight: not set (no roads excluded)"
        }
        guard let rated = model.towingRatings.gvwrLbs else { return "Vehicle weight: not set" }
        return "Vehicle weight: not set — counting its max, \(rated.fixed(0)) lb"
    }

    /// "I-90 E · 2.1° ✓ · 16'4" ✓" — measured attributes vs current limits.
    ///
    /// The row gains a check for every limit filter that is switched on, and
    /// in one non-wrapping line all three crushed the text against the road
    /// name. The name keeps its own line and the checks wrap under it when
    /// they no longer fit.
    @ViewBuilder
    fileprivate func routeVerdictRow(_ r: PlannedRoute) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(r.via.isEmpty ? "Route" : r.via)
                .scaledFont(size: 9, weight: .semibold)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: GoldenLive.gap(6)) {
                    gradeVerdict(r)
                    clearanceVerdict(r)
                    weightVerdict(r)
                    Spacer(minLength: 0)
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: GoldenLive.gap(6)) {
                        gradeVerdict(r)
                        clearanceVerdict(r)
                        Spacer(minLength: 0)
                    }
                    HStack(spacing: GoldenLive.gap(6)) {
                        weightVerdict(r)
                        Spacer(minLength: 0)
                    }
                }
            }
        }
    }

    @ViewBuilder
    fileprivate func gradeVerdict(_ r: PlannedRoute) -> some View {
        let limits = model.filterLimits
        Group {
            if model.routeFilters.contains(.mountainGrades) {
                if let g = r.maxGradePercent {
                    let deg = atan(g / 100) * 180 / .pi
                    Label(
                        String("\(deg.fixed(1))°"),
                        systemImage: limits.passesGrade(g)
                            ? "checkmark.circle.fill" : "xmark.octagon.fill"
                    )
                    .scaledFont(size: 9, weight: .bold)
                    .foregroundStyle(limits.passesGrade(g) ? Theme.riskGreen : Theme.riskRed)
                } else if r.attributesScored {
                    // The check finished with no answer: say so, not "still checking".
                    Text("no grade data").scaledFont(size: 9, weight: .bold)
                        .foregroundStyle(Theme.riskYellow)
                } else {
                    Text("grade…").scaledFont(size: 9).foregroundStyle(.secondary)
                }
            }
        }
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
    }

    /// One bridge filter's answer on a road row: green when every bridge
    /// fits, red when one does not, yellow when the records cannot say
    /// (owner, 2026-11-17: yellow marks on the map show which bridges).
    @ViewBuilder
    private func bridgeReadRow(
        _ read: FilterLimits.BridgeRead, waiting: String, none: String, bad: String,
        number: (Double) -> String
    ) -> some View {
        switch read {
        case .checking:
            Text(waiting).scaledFont(size: 9).foregroundStyle(.secondary)
        case .fits(let lowest):
            Label(lowest.map(number) ?? none, systemImage: "checkmark.circle.fill")
                .scaledFont(size: 9, weight: .bold)
                .foregroundStyle(Theme.riskGreen)
        case .fails(let lowest):
            Label(lowest.map(number) ?? bad, systemImage: "xmark.octagon.fill")
                .scaledFont(size: 9, weight: .bold)
                .foregroundStyle(Theme.riskRed)
        case .unchecked(let count):
            Text(FilterLimits.uncheckedWords(count))
                .scaledFont(size: 9, weight: .bold)
                .foregroundStyle(Theme.riskYellow)
        }
    }

    @ViewBuilder
    fileprivate func clearanceVerdict(_ r: PlannedRoute) -> some View {
        Group {
            if model.routeFilters.contains(.lowBridges) {
                bridgeReadRow(
                    model.filterLimits.heightRead(r), waiting: "bridges…", none: "no low bridges",
                    bad: "too low", number: { FilterLimits.feetAndInches(meters: $0) })
            }
        }
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
    }

    @ViewBuilder
    fileprivate func weightVerdict(_ r: PlannedRoute) -> some View {
        let limits = model.filterLimits
        Group {
            if model.routeFilters.contains(.bridgeWeight) {
                if limits.rigWeightLbs == nil {
                    // No entered weight → nothing honest to check against.
                    Text("set weight").scaledFont(size: 9).foregroundStyle(.secondary)
                } else {
                    bridgeReadRow(
                        limits.weightRead(r), waiting: "weight…", none: "no weak bridges",
                        bad: "weak bridge", number: { "\($0.fixed(0)) lb" })
                }
            }
        }
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
    }
}

/// The settings gear — fuel type preference and future app settings.
struct SettingsGear: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.golden) private var golden

    var body: some View {
        Button {
            model.showSettings.toggle()
        } label: {
            Image(systemName: "gearshape.fill")
                // Both sides improved this: golden sizing AND Dynamic Type.
                // scaledFont takes a size, so they compose — a hardcoded 36pt
                // circle becomes golden, and the glyph still grows with the
                // driver's text-size setting.
                .font(.system(size: golden.iconCircle * 0.4, weight: .semibold))
                .frame(width: golden.iconCircle, height: golden.iconCircle)
                .background(Theme.cardBackground)
                .clipShape(Circle())
                .shadow(color: Theme.cardShadow, radius: 8, y: 3)
        }
        .accessibilityLabel("Settings")
        .buttonStyle(.plain)
        .help("Settings")
    }
}

/// Back to the driver's own position after a pan while planning, with the
/// follow turned back on. A pan stops the planning follow, and MapKit's own
/// location button is off (`.mapControls { }`), so without this the only
/// way back was to start a drive.
struct PlanningRecenterButton: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.golden) private var golden

    var body: some View {
        Button {
            model.recenterRequested = true
        } label: {
            Image(systemName: "location.fill")
                // Fixed glyph in a fixed circle, like the tucked-menu icons.
                .font(.system(size: golden.iconCircle * 0.4, weight: .semibold))
                .frame(width: golden.iconCircle, height: golden.iconCircle)
                .background(Theme.cardBackground)
                .clipShape(Circle())
                .shadow(color: Theme.cardShadow, radius: 8, y: 3)
        }
        .accessibilityLabel("Back to my location")
        .buttonStyle(.plain)
        .help("Back to my location")
    }
}

/// The tucked-menu tray: a small round icon per menu the driver collapsed
/// with its grab bar, pinned top-right under the gear and compass. Tapping
/// an icon brings that menu back.
/// Whether the map key would show on this screen once un-tucked (set by
/// ContentView, read by the tucked-menu tray).
private struct MapKeyComesBackKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var mapKeyComesBack: Bool {
        get { self[MapKeyComesBackKey.self] }
        set { self[MapKeyComesBackKey.self] = newValue }
    }
}

struct CollapsedPanelTray: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.golden) private var golden
    @Environment(\.mapKeyComesBack) private var mapKeyComesBack

    struct PanelBadge: Identifiable, Equatable {
        let id: String
        let symbol: String
        let name: String
    }

    /// Every menu that tucks into the tray: id → symbol + plain name.
    /// (Cards that already have their own bar button — radio, music,
    /// towing — minimize back into that button instead.)
    static let panels: [PanelBadge] = [
        PanelBadge(id: "planner", symbol: "magnifyingglass", name: "Trip planner"),
        PanelBadge(
            id: "routes", symbol: "arrow.triangle.turn.up.right.circle",
            name: "Route choices"),
        PanelBadge(id: "sliders", symbol: "slider.horizontal.3", name: "Vehicle limits"),
        PanelBadge(id: "legend", symbol: "list.bullet.rectangle", name: "Map key"),
        PanelBadge(
            id: "summary", symbol: "arrow.triangle.turn.up.right.circle.fill",
            name: "Trip summary"),
        PanelBadge(
            id: "fuel", symbol: "gauge.with.dots.needle.bottom.50percent",
            name: "Driving instruments"),
        PanelBadge(id: "rest", symbol: "bed.double.fill", name: "Rest"),
        // A warning closed with its X: still in force, waiting here.
        PanelBadge(
            id: AppModel.warningPanelID, symbol: "exclamationmark.triangle.fill",
            name: "Warning"),
    ]

    /// A column under the gear, or a row beside it where a column will not
    /// fit (`PlanningChrome.compactGearCorner`).
    var axis: Axis = .vertical

    /// The icons to show, always in the order `panels` declares them: the
    /// icons keep one fixed order (owner), whatever was put away first.
    @MainActor
    static func visible(_ model: AppModel, mapKeyComesBack: Bool) -> [PanelBadge] {
        let screen: ChromeScreen =
            switch model.mode {
            case .planning: .planning
            case .choosing: .choosing
            case .navigating: .driving
            }
        // Only the icons whose menu comes back on this screen (TuckedMenus).
        let shown = model.collapsedPanels.order.compactMap { id in
            panels.first {
                $0.id == id
                    // The trip summary only exists on the route screen, and the
                    // limits card only while a limit filter is on.
                    && (id != "summary" || screen == .choosing)
                    && (id != "sliders" || limitFilterOn(model))
                    // The gauge icon only where the gauge can come back: with
                    // no vehicle on file its icon vanished on a tap and
                    // nothing opened.
                    && (id != "fuel" || model.drivingInstrumentsApply)
                    // The bed icon is there while there is a rest to talk about.
                    && (id != "rest" || (screen == .driving && RestPresence.applies(model.restState)))
                    && TuckedMenus.comesBack(
                        id, on: screen,
                        mapKeyComesBack: mapKeyComesBack,
                        hasWarning: model.imminentWarning != nil)
            }
        }
        return shown.sorted { a, b in
            (panels.firstIndex { $0.id == a.id } ?? 0) < (panels.firstIndex { $0.id == b.id } ?? 0)
        }
    }

    @MainActor
    private static func limitFilterOn(_ model: AppModel) -> Bool {
        model.routeFilters.contains(.lowBridges) || model.routeFilters.contains(.mountainGrades)
            || model.routeFilters.contains(.bridgeWeight)
    }

    /// Brings a tucked menu back (the limits card also forgets a map click
    /// that hid it).
    @MainActor
    static func restore(_ id: String, model: AppModel) {
        _ = model.collapsedPanels.remove(id)
        model.noteHandOpened(id)
        if id == "sliders" { model.filterCardsHidden = false }
    }

    /// Whether any tucked menu has an icon to show on this screen.
    @MainActor
    static func hasIcons(_ model: AppModel, mapKeyComesBack: Bool) -> Bool {
        !visible(model, mapKeyComesBack: mapKeyComesBack).isEmpty
    }

    var body: some View {
        let tucked = Self.visible(model, mapKeyComesBack: mapKeyComesBack)
        // Whoever owns the top-right places it: the gear stacks it directly
        // underneath while planning (no dead gap), and the instruments row
        // carries it at its end while driving. It used to float at a fixed
        // offset that knew nothing about the alert banner, the route pill or
        // the directions window beneath it.
        if !tucked.isEmpty {
            let layout =
                axis == .horizontal
                ? AnyLayout(HStackLayout(spacing: GoldenLive.gap(8)))
                : AnyLayout(VStackLayout(spacing: GoldenLive.gap(8)))
            layout {
                ForEach(tucked) { panel in
                    badgeButton(panel)
                }
            }
            .chromeRegion(model.mode == .navigating ? "top.tray" : "tray")
        }
    }

    private func badgeButton(_ panel: PanelBadge) -> some View {
        let restore = {
            withAnimation(.easeInOut(duration: 0.2)) { Self.restore(panel.id, model: model) }
        }
        return Group {
            if panel.id == "rest" {
                RestBedIcon(action: restore)
            } else {
                TrayBadgeButton(symbol: panel.symbol, name: panel.name, action: restore)
            }
        }
    }
}

/// One round icon that brings a tucked or squeezed-out window back.
struct TrayBadgeButton: View {
    @Environment(\.golden) private var golden
    let symbol: String
    let name: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: golden.iconCircle * 0.4, weight: .semibold))
                .frame(width: golden.iconCircle, height: golden.iconCircle)
                .background(Theme.cardBackground)
                .clipShape(Circle())
                .shadow(color: Theme.cardShadow, radius: 8, y: 3)
        }
        .buttonStyle(.plain)
        .help("Show \(name)")
        // Said aloud by VoiceOver: the symbol's own name told nobody what the
        // button brings back.
        .accessibilityLabel("Show \(name)")
    }
}

/// First launch: the walkthrough replaces the old one-card permission
/// explainer. Its welcome page, settings page and finish step say the same
/// things in turn, and Finish runs `completeOnboarding()` (the single
/// up-front location prompt, then the vehicle link).
struct WelcomeCard: View {
    var body: some View {
        WalkthroughView()
    }
}

struct SettingsSheet: View {
    /// "Sticky" trip planning: Plan Trip comes back the way it was left.
    @AppStorage(PlannerStageModel.stickyKey) private var planTripSticky = false

    private var appearanceHelp: String {
        if model.appearanceOverride == nil {
            let sun: String =
                "Bright by day and dark by night, on the sunset and sunrise where you are, "
                + "not on a set hour. Dusk in Miami in June and dusk in Fairbanks in "
                + "December are hours apart."
            return sun
        }
        return "Pinned. Pick \"Follow the sun\" to have it change on its own at dusk and dawn."
    }

    private var scannerHelp: String {
        let source: String =
            model.scanner.available
            ? ", and from the police and fire radio set up for this device."
            : "."
        let head: String =
            "Police calls show on the map as small blue police icons, red for medical, "
            + "orange for fire, near you and along your route, and fade out over time. "
            + "A gun, a robbery or a fire within about a mile is also said out loud. "
            + "They come from the 911 lists cities publish for free (San Francisco "
            + "police and Seattle fire so far, a few minutes behind)"
        return head + source + " Treat them as a heads-up, not a fact."
    }

    /// Body shape for the map marker — "Match my vehicle" reads it from the
    /// make, model and weight already on file.
    private var vehicleShapePicker: some View {
        SettingsMenuPicker(
            name: "Shape", chosen: model.vehicleShapeOverride?.title ?? "Match my vehicle"
        ) {
            Picker(
                "Shape",
                selection: Binding(
                    get: { model.vehicleShapeOverride },
                    set: { model.vehicleShapeOverride = $0 })
            ) {
                Text("Match my vehicle").tag(VehicleShape?.none)
                ForEach(VehicleShape.allCases) { shape in
                    Text(shape.title).tag(VehicleShape?.some(shape))
                }
            }
        }
        // One line: the menu label wrapped to two with half the row empty.
        .fixedSize()
    }

    /// The shape picker with the map marker beside it: it re-reads the
    /// shape and the colour, so it changes as either is picked (O6).
    private var vehicleShapeRow: some View {
        HStack(spacing: GoldenLive.gap(12)) {
            vehicleShapePicker
            Spacer(minLength: 0)
            ChosenVehicleMapIcon()
        }
    }

    private var vehicleColorRow: some View {
        HStack(spacing: GoldenLive.gap(8)) {
            ForEach(AppModel.vehicleColorChoices, id: \.self) { name in
                let chosen = model.vehicleColorName == name
                Button {
                    model.vehicleColorName = name
                } label: {
                    Circle()
                        .fill(ContentView.markerColor(name))
                        .goldenFrame(width: 24, height: 24)
                        .overlay(
                            Circle().stroke(
                                chosen ? Color.primary : Color.clear,
                                lineWidth: 2.5))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(name) vehicle marker")
            }
        }
    }

    /// Settings → Voice: which of the device's voices speaks, how fast, and a
    /// line to hear it. The natural-sounding voices are free downloads in
    /// the device's own Settings — an app cannot fetch them — so the help
    /// text says where.
    @ViewBuilder
    private var voiceSection: some View {
        Text("Voice")
            .scaledFont(size: 14, weight: .bold)
        VoicePickerBlock()
        HStack(spacing: GoldenLive.gap(10)) {
            Text("Slower").scaledFont(.caption)
            Slider(
                value: Binding(
                    get: {
                        Double(
                            min(
                                max(model.voiceSpeedStep, 0),
                                SpeechVoiceRules.speeds.count - 1))
                    },
                    set: { model.voiceSpeedStep = Int($0.rounded()) }),
                in: 0...Double(SpeechVoiceRules.speeds.count - 1),
                step: 1
            )
            .accessibilityLabel("Speaking speed")
            Text("Faster").scaledFont(.caption)
        }
        Text(
            "The \"Are you OK?\" question after a crash keeps the plain voice, so it always starts right away."
        )
        .scaledFont(.caption)
        .foregroundStyle(.secondary)
        #if os(iOS)
            if model.personalVoiceAnnouncements {
                Text(
                    "Personal Voice is on (under Accessibility, below). When the "
                        + "phone has yours ready, FLOWS speaks with it, not this pick."
                )
                .scaledFont(.caption)
                .foregroundStyle(.secondary)
            }
        #endif
    }

    @EnvironmentObject private var model: AppModel
    @State private var showDemoGallery = false
    @State private var showContactPicker = false
    /// Seeds the text-size slider at the phone's current setting until the
    /// driver moves it (already clamped by the root modifier).
    @Environment(\.dynamicTypeSize) private var systemTypeSize
    /// Recent diagnostic-journal lines for the health log section.
    @State private var healthLines: [String] = []
    /// Shown after the driver erases what the app has learned.
    @State private var erasedConfirmation = false
    /// The one "are you sure?" before that erase.
    @State private var confirmingErase = false
    /// Settings → Accessibility's word-finding test: running, and what it
    /// picked.
    @State private var wordFindingTrying = false
    @State private var wordFindingResult: String?
    /// "Keys for extra info" unfolded: key setup is for the few who want it.
    @State private var keysOpen = false
    /// "Guided set-up" unfolded (S1).
    @State private var guidedOpen = false
    /// The connected car's one-time setup unfolded; nil until the driver
    /// folds or unfolds it (open while the car isn't set up yet).
    @State private var smartcarSetupOpen: Bool?
    /// "What FLOWS has learned about you" and "App health log" unfolded.
    /// Held here because the page is a lazy stack: a fold that kept its own
    /// state would snap shut when its row scrolled away and came back.
    @State private var learnedOpen = false
    @State private var healthLogOpen = false

    /// The name above one key field under "Keys for extra info".
    private func keyLabel(_ text: String) -> some View {
        Text(text).scaledFont(.caption, weight: .semibold)
    }

    /// A key field with its "Get one" steps beside it: the web addresses
    /// sit in the steps, not in the field's name.
    private func keyField(
        _ placeholder: String, text: Binding<String>, steps title: String,
        _ steps: [String], link: String, url: String
    ) -> some View {
        HStack(spacing: GoldenLive.gap(6)) {
            SecureField(placeholder, text: text)
                .textFieldStyle(.roundedBorder)
                .scaledFont(.caption)
            Menu {
                Text(title)
                ForEach(Array(steps.enumerated()), id: \.offset) { i, step in
                    Text("\(i + 1). \(step)")
                }
                Divider()
                if let destination = URL(string: url) {
                    Link(link, destination: destination)
                }
            } label: {
                Text("Get one")
                    .scaledFont(.caption, weight: .semibold)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
    }

    /// The fields under "Keys for extra info". Each key is named above its
    /// field: a filled field shows only dots, and a long placeholder was cut
    /// off before it was filled.
    private var keyFields: some View {
        VStack(alignment: .leading, spacing: GoldenLive.gap(8)) {
            keyLabel("Google Places key (a free amount each month) — stars, $ and open hours")
            keyField(
                "Paste key", text: $model.googlePlacesAPIKey,
                steps: "How to get a Google Places key:",
                [
                    "Open console.cloud.google.com",
                    "Make a project and turn on the Places API",
                    "Make an API key",
                    "Paste the key here",
                ],
                link: "Open the Google Cloud page",
                url: "https://console.cloud.google.com/")
            keyLabel("Yelp key (free for 30 days, then paid) — stars and $")
            keyField(
                "Paste key", text: $model.yelpAPIKey,
                steps: "How to get a Yelp key:",
                [
                    "Open business.yelp.com/data/products/places-api",
                    "Start the free 30-day trial (5,000 calls)",
                    "Create an app to get your API key",
                    "Paste the key here",
                ],
                link: "Open the Yelp API page",
                url: "https://business.yelp.com/data/products/places-api/")
            keyLabel("TomTom key (free plan) — live gas prices")
            keyField(
                "Paste key", text: $model.tomtomAPIKey,
                steps: "How to get a TomTom key:",
                [
                    "Open developer.tomtom.com",
                    "Make a free account",
                    "Copy the API key it gives you",
                    "Paste the key here",
                ],
                link: "Open the TomTom developer page",
                url: "https://developer.tomtom.com/")
            // Big chains carry a known $ level with no key at all
            // (BrandKnowledge), so "hidden without one" was not true.
            Text(
                "With a Google Places or Yelp key, hotels and food show "
                    + "review stars (yellow→gold) and $ price levels ($ = easy "
                    + "on a small budget, $$$$$ = the priciest). Without one, "
                    + "only big chains show $."
            )
            .scaledFont(.caption)
            .foregroundStyle(.secondary)
            keyLabel("Spotify token (optional) — play, pause and skip Spotify in FLOWS")
            keyField(
                "Paste token", text: $model.spotifyWebToken,
                steps: "How to get a Spotify token:",
                [
                    "Open developer.spotify.com (free account)",
                    "Create an app in the developer dashboard",
                    "Make an access token with the playback-state permissions",
                    "Paste the token here",
                ],
                link: "Open the Spotify developer page",
                url: "https://developer.spotify.com/documentation/web-api")
            Text(
                "With a token, Spotify play, pause, and skip work right in "
                    + "FLOWS (needs Spotify Premium; a token expires after about "
                    + "an hour). It is kept in the device's locked Keychain. "
                    + "Without one, FLOWS opens the Spotify app instead."
            )
            .scaledFont(.caption)
            .foregroundStyle(.secondary)
        }
        .goldenPadding(.top, 4)
    }

    /// The connected car's line: Refresh data and Disconnect, or Connect,
    /// and what Smartcar last said.
    private var smartcarStatusRow: some View {
        HStack {
            if model.smartcar.connected {
                Button("Refresh data") { Task { await model.smartcar.refreshData() } }
                    .buttonStyle(.plain).foregroundStyle(.blue).scaledFont(.caption, weight: .bold)
                Button("Disconnect") { model.smartcar.disconnect() }
                    .buttonStyle(.plain).foregroundStyle(.red).scaledFont(.caption, weight: .bold)
            } else if let url = model.smartcar.connectURL {
                Link("Connect vehicle →", destination: url)
                    .scaledFont(.caption, weight: .bold)
            } else {
                // Connect needs both halves; say so rather than just
                // leave the link out.
                Text("Add the Client ID and Secret under Set up to connect.")
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(model.smartcar.status).scaledFont(.caption).foregroundStyle(.secondary)
        }
    }

    /// The connected car's one-time setup: the app's two halves from the
    /// Smartcar dashboard, and how to get them.
    private var smartcarSetup: some View {
        VStack(alignment: .leading, spacing: GoldenLive.gap(8)) {
            HStack(spacing: GoldenLive.gap(8)) {
                // An ID is stored exactly as typed: the default sentence
                // capitals and autocorrect would change a hand-typed one.
                TextField(
                    "Client ID",
                    text: Binding(
                        get: { model.smartcar.clientID },
                        set: { model.smartcar.clientID = $0 })
                )
                .textFieldStyle(.roundedBorder)
                .scaledFont(size: 14)
                .autocorrectionDisabled()
                #if os(iOS)
                    .textInputAutocapitalization(.never)
                #endif
                SecureField(
                    "Client Secret",
                    text: Binding(
                        get: { model.smartcar.clientSecret },
                        set: { model.smartcar.clientSecret = $0 })
                )
                .textFieldStyle(.roundedBorder)
                .scaledFont(size: 14)
            }
            Text(
                "Set up once at dashboard.smartcar.com: make an app, set its "
                    + "redirect address to flows://smartcar, paste its Client ID "
                    + "and Secret here, then tap Connect. Your car's real fuel "
                    + "level and tire pressures then replace FLOWS's own guess."
            )
            .scaledFont(.caption)
            .foregroundStyle(.secondary)
        }
        .goldenPadding(.top, 4)
    }

    /// One "label … value" line in the learned-about-you section.
    private func learnedRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).scaledFont(.caption)
            Spacer()
            Text(value).scaledFont(.caption, weight: .semibold).foregroundStyle(.secondary)
        }
    }

    /// Camera height in the units a driver thinks in.
    private func zoomLabel(_ meters: Double) -> String {
        let feet = meters / 0.3048
        return feet < 2_000
            ? "\(feet.fixed(0)) ft up"
            : "\((meters / 1609.344).fixed(1)) mi up"
    }

    private var settingsPart1: some View {
        Group {
            // No Music part here (owner, 2026-11-16): the service is picked in
            // Radio, where all music and radio play.
            Divider()
            Text("Police and fire calls on the map")
                .scaledFont(size: 14, weight: .bold)
            Toggle(
                "Show calls heard nearby",
                isOn: Binding(
                    get: { model.scanner.enabled },
                    set: { model.scanner.enabled = $0 })
            )
            .scaledFont(.caption)
            Text(scannerHelp)
                .scaledFont(.caption)
                .foregroundStyle(.secondary)
            ForEach(
                [model.openDispatch.status, model.scanner.status].compactMap { $0 },
                id: \.self
            ) { status in
                Text(status).scaledFont(.caption).foregroundStyle(.secondary)
            }

            Divider()
            Text("Your vehicle on the map")
                .scaledFont(size: 14, weight: .bold)
            vehicleShapeRow
            vehicleColorRow
            Text(
                "The marker is drawn from the angle the camera is looking "
                    + "from — the roof flat on the map, the back when following "
                    + "behind. Shape starts from the vehicle you entered."
            )
            .scaledFont(.caption)
            .foregroundStyle(.secondary)

            Divider()
            Text("Screen light")
                .scaledFont(size: 14, weight: .bold)
            WideOrTallChoice(
                title: "Screen light",
                selection: Binding(
                    get: { model.appearanceOverride },
                    set: { model.appearanceOverride = $0 }),
                options: [
                    .init(value: Bool?.none, title: "Follow the sun", symbol: "sun.horizon"),
                    .init(value: Bool?.some(false), title: "Always light", symbol: "sun.max"),
                    .init(value: Bool?.some(true), title: "Always dark", symbol: "moon"),
                ])
            Text(appearanceHelp)
                .scaledFont(.caption)
                .foregroundStyle(.secondary)

            Divider()
            Text("Vehicle limits")
                .scaledFont(size: 14, weight: .bold)
            HStack {
                Text("Height " + FilterLimits.feetAndInches(feet: model.vehicleHeightFeet))
                    .scaledFont(.caption)
                    .goldenFrame(width: 90, alignment: .leading)
                Slider(
                    value: $model.vehicleHeightFeet,
                    in: VehicleSpecs.heightSliderFloorFeet...16, step: 0.25)
            }
            VehicleSizeRows()
            HStack {
                Text(String("Max grade \(model.maxGradeDegrees.fixed(1))°"))
                    .scaledFont(.caption)
                    .goldenFrame(width: 90, alignment: .leading)
                Slider(value: $model.maxGradeDegrees, in: 2...WalkthroughVehiclePage.steepestDegrees, step: 0.5)
            }
            // The button sits under its note, as the fuel row's does: side by
            // side, the largest text step left the note a column three words
            // wide (seen on the Mac, 2026-11-16).
            VStack(alignment: .leading, spacing: GoldenLive.gap(4)) {
                Text(
                    "Preset from your vehicle — the slope where you'd really "
                        + "want the parking brake. Towing or a heavy rig lowers it. "
                        + "Move the slider to pick your own."
                )
                .scaledFont(.caption)
                .foregroundStyle(.secondary)
                Button("Use my vehicle's number") {
                    model.applyVehicleMaxGradeDefault(force: true)
                }
                .buttonStyle(.plain)
                .scaledFont(.caption, weight: .bold)
                .foregroundStyle(.blue)
                .fixedSize()
            }

        }
    }

    private var settingsPart2: some View {
        Group {
            Divider()
            Text("Notifications")
                .scaledFont(size: 14, weight: .bold)
            SettingsSwitchList(trucker: model.truckerUI) { row in
                Binding(
                    get: { model[keyPath: row.path] },
                    set: { model[keyPath: row.path] = $0 })
            }
            Toggle(isOn: $model.speakTurns) {
                Text("Turn-by-turn voice directions").scaledFont(.caption)
            }
            // Part of the fuel reminders: with those off it asks nothing,
            // so it greys out rather than show an ON that does nothing.
            Toggle(isOn: $model.refuelCheckInsEnabled) {
                Text("After I stop at a gas station, ask if I filled up")
                    .scaledFont(.caption)
            }
            .disabled(!model.notifyFuel)
            // Last in the section, with what turning it off does right under
            // it (owner, 2026-10-01).
            Toggle(isOn: $model.notifyTraffic) {
                Text("Show traffic jams and road work").scaledFont(.caption)
            }
            Text(
                "Off hides them, and FLOWS stops asking about faster roads. "
                    + "It still takes a faster road on its own when it is just "
                    + "as safe."
            )
            .scaledFont(.caption)
            .foregroundStyle(.secondary)

            Divider()
            voiceSection

            Divider()
            Text("Text size")
                .scaledFont(size: 14, weight: .bold)
            HStack(spacing: GoldenLive.gap(10)) {
                Text("A").scaledFont(size: 12, weight: .semibold)
                Slider(
                    value: Binding(
                        get: {
                            Double(
                                model.textSizeIndex >= 0
                                    ? min(model.textSizeIndex, model.textSizeMaxIndex)
                                    : min(
                                        TextScale.index(of: systemTypeSize),
                                        model.textSizeMaxIndex))
                        },
                        set: { model.textSizeIndex = Int($0.rounded()) }),
                    in: 0...Double(max(model.textSizeMaxIndex, 1)),
                    step: 1
                )
                .accessibilityLabel("Text size")
                Text("A").scaledFont(size: 22, weight: .semibold)
            }
            if model.textSizeIndex >= 0 {
                Button("Match the phone's text size") { model.textSizeIndex = -1 }
                    .buttonStyle(.plain)
                    .foregroundStyle(.blue)
                    .scaledFont(.caption, weight: .bold)
            }
            Text(
                "Bigger or smaller words, your pick. The top end is capped "
                    + "to this screen's size, so words never warp or fall off "
                    + "the edge. Until you move the slider, FLOWS follows the "
                    + "phone's own text-size setting."
            )
            .scaledFont(.caption)
            .foregroundStyle(.secondary)

            Divider()
            Text("Accessibility")
                .scaledFont(size: 14, weight: .bold)
            Toggle(isOn: $model.wordFindingHelp) {
                Text("Word-finding help (stays on the phone)").scaledFont(.caption)
            }
            Text(
                "When FLOWS asks you a question out loud (which stop, which "
                    + "station) and can't make out your answer, the phone's own "
                    + "helper matches your words to the choices — \"the one with "
                    + "the tacos\" finds Taco Bell. Nothing you say leaves the "
                    + "phone. Needs Apple Intelligence; off or unsupported, FLOWS "
                    + "just asks again."
            )
            .scaledFont(.caption)
            .foregroundStyle(.secondary)
            // Whether it works HERE, and a way to see it work: it only ever
            // acts inside a spoken question, so there was nothing to check.
            HStack(spacing: GoldenLive.gap(8)) {
                Text(IntentClarifier.statusText)
                    .scaledFont(.caption, weight: .semibold)
                Spacer(minLength: 4)
                Button(wordFindingTrying ? "Trying…" : "Try it") {
                    wordFindingTrying = true
                    Task {
                        let options = ["Starbucks", "Taco Bell", "Shell"]
                        let pick = await IntentClarifier.pick(
                            reply: "the one with the tacos",
                            options: options)
                        wordFindingTrying = false
                        wordFindingResult =
                            pick.map {
                                "\"The one with the tacos\" → \(options[$0]). It's working."
                            } ?? "It couldn't pick one here, so FLOWS would ask again."
                    }
                }
                .buttonStyle(.plain)
                .scaledFont(.caption, weight: .bold)
                .foregroundStyle(.blue)
                .disabled(wordFindingTrying)
            }
            if let wordFindingResult {
                Text(wordFindingResult)
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)
            }
            #if os(iOS)
                // iPhone only: the Mac never switched voices, so its switch
                // turned on and changed nothing.
                Toggle(isOn: $model.personalVoiceAnnouncements) {
                    Text("Speak with your Personal Voice").scaledFont(.caption)
                }
                Text(
                    "If you've made a Personal Voice (phone Settings → "
                        + "Accessibility → Personal Voice), FLOWS can speak its "
                        + "alerts and directions with it. The phone asks once for "
                        + "permission."
                )
                .scaledFont(.caption)
                .foregroundStyle(.secondary)
            #endif
            Toggle(isOn: $model.hapticAlerts) {
                Text("Vibration tap with every spoken alert").scaledFont(.caption)
            }
            Text(
                "A felt tap lands with each alert and faster-route offer — "
                    + "for drivers who can't hear the voice, the tap IS the "
                    + "announcement, and the banner carries the words."
            )
            .scaledFont(.caption)
            .foregroundStyle(.secondary)
            Text(
                "More help from the phone itself: Vocal Shortcuts (phone "
                    + "Settings → Accessibility) can trigger any FLOWS Siri "
                    + "command with any sound you can make — made for people "
                    + "who find talking hard. Type to Siri types those same commands. "
                    + "Live Speech can speak a typed reply out loud when FLOWS "
                    + "asks a question."
            )
            .scaledFont(.caption)
            .foregroundStyle(.secondary)
            Button {
                showDemoGallery = true
            } label: {
                Label("Preview alerts & notifications", systemImage: "eye")
                    .scaledFont(.caption, weight: .bold)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.blue)

        }
    }

    private var settingsPart3: some View {
        Group {
            Divider()
            Text("Emergency")
                .scaledFont(size: 14, weight: .bold)
            HStack(spacing: GoldenLive.gap(8)) {
                // A name and a number are kept as typed: autocorrect offered
                // "Smithsonian" for Smithson, and one tap on the space bar
                // would have sent the crash text to the wrong name.
                TextField("Contact name", text: $model.emergencyContactName)
                    .textFieldStyle(.roundedBorder)
                    .scaledFont(size: 14)
                    .autocorrectionDisabled()
                    #if os(iOS)
                        .textContentType(.name)
                        .textInputAutocapitalization(.words)
                    #endif
                TextField("Contact phone", text: $model.emergencyContactPhone)
                    .textFieldStyle(.roundedBorder)
                    .scaledFont(size: 14)
                    .autocorrectionDisabled()
                    #if os(iOS)
                        .textContentType(.telephoneNumber)
                        .keyboardType(.phonePad)
                    #endif
                #if os(iOS)
                    // iOS never exposes Medical ID contacts to apps — the
                    // Contacts picker is the sanctioned import path.
                    Button {
                        showContactPicker = true
                    } label: {
                        Image(systemName: "person.crop.circle.badge.plus")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.blue)
                #endif
            }
            TextField("Contact address", text: $model.emergencyContactAddress)
                .textFieldStyle(.roundedBorder)
                .scaledFont(size: 14)
                .autocorrectionDisabled()
                #if os(iOS)
                    .textContentType(.fullStreetAddress)
                #endif
            // Short enough to show whole on a phone; the words under it say
            // who reads the notes.
            TextField(
                "Medical notes (allergies, health problems)",
                text: $model.medicalNotes
            )
            .textFieldStyle(.roundedBorder)
            .scaledFont(size: 14)
            Text(
                "After a crash FLOWS asks out loud if you need help, and "
                    + "keeps asking until you answer or close it. If you say "
                    + "yes: one tap calls 911 (a phone never lets an app call "
                    + "on its own). With a contact's phone number saved, a "
                    + "ready-to-send text tells them where you are (map spot, "
                    + "address, time, vehicle, notes), and one more tap calls "
                    + "them. Apps can't read the Medical ID in the Health app, "
                    + "so the notes here go in the text instead."
            )
            .scaledFont(.caption)
            .foregroundStyle(.secondary)

            Divider()
            Toggle(isOn: $model.truckerUI) {
                Label("Trucker mode", systemImage: "truck.box.fill")
                    .scaledFont(size: 14, weight: .bold)
            }
            // The truck route badge shows for everyone (truckerRouteID), so it
            // is not listed as something this switch adds.
            Text(
                "Adds showers, legal truck parking, truck-friendly motels, and "
                    + "diesel-by-cost. The drive-bar radio works for everyone — "
                    + "this just renames it trucker radio."
            )
            .scaledFont(.caption)
            .foregroundStyle(.secondary)

            Divider()
            Text("Vehicle")
                .scaledFont(size: 14, weight: .bold)
            HStack(spacing: GoldenLive.gap(8)) {
                if let v = model.vehicle.profile {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(v.displayName.isEmpty ? "My vehicle" : v.displayName)
                            .scaledFont(.caption, weight: .semibold)
                        // "left now", not "range": the editor's rated range
                        // is tank times mileage, and this one follows how
                        // the car is driven — two "range" numbers for one
                        // truck read as a mistake.
                        Text(
                            String(
                                "\(v.tankCapacityUnits.fixed(0)) \(v.fuelType == .electric ? "kWh" : "gal") tank · \(v.ratedMilesPerUnit.fixed(0)) mi/\(v.fuelType == .electric ? "kWh" : "gal") · about \((model.vehicle.expectedRangeMiles ?? v.ratedRangeMiles).fixed(0)) mi left now"
                            )
                        )
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                    }
                } else {
                    Text("No vehicle on file — add one for range tracking + fuel timing.")
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(model.vehicle.profile == nil ? "Add vehicle" : "Edit") {
                    model.showSettings = false
                    model.showVehicleEditor = true
                }
                .scaledFont(.caption, weight: .bold)
                .buttonStyle(.plain)
                .foregroundStyle(.blue)
            }

            Divider()
            Text("Map zoom while driving")
                .scaledFont(size: 14, weight: .bold)
            SettingsMenuPicker(name: "Map zoom", chosen: model.cameraZoomMode.rawValue) {
                Picker("Map zoom", selection: $model.cameraZoomMode) {
                    ForEach(AppModel.CameraZoomMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
            }
            if model.cameraZoomMode == .manual {
                HStack {
                    Text(zoomLabel(model.manualZoomMeters))
                        .scaledFont(.caption)
                        .goldenFrame(width: 90, alignment: .leading)
                    // Log scale: the useful range spans street level to
                    // continent, and a linear slider spends most of its
                    // travel in the far end nobody drives at.
                    Slider(
                        value: Binding(
                            get: { log10(model.manualZoomMeters) },
                            set: { model.manualZoomMeters = pow(10, $0) }),
                        in: log10(150)...log10(200_000))
                }
            }
            Text(
                "Automatic follows the road: close together in town where "
                    + "turns come fast, farther out on a highway between exits, "
                    + "and tight on the turn itself. Walking always stays close. "
                    + "Flying stays far until the airport. Pick another option to "
                    + "hold one view — handy for seeing the walking and flying "
                    + "views without walking or flying."
            )
            .scaledFont(.caption)
            .foregroundStyle(.secondary)

            Divider()
            Toggle(isOn: $model.show3DMap) {
                Label("3D terrain", systemImage: "mountain.2.fill")
                    .scaledFont(size: 14, weight: .bold)
            }
            Text(
                "Shows hills and mountains in 3D and tilts the map so you "
                    + "can see them. Signs mark the steepest stretches of the "
                    + "route you pick or drive with their slope."
            )
            .scaledFont(.caption)
            .foregroundStyle(.secondary)

            Divider()
            Toggle(isOn: $planTripSticky) {
                Label("Keep Plan Trip the way I left it", systemImage: "pin.fill")
                    .scaledFont(size: 14, weight: .bold)
            }
            Text(
                "Plan Trip starts at No for each new trip. Turn this on and it "
                    + "stays on Yes or No, the way you left it last time."
            )
            .scaledFont(.caption)
            .foregroundStyle(.secondary)

            Divider()
            Text("Trip needs")
                .scaledFont(size: 14, weight: .bold)
            Toggle(isOn: $model.tripNeedsEnabled) {
                Text("Schedule recurring stops")
                    .scaledFont(.caption)
            }
            if model.tripNeedsEnabled {
                HStack {
                    Text(String("Rest every \(model.tripRestMinutes.fixed(0)) min"))
                        .scaledFont(.caption)
                        .goldenFrame(width: 130, alignment: .leading)
                    Slider(value: $model.tripRestMinutes, in: 60...TripNeedsDefaults.restMaxMinutes, step: 15)
                }
                HStack {
                    // %g keeps the half hour: the 3.5 h default read "4 h".
                    Text(String("Food every \((model.tripFoodMinutes / 60).general) h"))
                        .scaledFont(.caption)
                        .goldenFrame(width: 130, alignment: .leading)
                    Slider(value: $model.tripFoodMinutes, in: 90...360, step: 30)
                }
                HStack {
                    Text(
                        model.derivedFuelIntervalMiles.map {
                            (model.vehicle.profile?.fuelType == .electric
                                ? "Charge every ~" : "Fuel every ~") + "\($0.fixed(0)) mi"
                        } ?? "Fuel: add a vehicle"
                    )
                    .scaledFont(.caption)
                    .goldenFrame(width: 130, alignment: .leading)
                    if model.vehicle.profile != nil {
                        Slider(
                            value: Binding(
                                get: {
                                    model.tripFuelMilesOverride
                                        ?? model.derivedFuelIntervalMiles ?? 300
                                },
                                set: { model.tripFuelMilesOverride = $0 }),
                            in: 50...1200, step: 25)
                    }
                }
                // Once moved, the slider had no way back to the vehicle's
                // own number — even after the vehicle changed.
                if model.tripFuelMilesOverride != nil, model.vehicle.profile != nil {
                    Button("Use my vehicle's number") { model.tripFuelMilesOverride = nil }
                        .buttonStyle(.plain)
                        .scaledFont(.caption, weight: .bold)
                        .foregroundStyle(.blue)
                }
            }
            Text(
                "Where these start: a rest stop about every 2 hours or 100 "
                    + "miles keeps you alert, as road-safety experts advise. Food "
                    + "about every 3½ hours stays ahead of the 30-minute break truck "
                    + "drivers must take by hour 8. Fuel when about three-quarters "
                    + "of your tank (or battery) is used, the way you drive — "
                    + "sooner when towing. Change any of them here."
            )
            .scaledFont(.caption)
            .foregroundStyle(.secondary)

            Divider()
            Text("Favorites")
                .scaledFont(size: 14, weight: .bold)
            if model.favorites.favorites.isEmpty {
                Text("Star a destination in the planner to save it here.")
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)
            }
            ForEach(model.favorites.favorites) { fav in
                HStack(spacing: GoldenLive.gap(8)) {
                    Image(systemName: fav.symbol.systemImage)
                        .foregroundStyle(.secondary)
                    Text(fav.name).scaledFont(.caption)
                    Spacer()
                    Button {
                        model.favorites.remove(fav)
                    } label: {
                        Image(systemName: "trash").scaledFont(.caption)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.red)
                }
            }

        }
    }

    private var settingsPart4: some View {
        Group {
            Divider()
            // Key setup is for the few who want it: folded, so the drive's
            // own settings aren't buried under developer steps and web
            // addresses. The name stays: the music note and the stop list
            // point at it.
            DisclosureGroup(isExpanded: $keysOpen) {
                keyFields
            } label: {
                Text("Keys for extra info")
                    .scaledFont(size: 14, weight: .bold)
            }
            DisclosureGroup(isExpanded: $guidedOpen) {
                VStack(alignment: .leading, spacing: GoldenLive.gap(14)) {
                    LinkSetupView(service: .spotify, title: "Spotify")
                    LinkSetupView(service: .appleMusic, title: "Apple Music")
                    LinkSetupView(service: .smartcar, title: "Connected car (Smartcar)")
                    LinkSetupView(service: .other("googlePlaces.key"), title: "Google Places")
                    LinkSetupView(service: .other("yelp.key"), title: "Yelp")
                }
            } label: {
                Text("Guided set-up").scaledFont(size: 14, weight: .bold)
            }

            Divider()
            Text("Connected vehicle (cloud — Smartcar)")
                .scaledFont(size: 14, weight: .bold)
            // The car's status, Refresh data and Disconnect stay in plain
            // view: a driver whose sign-in ran out must find them.
            smartcarStatusRow
            DisclosureGroup(
                isExpanded: Binding(
                    get: {
                        smartcarSetupOpen
                            ?? (model.smartcar.connectURL == nil && !model.smartcar.connected)
                    },
                    set: { smartcarSetupOpen = $0 })
            ) {
                smartcarSetup
            } label: {
                Text("Set up (one time)").scaledFont(.caption, weight: .semibold)
            }

            Divider()
            Text("Vehicle link (Bluetooth)")
                .scaledFont(size: 14, weight: .bold)
            Toggle(
                isOn: Binding(
                    get: { model.vehicleLink.scanning },
                    set: {
                        model.vehicleLink.scanning = $0
                        // Persisted: on by default, and a driver who turns it off
                        // keeps it off on later launches.
                        UserDefaults.standard.set($0, forKey: "flows.vehicleLinkScanning")
                    })
            ) {
                Text("Listen for tire sensors and car plug-ins").scaledFont(.caption)
            }
            Text(model.vehicleLink.status).scaledFont(.caption).foregroundStyle(.secondary)
            if !model.vehicleLink.tirePressuresPsi.isEmpty {
                Text(
                    model.vehicleLink.tirePressuresPsi
                        .sorted { $0.key < $1.key }
                        .map { "\($0.key) \($0.value.fixed(0)) psi" }
                        .joined(separator: " · ")
                )
                .font(.caption.monospacedDigit())
            }
            Text(
                "Bluetooth tire-pressure caps send each tire's pressure. A "
                    + "Bluetooth reader plugged in under the dashboard (such as "
                    + "OBDLink or Veepeak) sends the real fuel level."
            )
            .scaledFont(.caption)
            .foregroundStyle(.secondary)

            Divider()
            Text("Data sources & refresh")
                .scaledFont(size: 14, weight: .bold)
            Text(
                "Weather alerts: the National Weather Service, checked "
                    + "every 4 minutes while you drive. Risk map: 20 years of "
                    + "storm records from the national weather agency (NOAA). "
                    + "Hills: height data from the U.S. map agency (USGS), "
                    + "looked up for each trip. Low bridges: OpenStreetMap, "
                    + "looked up for each trip. Flood areas: flood maps from "
                    + "the national disaster agency (FEMA), looked up for each "
                    + "trip. Missing data never rules out a route."
            )
            .scaledFont(.caption)
            .foregroundStyle(.secondary)
            // The risk map's vintage. The text above used to point at a
            // "generated time in Map Filter" that nothing ever displayed —
            // the value was published and never read. It was then shown as
            // the raw stamp ("2026-07-04T11:39:45Z"), which read like stale
            // live data; it is a long-term pattern, and says so.
            if let built = model.riskField.generatedUTC.flatMap({
                RiskFieldService.builtDate($0)
            }) {
                Text(
                    "Risk map built \(built) from 20 years of storm records — "
                        + "a long-term pattern, not live weather. Live warnings "
                        + "come from the Weather Service."
                )
                .scaledFont(.caption)
                .foregroundStyle(.secondary)
            }

            Divider()
            Text("Your everyday area")
                .scaledFont(size: 14, weight: .bold)
            Text(
                String(
                    "Stops you use often within ~\(EverydayPlaces.shared.radiusMiles.fixed(0)) miles of "
                        + "home are remembered on this device for instant results. "
                        + "The area is learned from your trips and "
                        + "never leaves your phone.")
            )
            .scaledFont(.caption)
            .foregroundStyle(.secondary)

            Divider()
            Text("Attribution & licenses")
                .scaledFont(size: 14, weight: .bold)
            Text(
                "Maps, routing, search and traffic: Apple Maps — "
                    + "© Apple Inc. and its data providers. The Apple logo and "
                    + "Legal link on the map are required by Apple's terms and "
                    + "cannot be removed by an app; tapping Legal there opens "
                    + "Apple's full notices.\n"
                    + "Places (fuel, food, lodging, medical, transit): Foursquare "
                    + "Open Source Places, © Foursquare Labs, Inc., licensed under "
                    + "Apache License 2.0.\n"
                    + "Low-bridge clearances, weight limits, posted speed limits, "
                    + "lane guidance and opening hours: © OpenStreetMap contributors, available "
                    + "under the Open Database License (ODbL) — "
                    + "openstreetmap.org/copyright.\n"
                    + "Train, bus and ferry times and fares: Amtrak and each city's "
                    + "own bus, rail and ferry service, from the schedules and fares "
                    + "they publish, found through MobilityData's free list of "
                    + "transit schedules. Each service's own terms apply.\n"
                    + "Ferries without a published timetable: the U.S. Bureau of "
                    + "Transportation Statistics' National Census of Ferry Operators, "
                    + "public domain.\n"
                    + "Airports: OurAirports, public domain.\n"
                    + "Federal campgrounds and visitor centers: the Recreation "
                    + "Information Database (RIDB), ridb.recreation.gov, offered as it "
                    + "is. FLOWS is not endorsed by the U.S. Government.\n"
                    + "Average gas and diesel prices: U.S. Energy Information "
                    + "Administration (EIA), weekly, public domain.\n"
                    + "Police and fire calls: the City of San Francisco and the "
                    + "City of Seattle's public 911 lists, public domain.\n"
                    + "Chain logos: Brandfetch. Every logo and brand name belongs "
                    + "to its owner; FLOWS is not affiliated with them.\n"
                    + "Town locations for rental car links: U.S. Census Bureau, USGS "
                    + "Geographic Names Information System, Natural Earth and NGA "
                    + "GEOnet Names Server, public domain.\n"
                    + "Bridge heights and weight limits: the Federal Highway "
                    + "Administration's National Bridge Inventory, public domain.\n"
                    + "Storm history: NOAA's Storm Events Database, public domain.\n"
                    + "Government feeds (NWS, USGS, FEMA, SPC, NOAA, Census TIGER, "
                    + "EPA, DOT WZDx, ECCC, SMN) are public-domain or open government "
                    + "data. FLOWS is not affiliated with any of these agencies."
            )
            .scaledFont(.caption)
            .foregroundStyle(.secondary)
            .textSelection(.enabled)

            Divider()
            // The rental partnership, said where anyone looking at the app's
            // sources and terms will find it — with the partner program's own
            // link, under FLOWS's code (the owner's rule for every disclosure).
            Text("Partner links")
                .scaledFont(size: 14, weight: .bold)
            Text(RentalCars.partnerDisclosure)
                .scaledFont(.caption)
                .foregroundStyle(.secondary)
            if let program = RentalCars.partnerProgramURL {
                Link("DiscoverCars partner program", destination: program)
                    .scaledFont(.caption, weight: .semibold)
            }

        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // The header stays put while everything under it scrolls: the close
            // X is always in the top-right corner, never a scroll away (owner,
            // 2026-10-01).
            HStack {
                Text("Settings")
                    .scaledFont(size: 17, weight: .bold)
                Spacer()
                Button {
                    model.showSettings = false
                } label: {
                    CloseGlyph()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close settings")
                .help("Close settings")
            }
            .goldenPadding(.leading, 20)
            .goldenPadding(.trailing, 20)
            .goldenPadding(.vertical, 12)
            Divider()
            ScrollView {
                // Lazy on purpose: the page is some 170 rows, and a plain VStack
                // built every one of them before the sheet could come up — most of
                // a second of nothing after the first tap on the gear. A lazy stack
                // builds the rows on screen and the rest as they scroll in. Rows
                // that scroll away may be rebuilt, so anything a row must remember
                // (a fold left open) lives in this view's own state, not the row's.
                LazyVStack(alignment: .leading, spacing: GoldenLive.gap(14)) {
                    Text("Fuel type")
                        .scaledFont(size: 14, weight: .bold)
                    FuelTypeChoice()
                    Text(
                        "Used to pick which stations Gas searches for and how they're "
                            + "ranked (fill cost + detour time). Station-level prices need a "
                            + "licensed feed — until then stations rank by detour time."
                    )
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)

                    settingsPart1
                    settingsPart2
                    settingsPart3
                    settingsPart4
                    Divider()

                    // WHAT FLOWS HAS LEARNED — the driver can see everything the app
                    // has inferred about them, and erase it in one press. Learning
                    // about someone without showing them what you learned, or
                    // letting them take it back, isn't a feature.
                    DisclosureGroup("What FLOWS has learned about you", isExpanded: $learnedOpen) {
                        // Counted only while the fold is open: the counts read nine
                        // stores (one loads its file the first time), and building
                        // them for a fold nobody has opened slowed Settings' opening.
                        if learnedOpen {
                            let summary = SeasonalRiskModel.shared.learningSummary
                            VStack(alignment: .leading, spacing: GoldenLive.gap(4)) {
                                // "A key that never leaves it" was not true on a Mac,
                                // whose login keychain rides Time Machine.
                                Text(
                                    "All of this is stored on this device only, encrypted "
                                        + "with a key made on it. None of it is sent anywhere."
                                )
                                .scaledFont(.caption)
                                .foregroundStyle(.secondary)
                                learnedRow("Trips remembered", "\(summary.trips)")
                                learnedRow("Routes recognized", "\(summary.routes)")
                                // Until enough trips are in, the radius is the starting
                                // default — shown as learned, it made a fresh install
                                // (or a just-erased list) look like it knew something.
                                learnedRow(
                                    "Everyday area",
                                    EverydayPlaces.shared.radiusLearned
                                        ? "\(EverydayPlaces.shared.radiusMiles.fixed(0)) mi"
                                        : "Not learned yet")
                                learnedRow(
                                    "Home area learned",
                                    EverydayPlaces.shared.homeAnchor == nil ? "No" : "Yes")
                                learnedRow("Places remembered", "\(EverydayPlaces.shared.allPlaces.count)")
                                learnedRow("Destinations kept", "\(model.recents.entries.count)")
                                learnedRow("Choices recorded", "\(ChoiceLogStore.shared.eventCount)")
                                learnedRow("Alerts learned from", "\(AlertLengthMemory.shared.eventCount)")
                                learnedRow("Your pace", DrivingProfileStore.shared.profile.etaDescription)
                                // Where the driver has actually been. The erase button
                                // reached these four, but this list — "exactly what is
                                // stored", in the privacy policy's words — left them out.
                                learnedRow("Trail points saved", "\(model.breadcrumbs.points.count)")
                                learnedRow("Roads saved for no signal", "\(model.corridors.corridors.count)")
                                learnedRow("Traffic times learned", "\(model.trafficModel.store.cells.count)")
                                learnedRow("Fuel use learned", "\(model.roadEfficiency.store.cells.count)")
                                learnedRow(
                                    "People you shared trips with",
                                    "\(model.shareHistory.recipients.count)")
                                // What decides whether the vehicle-limits card opens
                                // on its own (LimitsCardHabit).
                                learnedRow(
                                    "Recent plans that used vehicle limits",
                                    "\(model.limitsHabit.filter { $0 != 0 }.count) of "
                                        + "\(model.limitsHabit.count)")
                                if let cal = summary.calibration, cal.isFinite {
                                    // An error on the 0–1 risk scale, as a percentage.
                                    learnedRow(
                                        "How far off risk guesses were",
                                        "about \(Int((cal * 100).rounded()))%")
                                }
                                if summary.tuned {
                                    Text("The risk model has been fine-tuned on your own trips.")
                                        .scaledFont(.caption).foregroundStyle(.secondary)
                                }
                                // One press, but not one stray tap: nothing brings it back.
                                Button(role: .destructive) {
                                    confirmingErase = true
                                } label: {
                                    Label(
                                        "Erase everything FLOWS has learned",
                                        systemImage: "trash")
                                }
                                .scaledFont(.caption, weight: .semibold)
                                .goldenPadding(.top, 4)
                                .alert(
                                    "Erase everything FLOWS has learned?",
                                    isPresented: $confirmingErase
                                ) {
                                    Button("Erase", role: .destructive) {
                                        Task {
                                            // The list itself lives in AppModel, beside
                                            // the stores, so a new one is added there.
                                            await model.eraseEverythingLearned()
                                            erasedConfirmation = true
                                            healthLines = await FlowsDiag.shared.recent(120)
                                        }
                                    }
                                    Button("Cancel", role: .cancel) {}
                                } message: {
                                    Text("This can't be undone.")
                                }
                                // Weather by ZIP, not the person: counted here so the
                                // driver sees it, kept apart because the erase button
                                // leaves it alone (owner, 2026-11-17).
                                Text(
                                    "Weather readings kept by ZIP: \(RiskRecords.shared.readings). "
                                        + "They are about the weather, not about you, so they stay."
                                )
                                .scaledFont(.caption)
                                .foregroundStyle(.secondary)
                                if erasedConfirmation {
                                    Text("Erased. The app is back to knowing nothing about your travel.")
                                        .scaledFont(.caption)
                                        .foregroundStyle(Theme.riskGreen)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .scaledFont(size: 13, weight: .semibold)

                    Divider()

                    // App health log: the rotating diagnostic journal's recent
                    // lines — which backup source kicked in, which feed was down —
                    // so a field report can carry the app's own account.
                    DisclosureGroup("App health log", isExpanded: $healthLogOpen) {
                        ScrollView {
                            Text(
                                healthLines.isEmpty
                                    ? "No problems recorded — every weather and road source is answering."
                                    : healthLines.joined(separator: "\n")
                            )
                            .scaledFont(size: 9, design: .monospaced)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                        }
                        .goldenFrame(maxHeight: 150)
                        HStack(spacing: GoldenLive.gap(12)) {
                            Button("Copy log") {
                                let text = healthLines.joined(separator: "\n")
                                #if os(macOS)
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(text, forType: .string)
                                #else
                                    UIPasteboard.general.string = text
                                #endif
                            }
                            .scaledFont(.caption)
                            // The visible tail is a preview; a trip review wants
                            // the WHOLE journal, so the files themselves ship out —
                            // only the ones that exist.
                            let logFiles = FlowsDiag.shared.fileURLs
                            if !logFiles.isEmpty {
                                ShareLink(items: logFiles) {
                                    Text("Send full log").scaledFont(.caption)
                                }
                            }
                        }
                        Text(
                            "After a drive, send the full log to have the music "
                                + "handoffs, learned buffer times, and any feed "
                                + "problems reviewed."
                        )
                        .scaledFont(.caption2)
                        .foregroundStyle(.secondary)
                    }
                    .scaledFont(size: 13, weight: .semibold)
                    .task { healthLines = await FlowsDiag.shared.recent(120) }

                    Divider()

                    SourcesSection()

                    Divider()

                    // Redo Walkthrough: opens the first-run walkthrough again.
                    // It starts from the answers saved last time.
                    Button {
                        Onboarding.reset()
                        model.showSettings = false
                    } label: {
                        Label("Redo Walkthrough", systemImage: "arrow.counterclockwise")
                            .scaledFont(size: 13, weight: .semibold)
                            .goldenFrame(minHeight: Theme.tapMinimum, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.blue)

                    // The tutorial again (H3): a tour of each screen's buttons.
                    if Tutorial.isHere {
                        Button {
                            model.showSettings = false
                            Tutorial.shared.start()
                        } label: {
                            Label("Take the Tutorial", systemImage: "questionmark.circle")
                                .scaledFont(size: 13, weight: .semibold)
                                .goldenFrame(minHeight: Theme.tapMinimum, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.blue)
                    }
                    // H4: say so when the intro pictures were removed after use.
                    if (IntroContent.wasRemoved(.tutorial) && !Tutorial.isHere)
                        || (IntroContent.wasRemoved(.walkthrough) && !WalkthroughArt.has(.cliffRoad))
                    {
                        Text(IntroContent.removedWords)
                            .scaledFont(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .goldenPadding(20)
            }
            // The page is always longer than its room, so its foot fades like
            // every other scrolling list: a row cut at the edge reads as "more
            // below". The page's own foot padding is wider than the fade, so
            // the last row is never dim.
            .footFade(true)
        }
        // The width floor is for the macOS panel — on an iPhone sheet a
        // 480 pt floor pushed the scroll area past a landscape window's
        // edge. The panel takes its height from the room the Mac window has
        // (SettingsWindowBody).
        #if os(macOS)
            .goldenFrame(minWidth: 340)
        #endif
        .sheet(isPresented: $showDemoGallery) {
            DemoAlertsView()
                .environmentObject(model)
                // Inside the sheet: it is presented into its own environment
                // root, and a preferredColorScheme on the PRESENTER never
                // reaches it — Settings opened bright white in a dark cab.
                .preferredColorScheme(model.resolvedColorScheme)
        }
        // A sheet is presented into its own environment root and does
        // NOT inherit the presenter's appearance — say it again here or
        // settings opens bright white in a dark cab.
        .presentationColorScheme(model.resolvedColorScheme)
        #if os(iOS)
            .sheet(isPresented: $showContactPicker) {
                ContactPicker(onAddress: { model.emergencyContactAddress = $0 }) { name, phone in
                    model.emergencyContactName = name
                    model.emergencyContactPhone = phone
                }
                .preferredColorScheme(model.resolvedColorScheme)  // inside the sheet, see above
            }
            // A sheet is presented into its own environment root and does
            // NOT inherit the presenter's appearance — say it again here or
            // settings opens bright white in a dark cab.
            .presentationColorScheme(model.resolvedColorScheme)
            // The system switch draws its ring about 2 points past its own
            // frame, so every switch stood out past the right text edge.
            .toggleStyle(EdgeSwitchStyle())
        #endif
    }
}

/// "30809 → 53203 · Edit" — what the planner becomes once routes are shown.
private struct TripSummaryPill: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: GoldenLive.gap(8)) {
            Image(systemName: "arrow.triangle.turn.up.right.circle.fill")
                .foregroundStyle(Theme.cta)
            Text(tripText)
                .scaledFont(size: 13, weight: .semibold)
                .lineLimit(1)
            Spacer(minLength: 0)
            Button("Edit") {
                // A trip still loaded under the choices (arrived, Done not
                // pressed, when the next was planned) ends here as Done would
                // end it: planning must not leave its guidance and crash
                // check running with no End button. (One being driven keeps
                // the drive screen: AppModel.present.)
                if model.navigation.route != nil { model.endNavigation() }
                model.routeChoices = []
                model.highlightedRouteID = nil
                // The discarded plan's pins go with it: a tapped star still
                // reported a detour off the route that no longer exists.
                model.poi.reset()
                model.plannedStop = nil
                // So does a transit trip: its searches still landing drew it
                // back, and a late flight turned the follow camera on over
                // the planning map; the "you are here" mark wore its glyph.
                model.resetTransitTrip()
                // Walking is a per-choice mode, not a persistent setting:
                // leaving it set made the NEXT plan silently request a
                // pedestrian route (which can fail at driving distances),
                // leaving the planner stuck "on walking" with no routes.
                model.walkingMode = false
                model.mode = .planning
            }
            .scaledFont(size: 13, weight: .bold)
            .buttonStyle(.plain)
            .foregroundStyle(.blue)
            WindowCloseButton(id: "trip-pill", label: "Tuck the trip summary away") {
                withAnimation(.easeInOut(duration: 0.2)) {
                    _ = model.collapsedPanels.insert("summary")
                }
            }
        }
        .goldenPadding(.leading, 14)
        .goldenPadding(.trailing, 4)
        .goldenFrame(maxWidth: .infinity, minHeight: 40)
        .background(Theme.cardBackground)
        .clipShape(Capsule())
        .shadow(color: Theme.cardShadow, radius: 8, y: 3)
    }

    /// "A → B", or "A ⇄ B" for a round trip.
    private var tripText: String {
        let src = model.routeChoices.first?.sourceName ?? model.plannerSource
        let dst = model.routeChoices.first?.destinationName ?? model.plannerDestination
        return "\(src) \(model.roundTrip ? "⇄" : "→") \(dst)"
    }
}

/// The web app's legend-shell, compact: what the route/band colors and
/// weather blotches mean. Hidden while navigating (driver knows by then),
/// and shown ONLY while the map owns most of the window (see
/// ContentView.legendHasRoom). All sizes are golden fractions of the window.
private struct LegendCard: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.golden) private var golden
    /// Phones pin the legend TOP-LEFT — the planner and choices panels own
    /// the bottom, and the legend must never sit under them. Regular
    /// layouts keep it bottom-left like the web app.
    var isCompact = false
    /// Placed by the chrome's own stack — on the route screen, right under
    /// the trip pill and its Edit — rather than snapped to a corner.
    var inStack = false
    /// A hazard sweep is out for the area on screen.
    var checking = false
    /// The width the registry gave the key; nil draws it at its own size.
    var fillWidth: CGFloat?
    private var drawWidth: CGFloat { fillWidth.map { max($0 - golden.padCard * 2, 0) } ?? golden.legendDrawWidth }

    /// Which free corner the legend snaps to (planning; the route screen
    /// stacks it under the trip pill). Regular layouts keep the web app's
    /// bottom-left; a phone's planner owns the bottom, so top-left.
    private var anchorsBottom: Bool { !isCompact }

    var body: some View {
        if inStack {
            legendBox
        } else {
            // Corner-snapped: the SAME inset from both edges of its corner —
            // corner elements never float an uneven distance from the two edges.
            VStack {
                if anchorsBottom { Spacer() }
                HStack {
                    legendBox
                    Spacer()
                }
                .padding(.leading, golden.pad)
                .padding(anchorsBottom ? .bottom : .top, golden.pad)
                if !anchorsBottom { Spacer() }
            }
        }
    }

    /// The key itself: everything but the X is BACKGROUND (map taps pass
    /// straight through), so the button is overlaid rather than nested —
    /// hit testing disabled on a parent can't be re-enabled by a child.
    private var legendBox: some View {
        legendContent
            .allowsHitTesting(false)
            // In its window the card is the scroll surface: the rows stay
            // non-interactive, but the card area must be hit-testable or a
            // shrunk window cannot be dragged or wheel-scrolled.
            .background {
                if inStack { Color.clear.contentShape(Rectangle()) }
            }
            .overlay(alignment: .topTrailing) {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        _ = model.collapsedPanels.insert("legend")
                    }
                } label: {
                    CloseGlyph(lineSize: Self.titleSize)
                }
                .buttonStyle(.plain)
                .help("Tuck the key away")
                // The overlay spans the padded card, so without this the X sat
                // at the card's corner, a line above the "Risk %" row it
                // shares a line with.
                .padding(golden.padCard)
            }
    }

    /// The size of the "Risk %" words (caption2), which the X matches.
    private static let titleSize = TextScale.baseSize(.caption2)

    private var legendContent: some View {
        VStack(alignment: .leading, spacing: GoldenLive.gap(5)) {
            HStack(spacing: GoldenLive.gap(6)) {
                Text("Risk %")
                    .scaledFont(.caption2, weight: .bold)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                // Room for the X, which sits on this same line (overlaid
                // top-right) and is no taller than these words.
                Color.clear.frame(width: CloseGlyph.lineHeight * Self.titleSize / 15, height: 1)
            }
            // Continuous gradient — risk is a 0…1 scale, not four discrete
            // buckets — with a line at every 20%, so "Local risk score 62%"
            // on a tap card finds its place on the key. Clear is the pale
            // end of the greens, never blue: blue is the map's water.
            VStack(alignment: .leading, spacing: 2) {
                LinearGradient(
                    stops: [
                        // Clear is see-through, as on the map, where a clear
                        // place draws nothing (owner, 2026-11-14).
                        .init(color: Theme.riskClear.opacity(0), location: 0),
                        .init(color: Theme.riskClear.opacity(0), location: 0.12),
                        .init(color: Theme.riskClear, location: 0.30),
                        .init(color: Theme.riskGreen, location: 0.40),
                        .init(color: Theme.riskYellow, location: 0.70),
                        .init(color: Theme.riskRed, location: 0.92),
                    ],
                    startPoint: .leading, endPoint: .trailing
                )
                .frame(width: drawWidth, height: golden.points(8))
                .clipShape(Capsule())
                // The see-through end still shows where the scale starts.
                .overlay(Capsule().stroke(Color.secondary.opacity(0.6), lineWidth: 0.75))
                .overlay(alignment: .leading) { percentLines }
                .goldenFrame(height: 12)
                percentLabels
                HStack {
                    Text("Clear").scaledFont(size: 8)
                    Spacer()
                    Text("Severe").scaledFont(size: 8)
                }
                .frame(width: drawWidth)
                .foregroundStyle(.secondary)
            }
            // A colour ramp says nothing to a screen reader, and nothing to
            // a driver who can't separate the hues — so the scale is stated
            // in words too. (Carried across the merge: the extracted,
            // minimizable legend structure came from one branch and this
            // accessibility from the other; dropping either would be a
            // regression.)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Risk scale, 0 to 100 percent")
            .accessibilityValue(
                "Runs from pale green for clear, through green "
                    + "for normal and yellow for elevated, to "
                    + "red for severe, with a mark at every 20 percent.")
            if model.showWeatherLayer && model.riskField.loaded {
                // The area on screen is still being read: quiet so far is
                // not the same as clear. The words sit on the right of the
                // "Hazards" line, always in the layout and shown by opacity,
                // so the card never changes height when the check starts or
                // ends (W7).
                HStack(spacing: GoldenLive.gap(4)) {
                    Text("Hazards")
                        .scaledFont(.caption2, weight: .bold)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    Text("Checking this area…")
                        .scaledFont(size: 9)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .opacity(checking ? 1 : 0)
                        .accessibilityHidden(!checking)
                }
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 72), spacing: GoldenLive.gap(4))],
                    alignment: .leading, spacing: GoldenLive.gap(3)
                ) {
                    ForEach(HazardStyle.legendKinds, id: \.self) { kind in
                        HStack(spacing: GoldenLive.gap(3)) {
                            Image(systemName: kind.symbol)
                                .scaledFont(size: 9, weight: .bold)
                                .foregroundStyle(kind.color)
                                .goldenFrame(width: 12)
                            Text(kind.title).scaledFont(size: 9)
                        }
                        // Icon + name are one idea; read them as one.
                        .accessibilityElement(children: .combine)
                    }
                }
                .frame(width: drawWidth)
            }
        }
        // The key hugs its own content — without a width the header's
        // spacer would stretch the whole card across the window.
        .frame(width: drawWidth)
        .padding(golden.padCard)
        .background(Theme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: GoldenLive.gap(12), style: .continuous))
        .shadow(color: Theme.cardShadow, radius: 8, y: 3)
    }

    /// The marks on the ramp: one line at each 20% (0, 20, 40, 60, 80, 100),
    /// a dark core with a light edge so it reads on green and on red.
    private var percentLines: some View {
        let width = drawWidth
        return ZStack(alignment: .leading) {
            ForEach(0...5, id: \.self) { step in
                // Centred on its mark, kept inside the ramp at both ends.
                let at: CGFloat = width * CGFloat(step) / 5 - 0.75
                let x: CGFloat = min(max(at, 0), width - 1.5)
                Rectangle()
                    .fill(Color.black.opacity(0.65))
                    .goldenFrame(width: 1.5, height: 12)
                    .overlay(Rectangle().stroke(Color.white.opacity(0.7), lineWidth: 0.5))
                    .offset(x: x)
            }
        }
        .frame(width: width, height: 12, alignment: .leading)
        .allowsHitTesting(false)
    }

    /// "0 20 40 60 80 100" under their lines (the "%" is in the title). Each
    /// number ends at its own line, in a fifth of the ramp no neighbour can
    /// reach, and shrinks to fit it: on a phone the ramp is ~80 pt, and
    /// "80" and "100%" printed on top of each other ("1800%") or cut off.
    private var percentLabels: some View {
        let width = drawWidth
        let slot = width / 5 - 1
        return ZStack(alignment: .leading) {
            // The scale starts at 0, under the first line (owner, 2026-11-14).
            Text("0")
                .scaledFont(size: 8, weight: .semibold)
                .monospacedDigit()
                .lineLimit(1)
            ForEach(1...5, id: \.self) { step in
                Text("\(step * 20)")
                    .scaledFont(size: 8, weight: .semibold)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .frame(width: slot, alignment: .trailing)
                    .offset(x: width * CGFloat(step) / 5 - slot)
            }
        }
        .frame(width: width, height: 10, alignment: .leading)
        .foregroundStyle(.secondary)
    }
}

struct VehicleEditorSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    private static let customMake = "Custom"

    @State private var make = VehicleEditorSheet.customMake
    @State private var specModel = ""
    @State private var fuelType: FuelType = .gas
    @State private var tankUnits: Double = 15
    @State private var milesPerUnit: Double = 28
    @State private var heightFeet: Double = 5.0
    // EPA everything-path state.
    @State private var vehicleYear = ""
    @State private var useEPADatabase = true  // all makes/models by default
    @State private var epaYears: [String] = []
    @State private var epaYear = "2025"
    @State private var epaMakes: [String] = []
    @State private var epaMake = ""
    @State private var epaModels: [String] = []
    @State private var epaModel = ""
    /// Auto-filled values collapse behind this until asked for.
    @State private var fineTune = false
    /// City/highway split carried through to the saved profile.
    @State private var citySplit: (city: Double, highway: Double)?
    /// EPA class-typical ratings staged for save.
    @State private var pendingEPARatings: (gvwr: Double?, towCap: Double?)?
    /// The driver picked a different make/model (by hand, or a model from
    /// the EPA list loaded): Save builds a new profile instead of editing
    /// the one on file.
    @State private var pickedNewVehicle = false
    /// "year|make|model" of the EPA pick whose details loaded, or failed to.
    /// Save waits for the one on screen: an empty or unloaded pick used to
    /// save a hidden Toyota Corolla.
    @State private var appliedEPAKey = ""
    @State private var failedEPAKey = ""
    /// The EPA list could not be reached, so the sheet went to hand entry.
    @State private var epaListUnreachable = false
    /// "year|make|model" the driver chose from the Model menu — unlike the
    /// first entries the list fills in by itself, or a model a later year or
    /// make pick swapped in (both change `epaKey`).
    @State private var chosenEPAKey = ""
    /// Hand entry as the driver left it for the EPA list (for an edit, the
    /// vehicle on file). Coming back without choosing a model there puts it
    /// back: the list fills in its newest year's first make and model by
    /// itself, and Save wrote that car, ~4.7 ft height included, over the
    /// truck the driver only went looking for.
    @State private var handEntryBeforeList: HandEntry?

    /// The vehicle on file when editing, nil when adding. Save starts from
    /// it, so what this sheet never shows — tow ratings, the city/highway
    /// split, an EPA model's name — survives changing the tank.
    private let original: VehicleProfile?
    private let openedHeightFeet: Double

    /// Editing opens on the vehicle on file, restored before the first
    /// render. It used to open on the EPA pickers, which filled in the
    /// newest year's first make and model by themselves — and Save wrote
    /// that car, and its ~4.7 ft height, over the driver's truck.
    init(original: VehicleProfile?, heightFeet: Double) {
        self.original = original
        openedHeightFeet = heightFeet
        guard let v = original else { return }
        _useEPADatabase = State(initialValue: false)
        _fineTune = State(initialValue: true)
        _vehicleYear = State(initialValue: v.year ?? "")
        // The hand pickers list only the curated table; anything else shows
        // as Custom and keeps its own name on Save (pickedNewVehicle).
        if VehicleSpecs.spec(make: v.make, model: v.model) != nil {
            _make = State(initialValue: v.make)
            _specModel = State(initialValue: v.model)
        }
        _fuelType = State(initialValue: v.fuelType)
        _tankUnits = State(initialValue: v.tankCapacityUnits)
        _milesPerUnit = State(initialValue: v.ratedMilesPerUnit)
        _heightFeet = State(initialValue: heightFeet)
        if let city = v.cityMilesPerUnit, let highway = v.highwayMilesPerUnit {
            _citySplit = State(initialValue: (city: city, highway: highway))
        }
    }

    /// The EPA pick on screen, as `appliedEPAKey` records it.
    private var epaKey: String { "\(epaYear)|\(epaMake)|\(epaModel)" }

    /// On the EPA path, Save needs the details of the model on screen.
    private var awaitingEPAPick: Bool {
        useEPADatabase && (epaModel.isEmpty || appliedEPAKey != epaKey)
    }

    var body: some View {
        // iOS sheets can be shorter than the form (landscape), so the form
        // always rides a ScrollView there — a fits/scrolls swap mid-edit
        // would rebuild the form and reset its fields. macOS keeps the
        // fixed panel (its sheet sizes to the content).
        #if os(iOS)
            ScrollView { editorForm }
        #else
            editorForm
                .goldenFrame(minWidth: 420)
        #endif
    }

    private var editorForm: some View {
        VStack(alignment: .leading, spacing: GoldenLive.gap(14)) {
            HStack {
                Text(model.vehicle.profile == nil ? "Add vehicle" : "Edit vehicle")
                    .scaledFont(size: 17, weight: .bold)
                Spacer()
                Button("Cancel") { dismiss() }
                    .buttonStyle(.plain)
                    .scaledFont(size: 14, weight: .semibold)
                    .foregroundStyle(.blue)
            }
            // Year → make → model IS the whole ask: those three answers
            // fill everything else (economy, fuel, tank, height, tow
            // ratings) from the EPA database + class-typical specs. The
            // sliders live under Fine-tune for trim differences; hand
            // entry is the no-internet/can't-find-it fallback.
            Text(
                useEPADatabase
                    ? "Pick the year, make, and model — FLOWS fills in the rest."
                    : epaListUnreachable
                        ? "Can't reach the vehicle list right now — enter your vehicle by hand."
                        : original != nil && !pickedNewVehicle
                            ? "Your vehicle on file — change what you need, then save."
                            : "Enter your vehicle by hand."
            )
            .scaledFont(.caption)
            .foregroundStyle(.secondary)
            if useEPADatabase {
                epaPickers
            } else {
                // Make → model, filtered from the curated table.
                HStack(spacing: GoldenLive.gap(8)) {
                    // The same drawn label as Settings: a system menu button
                    // came out larger than the sheet's own title.
                    SettingsMenuPicker(name: "Make", chosen: make) {
                        Picker("Make", selection: $make) {
                            ForEach(VehicleSpecs.makes, id: \.self) { Text($0).tag($0) }
                            Text(Self.customMake).tag(Self.customMake)
                        }
                    }
                    .labelsHidden()
                    .onChange(of: make) { _, newMake in
                        pickedNewVehicle = true
                        if let first = VehicleSpecs.models(make: newMake).first {
                            specModel = first.model
                            apply(first)
                        } else {
                            specModel = ""
                        }
                    }
                    if make == Self.customMake {
                        TextField("Year (e.g. 2022)", text: $vehicleYear)
                            .textFieldStyle(.roundedBorder)
                            .scaledFont(size: 14)
                            .goldenFrame(width: 110)
                    }
                    if make != Self.customMake {
                        SettingsMenuPicker(name: "Model", chosen: specModel.isEmpty ? "Model" : specModel) {
                            Picker("Model", selection: $specModel) {
                                ForEach(VehicleSpecs.models(make: make)) { spec in
                                    Text(spec.model).tag(spec.model)
                                }
                            }
                        }
                        .labelsHidden()
                        .onChange(of: specModel) { _, newModel in
                            pickedNewVehicle = true
                            if let spec = VehicleSpecs.spec(make: make, model: newModel) {
                                apply(spec)
                            }
                        }
                    }
                }
                if make != Self.customMake, VehicleSpecs.spec(make: make, model: specModel) != nil {
                    Text(
                        "Filled from the vehicle table (manufacturer-typical specs — "
                            + "adjust below if your trim differs)."
                    )
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)
                }
            }

            Button(
                useEPADatabase
                    ? "No internet, or can't find it? Enter it by hand"
                    : "Pick from every US vehicle since 1984 instead"
            ) {
                if useEPADatabase {
                    startHandEntry()
                } else {
                    handEntryBeforeList = handEntry  // for coming back unchosen
                    useEPADatabase = true
                    // Back on the list: the model it shows is what Save
                    // writes, so its numbers go back in (hand edits made
                    // meanwhile would otherwise ride under its name).
                    if !epaModel.isEmpty {
                        appliedEPAKey = ""
                        failedEPAKey = ""
                        Task { await applyEPA(model: epaModel) }
                    }
                }
            }
            .buttonStyle(.plain)
            .scaledFont(.caption, weight: .semibold)
            .foregroundStyle(.blue)

            // Auto-filled values stay out of the way until asked for —
            // the pop-up is three pickers, not a wall of sliders.
            DisclosureGroup(isExpanded: $fineTune) {
                VStack(alignment: .leading, spacing: GoldenLive.gap(12)) {
                    WideOrTallChoice(
                        title: "Fuel", selection: $fuelType,
                        options: FuelType.allCases.map {
                            .init(value: $0, title: $0.rawValue, symbol: $0.symbol)
                        })
                    HStack {
                        Text(
                            String("Tank: \(tankUnits.fixed(0)) \(fuelType == .electric ? "kWh" : "gal")")
                        )
                        .scaledFont(.caption)
                        .goldenFrame(width: 120, alignment: .leading)
                        Slider(value: $tankUnits, in: fuelType == .electric ? 20...250 : 5...300, step: 1)
                    }
                    HStack {
                        Text(
                            String("Economy: \(milesPerUnit.fixed(1)) mi/\(fuelType == .electric ? "kWh" : "gal")")
                        )
                        .scaledFont(.caption)
                        .goldenFrame(width: 120, alignment: .leading)
                        Slider(
                            value: $milesPerUnit, in: fuelType == .electric ? 1...6 : 4...60,
                            step: fuelType == .electric ? 0.1 : 0.5)
                    }
                    HStack {
                        Text(String("Height: \(heightFeet.fixed(1)) ft"))
                            .scaledFont(.caption)
                            .goldenFrame(width: 120, alignment: .leading)
                        Slider(value: $heightFeet, in: VehicleSpecs.minimumHeightFeet...14, step: 0.1)
                    }
                }
                .goldenPadding(.top, 6)
            } label: {
                Text("Adjust the numbers for your exact vehicle")
                    .scaledFont(.caption, weight: .semibold)
            }
            .onAppear {
                // Editing an existing vehicle (or entering by hand): the
                // numbers ARE the point — show them.
                if model.vehicle.profile != nil || !useEPADatabase {
                    fineTune = true
                }
            }
            Text(
                String(
                    "Rated range ~\((tankUnits * milesPerUnit).fixed(0)) mi. Height feeds the low-bridge "
                        + "filter automatically; on the road FLOWS adjusts range for "
                        + "how you drive and recommends fuel stops early.")
            )
            .scaledFont(.caption)
            .foregroundStyle(.secondary)
            HStack {
                if model.vehicle.profile != nil {
                    Button("Mark tank full") { model.vehicle.filledUp() }
                        .buttonStyle(.plain)
                        .foregroundStyle(.blue)
                        .scaledFont(.caption, weight: .bold)
                }
                Spacer()
                Button("Save vehicle") {
                    var profile: VehicleProfile
                    let keepsOriginal = original != nil && !pickedNewVehicle
                    if let original, keepsOriginal {
                        // Editing: only what this sheet changes. Make, model,
                        // tow ratings and the split stay the vehicle's own.
                        profile = original
                        profile.year = vehicleYear.isEmpty ? nil : vehicleYear
                        profile.fuelType = fuelType
                        profile.tankCapacityUnits = tankUnits
                        profile.ratedMilesPerUnit = milesPerUnit
                    } else {
                        let isSpec = make != Self.customMake
                        profile = VehicleProfile(
                            make: isSpec ? make : "Custom",
                            model: isSpec ? specModel : "vehicle",
                            year: vehicleYear.isEmpty ? nil : vehicleYear,
                            fuelType: fuelType,
                            tankCapacityUnits: tankUnits, ratedMilesPerUnit: milesPerUnit)
                        // Ratings ride the profile: curated spec first, EPA
                        // class-typical otherwise — GVWR/tow alerts always work.
                        if let spec = VehicleSpecs.spec(make: make, model: specModel) {
                            profile.gvwrLbs = spec.gvwrLbs
                            profile.towCapacityLbs = spec.towCapacityLbs
                            profile.gcwrLbs = spec.gcwrLbs
                        } else if let ratings = pendingEPARatings {
                            profile.gvwrLbs = ratings.gvwr
                            profile.towCapacityLbs = ratings.towCap
                        }
                    }
                    // Keep the city/highway split (speed-aware predictions);
                    // manual slider tweaks scale both figures proportionally.
                    // An edit that left the economy alone keeps it exactly —
                    // re-rounding the scaled figures would drift each Save.
                    if let split = citySplit,
                        !(keepsOriginal && milesPerUnit == original?.ratedMilesPerUnit)
                    {
                        let combined = 1 / (0.55 / split.city + 0.45 / split.highway)
                        let f = combined > 0 ? milesPerUnit / combined : 1
                        profile.cityMilesPerUnit = (split.city * f * 10).rounded() / 10
                        profile.highwayMilesPerUnit = (split.highway * f * 10).rounded() / 10
                    }
                    model.vehicle.profile = profile
                    // The vehicle's height IS the route-planning height. An
                    // edit that left it alone leaves it exactly as it was.
                    if original == nil || heightFeet != openedHeightFeet {
                        model.vehicleHeightFeet = (heightFeet * 4).rounded() / 4
                    }
                    // Big rigs get the trucker UI automatically: RVs, box
                    // trucks, semis, buses, cutaways — anything ≥ 9 ft tall.
                    // Only for a new vehicle or a changed height or model: an
                    // edit of the colour must not turn back on what the
                    // driver turned off in Settings.
                    let changed =
                        original == nil || heightFeet != openedHeightFeet
                        || profile.model != original?.model
                    if changed, heightFeet >= 9 || VehicleSpecs.soundsLikeBigRig(profile.model) {
                        model.truckerUI = true
                    }
                    model.poi.fuelType = fuelType  // gas searches follow the vehicle
                    dismiss()
                }
                .buttonStyle(PillCTAStyle())
                .goldenFrame(width: 160)
                .disabled(awaitingEPAPick)
                .opacity(awaitingEPAPick ? 0.45 : 1)  // the pill style doesn't dim itself
            }
        }
        .goldenPadding(20)
    }

    /// Hand entry. Back from the EPA list without a model chosen there (and
    /// loaded), it is as the driver left it — for an edit, the vehicle on
    /// file. Adding a vehicle with nothing picked yet starts it on the
    /// table's first vehicle — in plain view in the make/model pickers, where
    /// it can be changed. (It used to be applied behind the EPA pickers too,
    /// and saved from there unseen.)
    private func startHandEntry() {
        useEPADatabase = false
        fineTune = true
        let choseFromList = !epaModel.isEmpty && chosenEPAKey == epaKey && appliedEPAKey == epaKey
        if let before = handEntryBeforeList, !choseFromList {
            handEntry = before
            return
        }
        guard original == nil, make == Self.customMake,
            let first = VehicleSpecs.makes.first,
            let spec = VehicleSpecs.models(make: first).first
        else { return }
        make = first
        specModel = spec.model
        apply(spec)
    }

    private func apply(_ spec: VehicleSpec) {
        fuelType = spec.fuelType
        tankUnits = spec.tankUnits
        milesPerUnit = (spec.combinedMPU * 10).rounded() / 10
        heightFeet = spec.heightFeet
        citySplit = (spec.cityMPU, spec.highwayMPU)
    }

    /// Everything hand entry shows or saves.
    private struct HandEntry {
        var make: String
        var specModel: String
        var vehicleYear: String
        var fuelType: FuelType
        var tankUnits: Double
        var milesPerUnit: Double
        var heightFeet: Double
        var citySplit: (city: Double, highway: Double)?
        var pendingEPARatings: (gvwr: Double?, towCap: Double?)?
        var pickedNewVehicle: Bool
    }

    private var handEntry: HandEntry {
        get {
            HandEntry(
                make: make, specModel: specModel, vehicleYear: vehicleYear,
                fuelType: fuelType, tankUnits: tankUnits, milesPerUnit: milesPerUnit,
                heightFeet: heightFeet, citySplit: citySplit,
                pendingEPARatings: pendingEPARatings, pickedNewVehicle: pickedNewVehicle)
        }
        nonmutating set {
            make = newValue.make
            specModel = newValue.specModel
            vehicleYear = newValue.vehicleYear
            fuelType = newValue.fuelType
            tankUnits = newValue.tankUnits
            milesPerUnit = newValue.milesPerUnit
            heightFeet = newValue.heightFeet
            citySplit = newValue.citySplit
            pendingEPARatings = newValue.pendingEPARatings
            pickedNewVehicle = newValue.pickedNewVehicle
        }
    }

    // MARK: EPA everything-path (live year/make/model menus)

    @ViewBuilder
    private var epaPickers: some View {
        HStack(spacing: GoldenLive.gap(8)) {
            SettingsMenuPicker(name: "Year", chosen: epaYear.isEmpty ? "Year" : epaYear) {
                Picker("Year", selection: $epaYear) {
                    ForEach(epaYears, id: \.self) { Text($0).tag($0) }
                }
            }
            .labelsHidden()
            .onChange(of: epaYear) { _, y in
                vehicleYear = y
                Task {
                    let makes = await EPAVehicleDatabase.shared.makes(year: y)
                    // Commit only if this fetch still matches the picker (two
                    // quick changes race; the slower stale one must lose).
                    guard y == epaYear else { return }
                    epaMakes = makes
                    let make = makes.contains(epaMake) ? epaMake : (makes.first ?? "")
                    // Refetch models even when the make NAME is unchanged —
                    // onChange won't fire for an equal value, and make lists
                    // are near-identical across years, so 2024's models would
                    // silently stand in for 2025's (applyEPA then keeps the
                    // previous vehicle's specs behind a new label).
                    if make == epaMake {
                        let models = await EPAVehicleDatabase.shared.models(year: y, make: make)
                        guard y == epaYear, make == epaMake else { return }
                        epaModels = models
                        epaModel = models.first ?? ""
                        // onChange(of: epaModel) does not fire when the name is
                        // the same under the new year — apply explicitly, or the
                        // old year's tank and height stay on file.
                        await applyEPA(model: epaModel)
                    } else {
                        epaMake = make
                    }
                }
            }
            SettingsMenuPicker(name: "Make", chosen: epaMake.isEmpty ? "Make" : epaMake) {
                Picker("Make", selection: $epaMake) {
                    ForEach(epaMakes, id: \.self) { Text($0).tag($0) }
                }
            }
            .labelsHidden()
            .onChange(of: epaMake) { _, m in
                Task {
                    let models = await EPAVehicleDatabase.shared.models(year: epaYear, make: m)
                    guard m == epaMake else { return }  // superseded by a newer tap
                    epaModels = models
                    let first = models.first ?? ""
                    if first == epaModel {
                        // onChange(of: epaModel) does not fire for the same
                        // name under a new make — apply here, or Save waits
                        // on a pick that never loads.
                        await applyEPA(model: first)
                    } else {
                        epaModel = first
                    }
                }
            }
            // Only the driver's own pick passes through this setter; the
            // list's automatic first entries set the state directly.
            SettingsMenuPicker(name: "Model", chosen: epaModel.isEmpty ? "Model" : epaModel) {
                Picker(
                    "Model",
                    selection: Binding(
                        get: { epaModel },
                        set: { picked in
                            chosenEPAKey = "\(epaYear)|\(epaMake)|\(picked)"
                            epaModel = picked
                        })
                ) {
                    ForEach(epaModels, id: \.self) { Text($0).tag($0) }
                }
            }
            .labelsHidden()
            .onChange(of: epaModel) { _, mo in
                Task { await applyEPA(model: mo) }
            }
        }
        .task {
            if epaYears.isEmpty {
                epaYears = await EPAVehicleDatabase.shared.years()
                guard !epaYears.isEmpty else {
                    // No list (no signal): the pickers would sit empty. Hand
                    // entry is the no-internet path — go there and say why.
                    // (Cancelled = the driver already left for hand entry.)
                    if !Task.isCancelled {
                        epaListUnreachable = true
                        startHandEntry()
                    }
                    return
                }
                epaListUnreachable = false
                epaYear = epaYears.first ?? "2025"
                epaMakes = await EPAVehicleDatabase.shared.makes(year: epaYear)
                epaMake = epaMakes.first ?? ""
            }
        }
        if !epaModel.isEmpty, appliedEPAKey == epaKey {
            // The proof the three answers were enough: everything that got
            // filled in, on one line.
            Text(
                String(
                    "Filled in: \(fuelType.rawValue) · \(tankUnits.fixed(0)) \(fuelType == .electric ? "kWh" : "gal") tank · \(milesPerUnit.fixed(1)) mi/\(fuelType == .electric ? "kWh" : "gal") "
                        + "· \(heightFeet.fixed(1)) ft tall\(pendingEPARatings?.gvwr != nil ? " · tow ratings" : "")")
            )
            .scaledFont(.caption)
            .foregroundStyle(.secondary)
        } else if !epaModel.isEmpty, failedEPAKey == epaKey {
            // Save waits for this pick; say why, and offer the retry the
            // picker can't (choosing the same model again changes nothing).
            HStack(spacing: GoldenLive.gap(8)) {
                Text("Couldn't look up this model.")
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)
                Button("Try again") {
                    failedEPAKey = ""
                    Task { await applyEPA(model: epaModel) }
                }
                .buttonStyle(.plain)
                .scaledFont(.caption, weight: .semibold)
                .foregroundStyle(.blue)
            }
        } else if !epaModel.isEmpty {
            Text("Looking up this model…")
                .scaledFont(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func applyEPA(model modelName: String) async {
        guard !modelName.isEmpty else { return }
        // The pick this lookup is for. The pickers may move on during the
        // await; a slower fetch for an EARLIER pick must not land on top of
        // the one now chosen — nor on hand entry, if the driver left the list
        // meanwhile (it overwrote the fields there, the make included).
        let key = "\(epaYear)|\(epaMake)|\(modelName)"
        let details = await EPAVehicleDatabase.shared.details(
            year: epaYear, make: epaMake, model: modelName)
        guard useEPADatabase, key == epaKey else { return }
        guard let details else {
            failedEPAKey = key
            return
        }
        let physical = EPAClassSpecs.physical(forVClass: details.vClass)
        pendingEPARatings = (physical.gvwr, physical.towCap)
        // Economy in FLOWS units (an EV's MPGe becomes mi/kWh) and the tank —
        // the class tank clamped for gas and diesel, EPA's own range for an EV.
        let filled = EPAClassSpecs.filledIn(
            cityEPA: details.cityMPU, highwayEPA: details.highwayMPU,
            fuelType: details.fuelType, epaRangeMiles: details.rangeMiles,
            classTank: physical.tank)
        citySplit = (filled.city, filled.highway)
        fuelType = details.fuelType
        tankUnits = filled.tank
        milesPerUnit = (filled.combined * 10).rounded() / 10
        heightFeet = physical.height
        make = epaMake
        specModel = modelName
        appliedEPAKey = key
        failedEPAKey = ""
        pickedNewVehicle = true
    }
}

/// The crash check-in / assisted-emergency card. Persistent: it re-asks by
/// voice until answered and only a PHYSICAL press dismisses it.
struct CrashCheckInCard: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.golden) private var golden

    var body: some View {
        // The chrome places it (right above the drive bar while driving).
        // Its words scroll when the card is short; its buttons never do: a
        // short window used to cut them off first, Done included.
        VStack(alignment: .leading, spacing: GoldenLive.gap(10)) {
            Label("Possible crash detected", systemImage: "car.side.rear.and.collision.and.car.side.front")
                .scaledFont(size: 15, weight: .heavy)
            // Up to a quarter of the window, so the card never takes every
            // other row's room; the rest scrolls.
            ScrollWhenTight(maxHeight: golden.size.height / 4) {
                VStack(alignment: .leading, spacing: GoldenLive.gap(10)) {
                    if case .checkingIn(let attempt) = model.crash.state {
                        Text(
                            "Do you need assistance? Say “yes” or “I'm okay” — "
                                + "or use the buttons. FLOWS keeps asking (attempt \(attempt)) "
                                + "until you respond."
                        )
                        .scaledFont(size: 15)
                    } else {
                        #if os(iOS)
                            Text(
                                CrashLogic.assistSteps(
                                    contactName: model.emergencyContactName,
                                    hasContactPhone: !model.emergencyContactPhone.isEmpty)
                            )
                            .scaledFont(size: 15)
                            Text(model.crash.emergencyReport())
                                .font(.caption.monospaced())
                        #endif
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if case .checkingIn = model.crash.state {
                HStack(spacing: GoldenLive.gap(10)) {
                    Button("I'm OK") { model.crash.standDown() }
                        .scaledFont(size: 15, weight: .bold)
                        .buttonStyle(.plain)
                        .goldenFrame(maxWidth: .infinity, minHeight: Theme.tapMinimum)
                        .background(Color.white.opacity(0.25))
                        .clipShape(Capsule())
                    Button("Get help") { model.crash.requestAssistance() }
                        .scaledFont(size: 15, weight: .heavy)
                        .buttonStyle(.plain)
                        .goldenFrame(maxWidth: .infinity, minHeight: Theme.tapMinimum)
                        .background(Color.white)
                        .foregroundStyle(Theme.riskRed)
                        .clipShape(Capsule())
                }
            } else {
                // One row when it fits (a phone on its side has height to
                // spare for nothing), the call buttons over Done when not.
                // Plain buttons: laying the row out twice to measure is safe.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: GoldenLive.gap(8)) {
                        callButtons
                        doneButton
                    }
                    VStack(spacing: GoldenLive.gap(8)) {
                        HStack(spacing: GoldenLive.gap(8)) {
                            callButtons
                        }
                        doneButton
                    }
                }
            }
        }
        .padding(golden.padCard)
        .frame(maxWidth: golden.cardMax)
        .background(Theme.riskRed.opacity(0.97))
        .foregroundStyle(.white)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        .shadow(color: Theme.cardShadow, radius: 18, y: 6)
    }

    /// Call 911, and the report to the emergency contact when one is set.
    @ViewBuilder
    private var callButtons: some View {
        #if os(iOS)
            Button("Call 911") { model.crash.call911() }
                .scaledFont(size: 15, weight: .heavy)
                .buttonStyle(.plain)
                .goldenFrame(maxWidth: .infinity, minHeight: Theme.tapMinimum)
                .background(Color.white)
                .foregroundStyle(Theme.riskRed)
                .clipShape(Capsule())
            if !model.emergencyContactPhone.isEmpty {
                Button("Text report") {
                    model.crash.messageContact(number: model.emergencyContactPhone)
                }
                .scaledFont(size: 15, weight: .bold)
                .buttonStyle(.plain)
                .goldenFrame(maxWidth: .infinity, minHeight: Theme.tapMinimum)
                .background(Color.white.opacity(0.25))
                .clipShape(Capsule())
                Button("Call contact") {
                    model.crash.callContact(number: model.emergencyContactPhone)
                }
                .scaledFont(size: 15, weight: .bold)
                .buttonStyle(.plain)
                .goldenFrame(maxWidth: .infinity, minHeight: Theme.tapMinimum)
                .background(Color.white.opacity(0.25))
                .clipShape(Capsule())
            }
        #endif
    }

    private var doneButton: some View {
        Button("Done — dismiss") { model.crash.standDown() }
            .scaledFont(size: 14, weight: .bold)
            .buttonStyle(.plain)
            .goldenFrame(maxWidth: .infinity, minHeight: 38)
            .background(Color.white.opacity(0.25))
            .clipShape(Capsule())
    }
}

/// The fuel type choice in Settings. A wide window sets the choices side by
/// side and a tall one stacks them (owner, 2026-11-15: options run along
/// the axis that has the room).
private struct FuelTypeChoice: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        WideOrTallChoice(
            title: "Fuel type",
            selection: Binding(
                get: { model.poi.fuelType },
                set: { model.poi.fuelType = $0 }),
            // No "Not set" row (owner, 2026-11-17): until a fuel is picked
            // no row is lit, and that says it.
            options: FuelType.allCases.map {
                .init(value: FuelType?.some($0), title: $0.rawValue, symbol: $0.symbol)
            })
    }
}
