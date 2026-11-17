// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! Meal windows (P10): which stretches of the route are driven at meal time,
//! by local clock.

/// The middle half hour of each meal time (owner, 2026-11-16: 7 to 9 is too
/// wide and floods the lists, so 7:45 to 8:15): breakfast 7:45-8:15, lunch
/// 12:15-12:45, dinner 18:15-18:45 (seconds of the local day).
pub const MEALS: [(f64, f64); 3] = [
    (27_900.0, 29_700.0),
    (44_100.0, 45_900.0),
    (65_700.0, 67_500.0),
];
const DAY_S: f64 = 86_400.0;
/// A run covering less driving than this gives no oval.
pub const MIN_RUN_S: f64 = 600.0;
/// Numbers per run in the answer: meal, first sample, last sample, local clock
/// (seconds of the day) at the first, local clock at the last.
pub const RUN_STRIDE: usize = 5;

/// Every contiguous run of samples inside a meal window, per meal and per day,
/// meal by meal in route order: `[meal, first, last, local_first, local_last]`
/// repeated. A run is the samples from one entry into the window to the last
/// before the next sample outside it, so a dinner on day 1 and one on day 2
/// are two runs. A run covering under [`MIN_RUN_S`] of driving (`eta_s` of its
/// last sample less its first) is left out, so a window touched at one sample,
/// or for a minute at the start, draws nothing. `eta_s` is each sample's
/// arrival time (UTC seconds), `utc_off_s` its local offset.
#[must_use]
pub fn windows(eta_s: &[f64], utc_off_s: &[f64]) -> Vec<f64> {
    let n = eta_s.len().min(utc_off_s.len());
    let mut out = Vec::new();
    for (meal, (from, to)) in MEALS.iter().enumerate() {
        // (first, last, local clock at first, local clock at last)
        let mut run: Option<(usize, usize, f64, f64)> = None;
        for i in 0..=n {
            let local = if i < n && eta_s[i].is_finite() && utc_off_s[i].is_finite() {
                Some((eta_s[i] + utc_off_s[i]).rem_euclid(DAY_S))
            } else {
                None
            };
            match local.filter(|l| *l >= *from && *l <= *to) {
                Some(l) => {
                    run = Some(match run {
                        Some((a, _, la, _)) => (a, i, la, l),
                        None => (i, i, l, l),
                    });
                }
                None => {
                    if let Some((a, b, la, lb)) = run.take() {
                        if eta_s[b] - eta_s[a] >= MIN_RUN_S {
                            out.extend([meal as f64, a as f64, b as f64, la, lb]);
                        }
                    }
                }
            }
        }
    }
    out
}

/// The runs with each sample's local offset taken from the time-zone table. A
/// sample the table does not cover (or a table that does not open) uses
/// `device_off_s`. The answer is the runs of [`windows`] and then one number,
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
