// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! Electric: was it charged while it sat at home (D2). Asks only when the
//! charge cannot be read and the car sat at Home for more than six hours.

pub const HOME_DWELL_ASK_S: f64 = 21_600.0;
pub const HOME_RADIUS_M: f64 = 150.0;
/// The level a "yes" sets, at least. A higher guess would be unsafe.
pub const CHARGED_LEVEL: f64 = 0.80;

/// 1 to ask: an electric car, charge unreadable, dwell strictly over the
/// limit, not yet asked for this departure.
#[must_use]
pub fn should_ask(is_ev: bool, readable: bool, home_dwell_s: f64, asked: bool) -> bool {
    is_ev && !readable && !asked && home_dwell_s > HOME_DWELL_ASK_S
}

/// Seconds at Home: 0 unless the car was at Home on arrival and is now.
#[must_use]
pub fn dwell(arrived_home_at: f64, now: f64, at_home_now: bool) -> f64 {
    if !at_home_now || arrived_home_at.is_nan() || now.is_nan() || now <= arrived_home_at {
        return 0.0;
    }
    now - arrived_home_at
}

/// The level after a "yes": never lower than what was there.
#[must_use]
pub fn level_after_yes(current: f64) -> f64 {
    if current.is_nan() {
        CHARGED_LEVEL
    } else {
        current.max(CHARGED_LEVEL)
    }
}
