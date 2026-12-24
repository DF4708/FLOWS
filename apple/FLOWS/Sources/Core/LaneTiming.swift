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

/// When to remind the driver to move over for the next exit or turn (owner,
/// 2026-11-17): start moving two miles before a highway exit and be in the
/// lane for the last mile; where exits come closer together, both shrink
/// with the mean gap between them. The rule is Rust's (flows-core,
/// lane_timing.rs); this is its Swift face.
///
/// FLOWS never sends a driver to a fast lane. A reminder names the side of
/// the next exit or turn, and nothing is said when the side is not known.
enum LaneTiming {
    /// Which rule times the reminder.
    enum Kind: Int64 {
        case none = 0
        case exit = 1
        case turn = 2
    }

    /// "Start moving over", then "be in the lane".
    enum Phase: Int64, Comparable {
        case none = 0
        case move = 1
        case inLane = 2
        static func < (a: Phase, b: Phase) -> Bool { a.rawValue < b.rawValue }
    }

    /// The road ahead exits are counted over: four miles.
    static let lookAheadMeters = 4 * 1_609.344
    /// Past the exit's own point a junction still counts as the driver's.
    static let ownExitSlackMeters = 60.0

    static func kindAndSide(instruction: String, speedMps: Double) -> (kind: Kind, side: ManeuverSymbol.Side) {
        guard !instruction.isEmpty else { return (.none, .none) }
        let code = flows_lane_kind_side(instruction, speedMps)
        return (Kind(rawValue: code / 4) ?? .none, side(code: code % 4))
    }

    /// The side the lit lanes of a tagged road sit on.
    static func sideFromLanes(recommended: Set<Int>, total: Int) -> ManeuverSymbol.Side {
        guard !recommended.isEmpty else { return .none }
        let lit = recommended.sorted().map { Int64($0) }
        return side(code: lit.lent { flows_lane_side_from_lanes($0, Int64(total)) })
    }

    /// How far out to start moving over, and how far out to be in the lane.
    /// `gapMeters` is the mean gap between exits (0: not known).
    static func distances(
        kind: Kind, speedMps: Double, gapMeters: Double, lanes: Int
    ) -> (start: Double, inLane: Double) {
        let d = Array(flows_lane_distances(kind.rawValue, speedMps, gapMeters, Int64(lanes)))
        return d.count == 2 ? (d[0], d[1]) : (0, 0)
    }

    static func phase(distance: Double, start: Double, inLane: Double) -> Phase {
        Phase(rawValue: flows_lane_phase(distance, start, inLane)) ?? .none
    }

    /// The mean gap between exits on the road from the car to the driver's
    /// own exit; 0 when it is not known.
    static func meanGap(exits: Int, stretchMeters: Double) -> Double {
        flows_lane_mean_gap(Int64(exits), stretchMeters)
    }

    /// The exits of this road within `withinMeters` along `route` (from the
    /// car on): the junctions that sit on the route's own line.
    static func exitsAhead(
        route: [CLLocationCoordinate2D], junctions: [CLLocationCoordinate2D], withinMeters: Double
    ) -> Int {
        guard route.count >= 2, !junctions.isEmpty else { return 0 }
        let road = route.flatMap { [$0.latitude, $0.longitude] }
        let nodes = junctions.flatMap { [$0.latitude, $0.longitude] }
        return road.lent { r in
            nodes.lent { n in Int(flows_lane_exits_ahead(r, n, withinMeters)) }
        }
    }

    /// The reminder's words, shown and spoken; nil when there is none.
    static func line(phase: Phase, side: ManeuverSymbol.Side, kind: Kind) -> String? {
        let text = flows_lane_line(phase.rawValue, Int64(side.rustCode), kind.rawValue).text
        return text == "-" || text.isEmpty ? nil : text
    }

    private static func side(code: Int64) -> ManeuverSymbol.Side {
        ManeuverSymbol.Side(rustCode: UInt8(clamping: code))
    }
}

/// The lane reminder through one drive: which phase the current maneuver is
/// in, and whether the gap between exits has been measured for it. A value
/// type with no clock and no network, so the rules can be tested; AppModel
/// feeds it each fix and hands it the exit count when that arrives.
struct LaneReminderTracker {
    struct Reminder: Equatable {
        let step: Int
        let phase: LaneTiming.Phase
        let text: String
    }

    private var step = -1
    private var phase: LaneTiming.Phase = .none
    private var isExit = false
    /// The mean gap between exits for this maneuver; nil until measured (or
    /// until the lookup has failed, which settles it at 0: not known).
    private var gapMeters: Double?

    mutating func reset() { self = LaneReminderTracker() }

    /// Whether the exits ahead of this maneuver still need counting: a
    /// highway exit inside the look-ahead whose gap is not settled.
    func needsExits(step: Int) -> Bool {
        step == self.step && isExit && gapMeters == nil
    }

    /// The exit count came back (`exits` on `stretchMeters` of road), or the
    /// lookup failed (`exits` nil): the default distances then stand.
    mutating func settle(step: Int, exits: Int?, stretchMeters: Double) {
        guard step == self.step, gapMeters == nil else { return }
        gapMeters = exits.map { LaneTiming.meanGap(exits: $0, stretchMeters: stretchMeters) } ?? 0
    }

    /// One fix. The reminder to show now, nil for none. Within a maneuver
    /// the phase only moves forward, so a slow stretch cannot take "be in
    /// the lane" back to "start moving".
    mutating func update(
        step: Int, instruction: String, distance: Double, speedMps: Double,
        lanes: [LaneData.Lane]
    ) -> Reminder? {
        if step != self.step {
            self = LaneReminderTracker()
            self.step = step
        }
        var (kind, side) = LaneTiming.kindAndSide(instruction: instruction, speedMps: speedMps)
        // A fork read as a highway one stays one through a slow stretch.
        if kind == .exit, distance <= LaneTiming.lookAheadMeters { isExit = true }
        if isExit, kind == .turn { kind = .exit }
        guard kind != .none else { return nil }
        // "Take exit 5" names no side and is taken as a right exit. Where the
        // road's own lanes are tagged and say otherwise, they win; where they
        // do not say, nothing is said.
        if kind == .exit, !lanes.isEmpty, ManeuverSymbol.side(of: instruction) == .none {
            let right = LaneData.recommended(lanes: lanes, maneuver: .right)
            let left = LaneData.recommended(lanes: lanes, maneuver: .left)
            if right.isEmpty, !left.isEmpty {
                side = LaneTiming.sideFromLanes(recommended: left, total: lanes.count)
            }
        }
        // An exit waits for its gap: in a city the default two miles would
        // speak many exits too soon.
        if kind == .exit, gapMeters == nil { return nil }
        let (start, inLane) = LaneTiming.distances(
            kind: kind, speedMps: speedMps, gapMeters: gapMeters ?? 0, lanes: lanes.count)
        phase = max(phase, LaneTiming.phase(distance: distance, start: start, inLane: inLane))
        guard let text = LaneTiming.line(phase: phase, side: side, kind: kind) else { return nil }
        return Reminder(step: step, phase: phase, text: text)
    }
}

/// The lit lane arrow's slow green wave while the driver should be moving
/// over (owner, 2026-11-17): light green to dark green and back, passing
/// through the solid green in between. When the wave has to stop it runs on
/// to the next moment it equals the solid green, so the change is not seen.
enum LanePulse {
    /// One full wave, light to dark and back.
    static let period = 2.4

    /// -1 (darkest) ... 0 (the solid green) ... 1 (lightest) at `time`.
    static func level(at time: Double) -> Double {
        sin(2 * Double.pi * time / period)
    }

    /// The first moment at or after `time` the wave equals the solid green.
    static func settleTime(after time: Double) -> Double {
        let half = period / 2
        return (time / half).rounded(.up) * half
    }

    /// The level to draw: the wave while `moving`, the wave until `settleAt`
    /// after it stopped, then the solid green.
    static func drawnLevel(at time: Double, moving: Bool, settleAt: Double?) -> Double {
        if moving { return level(at: time) }
        if let settleAt, time < settleAt { return level(at: time) }
        return 0
    }
}
