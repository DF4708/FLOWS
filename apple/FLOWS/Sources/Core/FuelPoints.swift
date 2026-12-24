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

/// Where on a planned trip the tank runs low (P9, D1). The rules live in
/// rust/flows-core/src/fuel_points.rs; this builds the inputs from the
/// vehicle and puts each answer on the map.
enum FuelColour: Equatable, Sendable {
    case yellow, red
}

/// A fuel station the driver chose, as a mile mark along the route.
struct FuelStop: Equatable, Sendable {
    let mile: Double
    var coordinate: CLLocationCoordinate2D?

    static func == (a: FuelStop, b: FuelStop) -> Bool {
        a.mile == b.mile
            && a.coordinate?.latitude == b.coordinate?.latitude
            && a.coordinate?.longitude == b.coordinate?.longitude
    }
}

struct FuelPoint: Equatable, Sendable {
    let mile: Double
    let colour: FuelColour
    /// Which stretch of the trip this point is on (0 = before any stop).
    let leg: Int
    let coordinate: CLLocationCoordinate2D
    let bearingDegrees: Double

    static func == (a: FuelPoint, b: FuelPoint) -> Bool {
        a.mile == b.mile && a.colour == b.colour && a.leg == b.leg
    }
}

enum FuelStatus: Equatable, Sendable {
    case covered, short, unknown
}

struct FuelPlan: Equatable, Sendable {
    let points: [FuelPoint]
    let status: FuelStatus
    let shortfallMiles: Double

    static let unknown = FuelPlan(points: [], status: .unknown, shortfallMiles: 0)

    /// Trip planning shows one yellow and one red line at a time (owner,
    /// 2026-11-20): those of the stretch after the last fuel stop the tank
    /// reaches. `stopCount` is the fuel stops on the road; when they cover
    /// the trip that stretch is the one after the last of them, which may
    /// have no lines at all.
    func latestStretch(stopCount: Int) -> FuelPlan {
        let last = status == .covered ? stopCount : (points.map(\.leg).max() ?? 0)
        return FuelPlan(
            points: points.filter { $0.leg == last }, status: status, shortfallMiles: shortfallMiles)
    }
}

enum FuelPoints {
    /// Miles from the end of the trip to the nearest fuel station, from the
    /// stations found along the road (`along` miles from the start, `off`
    /// miles from the road). No stations gives 0: nothing is guessed.
    static func milesPastEnd(tripMiles: Double, stations: [(along: Double, off: Double)]) -> Double {
        // The bridge must never see an empty buffer.
        guard !stations.isEmpty else { return 0 }
        return stations.flatMap { [$0.along, $0.off] }.lent { flows_fuel_past_end(tripMiles, $0) }
    }

    /// The fuel plan for `route` with this vehicle and these chosen stops.
    /// `learnedFactor` is what the driver's own road history says (1 = as
    /// rated); nil leaves the rating alone. Unknown vehicle data gives
    /// `.unknown`, never a guess.
    /// `continuation` is the road on from the end of `route` (the leg after an
    /// added stop): the lines then run on along it, the same tank.
    @MainActor
    static func compute(
        route: PlannedRoute, vehicle: VehicleStore, stops: [FuelStop],
        learnedFactor: Double? = nil, milesPastEnd: Double = 0,
        continuation: PlannedRoute? = nil
    ) -> FuelPlan {
        guard let profile = vehicle.profile else { return .unknown }
        return compute(
            route: route, profile: profile, level: vehicle.displayedFuelFraction,
            stops: stops, learnedFactor: learnedFactor, milesPastEnd: milesPastEnd,
            continuation: continuation)
    }

    static func compute(
        route: PlannedRoute, profile: VehicleProfile, level: Double?,
        stops: [FuelStop], learnedFactor: Double? = nil, milesPastEnd: Double = 0,
        continuation: PlannedRoute? = nil
    ) -> FuelPlan {
        let legMiles = route.distanceMeters / 1609.344
        let onMiles = continuation.map { $0.distanceMeters / 1609.344 } ?? 0
        let tripMiles = legMiles + (onMiles.isFinite ? max(0, onMiles) : 0)
        guard tripMiles.isFinite, tripMiles > 0 else { return .unknown }
        // A jam burns fuel standing still: the more congested, the bigger
        // the loss (the idle ratio itself lives in Rust).
        let ratio = route.congestionRatio
        let loss = ratio.isFinite && ratio > 1 ? 0.4 * (1 - 1 / ratio) : 0
        func inputs(_ level: Double) -> [Double] {
            [
                profile.tankCapacityUnits, level, profile.tankCapacityUnits * profile.ratedMilesPerUnit,
                profile.highwayMilesPerUnit ?? .nan, profile.cityMilesPerUnit ?? .nan,
                learnedFactor ?? .nan, route.hasHighways ? .nan : 0.3, loss,
                VehicleProfile.reserveMiles,
            ]
        }
        let full = inputs(1).lent { flows_fuel_range($0) }
        let current = inputs(level ?? 1).lent { flows_fuel_range($0) }
        let marks = stops.map(\.mile)
        // The drive from the end of the trip to the nearest station counts
        // too, so the driver does not arrive on an empty tank.
        let beyond = milesPastEnd.isFinite ? max(0, milesPastEnd) : 0
        let answer: [Double]
        if marks.isEmpty {
            answer = Array([0.0].lent { flows_fuel_points(tripMiles, beyond, full, current, $0) })
        } else {
            answer = Array(marks.lent { flows_fuel_points(tripMiles, beyond, full, current, $0) })
        }
        guard answer.count >= 3 else { return .unknown }
        let status: FuelStatus
        switch Int(answer[0]) {
        case 0: status = .covered
        case 1: status = .short
        default: status = .unknown
        }
        let count = Int(answer[2])
        var points: [FuelPoint] = []
        if count > 0, answer.count >= 3 + 3 * count {
            for i in 0..<count {
                let mile = answer[3 + 3 * i]
                let placed =
                    mile <= legMiles
                    ? route.point(atMile: mile)
                    : continuation?.point(atMile: mile - legMiles)
                guard let at = placed else { continue }
                points.append(
                    FuelPoint(
                        mile: mile, colour: answer[4 + 3 * i] == 0 ? .yellow : .red,
                        leg: Int(answer[5 + 3 * i]), coordinate: at.coordinate,
                        bearingDegrees: at.bearingDegrees))
            }
        }
        return FuelPlan(
            points: points, status: status,
            shortfallMiles: answer[1].isFinite ? max(0, answer[1]) : 0)
    }

    /// Index of the first not-yet-handled line crossed going from `previous`
    /// to `current` mile, or nil. `handled[i]` says line `i` was answered.
    static func crossed(previous: Double, current: Double, marks: [Double], handled: [Bool])
        -> Int?
    {
        guard !marks.isEmpty else { return nil }
        let flags = marks.indices.map { $0 < handled.count && handled[$0] ? 1.0 : 0.0 }
        let i = marks.lent { m in flags.lent { flows_fuel_crossed(previous, current, m, $0) } }
        return i >= 0 ? Int(i) : nil
    }
}
