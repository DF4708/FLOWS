// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import Foundation

extension LaneTiming {
    /// The side the lane box lights for an instruction. A named side wins.
    /// "Take exit 73A" names none, and the exit rule the lane reminders use
    /// applies: a right exit, unless the road's tagged lanes reach only the
    /// left (the same words as `LaneReminderTracker.update`). Before this
    /// the box read such an exit as no side and lit the through lanes.
    static func laneSide(
        instruction: String, lanes: [LaneData.Lane], speedMps: Double
    ) -> ManeuverSymbol.Side {
        let named = ManeuverSymbol.side(of: instruction)
        if named != .none { return named }
        let (kind, side) = kindAndSide(instruction: instruction, speedMps: speedMps)
        guard kind == .exit else { return .none }
        guard !lanes.isEmpty else { return side }
        let right = LaneData.recommended(lanes: lanes, maneuver: .right)
        let left = LaneData.recommended(lanes: lanes, maneuver: .left)
        if right.isEmpty, !left.isEmpty {
            return sideFromLanes(recommended: left, total: lanes.count)
        }
        return side
    }
}
