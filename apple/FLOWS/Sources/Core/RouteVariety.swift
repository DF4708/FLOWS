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
        if let tail { lines.append(tail.route.polyline) }
        return lines
    }

    /// Every point of the road, lat then lon, head then tail.
    var flatCoordinates: [Double] {
        var out: [Double] = []
        for line in drawPolylines {
            for c in line.coordinateList { out.append(c.latitude); out.append(c.longitude) }
        }
        return out
    }

    /// The road's own words for each step, exactly as MapKit wrote them
    /// (no speech rewrite). Steps with no words are left out.
    var printableSteps: [PrintStep] {
        var steps: [PrintStep] = []
        var all = route.steps
        if let tail { all += tail.route.steps }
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
