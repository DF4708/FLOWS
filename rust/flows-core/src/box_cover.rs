// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! Whether map boxes already looked at cover the boxes now needed (owner,
//! 2026-11-15: adding a stop took over a minute because the posted bridge
//! and weight signs were fetched again for almost the same road).
//!
//! The answer is exact, not sampled: a needed box counts as covered only when
//! every part of it lies inside at least one box already looked at. Anything
//! that cannot be read (a number that is not a number, a box inside out, a
//! list that is not whole boxes) answers "not covered", so the signs are
//! fetched again rather than guessed.

/// Boxes are flat lists of `south, west, north, east`, four numbers each.
/// True when every `need` box lies wholly inside the union of `have` boxes.
/// An empty `need` is covered; an empty `have` covers nothing.
#[must_use]
pub fn boxes_cover(need: &[f64], have: &[f64]) -> bool {
    let (Some(need), Some(have)) = (boxes(need), boxes(have)) else {
        return false;
    };
    need.iter().all(|n| one_covered(*n, &have))
}

type MapBox = (f64, f64, f64, f64);

/// The list as whole, well-formed boxes, or `None`.
fn boxes(flat: &[f64]) -> Option<Vec<MapBox>> {
    if !flat.len().is_multiple_of(4) {
        return None;
    }
    flat.chunks_exact(4)
        .map(|b| {
            let ok = b.iter().all(|v| v.is_finite()) && b[0] <= b[2] && b[1] <= b[3];
            ok.then_some((b[0], b[1], b[2], b[3]))
        })
        .collect()
}

/// One needed box against the boxes held. The held boxes' edges cut the
/// needed box into cells; inside a cell nothing changes, so each cell's
/// middle point speaks for the whole cell.
fn one_covered(need: MapBox, have: &[MapBox]) -> bool {
    let (s, w, n, e) = need;
    let mut lats = vec![s, n];
    let mut lons = vec![w, e];
    for h in have {
        for lat in [h.0, h.2] {
            if lat > s && lat < n {
                lats.push(lat);
            }
        }
        for lon in [h.1, h.3] {
            if lon > w && lon < e {
                lons.push(lon);
            }
        }
    }
    lats.sort_by(f64::total_cmp);
    lons.sort_by(f64::total_cmp);
    // A box with no height or width is a line or a point: its cells are
    // its own edges, checked the same way.
    for la in lats.windows(2) {
        for lo in lons.windows(2) {
            let (mid_lat, mid_lon) = ((la[0] + la[1]) / 2.0, (lo[0] + lo[1]) / 2.0);
            let inside = have
                .iter()
                .any(|h| mid_lat >= h.0 && mid_lat <= h.2 && mid_lon >= h.1 && mid_lon <= h.3);
            if !inside {
                return false;
            }
        }
    }
    true
}
