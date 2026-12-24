// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! Three legal drive routes (T3), the always-on traffic rule (P2), the draw
//! order (T2) and the point at a mile (P9). Pure; Swift owns the requests.

use crate::geo;
use crate::vehicle_policy::{passes_clearances, passes_grade, passes_weight_limits};

pub const WANT: i64 = 3;
pub const MAX_EXTRA: i64 = 6;
pub const SHOW_CAP: i64 = 5;
/// Consecutive detour requests that added nothing before the search stops.
pub const DRY_STREAK_STOP: i64 = 3;
pub const TRAFFIC_ALLOWANCE: f64 = 0.3;
pub const VIA_OFFSETS: [f64; 3] = [0.08, 0.15, 0.25];
pub const VIA_CAP_M: f64 = 80_000.0;
pub const FACT_SLOTS: usize = 8;
pub const LIMIT_SLOTS: usize = 6;
const METERS_PER_MILE: f64 = 1_609.344;

fn opt(x: f64) -> Option<f64> {
    (!x.is_nan()).then_some(x)
}

/// The old `RouteFilter.avoidsTraffic`, bit for bit: a route fails only when
/// its ratio is more than the allowance above the calmest route of the same
/// road kind among `ratios`/`highways` (the calmest of each kind passes).
#[must_use]
pub fn keeps_traffic(ratios: &[f64], highways: &[f64], idx: usize) -> bool {
    let (Some(&ratio), Some(&hw)) = (ratios.get(idx), highways.get(idx)) else {
        return true;
    };
    let kind = hw != 0.0;
    let mut calmest: Option<f64> = None;
    for (r, h) in ratios.iter().zip(highways.iter()) {
        if (*h != 0.0) == kind {
            calmest = Some(match calmest {
                Some(m) if m <= *r => m,
                _ => *r,
            });
        }
    }
    let calmest = calmest.unwrap_or(ratio);
    ratio <= calmest.min(ratio) + TRAFFIC_ALLOWANCE
}

/// 1.0 / 0.0 per route. `facts` is `FACT_SLOTS` per route: min clearance m,
/// max grade %, min weight limit lbs (NaN = unknown, which never excludes),
/// has highways, has tolls, congestion ratio, eta s, distance m. `limits` is
/// `LIMIT_SLOTS`: rig height m, clearance margin m, rig weight lbs (NaN or
/// 0 = none), max grade %, avoid highways, reserved.
#[must_use]
pub fn legal(facts: &[f64], n: usize, limits: &[f64]) -> Vec<f64> {
    if limits.len() < LIMIT_SLOTS || facts.len() < n.saturating_mul(FACT_SLOTS) {
        return vec![0.0; n];
    }
    let ratios: Vec<f64> = (0..n).map(|i| facts[i * FACT_SLOTS + 5]).collect();
    let highways: Vec<f64> = (0..n).map(|i| facts[i * FACT_SLOTS + 3]).collect();
    (0..n)
        .map(|i| {
            let f = &facts[i * FACT_SLOTS..(i + 1) * FACT_SLOTS];
            let clear = opt(f[0]);
            let ok_clear = passes_clearances(
                limits[0],
                limits[1],
                clear.as_ref().map(std::slice::from_ref),
            );
            let ok_grade = passes_grade(limits[3], opt(f[1]));
            let weight = opt(f[2]);
            let ok_weight =
                passes_weight_limits(opt(limits[2]), weight.as_ref().map(std::slice::from_ref));
            let ok_hw = limits[4] == 0.0 || f[3] == 0.0;
            let ok =
                ok_clear && ok_grade && ok_weight && ok_hw && keeps_traffic(&ratios, &highways, i);
            if ok {
                1.0
            } else {
                0.0
            }
        })
        .collect()
}

/// 0 enough, 1 try the next request flavour, 2 try a detour, 100 stop
/// (searched out), 101 stop (budget spent).
#[must_use]
pub fn next(legal_count: i64, extra_used: i64, flavours_left: i64, dry_streak: i64) -> i64 {
    if legal_count >= WANT {
        0
    } else if flavours_left > 0 {
        1
    } else if extra_used >= MAX_EXTRA {
        101
    } else if dry_streak >= DRY_STREAK_STOP {
        100
    } else {
        2
    }
}

/// One via point `(lat, lon)`: the middle of the trip pushed sideways by 8,
/// 15 or 25 percent of its length (never over 80 km), alternating sides.
#[must_use]
pub fn via(
    from_lat: f64,
    from_lon: f64,
    to_lat: f64,
    to_lon: f64,
    attempt: i64,
    seed: u64,
) -> Vec<f64> {
    let len = geo::meters(from_lat, from_lon, to_lat, to_lon);
    let step = usize::try_from(attempt.max(0)).unwrap_or(0);
    let frac = VIA_OFFSETS[step % VIA_OFFSETS.len()];
    let push = (len * frac).min(VIA_CAP_M);
    let flip = (u64::try_from(step).unwrap_or(0).wrapping_add(seed)) % 2 == 0;
    let b = geo::bearing_degrees(from_lat, from_lon, to_lat, to_lon);
    let theta = (b + if flip { 90.0 } else { -90.0 }).to_radians();
    let mid_lat = (from_lat + to_lat) / 2.0;
    let mid_lon = (from_lon + to_lon) / 2.0;
    let dlat = push * theta.cos() / geo::METERS_PER_DEGREE;
    let dlon = push * theta.sin() / (geo::METERS_PER_DEGREE * mid_lat.to_radians().cos().max(1e-6));
    vec![mid_lat + dlat, mid_lon + dlon]
}

/// The most detours the wind search asks for.
pub const WIND_TRIES: i64 = 4;
/// How far past the edge of the windy stretch the first two tries go.
pub const WIND_NEAR_M: f64 = 40_000.0;
/// How far past it the last two go.
pub const WIND_FAR_M: f64 = 80_000.0;
/// The most of the trip's length a wind detour point may sit to the side.
pub const WIND_CAP_FRAC: f64 = 0.6;

/// One via point `(lat, lon)` beside the windy stretch of a road: the
/// centre of the windy check points (`windy`, flat lat, lon pairs in driving
/// order) pushed sideways of the trip's heading, left then right. Tries 0
/// and 1 clear the stretch by half its length plus 40 km; tries 2 and 3 by
/// its whole length plus 80 km; never more than 0.6 of the trip. NaNs when
/// there is no windy point, the try is past the last, or a number is not
/// finite: no point is better than a wild one.
#[must_use]
pub fn wind_via(
    from_lat: f64,
    from_lon: f64,
    to_lat: f64,
    to_lon: f64,
    windy: &[f64],
    attempt: i64,
) -> Vec<f64> {
    let none = vec![f64::NAN, f64::NAN];
    let n = windy.len() / 2;
    let finite = [from_lat, from_lon, to_lat, to_lon]
        .iter()
        .chain(windy)
        .all(|v| v.is_finite());
    if n == 0 || !windy.len().is_multiple_of(2) || !finite || !(0..WIND_TRIES).contains(&attempt) {
        return none;
    }
    let len = geo::meters(from_lat, from_lon, to_lat, to_lon);
    if len <= 0.0 {
        return none;
    }
    #[allow(clippy::cast_precision_loss)]
    let count = n as f64;
    let mid_lat = windy.iter().step_by(2).sum::<f64>() / count;
    let mid_lon = windy.iter().skip(1).step_by(2).sum::<f64>() / count;
    let stretch = geo::meters(windy[0], windy[1], windy[2 * n - 2], windy[2 * n - 1]);
    let push = if attempt < 2 {
        stretch / 2.0 + WIND_NEAR_M
    } else {
        stretch + WIND_FAR_M
    }
    .min(len * WIND_CAP_FRAC);
    let b = geo::bearing_degrees(from_lat, from_lon, to_lat, to_lon);
    let theta = (b + if attempt % 2 == 0 { 90.0 } else { -90.0 }).to_radians();
    let dlat = push * theta.cos() / geo::METERS_PER_DEGREE;
    let dlon = push * theta.sin() / (geo::METERS_PER_DEGREE * mid_lat.to_radians().cos().max(1e-6));
    let (lat, lon) = (mid_lat + dlat, mid_lon + dlon);
    if (-89.0..=89.0).contains(&lat) && (-180.0..=180.0).contains(&lon) {
        vec![lat, lon]
    } else {
        none
    }
}

/// Indices `0..count` with `selected` moved last (drawn on top), others in
/// order. An out-of-range selection leaves the order as it is.
#[must_use]
pub fn draw_order(count: i64, selected: i64) -> Vec<f64> {
    let n = count.clamp(0, 1_000_000);
    (0..n)
        .filter(|i| *i != selected)
        .chain((0..n).filter(|i| *i == selected))
        .map(|i| i as f64)
        .collect()
}

/// `[lat, lon, bearing]` at `mile` along `route` (flat lat, lon pairs); NaNs
/// when the route is shorter, empty or the mile is negative.
#[must_use]
pub fn point_at_mile(route: &[f64], n: usize, mile: f64) -> Vec<f64> {
    let none = vec![f64::NAN; 3];
    if n < 2 || route.len() < n.saturating_mul(2) || mile.is_nan() || mile < 0.0 {
        return none;
    }
    let target = mile * METERS_PER_MILE;
    let mut acc = 0.0;
    for i in 0..n - 1 {
        let (a_lat, a_lon, b_lat, b_lon) = (
            route[2 * i],
            route[2 * i + 1],
            route[2 * i + 2],
            route[2 * i + 3],
        );
        let seg = geo::meters(a_lat, a_lon, b_lat, b_lon);
        if seg > 0.0 && acc + seg >= target {
            let t = (target - acc) / seg;
            return vec![
                a_lat + (b_lat - a_lat) * t,
                a_lon + (b_lon - a_lon) * t,
                geo::bearing_degrees(a_lat, a_lon, b_lat, b_lon),
            ];
        }
        acc += seg;
    }
    none
}
