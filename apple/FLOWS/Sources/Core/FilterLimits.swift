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

/// Driver-tunable filter limits (the right-hand sliders). Pure — the
/// clearance, grade, and bridge-weight admission rules live here so the
/// canonical scenario (10 ft van that cannot pass a 12 ft post; 14° grade
/// ceiling towing heavy) is pinned by FLOWSTests.
///
/// The rules and the slider default are computed in rust/flows-core
/// (vehicle_policy.rs) and called through rust/flows-bridge; the defaults are
/// read from Rust. Swift still owns the `flows.maxGradeDegrees` preference the
/// app model writes when the driver moves the slider. Pinned bit for bit to
/// the Swift this replaced by
/// rust/flows-bridge/tests/fixtures/swift_vehicle_policy_oracle.tsv.
struct FilterLimits {
    var vehicleHeightMeters: Double = FilterLimits.defaultVehicleHeightMeters  // 13'6"
    /// Grade limit as PERCENT (what USGS elevation profiles measure). The UI
    /// slider works in DEGREES — a driver towing heavy thinks "14°", which is
    /// tan(14°) ≈ 24.9% — and converts via `degreesToPercent`.
    var maxGradePercent: Double = FilterLimits.defaultMaxGradePercent
    /// A posted bridge limit must exceed the vehicle height by this margin —
    /// a 10 ft vehicle cannot take a bridge posted 12 ft or smaller (2 ft
    /// of breathing room for load shift and repaving).
    var clearanceMarginMeters: Double = FilterLimits.defaultClearanceMarginMeters  // 2 ft
    /// The rig's total weight (vehicle + what it tows, pounds) for the
    /// bridge-weight check; nil = no weights entered → never excludes.
    var rigWeightLbs: Double? = nil

    static let defaultVehicleHeightMeters = flows_vehicle_policy_filter_default_vehicle_height_meters()
    static let defaultMaxGradePercent = flows_vehicle_policy_filter_default_max_grade_percent()
    static let defaultClearanceMarginMeters = flows_vehicle_policy_filter_default_clearance_margin_meters()

    static func degreesToPercent(_ degrees: Double) -> Double {
        flows_vehicle_policy_degrees_to_percent(degrees)
    }

    /// True when every posted clearance is passable for this vehicle.
    /// "Or smaller" is inclusive: a 10 ft vehicle fails a 12 ft post.
    /// nil (no data yet) never excludes a route.
    func passesClearances(_ clearancesMeters: [Double]?) -> Bool {
        // No data and no postings both pass; nothing to send across.
        guard let clearancesMeters, !clearancesMeters.isEmpty else { return true }
        return clearancesMeters.lent {
            flows_vehicle_policy_passes_clearances(vehicleHeightMeters, clearanceMarginMeters, $0)
        }
    }

    /// True when the route's steepest measured grade stays under the limit.
    /// nil (no data yet) never excludes a route.
    func passesGrade(_ routeMaxGradePercent: Double?) -> Bool {
        flows_vehicle_policy_passes_grade(
            maxGradePercent, routeMaxGradePercent ?? 0, routeMaxGradePercent != nil)
    }

    /// True when every posted weight limit can take the rig's total weight.
    /// A posted limit is the legal maximum the bridge or road carries — AT
    /// the limit is allowed, one pound over is not. nil data (no fetch yet)
    /// or no entered weight never excludes a route.
    func passesWeightLimits(_ limitsLbs: [Double]?) -> Bool {
        // No data and no postings both pass; nothing to send across.
        guard let limitsLbs, !limitsLbs.isEmpty else { return true }
        return limitsLbs.lent {
            flows_vehicle_policy_passes_weight_limits(rigWeightLbs ?? 0, rigWeightLbs != nil, $0)
        }
    }

    /// What the federal bridge table says for this vehicle on one road.
    struct BridgeVerdicts: Equatable {
        /// The worst bridge for height and for weight: 0 fits, 1 could not
        /// be checked, 2 does not fit.
        var height = 0
        var weight = 0
        /// One entry per bridge, in the order of the route's rows; `roof` is
        /// the low clearance in meters, 0 when the records have no number.
        var each: [(height: Int, weight: Int, roof: Double)] = []

        static func == (a: BridgeVerdicts, b: BridgeVerdicts) -> Bool {
            a.height == b.height && a.weight == b.weight
                && a.each.elementsEqual(b.each) { $0 == $1 }
        }
    }

    /// Judges the route's federal bridge rows (`PlannedRoute.bridgeRows`)
    /// against this vehicle: its height plus the margin, and the rig weight
    /// (none entered excludes nothing). The rule is Rust's (bridges.rs).
    func bridgeVerdicts(_ rows: [Double]) -> BridgeVerdicts {
        // No bridge in the table on this road: nothing to send across.
        guard !rows.isEmpty else { return BridgeVerdicts() }
        let reply = Array(
            rows.lent {
                flows_bridges_verdicts($0, vehicleHeightMeters + clearanceMarginMeters, rigWeightLbs ?? 0)
            })
        guard reply.count >= 2, (reply.count - 2) % 3 == 0 else {
            return BridgeVerdicts(height: 1, weight: 1)
        }
        let each = stride(from: 2, to: reply.count, by: 3).map {
            (height: Int(reply[$0]), weight: Int(reply[$0 + 1]), roof: reply[$0 + 2])
        }
        return BridgeVerdicts(height: Int(reply[0]), weight: Int(reply[1]), each: each)
    }

    /// What a card says about one bridge filter on a road: the posted signs
    /// and the federal table read together.
    enum BridgeRead: Equatable {
        /// The look-up has not finished.
        case checking
        /// Every bridge fits; `lowest` is the smallest number found (meters
        /// of clearance or pounds of posted limit), nil when none is posted.
        case fits(lowest: Double?)
        /// A bridge does not fit this vehicle.
        case fails(lowest: Double?)
        /// `count` bridges have no number on record; 0 = nothing could check
        /// the road at all.
        case unchecked(count: Int)
    }

    /// The height read for the No low bridges filter.
    func heightRead(_ route: PlannedRoute) -> BridgeRead {
        guard route.attributesScored else { return .checking }
        let table = bridgeVerdicts(route.bridgeRows)
        // Only bridges that were judged count toward the number shown: the
        // roof of a bridge the records cannot place over or under the road
        // is not this road's clearance.
        let signs = route.clearancesMeters ?? []
        let lowest = (signs + table.each.filter { $0.height != 1 }.map(\.roof).filter { $0 > 0 }).min()
        if !passesClearances(route.clearancesMeters) || table.height == 2 {
            // The number beside "too low" is the lowest one that fails.
            let failing =
                signs.filter { !passesClearances([$0]) }
                + table.each.filter { $0.height == 2 }.map(\.roof).filter { $0 > 0 }
            return .fails(lowest: failing.min() ?? lowest)
        }
        if route.bridgesUnchecked { return .unchecked(count: 0) }
        if table.height == 1 { return .unchecked(count: table.each.count { $0.height == 1 }) }
        return .fits(lowest: lowest)
    }

    /// Why a failing bridge fails: it is lower than the vehicle, or it only
    /// lacks the room this vehicle keeps over its roof. A 14'5" bridge is
    /// not "too low" for a 13'6" vehicle; it is short of the room.
    func tooLowWords(lowest: Double?) -> String {
        guard let lowest, lowest > vehicleHeightMeters else { return "too low for your vehicle" }
        return "less than \(FilterLimits.feetAndInches(meters: clearanceMarginMeters)) of room over your vehicle"
    }

    /// The weight read for the No weak bridges filter. The federal table
    /// keeps ratings, not signs, so `lowest` is the lowest posted sign only.
    func weightRead(_ route: PlannedRoute) -> BridgeRead {
        guard route.attributesScored else { return .checking }
        let table = bridgeVerdicts(route.bridgeRows)
        let lowest = route.weightLimitsLbs?.min()
        if !passesWeightLimits(route.weightLimitsLbs) || table.weight == 2 { return .fails(lowest: lowest) }
        if route.bridgesUnchecked { return .unchecked(count: 0) }
        if table.weight == 1 { return .unchecked(count: table.each.count { $0.weight == 1 }) }
        return .fits(lowest: lowest)
    }

    /// Where the map puts a yellow bridge mark: each bridge on the road the
    /// records cannot answer for, for the bridge filters that are on.
    func uncheckedBridges(_ route: PlannedRoute, height: Bool, weight: Bool) -> [CLLocationCoordinate2D] {
        guard height || weight, !route.bridgeRows.isEmpty else { return [] }
        let each = bridgeVerdicts(route.bridgeRows).each
        guard each.count * 8 == route.bridgeRows.count else { return [] }
        return each.enumerated().compactMap { i, v in
            (height && v.height == 1) || (weight && v.weight == 1)
                ? CLLocationCoordinate2D(
                    latitude: route.bridgeRows[i * 8], longitude: route.bridgeRows[i * 8 + 1])
                : nil
        }
    }

    /// The vehicle's share of the rig weight: the weight the driver entered,
    /// else — once a trailer weight is entered — the vehicle's max rating
    /// (GVWR). A trailer alone is not the rig, and the max is the safe side.
    /// Nothing entered stays 0, so no road is excluded on a guess.
    static func rigVehicleLbs(
        entered: Double, towedLbs: Double,
        ratedMaxLbs: @autoclosure () -> Double?
    ) -> Double {
        if entered > 0 { return entered }
        return towedLbs > 0 ? ratedMaxLbs() ?? 0 : 0
    }

    /// A height the way a clearance sign reads it: whole inches first, then
    /// feet and inches. Truncating feet and then inches showed a posted
    /// 13'6" (4.1148 m, 13.4999… ft) as 13'5", and rounding the inches alone
    /// showed 14'0" as 13'12".
    static func feetAndInches(meters: Double) -> String {
        let inches = (meters / 0.0254).rounded()
        guard inches.isFinite, abs(inches) < 1_000_000 else { return "—" }
        let whole = Int(inches)
        return "\(whole / 12)'\(whole % 12)\""
    }

    static func feetAndInches(feet: Double) -> String {
        feetAndInches(meters: feet * 0.3048)
    }

    /// The yellow line for bridges the records cannot answer for: 0 means
    /// nothing could check the road at all.
    static func uncheckedWords(_ count: Int) -> String {
        switch count {
        case ...0: return "bridges not checked"
        case 1: return "1 bridge not checked"
        default: return "\(count) bridges not checked"
        }
    }

    /// The grade slider's DEFAULT, derived from the vehicle — informally,
    /// "the grade where a parking brake is highly encouraged." The driver can
    /// always slide past it; this only sets where the slider starts.
    ///
    /// The heuristic, in grade PERCENT (converted to degrees at the end):
    ///
    /// 1. Start from the maker's published steep-grade guidance when the
    ///    curated table has one (heavy chassis handbooks: the sustained grade
    ///    above which engine braking is called for). Otherwise start from the
    ///    weight class via GVWR — heavier rigs hold less speed uphill and
    ///    fade brakes sooner downhill:
    ///      under 6,000 lb (cars/crossovers)       18%
    ///      under 10,000 lb (pickups, big SUVs)    15%
    ///      under 14,000 lb (HD pickups, cutaways) 12%
    ///      under 26,000 lb (RVs, box trucks)       9%
    ///      26,000 lb and up (semis, buses)         6%
    ///    No GVWR at all → the same ladder keyed off vehicle height
    ///    (the only physical size signal left).
    /// 2. Towing lowers it — the trailer pushes downhill and doubles brake
    ///    load: any trailer caps the default at 10%; a trailer at 60% of tow
    ///    capacity (or 5,000+ lb when capacity is unknown) caps it at 8%;
    ///    at or over capacity caps it at 6%.
    /// 3. Convert percent → degrees, clamp to the slider's 2°–15° range,
    ///    round to its 0.5° step.
    static func vehicleDefaultMaxGradeDegrees(
        publishedMaxGradePercent: Double?,
        gvwrLbs: Double?,
        towCapacityLbs: Double?,
        heightFeet: Double,
        towing: Bool,
        trailerWeightLbs: Double
    ) -> Double {
        flows_vehicle_policy_default_max_grade_degrees(
            publishedMaxGradePercent ?? 0, publishedMaxGradePercent != nil,
            gvwrLbs ?? 0, gvwrLbs != nil,
            towCapacityLbs ?? 0, towCapacityLbs != nil,
            heightFeet, towing, trailerWeightLbs)
    }
}

/// The map re-checks its highlighted route whenever a slider behind these
/// limits moves; equal limits hide the same routes.
extension FilterLimits: Equatable {}

extension RouteFilter {
    /// The routes every `judged` filter lets through — what traffic is
    /// compared among, so it thins the list the filters leave and can
    /// never empty it.
    static func trafficPeers(
        _ routes: [PlannedRoute], judged: Set<RouteFilter>,
        limits: FilterLimits
    ) -> [PlannedRoute] {
        routes.filter { r in
            judged.allSatisfy { $0.passes(r, limits: limits) }
        }
    }

    /// The routes the choices list shows, in `routes` order, under the
    /// filters that judge them (`judging`). Traffic is always judged and is
    /// relative: a route passes next to its peers, never alone.
    static func listed(
        _ routes: [PlannedRoute], judged: Set<RouteFilter>,
        limits: FilterLimits
    ) -> [PlannedRoute] {
        let peers = trafficPeers(routes, judged: judged, limits: limits)
        return peers.filter { !RouteTraffic.busier($0, among: peers) }
    }

    /// The routes the map draws as gray alternates: those the choices list
    /// shows, since a route a filter hid ("No tolls", "Low bridges", a jam
    /// the traffic rule left out) is not an option. When none passes, the list
    /// falls back to its closest match among them, so all stay. It judged
    /// alone, and traffic passes every route with no peers to compare:
    /// the map drew the jammed road the list had hidden.
    static func offered(
        _ routes: [PlannedRoute], judged: Set<RouteFilter>,
        limits: FilterLimits
    ) -> [PlannedRoute] {
        let shown = listed(routes, judged: judged, limits: limits)
        return shown.isEmpty ? routes : shown
    }
}

/// Whether the vehicle-limits card opens on its own when routes appear: only
/// for a driver who uses it — trucker mode, towing, or a limit set by hand on
/// at least 3 of their last 10 plans. Everyone else finds it tucked under its
/// round icon (owner, 2026-10-01: "Vehicle limits should not open by default
/// unless the user uses trucker mode often, interacts with those settings
/// often, or has towing mode on often").
enum LimitsCardHabit {
    /// How many plans the habit looks back over, and how many must use the
    /// limits.
    static let window = 10
    static let enough = 3
    /// What one plan recorded.
    static let trucker: UInt8 = 1
    static let towing: UInt8 = 2
    static let touched: UInt8 = 4

    static func opensByDefault(_ history: [UInt8]) -> Bool {
        history.suffix(window).filter { $0 != 0 }.count >= enough
    }

    /// The history with one more plan on the end, the oldest past the window
    /// dropped.
    static func recorded(_ history: [UInt8], plan flags: UInt8) -> [UInt8] {
        Array((history + [flags]).suffix(window))
    }
}
