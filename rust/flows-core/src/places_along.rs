// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! Places along the route (E1): which candidates lie within reach of the
//! route, how far off it, and how far along it.

use crate::geo;

const METERS_PER_MILE: f64 = 1_609.344;
const METERS_PER_DEGREE: f64 = 111_320.0;

/// `route` is `n` lat/lon pairs, `cand` is `m` lat/lon pairs. Returns
/// `[idx, miles_from_route, miles_along]` per candidate within `max_off_mi`,
/// sorted by along (ties by index). Non-finite points are skipped.
#[must_use]
pub fn corridor(route: &[f64], n: usize, cand: &[f64], m: usize, max_off_mi: f64) -> Vec<f64> {
    if n < 2
        || route.len() < n.saturating_mul(2)
        || cand.len() < m.saturating_mul(2)
        || max_off_mi.is_nan()
        || max_off_mi < 0.0
    {
        return Vec::new();
    }
    let mut cumulative = Vec::with_capacity(n);
    let mut acc = 0.0;
    cumulative.push(0.0);
    for i in 0..n - 1 {
        acc += geo::meters(
            route[2 * i],
            route[2 * i + 1],
            route[2 * i + 2],
            route[2 * i + 3],
        );
        cumulative.push(acc);
    }
    let mut found: Vec<(f64, usize, f64)> = Vec::new();
    for c in 0..m {
        let (lat, lon) = (cand[2 * c], cand[2 * c + 1]);
        if !lat.is_finite() || !lon.is_finite() {
            continue;
        }
        let scale = METERS_PER_DEGREE * (lat * std::f64::consts::PI / 180.0).cos();
        let mut best = f64::INFINITY;
        let mut along = 0.0;
        for i in 0..n - 1 {
            let (a_lat, a_lon, b_lat, b_lon) = (
                route[2 * i],
                route[2 * i + 1],
                route[2 * i + 2],
                route[2 * i + 3],
            );
            let d =
                geo::distance_to_segment_meters_scaled(lat, lon, a_lat, a_lon, b_lat, b_lon, scale);
            if d < best {
                best = d;
                let ax = (a_lon - lon) * scale;
                let ay = (a_lat - lat) * METERS_PER_DEGREE;
                let dx = (b_lon - a_lon) * scale;
                let dy = (b_lat - a_lat) * METERS_PER_DEGREE;
                let len2 = dx * dx + dy * dy;
                let t = if len2 > 0.0 {
                    (-(ax * dx + ay * dy) / len2).clamp(0.0, 1.0)
                } else {
                    0.0
                };
                along = cumulative[i] + t * (cumulative[i + 1] - cumulative[i]);
            }
        }
        if best.is_finite() && best / METERS_PER_MILE <= max_off_mi {
            found.push((along, c, best));
        }
    }
    found.sort_by(|a, b| a.0.total_cmp(&b.0).then(a.1.cmp(&b.1)));
    let mut out = Vec::with_capacity(found.len() * 3);
    for (along, c, off) in found {
        out.extend([c as f64, off / METERS_PER_MILE, along / METERS_PER_MILE]);
    }
    out
}
