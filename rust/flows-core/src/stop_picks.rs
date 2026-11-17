// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! Which stops a Trip Options list recommends first (owner, 2026-11-16).
//!
//! A small screen shows the top three rows and the rest by scrolling, so the
//! order must be the recommendation. The order is worked out from numbers
//! only, the same way every time:
//!
//! - fuel is cut to the stretch from the last fuel stop to the next red
//!   line, and each station gets a band (green, yellow, red) by where it
//!   sits against the yellow and red lines;
//! - every kind is scored by the stop's special worth (a large travel stop),
//!   what the driver picked before, stars and how many reviews stand behind
//!   them, how its cost sits against the driver's usual cost, and how far
//!   off the road it is.

use std::cmp::Ordering;

/// Not offered: before the last fuel stop or past the red line.
pub const BAND_HIDDEN: f64 = 0.0;
/// Near where the stretch starts.
pub const BAND_GREEN: f64 = 1.0;
/// Near the yellow line, not after it.
pub const BAND_YELLOW: f64 = 2.0;
/// After the yellow line, not after the red one.
pub const BAND_RED: f64 = 3.0;

/// The share of a stretch that counts as "near" its far line: the small
/// part of a golden cut.
pub const NEAR_SHARE: f64 = 0.381_966_011_250_105;

/// Numbers per stop handed to [`fuel_order`] and [`rank`]: miles along,
/// miles off the road, special worth (0 none, 1 travel center, 2 large
/// family stop), times picked before, stars (NaN unknown), review count
/// (NaN unknown), cost tier 1..5 (NaN unknown), closed (1 known to be closed,
/// anything else open or not known).
pub const ROW_STRIDE: usize = 8;

/// What a place known to be closed loses: more than every other count can
/// add, so no closed place is listed above an open one.
pub const CLOSED_COST: f64 = 1_000.0;

/// The most a past pick count is worth: twenty picks say as much as fifty.
const LEARNED_CAP: f64 = 20.0;
/// Reviews at which stars are taken at full weight.
const FULL_TRUST_REVIEWS: f64 = 200.0;

fn finite(x: f64) -> Option<f64> {
    x.is_finite().then_some(x)
}

/// The stretch a fuel list looks at: `[from, yellow, red]` miles. `from` is
/// the last chosen fuel stop that is at or after `here_mile` (the driver's
/// place; 0 before the drive), or `here_mile`. `marks` are the plan's lines
/// as `(mile, colour 0 yellow / 1 red)` pairs; the yellow and red are the
/// first of each after `from`, NaN when the plan has none (the tank reaches
/// the end).
#[must_use]
pub fn fuel_window(here_mile: f64, stops: &[f64], marks: &[f64]) -> [f64; 3] {
    let here = finite(here_mile).map_or(0.0, |m| m.max(0.0));
    let from = stops
        .iter()
        .copied()
        .filter(|m| m.is_finite() && *m >= here)
        .fold(here, f64::max);
    let first = |colour: f64| {
        marks
            .chunks_exact(2)
            .filter(|m| m[0].is_finite() && m[0] > from && m[1] == colour)
            .map(|m| m[0])
            .fold(f64::NAN, f64::min)
    };
    [from, first(0.0), first(1.0)]
}

/// The band of a station at `mile` in the stretch `from`..`red` of a trip
/// `end` miles long. With no yellow line ahead (it is already behind, or the
/// tank reaches the end) a station is green unless it is near the red line.
#[must_use]
pub fn fuel_band(mile: f64, from: f64, yellow: f64, red: f64, end: f64) -> f64 {
    if !mile.is_finite() || !from.is_finite() || mile < from {
        return BAND_HIDDEN;
    }
    if end.is_finite() && mile > end {
        return BAND_HIDDEN;
    }
    if red.is_finite() && mile > red {
        return BAND_HIDDEN;
    }
    if yellow.is_finite() {
        if mile > yellow {
            return BAND_RED;
        }
        let near = yellow - (yellow - from).max(0.0) * NEAR_SHARE;
        return if mile >= near {
            BAND_YELLOW
        } else {
            BAND_GREEN
        };
    }
    if red.is_finite() {
        let near = red - (red - from).max(0.0) * NEAR_SHARE;
        return if mile >= near { BAND_RED } else { BAND_GREEN };
    }
    BAND_GREEN
}

/// How much a stop is worth recommending; higher is better. `row` is one
/// [`ROW_STRIDE`] run; `budget` is the driver's usual cost tier (NaN when
/// not learned yet).
#[must_use]
pub fn score(row: &[f64], budget: f64) -> f64 {
    if row.len() < ROW_STRIDE {
        return f64::NEG_INFINITY;
    }
    let mut s = 0.0;
    // A large family stop or a travel center serves more needs in one stop.
    s += 2.0 * finite(row[2]).map_or(0.0, |t| t.clamp(0.0, 2.0));
    // What the driver chose before, with less and less added per pick.
    s += 1.5 * finite(row[3]).map_or(0.0, |n| n.clamp(0.0, LEARNED_CAP).ln_1p());
    // Stars count for more the more reviews stand behind them.
    if let Some(stars) = finite(row[4]).filter(|v| (0.0..=5.0).contains(v)) {
        let trust = finite(row[5]).map_or(0.5, |n| {
            (n.max(0.0).ln_1p() / FULL_TRUST_REVIEWS.ln_1p()).min(1.0)
        });
        s += (stars - 3.5) * trust;
    }
    // A cost far from what the driver usually picks counts against it.
    if let (Some(price), Some(usual)) = (finite(row[6]), finite(budget)) {
        s -= 0.75 * (price - usual).abs();
    }
    // Each mile off the road counts against it.
    s -= 0.5 * finite(row[1]).map_or(0.0, |m| m.max(0.0));
    // A closed door serves no one.
    if row[7] == 1.0 {
        s -= CLOSED_COST;
    }
    s
}

fn by_score_then_place(a: &(usize, f64, f64), b: &(usize, f64, f64)) -> Ordering {
    b.1.partial_cmp(&a.1)
        .unwrap_or(Ordering::Equal)
        .then(a.2.partial_cmp(&b.2).unwrap_or(Ordering::Equal))
        .then(a.0.cmp(&b.0))
}

/// The fuel list in the order to show it: `(row index, band)` pairs, hidden
/// stations left out. Stations near the yellow line come first, then the
/// green ones, then the red ones; in a band the better [`score`] is first,
/// less a share for each part of the stretch it sits away from the line the
/// band is named for. `window` is [`fuel_window`]'s answer.
#[must_use]
pub fn fuel_order(window: [f64; 3], end: f64, budget: f64, rows: &[f64]) -> Vec<f64> {
    let [from, yellow, red] = window;
    let far = [red, yellow, end]
        .into_iter()
        .find(|m| m.is_finite())
        .unwrap_or(from);
    let span = (far - from).max(1.0);
    // (index, score, distance from the band's line)
    let mut bands: [Vec<(usize, f64, f64)>; 3] = [Vec::new(), Vec::new(), Vec::new()];
    for (i, row) in rows.chunks_exact(ROW_STRIDE).enumerate() {
        let mile = row[0];
        let band = fuel_band(mile, from, yellow, red, end);
        // The line a band is named for: yellow for yellow and green (a green
        // stop nearer the yellow line uses more of the tank), red for red
        // only when no yellow is ahead; a red stop is better the sooner
        // after the yellow line it comes.
        let (slot, away) = if band == BAND_YELLOW {
            (0, yellow - mile)
        } else if band == BAND_GREEN {
            let line = if yellow.is_finite() { yellow } else { from };
            (1, (line - mile).abs())
        } else if band == BAND_RED {
            let line = if yellow.is_finite() { yellow } else { from };
            (2, (mile - line).abs())
        } else {
            continue;
        };
        let away = away.max(0.0);
        bands[slot].push((i, score(row, budget) - 2.0 * away / span, away));
    }
    let mut out = Vec::new();
    for (slot, band) in [(0, BAND_YELLOW), (1, BAND_GREEN), (2, BAND_RED)] {
        bands[slot].sort_by(by_score_then_place);
        for (i, _, _) in &bands[slot] {
            out.extend([*i as f64, band]);
        }
    }
    out
}

/// Any other list in the order to show it: row indexes, best [`score`]
/// first; equal scores keep the order along the road.
#[must_use]
pub fn rank(budget: f64, rows: &[f64]) -> Vec<f64> {
    let mut scored: Vec<(usize, f64, f64)> = rows
        .chunks_exact(ROW_STRIDE)
        .enumerate()
        .map(|(i, row)| (i, score(row, budget), finite(row[0]).unwrap_or(f64::MAX)))
        .collect();
    scored.sort_by(by_score_then_place);
    scored.into_iter().map(|(i, _, _)| i as f64).collect()
}

/// A fuel stop's special worth by name: 2 a large family stop (Buc-ee's:
/// cheap fuel, food, restrooms), 1 a travel center (Love's, Pilot, Flying J,
/// TA, Petro, Sapp Bros, Iowa 80, Little America: showers, scales, hot
/// food), 0 any other station.
#[must_use]
pub fn fuel_stop_worth(name: &str) -> f64 {
    let lower = name.to_lowercase().replace(['\u{2019}', '\''], "");
    let words: Vec<&str> = lower
        .split(|c: char| !c.is_alphanumeric())
        .filter(|w| !w.is_empty())
        .collect();
    let joined = words.join(" ");
    if joined.contains("buc ee") || joined.contains("bucee") {
        return 2.0;
    }
    let word = |w: &str| words.contains(&w);
    if word("loves")
        || word("pilot")
        || word("petro")
        || word("ta")
        || joined.contains("flying j")
        || joined.contains("travelcenters")
        || joined.contains("travel centers of america")
        || joined.contains("sapp bros")
        || joined.contains("iowa 80")
        || joined.contains("little america")
    {
        return 1.0;
    }
    0.0
}

/// The driver's usual cost tier from the tiers of past picks (`tiers[i]`
/// picked `counts[i]` times): the middle pick, NaN with fewer than three
/// picks so one cheap lunch does not set a budget.
#[must_use]
pub fn usual_cost_tier(tiers: &[f64], counts: &[f64]) -> f64 {
    let mut picks: Vec<(f64, f64)> = tiers
        .iter()
        .zip(counts)
        .filter(|(t, n)| t.is_finite() && n.is_finite() && **n > 0.0)
        .map(|(t, n)| (*t, *n))
        .collect();
    let total: f64 = picks.iter().map(|p| p.1).sum();
    if total < 3.0 {
        return f64::NAN;
    }
    picks.sort_by(|a, b| a.0.partial_cmp(&b.0).unwrap_or(Ordering::Equal));
    let mut seen = 0.0;
    for (tier, n) in picks {
        seen += n;
        if seen * 2.0 >= total {
            return tier;
        }
    }
    f64::NAN
}
