// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! Loading a list before it is picked (owner, 2026-11-15). Where several
//! buttons can come next, one is loaded ahead only when the driver's own
//! past picks make it likely enough: the picks are counted per button, and
//! the low end of the favourite's share has to pass a set confidence.
//!
//! The low end is the Wilson score bound at one standard error, so a few
//! lucky picks do not count as a habit: four of four pass, four of five do
//! not, five of six do.

/// Fewer picks than this say nothing yet.
pub const PRELOAD_MIN_PICKS: f64 = 4.0;
/// The favourite's share must be at least this, at its low end.
pub const PRELOAD_CONFIDENCE: f64 = 0.6;
/// Standard errors taken off the share for the low end.
pub const PRELOAD_Z: f64 = 1.0;

/// The low end of a share of `hits` in `total` picks (Wilson score bound).
/// Zero when the counts cannot be used.
#[must_use]
pub fn share_low_end(hits: f64, total: f64) -> f64 {
    if !(hits.is_finite() && total.is_finite()) || total <= 0.0 || hits < 0.0 || hits > total {
        return 0.0;
    }
    let p = hits / total;
    let z2 = PRELOAD_Z * PRELOAD_Z;
    let spread = PRELOAD_Z * (p * (1.0 - p) / total + z2 / (4.0 * total * total)).sqrt();
    ((p + z2 / (2.0 * total) - spread) / (1.0 + z2 / total)).clamp(0.0, 1.0)
}

/// Which button to load ahead, from how often each was picked; `None` when
/// no button is likely enough. A count that is negative or not a number
/// makes the whole answer `None`: a broken tally never starts a download.
#[must_use]
pub fn preload_pick(counts: &[f64]) -> Option<usize> {
    if counts.iter().any(|c| !c.is_finite() || *c < 0.0) {
        return None;
    }
    let total: f64 = counts.iter().sum();
    if total < PRELOAD_MIN_PICKS {
        return None;
    }
    let mut best = 0;
    for (i, c) in counts.iter().enumerate() {
        if *c > counts[best] {
            best = i;
        }
    }
    (share_low_end(counts[best], total) >= PRELOAD_CONFIDENCE).then_some(best)
}
