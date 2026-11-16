// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import FlowsBridge
import Foundation

/// What the drive log says right now (D4). Seconds and miles since the last
/// break, the last long rest, and when the day's window opened.
struct DriveLogSummary: Equatable, Sendable {
    var isTruck: Bool
    var drivingSecondsSinceBreak: Double
    var milesSinceBreak: Double
    var drivingSecondsSinceTenHoursOff: Double
    var secondsSinceWindowOpened: Double
    var onRoadSecondsToday: Double
    /// The driver's own break interval (the slider), in seconds.
    var sliderIntervalSeconds: Double
}

/// Where the driver stands against the rest rules.
struct RestState: Equatable, Sendable {
    enum Phase: Equatable, Sendable { case ok, warn, due }
    enum TooLong: Equatable, Sendable { case none, warn, hard }

    var phase: Phase
    var minutesToRest: Int?
    var milesToRest: Double?
    var tooLong: TooLong

    static let rested = RestState(phase: .ok, minutesToRest: nil, milesToRest: nil, tooLong: .none)
}

/// The rest rules live in rust/flows-core/src/rest_clock.rs.
enum RestClock {
    /// `tripMeters` over `tripSeconds` is the trip's own pace; with it the
    /// time left reads as miles ("Rest in X mi") for trucks too.
    static func evaluate(
        _ log: DriveLogSummary, tripMeters: Double = .nan, tripSeconds: Double = .nan
    ) -> RestState {
        let inputs: [Double] = [
            log.isTruck ? 1 : 0, log.drivingSecondsSinceBreak, log.milesSinceBreak,
            log.drivingSecondsSinceTenHoursOff, log.secondsSinceWindowOpened,
            log.onRoadSecondsToday, log.sliderIntervalSeconds,
        ]
        let out = Array(inputs.lent { flows_rest_evaluate($0) })
        guard out.count >= 5 else { return .rested }
        let phase: RestState.Phase = out[0] >= 2 ? .due : out[0] >= 1 ? .warn : .ok
        let tooLong: RestState.TooLong = out[4] >= 2 ? .hard : out[4] >= 1 ? .warn : .none
        let miles = flows_rest_miles_shown(out[2], out[3], tripMeters, tripSeconds)
        return RestState(
            phase: phase,
            minutesToRest: out[2].isFinite ? Int((max(0, out[2]) / 60).rounded(.up)) : nil,
            milesToRest: miles.isFinite ? max(0, miles) : nil,
            tooLong: tooLong)
    }
}
