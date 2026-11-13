// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! The central seeded test: engines driven with seeded random inputs, the
//! rules that must always hold checked on each. Meal ovals first (A1).

use flows_core::meal_windows::{windows, MEALS, MIN_RUN_S, RUN_STRIDE};

const HOUR: f64 = 3_600.0;
const DAY: f64 = 86_400.0;

/// A small seeded generator (no outside crates).
struct Seed(u64);

impl Seed {
    fn next(&mut self) -> u64 {
        self.0 ^= self.0 << 13;
        self.0 ^= self.0 >> 7;
        self.0 ^= self.0 << 17;
        self.0
    }
    fn range(&mut self, lo: f64, hi: f64) -> f64 {
        lo + (self.next() % 1_000_000) as f64 / 1_000_000.0 * (hi - lo)
    }
}

/// Samples one every `step_s` from a start (local seconds of day 0) for
/// `total_s`, all in one zone at `off_s`.
fn drive(start_local_s: f64, total_s: f64, step_s: f64, off_s: f64) -> (Vec<f64>, Vec<f64>) {
    let n = (total_s / step_s) as usize + 1;
    let eta: Vec<f64> = (0..n).map(|i| start_local_s - off_s + i as f64 * step_s).collect();
    (eta, vec![off_s; n])
}

fn runs(answer: &[f64]) -> Vec<&[f64]> {
    answer.chunks(RUN_STRIDE).collect()
}

#[test]
fn leaving_at_8_59_gives_no_breakfast_oval() {
    // One minute of breakfast window left, then ten hours on the road.
    let (eta, off) = drive(8.0 * HOUR + 59.0 * 60.0, 10.0 * HOUR, 300.0, -6.0 * HOUR);
    let out = windows(&eta, &off);
    assert!(runs(&out).iter().all(|r| r[0] != 0.0), "breakfast oval at 8:59: {out:?}");
    // The same drive leaving at 8:00 does have one.
    let (eta, off) = drive(8.0 * HOUR, 10.0 * HOUR, 300.0, -6.0 * HOUR);
    assert!(runs(&windows(&eta, &off)).iter().any(|r| r[0] == 0.0));
}

#[test]
fn a_window_touched_at_the_first_sample_only_gives_nothing() {
    let (eta, off) = drive(9.0 * HOUR, 1.0 * HOUR, 1_800.0, 0.0);
    assert!(windows(&eta, &off).is_empty());
}

#[test]
fn a_two_day_trip_gives_two_dinners() {
    // Day 0 at 15:00 to day 2 at 21:00, a sample every 10 minutes.
    let (eta, off) = drive(15.0 * HOUR, 2.0 * DAY + 6.0 * HOUR, 600.0, -5.0 * HOUR);
    let out = windows(&eta, &off);
    let dinners: Vec<_> = runs(&out).into_iter().filter(|r| r[0] == 2.0).collect();
    assert_eq!(dinners.len(), 3, "dinner on day 0, 1 and 2: {out:?}");
    for d in &dinners {
        assert!(d[3] >= MEALS[2].0 && d[4] <= MEALS[2].1);
    }
    // Each run is its own: the runs of one meal never share a sample.
    for pair in dinners.windows(2) {
        assert!(pair[1][1] > pair[0][2]);
    }
}

#[test]
fn a_time_zone_crossing_shifts_the_run() {
    // Eastward over three hours of road, the clock jumping an hour forward
    // halfway: a lunch run that would end at 13:30 on the first clock ends an
    // hour sooner on the road.
    let start = 11.0 * HOUR + 30.0 * 60.0;
    let n = 37;
    let eta: Vec<f64> = (0..n).map(|i| start + i as f64 * 300.0).collect();
    let flat = vec![0.0; n];
    let shifted: Vec<f64> = (0..n).map(|i| if i < 18 { 0.0 } else { HOUR }).collect();
    let a = windows(&eta, &flat);
    let b = windows(&eta, &shifted);
    let lunch = |o: &[f64]| runs(o).into_iter().find(|r| r[0] == 1.0).map(|r| (r[1], r[2]));
    let (a0, a1) = lunch(&a).expect("lunch without the crossing");
    let (b0, b1) = lunch(&b).expect("lunch with the crossing");
    assert_eq!(a0, b0);
    assert!(b1 < a1, "the clock jump ends the lunch run sooner: {a1} vs {b1}");
}

#[test]
fn seeded_random_drives_hold_the_meal_rules() {
    let mut seed = Seed(0x9E37_79B9_7F4A_7C15);
    for _ in 0..2_000 {
        let start = seed.range(0.0, 3.0 * DAY);
        let total = seed.range(600.0, 3.0 * DAY);
        let step = seed.range(60.0, 1_800.0);
        let n = (total / step) as usize + 1;
        let off0 = seed.range(-8.0, -4.0).round() * HOUR;
        let jump_at = (seed.next() % n as u64) as usize;
        let eta: Vec<f64> = (0..n).map(|i| start + i as f64 * step).collect();
        let off: Vec<f64> = (0..n).map(|i| if i < jump_at { off0 } else { off0 + HOUR }).collect();
        let out = windows(&eta, &off);
        assert_eq!(out.len() % RUN_STRIDE, 0);
        let mut last_end = vec![-1.0_f64; MEALS.len()];
        for r in runs(&out) {
            let (m, a, b) = (r[0] as usize, r[1] as usize, r[2] as usize);
            assert!(m < MEALS.len() && a <= b && b < n);
            // Long enough, and every sample of it inside the window.
            assert!(eta[b] - eta[a] >= MIN_RUN_S);
            for i in a..=b {
                let local = (eta[i] + off[i]).rem_euclid(DAY);
                assert!(local >= MEALS[m].0 && local <= MEALS[m].1);
            }
            // The sample before and after are outside it (the run is whole).
            for i in [a.checked_sub(1), Some(b + 1)].into_iter().flatten().filter(|i| *i < n) {
                let local = (eta[i] + off[i]).rem_euclid(DAY);
                assert!(!(local >= MEALS[m].0 && local <= MEALS[m].1), "run not whole");
            }
            // Runs of one meal are in order and apart.
            assert!(a as f64 > last_end[m]);
            last_end[m] = b as f64;
        }
    }
}
