// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! How much a place's risk score moves around (owner, 2026-11-17: the risk
//! card shows "47% | σ2%").
//!
//! The spread starts from the records: the 20-year climatology gives a score
//! for each week of the year, and the standard deviation of those scores over
//! the weeks around now is how much the risk here moves in this season. That
//! is the default. Every reading the device takes of a place then counts as
//! one more example for its season and time of day, and the two are blended
//! so the records always keep a say: the records count as [`PRIOR_WEIGHT`]
//! readings already taken.
//!
//! Scores are 0..1 throughout; the card shows them times 100.

/// Weeks on each side of now that count as "this season".
pub const SEASON_HALF_WEEKS: i64 = 6;
/// How many readings the records count as.
pub const PRIOR_WEIGHT: f64 = 12.0;
/// The most readings one bucket counts; past it the old ones fade.
pub const MAX_READINGS: f64 = 200.0;
/// Seasons and parts of the day a place's readings are filed under.
pub const SEASONS: i64 = 4;
pub const DAY_PARTS: i64 = 4;

/// The standard deviation of the weekly scores within [`SEASON_HALF_WEEKS`]
/// of `week`, wrapping at the year's end. 0 for an empty year; a score that
/// is not a number is left out.
#[must_use]
pub fn seasonal_sigma(weekly: &[f64], week: i64) -> f64 {
    let n = weekly.len() as i64;
    if n == 0 {
        return 0.0;
    }
    let half = SEASON_HALF_WEEKS.min((n - 1) / 2);
    let mut count = 0.0;
    let mut sum = 0.0;
    let mut sum_sq = 0.0;
    for d in -half..=half {
        let x = weekly[(week + d).rem_euclid(n) as usize];
        if x.is_finite() {
            count += 1.0;
            sum += x;
            sum_sq += x * x;
        }
    }
    if count < 1.0 {
        return 0.0;
    }
    let mean = sum / count;
    (sum_sq / count - mean * mean).max(0.0).sqrt()
}

/// The family in the twenty-year records that stands in for a hazard the
/// records do not keep under its own name: rain rides the same wet weeks as
/// the rain-driven flood family, a tornado comes with the storm family, ice
/// with the winter one. Empty for a hazard with no stand-in; its card then
/// shows the spread only once the device has readings of its own.
#[must_use]
pub fn stand_in_family(kind_name: &str) -> &'static str {
    match kind_name {
        "Rain chance" => "qpf_flood",
        "Tornado" => "convective",
        "Ice" => "winter",
        _ => "",
    }
}

/// Which of the sixteen buckets a reading is filed under: the season of the
/// week (thirteen weeks each, from the year's start) times the part of the
/// day (night 0-5, morning 6-11, afternoon 12-17, evening 18-23).
#[must_use]
pub fn bucket(week: i64, hour: i64) -> i64 {
    let season = (week.rem_euclid(52) / 13).min(SEASONS - 1);
    let part = (hour.rem_euclid(24) / 6).min(DAY_PARTS - 1);
    season * DAY_PARTS + part
}

/// A bucket's sums `[count, sum, sum of squares]` with one more reading. A
/// reading outside 0..1 or not a number changes nothing. Past
/// [`MAX_READINGS`] the sums are scaled back to it first, so old readings
/// fade and the newest always count.
#[must_use]
pub fn learn(stat: &[f64], x: f64) -> Vec<f64> {
    let mut s = [0.0; 3];
    for (slot, v) in s.iter_mut().zip(stat) {
        if v.is_finite() && *v >= 0.0 {
            *slot = *v;
        }
    }
    if !x.is_finite() || !(0.0..=1.0).contains(&x) {
        return s.to_vec();
    }
    if s[0] >= MAX_READINGS {
        let f = (MAX_READINGS - 1.0) / s[0];
        for v in &mut s {
            *v *= f;
        }
    }
    vec![s[0] + 1.0, s[1] + x, s[2] + x * x]
}

/// The spread shown: the records' `sigma0` blended with the bucket's
/// readings. `variance = (k·σ0² + Σ(x − mean)²) / (k + n)`. With no readings
/// it is `sigma0`; it is never negative and never over 0.5 (the most a score
/// in 0..1 can spread).
#[must_use]
pub fn blended_sigma(sigma0: f64, stat: &[f64]) -> f64 {
    let s0 = if sigma0.is_finite() {
        sigma0.clamp(0.0, 0.5)
    } else {
        0.0
    };
    let get = |i: usize| {
        stat.get(i)
            .copied()
            .filter(|v| v.is_finite() && *v >= 0.0)
            .unwrap_or(0.0)
    };
    let (n, sum, sum_sq) = (get(0), get(1), get(2));
    if n < 1.0 {
        return s0;
    }
    let scatter = (sum_sq - sum * sum / n).max(0.0);
    ((PRIOR_WEIGHT * s0 * s0 + scatter) / (PRIOR_WEIGHT + n))
        .sqrt()
        .clamp(0.0, 0.5)
}
