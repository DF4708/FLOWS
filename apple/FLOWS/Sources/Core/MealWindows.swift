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

enum Meal: Int, Equatable, Sendable {
    case breakfast = 0
    case lunch, dinner
}

/// A stretch of the road driven at meal time, drawn as an oval (P10).
struct MealOval: Equatable, Sendable {
    let meal: Meal
    let centre: CLLocationCoordinate2D
    let lengthMeters: Double
    /// Always 2 x 2,500 m.
    let widthMeters: Double
    let bearingDegrees: Double
    let fromMile: Double
    let toMile: Double
    /// True when part of the route lies outside the time-zone table (US and
    /// Canada), so those stretches used this device's own clock.
    let usesDeviceClock: Bool
    /// The road between `fromMile` and `toMile`, a point about every mile
    /// (at most 80); the drawn band follows it.
    var path: [CLLocationCoordinate2D] = []

    static func == (a: MealOval, b: MealOval) -> Bool {
        a.meal == b.meal && a.fromMile == b.fromMile && a.toMile == b.toMile
    }
}

enum MealWindows {
    private static let metersPerMile = 1609.344
    private static let widthMeters = 5000.0
    private static let maxSamples = 200.0

    /// The packed time-zone table, mapped from the bundle. Missing or damaged,
    /// Rust finds it does not open and every sample uses the device offset;
    /// one byte crosses because an empty buffer must never.
    private static let zoneTable: Data = {
        if let url = Bundle.main.url(forResource: "time_zones", withExtension: "ftz"),
            let data = try? Data(contentsOf: url, options: .alwaysMapped), !data.isEmpty
        {
            return data
        }
        FlowsDiag.log(.warn, "p10", "time-zone table unavailable; the device clock is used")
        return Data([0])
    }()

    /// One oval per meal the trip crosses. The local clock comes from the
    /// time-zone table (US and Canada, daylight time included); a sample
    /// outside it uses this device's offset and `usesDeviceClock` says so. A
    /// stretch with no sample in the window has no oval.
    static func ovals(route: PlannedRoute, start: Date) -> [MealOval] {
        let totalMiles = route.distanceMeters / metersPerMile
        let seconds = route.eta
        guard totalMiles.isFinite, totalMiles > 0, seconds.isFinite, seconds > 0 else { return [] }
        let count = Int(min(maxSamples, max(2, (totalMiles).rounded(.up) + 1)))
        let miles = (0..<count).map { totalMiles * Double($0) / Double(count - 1) }
        let t0 = start.timeIntervalSince1970
        let etas = miles.map { t0 + seconds * ($0 / totalMiles) }
        let offsets = etas.map { Double(TimeZone.current.secondsFromGMT(for: Date(timeIntervalSince1970: $0))) }
        let points = miles.map { route.point(atMile: $0)?.coordinate }
        let lats = points.map { $0?.latitude ?? .nan }
        let lons = points.map { $0?.longitude ?? .nan }
        let reply = Array(
            zoneTable.lentBytes { z in
                etas.lent { e in
                    lats.lent { la in
                        lons.lent { lo in
                            offsets.lent { o in flows_meal_windows(z, e, la, lo, o, Int64(count)) }
                        }
                    }
                }
            })
        guard reply.count == 10 else { return [] }
        let answer = Array(reply.prefix(9))
        let usesDevice = reply[9] > 0
        var ovals: [MealOval] = []
        var i = 0
        while i + 2 < answer.count {
            defer { i += 3 }
            guard let meal = Meal(rawValue: Int(answer[i])), answer[i + 1] >= 0, answer[i + 2] >= 0 else { continue }
            let a = miles[Int(answer[i + 1])]
            let b = miles[Int(answer[i + 2])]
            guard let p = route.point(atMile: a), let q = route.point(atMile: b) else { continue }
            let mid = route.point(atMile: (a + b) / 2)
            let centre =
                mid?.coordinate
                ?? CLLocationCoordinate2D(
                    latitude: (p.coordinate.latitude + q.coordinate.latitude) / 2,
                    longitude: (p.coordinate.longitude + q.coordinate.longitude) / 2)
            ovals.append(
                MealOval(
                    meal: meal, centre: centre,
                    lengthMeters: max((b - a) * metersPerMile, widthMeters),
                    widthMeters: widthMeters,
                    bearingDegrees: mid?.bearingDegrees ?? p.bearingDegrees,
                    fromMile: a, toMile: b, usesDeviceClock: usesDevice,
                    path: roadPath(route: route, from: a, to: b)))
        }
        return ovals
    }

    /// Points on the road from mile `a` to mile `b`, ends included.
    static func roadPath(route: PlannedRoute, from a: Double, to b: Double) -> [CLLocationCoordinate2D] {
        let n = Int(min(80, max(1, (b - a).rounded(.up))))
        return (0...n).compactMap { i in
            route.point(atMile: a + (b - a) * Double(i) / Double(n))?.coordinate
        }
    }
}
