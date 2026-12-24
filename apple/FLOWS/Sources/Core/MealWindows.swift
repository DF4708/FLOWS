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
    /// The local clock (seconds into the day, at the place) where the stretch
    /// starts and ends.
    var fromClockSeconds: Double = 0
    var toClockSeconds: Double = 0
    /// When the drive reaches each end of the stretch.
    var fromTime: Date?
    var toTime: Date?

    static func == (a: MealOval, b: MealOval) -> Bool {
        a.meal == b.meal && a.fromMile == b.fromMile && a.toMile == b.toMile
    }

    /// "11:30", "1:30": the local clock as a 12-hour time with no am or pm,
    /// to the nearest five minutes. The road is sampled about a mile apart,
    /// so a stretch ends a few seconds short of the meal's end ("7:29").
    static func clockText(_ seconds: Double) -> String {
        let minutes = (Int((seconds / 300).rounded()) * 5) % 1440
        let hour = (minutes / 60) % 12 == 0 ? 12 : (minutes / 60) % 12
        let minute = minutes % 60
        return "\(hour):\(minute < 10 ? "0" : "")\(minute)"
    }

    /// "Lunch, 11:30 to 1:30, miles 120 to 230".
    var cardText: String {
        let name: String
        switch meal {
        case .breakfast: name = "Breakfast"
        case .lunch: name = "Lunch"
        case .dinner: name = "Dinner"
        }
        return "\(name), \(stretchText)"
    }

    /// "11:30 to 1:30, miles 120 to 230": the line under a meal's heading.
    var stretchText: String {
        "\(Self.clockText(fromClockSeconds)) to \(Self.clockText(toClockSeconds)), "
            + "miles \(Int(fromMile.rounded())) to \(Int(toMile.rounded()))"
    }

    /// The stops inside this stretch of road: a meal's list searches only
    /// its own oval.
    func places(in all: [AlongPlace]) -> [AlongPlace] {
        all.filter { $0.milesAlong >= fromMile && $0.milesAlong <= toMile }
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

    /// One oval per stretch driven at a meal time (a meal on each day of a
    /// long trip is its own oval; a stretch under ten minutes of driving gives
    /// none). The local clock comes from the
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
        let etas = Self.arrivalTimes(route: route, miles: miles, start: t0)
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
        // Runs of five (meal, first, last, local clock at each end), then the
        // count of samples that used the device clock.
        guard reply.count >= 1, (reply.count - 1) % 5 == 0 else { return [] }
        let answer = Array(reply.dropLast())
        let usesDevice = reply[reply.count - 1] > 0
        var ovals: [MealOval] = []
        var i = 0
        while i + 4 < answer.count {
            defer { i += 5 }
            guard let meal = Meal(rawValue: Int(answer[i])), answer[i + 1] >= 0, answer[i + 2] >= 0,
                Int(answer[i + 1]) < miles.count, Int(answer[i + 2]) < miles.count
            else { continue }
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
                    path: roadPath(route: route, from: a, to: b),
                    fromClockSeconds: answer[i + 3], toClockSeconds: answer[i + 4],
                    fromTime: Date(timeIntervalSince1970: etas[Int(answer[i + 1])]),
                    toTime: Date(timeIntervalSince1970: etas[Int(answer[i + 2])])))
        }
        return ovals
    }

    /// How fast a step of this length is driven (MapKit gives each step its
    /// length, not its time): short steps are town streets, long ones highway.
    private static func stepSpeedMetersPerSecond(_ meters: Double) -> Double {
        meters < 400 ? 11 : (meters < 3_000 ? 18 : 29)
    }

    /// When the drive reaches each of `miles` (UTC seconds): `start` plus the
    /// cumulative travel time of the route's own steps, each step taking its
    /// length at its speed class, all scaled so the steps add up to the
    /// route's expected travel time. A route with no usable steps falls back
    /// to its time shared out by distance.
    static func arrivalTimes(route: PlannedRoute, miles: [Double], start: Double) -> [Double] {
        let totalMeters = route.distanceMeters
        var all = route.route.steps
        for t in route.tails { all += t.route.steps }
        let lengths = all.map(\.distance).filter { $0 > 0 && $0.isFinite }
        let raw = lengths.map { $0 / stepSpeedMetersPerSecond($0) }
        let rawTotal = raw.reduce(0, +)
        let stepMeters = lengths.reduce(0, +)
        guard !lengths.isEmpty, rawTotal > 0, stepMeters > 0, totalMeters > 0 else {
            return miles.map { start + route.eta * (($0 * metersPerMile) / max(totalMeters, 1)) }
        }
        let scale = route.eta / rawTotal
        // The steps cover `stepMeters`; map the route's own length onto them.
        let fit = stepMeters / totalMeters
        return miles.map { mile in
            var left = mile * metersPerMile * fit
            var seconds = 0.0
            for (length, time) in zip(lengths, raw) {
                if left <= length {
                    seconds += time * (left / length)
                    break
                }
                left -= length
                seconds += time
            }
            return start + seconds * scale
        }
    }

    /// Points on the road from mile `a` to mile `b`, ends included.
    static func roadPath(route: PlannedRoute, from a: Double, to b: Double) -> [CLLocationCoordinate2D] {
        let n = Int(min(80, max(1, (b - a).rounded(.up))))
        return (0...n).compactMap { i in
            route.point(atMile: a + (b - a) * Double(i) / Double(n))?.coordinate
        }
    }
}
