// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! Fuel lines (P9) and the line-crossed check (D1). The yellow line is at a
//! third of a full tank left, the red line at a tenth; after each stop the
//! next leg restarts at a full tank.

pub const YELLOW: f64 = 1.0 / 3.0;
pub const RED: f64 = 1.0 / 10.0;
/// How much of a traffic delay is burned idling, as a share of moving burn.
/// Reuses the idle-burn constant of `VehicleProfile.fuelFractionAfter`.
pub const TRAFFIC_IDLE_RATIO: f64 = 0.4;

pub const STATUS_COVERED: f64 = 0.0;
pub const STATUS_SHORT: f64 = 1.0;
pub const STATUS_UNKNOWN: f64 = 2.0;

fn good(x: f64) -> bool {
    x.is_finite() && x > 0.0
}

/// Miles the tank reaches now, after the reserve. Slots: tank (gal or kWh),
/// level 0..1 (NaN = full), maker range, maker highway economy, city
/// economy, learned factor (NaN = 1), highway share 0..1, traffic loss
/// 0..1, reserve miles. NaN when no range can be worked out.
#[must_use]
pub fn range_miles(inp: &[f64]) -> f64 {
    if inp.len() < 9 {
        return f64::NAN;
    }
    let level = if inp[1].is_nan() {
        1.0
    } else {
        inp[1].clamp(0.0, 1.0)
    };
    let learned = if good(inp[5]) { inp[5] } else { 1.0 };
    let loss = if inp[7].is_nan() {
        0.0
    } else {
        inp[7].clamp(0.0, 0.95)
    };
    let share = if inp[6].is_nan() {
        0.7
    } else {
        inp[6].clamp(0.0, 1.0)
    };
    let reserve = if inp[8].is_finite() {
        inp[8].max(0.0)
    } else {
        0.0
    };
    let full = if good(inp[0]) && good(inp[3]) && good(inp[4]) {
        let blended = 1.0 / (share / inp[3] + (1.0 - share) / inp[4]);
        inp[0] * blended
    } else if good(inp[2]) {
        inp[2]
    } else {
        return f64::NAN;
    };
    (level * full * learned * (1.0 - loss) - reserve).max(0.0)
}

/// `[status, shortfall_miles, count, (mile, colour 0 yellow/1 red, leg) x count]`.
#[must_use]
pub fn points(
    trip_miles: f64,
    dest_to_station_miles: f64,
    full_range: f64,
    cur_range: f64,
    stops: &[f64],
) -> Vec<f64> {
    if !good(full_range) || !good(trip_miles) || !cur_range.is_finite() {
        return vec![STATUS_UNKNOWN, 0.0, 0.0];
    }
    let beyond = if dest_to_station_miles.is_finite() {
        dest_to_station_miles.max(0.0)
    } else {
        0.0
    };
    let needed = trip_miles + beyond;
    let mut marks: Vec<f64> = stops
        .iter()
        .copied()
        .filter(|m| m.is_finite() && *m > 0.0 && *m < trip_miles)
        .collect();
    marks.sort_by(|a, b| a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Equal));
    let mut out: Vec<f64> = Vec::new();
    let mut status = STATUS_COVERED;
    let mut shortfall = 0.0;
    let mut start = 0.0;
    let mut range = cur_range.max(0.0);
    let mut leg = 0.0;
    let mut idx = 0;
    loop {
        let red = start + range - full_range * RED;
        let end_reach = start + range;
        let next_stop = marks.get(idx).copied();
        let boundary = match next_stop {
            Some(m) if m <= red => m,
            Some(m) => {
                status = STATUS_SHORT;
                shortfall = (m - end_reach).max(0.0);
                m
            }
            None => {
                if end_reach < needed {
                    status = STATUS_SHORT;
                    shortfall = needed - end_reach;
                }
                trip_miles
            }
        };
        for (frac, colour) in [(YELLOW, 0.0), (RED, 1.0)] {
            let at = start + range - full_range * frac;
            if at > start && at < boundary {
                out.extend_from_slice(&[at, colour, leg]);
            }
        }
        match next_stop {
            Some(m) if status == STATUS_COVERED => {
                start = m;
                range = full_range;
                leg += 1.0;
                idx += 1;
            }
            _ => break,
        }
    }
    let mut result = vec![status, shortfall, (out.len() / 3) as f64];
    result.extend(out);
    result
}

/// Index of the first unhandled line crossed between the two miles, or -1.
#[must_use]
pub fn crossed(prev_mile: f64, cur_mile: f64, marks: &[f64], handled: &[f64]) -> i64 {
    for (i, m) in marks.iter().enumerate() {
        let done = handled.get(i).is_some_and(|h| *h != 0.0);
        if !done && *m > prev_mile && *m <= cur_mile {
            return i as i64;
        }
    }
    -1
}

/// Miles from the end of the trip to the nearest fuel station. `stations`
/// is `(miles along, miles off the road)` pairs; a pair that is not a number
/// is skipped. No stations gives 0: nothing is guessed.
#[must_use]
pub fn miles_past_end(trip_miles: f64, stations: &[f64]) -> f64 {
    stations
        .chunks_exact(2)
        .filter(|s| s[0].is_finite() && s[1].is_finite())
        .map(|s| (trip_miles - s[0]).max(0.0) + s[1].max(0.0))
        .fold(None, |best: Option<f64>, d| {
            Some(best.map_or(d, |b| b.min(d)))
        })
        .unwrap_or(0.0)
}
