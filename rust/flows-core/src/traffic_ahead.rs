// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! Traffic ahead (D3): how bad the jam is, when it clears, and whether the
//! way around is worth offering.

pub const CLEAR_FRACTION: f64 = 0.25;
pub const CLEAR_STEP_MIN: f64 = 15.0;
pub const CLEAR_CAP_MIN: f64 = 120.0;
const MPS_PER_MPH: f64 = 0.44704;

/// `[jam_mph, delay_min]`, NaN when unknown. Free speed is the route over
/// its typical time; the jam speed is that over the slowdown. With no delay
/// from the router the learned one is used.
#[must_use]
pub fn jam(expected_s: f64, typical_s: f64, route_m: f64, learned_delay_s: f64) -> Vec<f64> {
    let positive = |x: f64| x.is_finite() && x > 0.0;
    if !positive(typical_s) || !positive(expected_s) || !positive(route_m) {
        return vec![
            f64::NAN,
            if learned_delay_s > 0.0 {
                learned_delay_s / 60.0
            } else {
                f64::NAN
            },
        ];
    }
    let free = route_m / typical_s;
    let mph = free / (expected_s / typical_s) / MPS_PER_MPH;
    let mut delay = expected_s - typical_s;
    if delay <= 0.0 && learned_delay_s > 0.0 {
        delay = learned_delay_s;
    }
    vec![mph, delay.max(0.0) / 60.0]
}

/// Minutes until the jam is under a quarter of its size, from predicted
/// delays at 0, 15, 30 .. 120 minutes; NaN when it does not clear.
#[must_use]
pub fn clear_minutes(delays: &[f64]) -> f64 {
    let Some(&now) = delays.first() else {
        return f64::NAN;
    };
    if now.is_nan() || now <= 0.0 {
        return 0.0;
    }
    for (i, d) in delays.iter().enumerate().skip(1) {
        let at = i as f64 * CLEAR_STEP_MIN;
        if at > CLEAR_CAP_MIN {
            break;
        }
        if *d < now * CLEAR_FRACTION {
            return at;
        }
    }
    f64::NAN
}

/// 0 stay, 1 offer the way around. A jam that clears before we reach it
/// counts as nothing; the way around must be legal and faster by the policy's minimum saving.
#[must_use]
pub fn choose(
    through_s: f64,
    around_s: f64,
    around_legal: bool,
    clear_s: f64,
    to_jam_s: f64,
    min_save_s: f64,
) -> i64 {
    if !around_legal || through_s.is_nan() || around_s.is_nan() {
        return 0;
    }
    let cleared = !clear_s.is_nan() && !to_jam_s.is_nan() && clear_s < to_jam_s;
    if cleared {
        return 0;
    }
    i64::from(around_s + min_save_s.max(0.0) < through_s)
}
