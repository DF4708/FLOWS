// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! The walkthrough radio (E3): the one station for a region. Barred regions
//! never get a station.

pub const BARRED: [&str; 4] = ["RU", "CN", "IR", "KP"];

/// Index of the region in the table, or -1. Case-blind; barred regions are
/// -1 whatever the table holds.
#[must_use]
pub fn pick(region: &str, regions: &[&str]) -> i64 {
    let r = region.trim().to_uppercase();
    if r.is_empty() || BARRED.contains(&r.as_str()) {
        return -1;
    }
    regions
        .iter()
        .position(|t| {
            let t = t.trim().to_uppercase();
            !BARRED.contains(&t.as_str()) && t == r
        })
        .map_or(-1, |i| i as i64)
}
