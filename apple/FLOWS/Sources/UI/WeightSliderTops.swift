// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import FlowsBridge
import Foundation

extension AppModel {
    /// Right end of the vehicle weight sliders (Limits card and Towing card):
    /// 40,000 lb, or past the vehicle's own rating so its red line, which
    /// stops at that rating, is never off the end. The rule is in Rust.
    var vehicleWeightSliderTop: Double {
        let r = towingRatings
        return flows_trip_vehicle_weight_slider_top(
            40000, r.gvwrLbs ?? 0, r.gvwrLbs != nil, 0, false)
    }

    /// Right end of the towing (trailer) weight sliders: 45,000 lb, or past
    /// the tow capacity and the combined rating, since the trailer may take
    /// all the combined rating the vehicle leaves.
    var trailerWeightSliderTop: Double {
        let r = towingRatings
        return flows_trip_vehicle_weight_slider_top(
            45000, r.towCapacityLbs ?? 0, r.towCapacityLbs != nil,
            r.effectiveGCWR ?? 0, r.effectiveGCWR != nil)
    }
}
