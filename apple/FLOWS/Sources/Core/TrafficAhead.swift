// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import FlowsBridge
import Foundation

/// The short notice that a jam is ahead (D3). Shown five seconds.
struct TrafficAheadPrompt: Equatable, Sendable {
    let text: String
    let jamMph: Double
    let delayMinutes: Int
    /// Minutes until the road clears, when it is known.
    let clearMinutes: Int?
    var visibleSeconds: Double { 5 }
}

/// Jam, clear-time and road-choice rules (rust/flows-core/src/traffic_ahead.rs).
enum TrafficAhead {
    /// Speed in the jam and minutes lost, from the time MapKit expects the
    /// road ahead to take against its typical time. nil when there is no
    /// jam worth saying. `learnedDelaySeconds` is what this road usually
    /// loses at this hour (0 when nothing is learned).
    static func jam(
        expectedSeconds: Double, typicalSeconds: Double, routeMeters: Double,
        learnedDelaySeconds: Double = 0
    ) -> (mph: Double, delayMinutes: Double)? {
        let v = Array(
            flows_traffic_jam(expectedSeconds, typicalSeconds, routeMeters, learnedDelaySeconds))
        guard v.count >= 2, v[0].isFinite, v[1].isFinite, v[1] > 0 else { return nil }
        return (v[0], v[1])
    }

    /// Minutes until the jam is under a quarter of its size, from the predicted
    /// delay (seconds) at 0, 15, 30 .. 120 minutes from now. nil when it does not clear.
    static func clearMinutes(predictedDelaysSeconds: [Double]) -> Double? {
        guard !predictedDelaysSeconds.isEmpty else { return nil }
        let m = predictedDelaysSeconds.lent { flows_traffic_clear_minutes($0) }
        return m.isFinite && m >= 0 ? m : nil
    }

    enum Choice: Equatable, Sendable {
        case stay, goAround
    }

    /// Stay in the jam, or offer the way around.
    static func choose(
        throughSeconds: Double, aroundSeconds: Double, aroundLegal: Bool,
        clearSeconds: Double?, toJamSeconds: Double, minSaveSeconds: Double
    ) -> Choice {
        flows_traffic_choose(
            throughSeconds, aroundSeconds, aroundLegal, clearSeconds ?? .nan, toJamSeconds,
            minSaveSeconds) == 1 ? .goAround : .stay
    }

    /// Minutes from now until the slowdown starts, read from the probed
    /// stretch: `distances` are metres ahead (ascending), `expectedSeconds`
    /// what the map expects the drive to each of them to take now, and
    /// `typicalSecondsPerMeter` the same road with no jam. The jam starts at
    /// the first leg that runs well under its usual speed (at least a quarter
    /// longer and at least 90 seconds lost); the answer is the time to the
    /// start of that leg. nil when no leg shows it: the start cannot be
    /// placed, so FLOWS is not sure enough to say (D3).
    static func minutesToJam(
        distances: [Double], expectedSeconds: [Double], typicalSecondsPerMeter: Double
    ) -> Double? {
        guard distances.count == expectedSeconds.count, typicalSecondsPerMeter > 0 else {
            return nil
        }
        var lastMeters = 0.0
        var lastSeconds = 0.0
        for (meters, seconds) in zip(distances, expectedSeconds) {
            guard meters > lastMeters, seconds.isFinite, seconds >= lastSeconds else { return nil }
            let usual = (meters - lastMeters) * typicalSecondsPerMeter
            let took = seconds - lastSeconds
            if took >= usual * 1.25, took - usual >= 90 {
                return lastSeconds / 60
            }
            lastMeters = meters
            lastSeconds = seconds
        }
        return nil
    }

    /// "a" or "an" before a spoken number: eight, eleven, eighteen and the
    /// eighties and eight hundreds take "an".
    private static func article(for n: Int) -> String {
        n == 11 || n == 18 || String(n).hasPrefix("8") ? "an" : "a"
    }

    /// The notice, in the plan's words (D3). The jam's start and speed are
    /// estimates, so each figure says "about".
    static func prompt(
        mph: Double, delayMinutes: Double, clearMinutes: Double?, toJamMinutes: Double
    ) -> TrafficAheadPrompt {
        let delay = max(1, Int(delayMinutes.rounded()))
        let clear = clearMinutes.map { max(1, Int($0.rounded())) }
        let toJam = max(1, Int(toJamMinutes.rounded()))
        let speed = max(1, Int(mph.rounded()))
        let text =
            "Traffic up ahead, expect to slow down in about \(toJam) minute\(toJam == 1 ? "" : "s") "
            + "to about \(speed) miles per hour and about \(article(for: delay)) \(delay) minute delay. "
            + "If a faster route appears, I will automatically re-route you to it."
        return TrafficAheadPrompt(
            text: text, jamMph: mph, delayMinutes: delay, clearMinutes: clear)
    }
}
