// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! The rest clock (D4). Cars and trucks take a break at two hours of
//! driving (cars also at 100 miles); trucks add the federal hard rules
//! (30 minutes after 8 h, 11 h driving, a 14 h window).

pub const BREAK_INTERVAL_S: f64 = 7_200.0;
pub const CAR_BREAK_MILES: f64 = 100.0;
pub const TRUCK_BREAK_S: f64 = 28_800.0;
pub const TRUCK_DRIVING_S: f64 = 39_600.0;
pub const TRUCK_WINDOW_S: f64 = 50_400.0;
pub const TRUCK_BREAK_RESET_S: f64 = 1_800.0;
pub const CAR_TOO_LONG_WARN_S: f64 = 34_200.0;
pub const CAR_TOO_LONG_HARD_S: f64 = 36_000.0;
/// Off the road this long and a car's day starts over.
pub const CAR_RESET_REST_S: f64 = 28_800.0;
pub const WARN_FRACTION: f64 = 0.75;
/// A truck is warned this long before its 11 h or 14 h limit.
pub const TRUCK_TOO_LONG_WARN_S: f64 = 1_800.0;

fn pos(x: f64) -> f64 {
    if x.is_finite() && x > 0.0 {
        x
    } else {
        0.0
    }
}

/// Inputs: vehicle (0 car, 1 truck), driving s since last break, miles since
/// last break, driving s since 10 h off, s since the window opened, on-road
/// s today, slider interval s. Output: `[phase 0 ok/1 warn/2 due, binding
/// rule 1 interval/2 miles/3 eight hours/4 eleven/5 window, seconds to due,
/// miles to due (NaN for a truck), too long 0/1/2]`.
#[must_use]
pub fn evaluate(inp: &[f64]) -> Vec<f64> {
    if inp.len() < 7 {
        return vec![0.0, 1.0, f64::NAN, f64::NAN, 0.0];
    }
    let truck = inp[0] >= 0.5;
    let (drive, miles, off10, window, road) = (
        pos(inp[1]),
        pos(inp[2]),
        pos(inp[3]),
        pos(inp[4]),
        pos(inp[5]),
    );
    let slider = if inp[6].is_finite() && inp[6] > 0.0 {
        inp[6]
    } else {
        BREAK_INTERVAL_S
    };
    let interval = slider.min(BREAK_INTERVAL_S);
    // (rule, elapsed, limit, is_time)
    let mut rules: Vec<(f64, f64, f64, bool)> = vec![(1.0, drive, interval, true)];
    if truck {
        rules.push((3.0, drive, TRUCK_BREAK_S, true));
        rules.push((4.0, off10, TRUCK_DRIVING_S, true));
        rules.push((5.0, window, TRUCK_WINDOW_S, true));
    } else {
        rules.push((2.0, miles, CAR_BREAK_MILES, false));
    }
    let mut best = (1.0, -1.0);
    let mut secs = f64::INFINITY;
    for (rule, elapsed, limit, time) in &rules {
        let ratio = elapsed / limit;
        if ratio > best.1 {
            best = (*rule, ratio);
        }
        if *time {
            secs = secs.min((limit - elapsed).max(0.0));
        }
    }
    let phase = if best.1 >= 1.0 {
        2.0
    } else if best.1 >= WARN_FRACTION {
        1.0
    } else {
        0.0
    };
    let miles_to = if truck {
        f64::NAN
    } else {
        (CAR_BREAK_MILES - miles).max(0.0)
    };
    let too_long = if truck {
        if off10 >= TRUCK_DRIVING_S || window >= TRUCK_WINDOW_S {
            2.0
        } else if off10 >= TRUCK_DRIVING_S - TRUCK_TOO_LONG_WARN_S
            || window >= TRUCK_WINDOW_S - TRUCK_TOO_LONG_WARN_S
        {
            1.0
        } else {
            0.0
        }
    } else if road >= CAR_TOO_LONG_HARD_S {
        2.0
    } else if road >= CAR_TOO_LONG_WARN_S {
        1.0
    } else {
        0.0
    };
    vec![phase, best.0, secs, miles_to, too_long]
}

const METERS_PER_MILE: f64 = 1_609.344;
/// Trip paces outside walking speed to well past any road limit are not
/// believed (metres per second).
const PACE_MIN_MPS: f64 = 1.0;
const PACE_MAX_MPS: f64 = 45.0;

/// The miles in "Rest in X mi" (owner, W11: the window counts miles, the
/// round icon counts minutes). A truck's rules are all hours, and a car's
/// two-hour rule can come before its 100 miles, so the time left is turned
/// into miles at the trip's own pace (its length over its expected time).
/// The answer is the nearer of that and the miles rule; NaN when neither
/// is known, so the window falls back to minutes instead of guessing.
#[must_use]
pub fn miles_shown(
    secs_to_due: f64,
    miles_to_due: f64,
    trip_meters: f64,
    trip_seconds: f64,
) -> f64 {
    let pace = trip_meters / trip_seconds;
    let by_time = if secs_to_due.is_finite()
        && secs_to_due >= 0.0
        && pace.is_finite()
        && (PACE_MIN_MPS..=PACE_MAX_MPS).contains(&pace)
    {
        secs_to_due * pace / METERS_PER_MILE
    } else {
        f64::NAN
    };
    let by_miles = if miles_to_due.is_finite() && miles_to_due >= 0.0 {
        miles_to_due
    } else {
        f64::NAN
    };
    // `f64::min` answers the other number when one is NaN.
    by_time.min(by_miles)
}
