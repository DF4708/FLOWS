// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! Meal windows (P10): which stretch of the route is being driven at meal
//! time, by local clock.

/// Breakfast 7:00-9:00, lunch 11:30-13:30, dinner 17:30-19:30 (seconds of the
/// local day).
pub const MEALS: [(f64, f64); 3] = [
    (25_200.0, 32_400.0),
    (41_400.0, 48_600.0),
    (63_000.0, 70_200.0),
];
const DAY_S: f64 = 86_400.0;

/// Per meal `[meal, from_index, to_index]` (indices -1 when no sample falls in
/// the window). `eta_s` is each sample's arrival time (UTC seconds),
/// `utc_off_s` its local offset.
#[must_use]
pub fn windows(eta_s: &[f64], utc_off_s: &[f64]) -> Vec<f64> {
    let n = eta_s.len().min(utc_off_s.len());
    let mut out = Vec::with_capacity(MEALS.len() * 3);
    for (meal, (from, to)) in MEALS.iter().enumerate() {
        let mut first: Option<usize> = None;
        let mut last: Option<usize> = None;
        for i in 0..n {
            if !eta_s[i].is_finite() || !utc_off_s[i].is_finite() {
                continue;
            }
            let local = (eta_s[i] + utc_off_s[i]).rem_euclid(DAY_S);
            if local >= *from && local <= *to {
                first.get_or_insert(i);
                last = Some(i);
            }
        }
        out.extend([
            meal as f64,
            first.map_or(-1.0, |v| v as f64),
            last.map_or(-1.0, |v| v as f64),
        ]);
    }
    out
}

/// The windows with each sample's local offset taken from the time-zone
/// table. A sample the table does not cover (or a table that does not open)
/// uses `device_off_s`. The answer is the nine numbers of [`windows`] and then
/// the count of samples that used the device offset, so the card can say so.
#[must_use]
pub fn windows_zoned(
    table: &[u8],
    eta_s: &[f64],
    lat: &[f64],
    lon: &[f64],
    device_off_s: &[f64],
) -> Vec<f64> {
    let n = eta_s
        .len()
        .min(lat.len())
        .min(lon.len())
        .min(device_off_s.len());
    let zones = crate::time_zones::Table::open(table);
    let mut offsets = Vec::with_capacity(n);
    let mut fallback = 0.0_f64;
    for i in 0..n {
        let found = zones
            .as_ref()
            .and_then(|z| z.offset_s(lat[i], lon[i], eta_s[i]));
        offsets.push(found.unwrap_or_else(|| {
            fallback += 1.0;
            device_off_s[i]
        }));
    }
    let mut out = windows(&eta_s[..n], &offsets);
    out.push(fallback);
    out
}
