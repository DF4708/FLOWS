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
    let eta: Vec<f64> = (0..n)
        .map(|i| start_local_s - off_s + i as f64 * step_s)
        .collect();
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
    assert!(
        runs(&out).iter().all(|r| r[0] != 0.0),
        "breakfast oval at 8:59: {out:?}"
    );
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
    // at 12:30: a lunch run that would end at 12:45 on the first clock ends at
    // the jump (the lunch half hour, owner 2026-11-16).
    let start = 11.0 * HOUR + 30.0 * 60.0;
    let n = 37;
    let eta: Vec<f64> = (0..n).map(|i| start + i as f64 * 300.0).collect();
    let flat = vec![0.0; n];
    let shifted: Vec<f64> = (0..n).map(|i| if i < 12 { 0.0 } else { HOUR }).collect();
    let a = windows(&eta, &flat);
    let b = windows(&eta, &shifted);
    let lunch = |o: &[f64]| {
        runs(o)
            .into_iter()
            .find(|r| r[0] == 1.0)
            .map(|r| (r[1], r[2]))
    };
    let (a0, a1) = lunch(&a).expect("lunch without the crossing");
    let (b0, b1) = lunch(&b).expect("lunch with the crossing");
    assert_eq!(a0, b0);
    assert!(
        b1 < a1,
        "the clock jump ends the lunch run sooner: {a1} vs {b1}"
    );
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
        let off: Vec<f64> = (0..n)
            .map(|i| if i < jump_at { off0 } else { off0 + HOUR })
            .collect();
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
            for i in [a.checked_sub(1), Some(b + 1)]
                .into_iter()
                .flatten()
                .filter(|i| *i < n)
            {
                let local = (eta[i] + off[i]).rem_euclid(DAY);
                assert!(
                    !(local >= MEALS[m].0 && local <= MEALS[m].1),
                    "run not whole"
                );
            }
            // Runs of one meal are in order and apart.
            assert!(a as f64 > last_end[m]);
            last_end[m] = b as f64;
        }
    }
}

// ---------------------------------------------------------------------------
// Fuel (P9, D1): the stops cover the whole trip and the drive after it.
// ---------------------------------------------------------------------------

use flows_core::fuel_points::{self, RED, STATUS_COVERED, STATUS_SHORT, STATUS_UNKNOWN, YELLOW};

impl Seed {
    fn pick(&mut self, n: usize) -> usize {
        (self.next() % n as u64) as usize
    }
    fn flip(&mut self) -> bool {
        self.next().is_multiple_of(2)
    }
}

fn near(a: f64, b: f64, tol: f64) -> bool {
    (a - b).abs() <= tol * (1.0 + a.abs().max(b.abs()))
}

/// The fuel plan worked out the plain way: `(covered, shortfall, marks)`.
fn fuel_by_hand(
    trip: f64,
    beyond: f64,
    full: f64,
    cur: f64,
    stops: &[f64],
) -> (bool, f64, Vec<[f64; 3]>) {
    let mut sorted: Vec<f64> = stops
        .iter()
        .copied()
        .filter(|m| *m > 0.0 && *m < trip)
        .collect();
    sorted.sort_by(f64::total_cmp);
    let (mut start, mut range, mut marks) = (0.0, cur, Vec::new());
    for (leg, stop) in sorted.iter().map(Some).chain([None]).enumerate() {
        let to = stop.copied().unwrap_or(trip);
        for (share, colour) in [(YELLOW, 0.0), (RED, 1.0)] {
            let at = start + range - full * share;
            if at > start && at < to {
                marks.push([at, colour, leg as f64]);
            }
        }
        match stop {
            // A stop must be reached with the red reserve still in the tank.
            Some(m) if *m > start + range - full * RED => {
                return (false, (m - start - range).max(0.0), marks)
            }
            Some(m) => {
                start = *m;
                range = full;
            }
            None => {
                let short = trip + beyond - start - range;
                return (short <= 0.0, short.max(0.0), marks);
            }
        }
    }
    (true, 0.0, marks)
}

#[test]
fn seeded_fuel_plans_cover_the_trip_and_the_drive_after_it() {
    let mut seed = Seed(0xF0E1_D2C3_B4A5_9687);
    let (mut covered_seen, mut short_seen) = (0, 0);
    for _ in 0..4_000 {
        let trip = seed.range(10.0, 1_500.0);
        let full = seed.range(60.0, 700.0);
        let cur = seed.range(0.0, full);
        let beyond = if seed.flip() {
            0.0
        } else {
            seed.range(0.0, 40.0)
        };
        let stops: Vec<f64> = (0..seed.pick(8))
            .map(|_| seed.range(-20.0, trip + 20.0))
            .collect();
        let out = fuel_points::points(trip, beyond, full, cur, &stops);
        let (covered, shortfall, marks) = fuel_by_hand(trip, beyond, full, cur, &stops);
        assert_eq!(
            out[0],
            if covered {
                STATUS_COVERED
            } else {
                STATUS_SHORT
            }
        );
        assert!(near(out[1], shortfall, 1e-9), "{} {}", out[1], shortfall);
        assert_eq!(out[2] as usize, marks.len());
        assert_eq!(out.len(), 3 + 3 * marks.len());
        for (got, want) in out[3..].chunks(3).zip(&marks) {
            assert!(near(got[0], want[0], 1e-9) && got[1] == want[1] && got[2] == want[2]);
            assert!(got[0] > 0.0 && got[0] < trip);
        }
        if covered {
            covered_seen += 1;
            assert_eq!(out[1], 0.0);
            // More to drive after the trip can only make it worse, never better.
            let more = fuel_points::points(trip, beyond + 500.0 + full, full, cur, &stops);
            assert_eq!(more[0], STATUS_SHORT);
        } else {
            short_seen += 1;
            // A plan short of the trip is short of the trip and the drive after it.
            assert_eq!(
                fuel_points::points(trip, beyond + 25.0, full, cur, &stops)[0],
                STATUS_SHORT
            );
        }
    }
    assert!(covered_seen > 200 && short_seen > 200);
    // The drive after the trip decides it alone: 100 miles of range, a
    // 95 mile trip, the nearest station 10 miles past the end.
    assert_eq!(
        fuel_points::points(95.0, 0.0, 300.0, 100.0, &[])[0],
        STATUS_COVERED
    );
    let short = fuel_points::points(95.0, 10.0, 300.0, 100.0, &[]);
    assert_eq!((short[0], short[1]), (STATUS_SHORT, 5.0));
    // Nothing known is never a guess.
    for bad in [f64::NAN, 0.0, -5.0, f64::INFINITY] {
        assert_eq!(
            fuel_points::points(100.0, 0.0, bad, 50.0, &[])[0],
            STATUS_UNKNOWN
        );
        assert_eq!(
            fuel_points::points(bad, 0.0, 300.0, 50.0, &[])[0],
            STATUS_UNKNOWN
        );
    }
    assert_eq!(
        fuel_points::points(100.0, 0.0, 300.0, f64::NAN, &[])[0],
        STATUS_UNKNOWN
    );
}

#[test]
fn seeded_fuel_range_and_lines() {
    let mut seed = Seed(0x1357_9BDF_2468_ACE0);
    let nan = f64::NAN;
    // tank, level, maker range, highway, city, learned, highway share, loss, reserve
    assert_eq!(
        fuel_points::range_miles(&[10.0, 1.0, nan, 30.0, 20.0, nan, 1.0, 0.0, 0.0]),
        300.0
    );
    assert!(near(
        fuel_points::range_miles(&[10.0, 1.0, nan, 30.0, 20.0, nan, 0.0, 0.0, 0.0]),
        200.0,
        1e-12
    ));
    assert!(near(
        fuel_points::range_miles(&[10.0, 1.0, nan, 30.0, 20.0, nan, 0.5, 0.0, 0.0]),
        240.0,
        1e-12
    ));
    assert_eq!(
        fuel_points::range_miles(&[nan, nan, 300.0, nan, nan, nan, nan, nan, 0.0]),
        300.0
    );
    assert!(near(
        fuel_points::range_miles(&[nan, 0.5, 300.0, nan, nan, 0.8, nan, 0.25, 30.0]),
        60.0,
        1e-12
    ));
    assert!(fuel_points::range_miles(&[nan, 0.5, nan, nan, nan, nan, nan, nan, 0.0]).is_nan());
    assert!(fuel_points::range_miles(&[10.0, 1.0, 300.0]).is_nan());
    for _ in 0..2_000 {
        let maker = seed.range(50.0, 700.0);
        let (a, b) = (seed.range(0.0, 1.0), seed.range(0.0, 1.0));
        let reserve = seed.range(0.0, 60.0);
        let loss = seed.range(0.0, 1.2);
        let at = |level: f64| {
            fuel_points::range_miles(&[nan, level, maker, nan, nan, nan, nan, loss, reserve])
        };
        // Never under zero; more in the tank never reaches less; a jam never adds range.
        assert!(at(a) >= 0.0 && at(a) <= maker);
        assert!(at(a.min(b)) <= at(a.max(b)));
        let free = fuel_points::range_miles(&[nan, a, maker, nan, nan, nan, nan, 0.0, reserve]);
        assert!(at(a) <= free);
        assert!(near(free, (a * maker - reserve).max(0.0), 1e-12));
        // The loss is held to 95 percent.
        let worst = fuel_points::range_miles(&[nan, 1.0, maker, nan, nan, nan, nan, 5.0, 0.0]);
        assert!(near(worst, maker * 0.05, 1e-9));

        // The first unhandled line crossed.
        let marks: Vec<f64> = (0..seed.pick(6)).map(|_| seed.range(0.0, 500.0)).collect();
        let handled: Vec<f64> = (0..seed.pick(7))
            .map(|_| if seed.flip() { 1.0 } else { 0.0 })
            .collect();
        let prev = seed.range(0.0, 500.0);
        let cur = prev + seed.range(0.0, 200.0);
        let want = marks
            .iter()
            .enumerate()
            .position(|(i, m)| handled.get(i).is_none_or(|h| *h == 0.0) && *m > prev && *m <= cur);
        assert_eq!(
            fuel_points::crossed(prev, cur, &marks, &handled),
            want.map_or(-1, |i| i as i64)
        );

        // The drive from the trip's end to the nearest station.
        let trip = seed.range(5.0, 900.0);
        let stations: Vec<(f64, f64)> = (0..seed.pick(9))
            .map(|_| (seed.range(0.0, trip + 30.0), seed.range(-1.0, 6.0)))
            .collect();
        let mut flat: Vec<f64> = stations.iter().flat_map(|s| [s.0, s.1]).collect();
        let want = stations
            .iter()
            .map(|s| (trip - s.0).max(0.0) + s.1.max(0.0))
            .fold(f64::INFINITY, f64::min);
        let got = fuel_points::miles_past_end(trip, &flat);
        assert_eq!(got, if stations.is_empty() { 0.0 } else { want });
        assert!(got >= 0.0);
        // A station with no number is left out, never counted as near.
        flat.extend([nan, 0.0, trip, nan]);
        assert_eq!(fuel_points::miles_past_end(trip, &flat), got);
    }
    assert_eq!(fuel_points::crossed(10.0, 20.0, &[20.0], &[]), 0);
    assert_eq!(fuel_points::crossed(10.0, 20.0, &[10.0], &[]), -1);
    assert_eq!(
        fuel_points::miles_past_end(100.0, &[90.0, 2.0, 120.0, 4.0]),
        4.0
    );
}

// ---------------------------------------------------------------------------
// Charge question (D2), traffic ahead (D3), rest clock (D4).
// ---------------------------------------------------------------------------

use flows_core::{charge_ask, rest_clock, traffic_ahead};

#[test]
fn the_charge_question_is_asked_only_when_it_should_be() {
    let mut seed = Seed(0x0BAD_CAFE_1234_5678);
    for _ in 0..2_000 {
        let (ev, readable, asked) = (seed.flip(), seed.flip(), seed.flip());
        let dwell = seed.range(0.0, 2.0 * charge_ask::HOME_DWELL_ASK_S);
        let want = ev && !readable && !asked && dwell > charge_ask::HOME_DWELL_ASK_S;
        assert_eq!(charge_ask::should_ask(ev, readable, dwell, asked), want);
        let (from, now) = (seed.range(0.0, 1e6), seed.range(0.0, 1e6));
        let home = seed.flip();
        assert_eq!(
            charge_ask::dwell(from, now, home),
            if home && now > from { now - from } else { 0.0 }
        );
        let level = seed.range(0.0, 1.0);
        let after = charge_ask::level_after_yes(level);
        assert!(after >= level && (charge_ask::CHARGED_LEVEL..=1.0).contains(&after));
        assert!(after == level || after == charge_ask::CHARGED_LEVEL);
    }
    assert!(!charge_ask::should_ask(
        true,
        false,
        charge_ask::HOME_DWELL_ASK_S,
        false
    ));
    assert!(charge_ask::should_ask(
        true,
        false,
        charge_ask::HOME_DWELL_ASK_S + 1.0,
        false
    ));
    assert!(!charge_ask::should_ask(true, false, f64::NAN, false));
    assert_eq!(charge_ask::dwell(f64::NAN, 10.0, true), 0.0);
    assert_eq!(
        charge_ask::level_after_yes(f64::NAN),
        charge_ask::CHARGED_LEVEL
    );
}

#[test]
fn seeded_traffic_ahead_rules() {
    let mut seed = Seed(0x7777_1111_AAAA_3333);
    for _ in 0..3_000 {
        let typical = seed.range(300.0, 20_000.0);
        let expected = typical * seed.range(0.6, 4.0);
        let meters = seed.range(1_000.0, 500_000.0);
        let learned = if seed.flip() {
            0.0
        } else {
            seed.range(1.0, 3_000.0)
        };
        let j = traffic_ahead::jam(expected, typical, meters, learned);
        // The jam speed is the road over the time it takes now.
        assert!(near(j[0], meters / expected / 0.447_04, 1e-9));
        let slow = expected - typical;
        let want = if slow > 0.0 { slow } else { learned };
        assert!(near(j[1], want / 60.0, 1e-9) && j[1] >= 0.0);

        // When it clears: the first quarter-hour mark under a quarter of now.
        let now = seed.range(1.0, 60.0);
        let delays: Vec<f64> = std::iter::once(now)
            .chain((0..seed.pick(12)).map(|_| seed.range(0.0, now)))
            .collect();
        let want = delays
            .iter()
            .enumerate()
            .skip(1)
            .take(8)
            .find(|(_, d)| **d < now * 0.25)
            .map(|(i, _)| i as f64 * 15.0);
        let got = traffic_ahead::clear_minutes(&delays);
        match want {
            Some(w) => assert_eq!(got, w),
            None => assert!(got.is_nan()),
        }

        // The way around: legal, faster by the least saving, and the jam still there.
        let through = seed.range(300.0, 9_000.0);
        let around = seed.range(300.0, 9_000.0);
        let legal = seed.flip();
        let clear = if seed.flip() {
            f64::NAN
        } else {
            seed.range(0.0, 7_200.0)
        };
        let to_jam = seed.range(0.0, 7_200.0);
        let save = seed.range(0.0, 900.0);
        let gone = clear < to_jam;
        let want = legal && !gone && around + save < through;
        assert_eq!(
            traffic_ahead::choose(through, around, legal, clear, to_jam, save),
            i64::from(want)
        );
    }
    let unknown = traffic_ahead::jam(f64::NAN, 600.0, 1_000.0, 120.0);
    assert!(unknown[0].is_nan() && unknown[1] == 2.0);
    assert!(traffic_ahead::jam(600.0, 0.0, 1_000.0, 0.0)[1].is_nan());
    assert_eq!(traffic_ahead::clear_minutes(&[0.0, 5.0]), 0.0);
    assert!(traffic_ahead::clear_minutes(&[]).is_nan());
    // A jam is not "clear" after the two-hour look ahead.
    let mut late = vec![40.0; 9];
    late.push(0.0);
    assert!(traffic_ahead::clear_minutes(&late).is_nan());
    assert_eq!(
        traffic_ahead::choose(f64::NAN, 100.0, true, f64::NAN, 0.0, 0.0),
        0
    );
    assert_eq!(
        traffic_ahead::choose(1_000.0, 900.0, true, f64::NAN, 10.0, -500.0),
        1
    );
}

/// The rest clock worked out the plain way.
fn rest_by_hand(inp: &[f64; 7]) -> [f64; 5] {
    let truck = inp[0] >= 0.5;
    let interval = inp[6].min(rest_clock::BREAK_INTERVAL_S);
    let rules: Vec<(f64, f64, f64, bool)> = if truck {
        vec![
            (1.0, inp[1], interval, true),
            (3.0, inp[1], rest_clock::TRUCK_BREAK_S, true),
            (4.0, inp[3], rest_clock::TRUCK_DRIVING_S, true),
            (5.0, inp[4], rest_clock::TRUCK_WINDOW_S, true),
        ]
    } else {
        vec![
            (1.0, inp[1], interval, true),
            (2.0, inp[2], rest_clock::CAR_BREAK_MILES, false),
        ]
    };
    let mut worst = (0.0, -1.0);
    for r in &rules {
        if r.1 / r.2 > worst.1 {
            worst = (r.0, r.1 / r.2);
        }
    }
    let secs = rules
        .iter()
        .filter(|r| r.3)
        .map(|r| (r.2 - r.1).max(0.0))
        .fold(f64::INFINITY, f64::min);
    let phase = if worst.1 >= 1.0 {
        2.0
    } else if worst.1 >= rest_clock::WARN_FRACTION {
        1.0
    } else {
        0.0
    };
    let long = if truck {
        let left = (rest_clock::TRUCK_DRIVING_S - inp[3]).min(rest_clock::TRUCK_WINDOW_S - inp[4]);
        if left <= 0.0 {
            2.0
        } else if left <= rest_clock::TRUCK_TOO_LONG_WARN_S {
            1.0
        } else {
            0.0
        }
    } else if inp[5] >= rest_clock::CAR_TOO_LONG_HARD_S {
        2.0
    } else if inp[5] >= rest_clock::CAR_TOO_LONG_WARN_S {
        1.0
    } else {
        0.0
    };
    let miles = if truck {
        f64::NAN
    } else {
        (rest_clock::CAR_BREAK_MILES - inp[2]).max(0.0)
    };
    [phase, worst.0, secs, miles, long]
}

#[test]
fn seeded_rest_clocks_hold_the_break_rules() {
    let mut seed = Seed(0x5151_ABAB_0101_FEFE);
    for _ in 0..6_000 {
        let inp = [
            if seed.flip() { 1.0 } else { 0.0 },
            seed.range(0.0, 36_000.0),
            seed.range(0.0, 160.0),
            seed.range(0.0, 45_000.0),
            seed.range(0.0, 56_000.0),
            seed.range(0.0, 40_000.0),
            seed.range(600.0, 14_400.0),
        ];
        let got = rest_clock::evaluate(&inp);
        let want = rest_by_hand(&inp);
        for k in [0, 1, 2, 4] {
            assert!(
                near(got[k], want[k], 1e-12),
                "slot {k}: {got:?} {want:?} {inp:?}"
            );
        }
        assert!(got[3].is_nan() == want[3].is_nan() && (got[3].is_nan() || got[3] == want[3]));
        // A break is never later than two hours of driving, whatever the slider.
        if inp[1] >= rest_clock::BREAK_INTERVAL_S {
            assert_eq!(got[0], 2.0);
        }
        assert!(got[2] >= 0.0 && got[2] <= rest_clock::BREAK_INTERVAL_S);
    }
    let car = |drive: f64, miles: f64, road: f64| {
        rest_clock::evaluate(&[0.0, drive, miles, 0.0, 0.0, road, 7_200.0])
    };
    // The warning starts at 75 percent, that mark included.
    assert_eq!(car(5_400.0, 0.0, 0.0)[0], 1.0);
    assert_eq!(car(5_399.0, 0.0, 0.0)[0], 0.0);
    assert_eq!(car(7_200.0, 0.0, 0.0)[..2], [2.0, 1.0]);
    assert_eq!(car(0.0, 75.0, 0.0)[..2], [1.0, 2.0]);
    assert_eq!(car(0.0, 100.0, 0.0)[..2], [2.0, 2.0]);
    // Too long for a car: warned at 9 h 30 min, the hard line at 10 h.
    assert_eq!(car(0.0, 0.0, 34_199.0)[4], 0.0);
    assert_eq!(car(0.0, 0.0, 34_200.0)[4], 1.0);
    assert_eq!(car(0.0, 0.0, 36_000.0)[4], 2.0);
    let truck = |drive: f64, off10: f64, window: f64| {
        rest_clock::evaluate(&[1.0, drive, 0.0, off10, window, 0.0, 7_200.0])
    };
    assert_eq!(truck(0.0, 39_600.0, 0.0)[..2], [2.0, 4.0]);
    assert_eq!(truck(0.0, 0.0, 50_400.0)[..2], [2.0, 5.0]);
    assert_eq!(truck(0.0, 37_800.0, 0.0)[4], 1.0);
    assert_eq!(truck(0.0, 37_799.0, 0.0)[4], 0.0);
    assert_eq!(truck(0.0, 0.0, 48_600.0)[4], 1.0);
    assert!(truck(0.0, 0.0, 0.0)[3].is_nan());
    // A slider that is not a number falls back to two hours; too few inputs say "ok".
    assert_eq!(
        rest_clock::evaluate(&[0.0, 7_200.0, 0.0, 0.0, 0.0, 0.0, f64::NAN])[0],
        2.0
    );
    assert_eq!(rest_clock::evaluate(&[0.0, 9_000.0])[0], 0.0);
}

// ---------------------------------------------------------------------------
// Small rules: key boxes (S1), the walkthrough radio (E3), the plan run (T1).
// ---------------------------------------------------------------------------

use flows_core::{link_setup, plan_run, walkthrough_radio};

#[test]
fn key_boxes_radio_and_the_plan_run() {
    for test in -1..4 {
        assert_eq!(link_setup::box_state(test, true), link_setup::GREY);
        let want = match test {
            1 => link_setup::GREEN,
            2 => link_setup::RED,
            _ => link_setup::GREY,
        };
        assert_eq!(link_setup::box_state(test, false), want);
    }

    let table = ["US", "gb", " CA ", "RU", "DE"];
    assert_eq!(walkthrough_radio::pick("us", &table), 0);
    assert_eq!(walkthrough_radio::pick(" GB ", &table), 1);
    assert_eq!(walkthrough_radio::pick("ca", &table), 2);
    assert_eq!(walkthrough_radio::pick("de", &table), 4);
    assert_eq!(walkthrough_radio::pick("FR", &table), -1);
    assert_eq!(walkthrough_radio::pick("", &table), -1);
    for barred in ["RU", "ru", "CN", "IR", "KP", " kp "] {
        assert_eq!(
            walkthrough_radio::pick(barred, &["RU", "CN", "IR", "KP"]),
            -1
        );
        assert_eq!(walkthrough_radio::pick(barred, &table), -1);
    }

    use plan_run::*;
    let mut seed = Seed(0x4242_4242_1717_1717);
    let mut finished = [0usize; 3];
    for _ in 0..3_000 {
        let mut state = IDLE;
        let mut clock = 0.0;
        let mut in_order = 0; // how many of the four steps came in order
        for _ in 0..40 {
            let event = seed.pick(6) as i64;
            clock += seed.range(0.0, 2_500.0);
            let before = state;
            state = next(state, event, clock);
            if is_terminal(before) {
                // Every plan ends, and an ended plan never starts again.
                assert_eq!(state, before);
                continue;
            }
            if clock >= PLAN_BOUND_MS {
                assert_eq!(state, TIMED_OUT);
            } else if event == EV_FAILED {
                assert_eq!(state, FAILED);
            } else if event == in_order && event <= EV_PRESENTED {
                in_order += 1;
                assert_eq!(state, before + 1);
            } else {
                assert_eq!(state, before);
            }
        }
        // 40 steps of up to 2.5 s always pass the 30 s bound.
        assert!(is_terminal(state));
        if state == DONE {
            assert_eq!(in_order, 4);
        }
        finished[(state - DONE) as usize] += 1;
    }
    assert!(finished.iter().all(|n| *n > 0), "{finished:?}");
    assert_eq!(next(ROUTING, EV_ROUTED, f64::NAN), TIMED_OUT);
    assert_eq!(next(ROUTING, EV_ROUTED, PLAN_BOUND_MS), TIMED_OUT);
    assert_eq!(next(ROUTING, EV_ROUTED, PLAN_BOUND_MS - 1.0), PRESENTING);
    assert_eq!(next(IDLE, EV_ROUTED, 0.0), IDLE);
}

// ---------------------------------------------------------------------------
// Places along the road (E1), route choices and limits (P3, P4).
// ---------------------------------------------------------------------------

use flows_core::{places_along, route_variety};

const DEGREE_M: f64 = 111_320.0;
const MILE_M: f64 = 1_609.344;

#[test]
fn seeded_places_along_a_road() {
    let mut seed = Seed(0xACE0_ACE0_BEEF_BEEF);
    for _ in 0..600 {
        // A road straight north from 40 to 41 degrees, cut in n points.
        let n = 2 + seed.pick(30);
        let route: Vec<f64> = (0..n)
            .flat_map(|i| [40.0 + i as f64 / (n - 1) as f64, -90.0])
            .collect();
        let m = seed.pick(40);
        let cand: Vec<f64> = (0..m)
            .flat_map(|_| [seed.range(39.9, 41.1), -90.0 + seed.range(-0.12, 0.12)])
            .collect();
        let reach = seed.range(0.0, 5.0);
        let out = places_along::corridor(&route, n, &cand, m, reach);
        assert_eq!(out.len() % 3, 0);
        let mut kept = vec![false; m];
        let mut last = (-1.0, -1.0);
        for row in out.chunks(3) {
            let c = row[0] as usize;
            let (lat, lon) = (cand[2 * c], cand[2 * c + 1]);
            let on = lat.clamp(40.0, 41.0);
            let east = (lon + 90.0) * DEGREE_M * lat.to_radians().cos();
            let off = ((lat - on) * DEGREE_M).hypot(east) / MILE_M;
            assert!(
                near(row[1], off, 1e-2) && row[1] <= reach,
                "{} {}",
                row[1],
                off
            );
            assert!(near(row[2], (on - 40.0) * DEGREE_M / MILE_M, 1e-2));
            // In order along the road, ties by the place's own order.
            assert!((row[2], row[0]) > last);
            last = (row[2], row[0]);
            kept[c] = true;
        }
        // Every place left out is farther than the reach.
        for c in (0..m).filter(|c| !kept[*c]) {
            let (lat, lon) = (cand[2 * c], cand[2 * c + 1]);
            let on = lat.clamp(40.0, 41.0);
            let east = (lon + 90.0) * DEGREE_M * lat.to_radians().cos();
            assert!(((lat - on) * DEGREE_M).hypot(east) / MILE_M > reach * (1.0 - 1e-2));
        }

        // A point along the road by its mile.
        let mile = seed.range(0.0, 69.0);
        let at = route_variety::point_at_mile(&route, n, mile);
        assert!(near(at[0], 40.0 + mile * MILE_M / DEGREE_M, 1e-4) && at[1] == -90.0);
        assert!(at[2].abs() < 1e-6 || (at[2] - 360.0).abs() < 1e-6);
    }
    let road = [40.0, -90.0, 41.0, -90.0];
    assert!(
        places_along::corridor(&road, 2, &[f64::NAN, -90.0, 40.5, f64::INFINITY], 2, 5.0)
            .is_empty()
    );
    assert!(places_along::corridor(&road, 1, &[40.5, -90.0], 1, 5.0).is_empty());
    assert!(places_along::corridor(&road, 2, &[40.5, -90.0], 1, f64::NAN).is_empty());
    assert_eq!(
        places_along::corridor(&road, 2, &[40.5, -90.0], 1, 0.0).len(),
        3
    );
    assert!(route_variety::point_at_mile(&road, 2, 70.0)[0].is_nan());
    assert!(route_variety::point_at_mile(&road, 2, -1.0)[0].is_nan());
    assert!(route_variety::point_at_mile(&road, 1, 1.0)[0].is_nan());
}

#[test]
fn seeded_routes_never_break_a_limit() {
    let mut seed = Seed(0x0F0F_F0F0_3C3C_C3C3);
    let nan = f64::NAN;
    let (mut legal_seen, mut barred_seen) = (0, 0);
    for _ in 0..4_000 {
        let n = 1 + seed.pick(6);
        let maybe = |seed: &mut Seed, lo: f64, hi: f64| {
            if seed.pick(4) == 0 {
                nan
            } else {
                seed.range(lo, hi)
            }
        };
        let limits = [
            seed.range(1.2, 4.5),
            seed.range(0.0, 0.5),
            if seed.pick(3) == 0 {
                nan
            } else {
                seed.range(0.0, 80_000.0)
            },
            seed.range(3.0, 20.0),
            if seed.flip() { 1.0 } else { 0.0 },
            0.0,
        ];
        let mut facts = Vec::new();
        for _ in 0..n {
            facts.extend([
                maybe(&mut seed, 2.0, 6.0),
                maybe(&mut seed, 0.0, 25.0),
                maybe(&mut seed, 5_000.0, 100_000.0),
                if seed.flip() { 1.0 } else { 0.0 },
                if seed.flip() { 1.0 } else { 0.0 },
                seed.range(1.0, 2.2),
                seed.range(600.0, 9_000.0),
                seed.range(5_000.0, 400_000.0),
            ]);
        }
        let got = route_variety::legal(&facts, n, &limits);
        assert_eq!(got.len(), n);
        for i in 0..n {
            let f = &facts[i * 8..i * 8 + 8];
            // The calmest road of the same kind (highway or not).
            let calmest = (0..n)
                .filter(|j| facts[j * 8 + 3] == f[3])
                .map(|j| facts[j * 8 + 5])
                .fold(f64::INFINITY, f64::min);
            let breaks = [
                f[0] <= limits[0] + limits[1], // a bridge too low (unknown never bars)
                f[1] >= limits[3],             // too steep
                limits[2] > 0.0 && f[2] < limits[2], // a bridge too weak
                limits[4] == 1.0 && f[3] == 1.0, // a highway when avoided
                f[5] > calmest + route_variety::TRAFFIC_ALLOWANCE, // far busier than the calmest
            ];
            assert_eq!(
                got[i] == 1.0,
                !breaks.iter().any(|b| *b),
                "{f:?} {limits:?} {breaks:?}"
            );
            if got[i] == 1.0 {
                legal_seen += 1;
            } else {
                barred_seen += 1;
            }
            let ratios: Vec<f64> = (0..n).map(|j| facts[j * 8 + 5]).collect();
            let kinds: Vec<f64> = (0..n).map(|j| facts[j * 8 + 3]).collect();
            assert_eq!(route_variety::keeps_traffic(&ratios, &kinds, i), !breaks[4]);
        }
        // Too little told is never a pass.
        assert!(route_variety::legal(&facts[..facts.len() - 1], n, &limits)
            .iter()
            .all(|x| *x == 0.0));
        assert!(route_variety::legal(&facts, n, &limits[..5])
            .iter()
            .all(|x| *x == 0.0));

        // The search for three roads always ends, with enough or a reason.
        let (mut legal, mut extra, mut flavours, mut dry) =
            (seed.pick(3) as i64, 0i64, seed.pick(4) as i64, 0i64);
        let mut steps = 0;
        let end = loop {
            let step = route_variety::next(legal, extra, flavours, dry);
            steps += 1;
            assert!(
                steps <= 4 + route_variety::MAX_EXTRA + 1,
                "the search never ended"
            );
            match step {
                1 => {
                    assert!(flavours > 0 && legal < route_variety::WANT);
                    flavours -= 1;
                    legal += i64::from(seed.pick(3) == 0);
                }
                2 => {
                    assert!(
                        flavours == 0
                            && extra < route_variety::MAX_EXTRA
                            && dry < route_variety::DRY_STREAK_STOP
                    );
                    extra += 1;
                    if seed.pick(3) == 0 {
                        legal += 1;
                        dry = 0;
                    } else {
                        dry += 1;
                    }
                }
                other => break other,
            }
        };
        match end {
            0 => assert!(legal >= route_variety::WANT),
            100 => assert!(legal < route_variety::WANT && dry >= route_variety::DRY_STREAK_STOP),
            101 => assert!(legal < route_variety::WANT && extra >= route_variety::MAX_EXTRA),
            other => panic!("no such answer {other}"),
        }

        // A way-around point: pushed sideways from the middle, sides taking turns.
        let (a, b) = (
            (seed.range(30.0, 48.0), seed.range(-120.0, -75.0)),
            (seed.range(30.0, 48.0), seed.range(-120.0, -75.0)),
        );
        let len = flows_core::geo::meters(a.0, a.1, b.0, b.1);
        let mid = ((a.0 + b.0) / 2.0, (a.1 + b.1) / 2.0);
        let salt = seed.next();
        let mut sides = Vec::new();
        for attempt in 0..6 {
            let v = route_variety::via(a.0, a.1, b.0, b.1, attempt, salt);
            let push = (len * route_variety::VIA_OFFSETS[attempt as usize % 3])
                .min(route_variety::VIA_CAP_M);
            assert!(
                near(
                    flows_core::geo::meters(mid.0, mid.1, v[0], v[1]),
                    push,
                    0.02
                ),
                "push"
            );
            let scale = mid.0.to_radians().cos();
            let cross = (b.1 - a.1) * scale * (v[0] - mid.0) - (b.0 - a.0) * (v[1] - mid.1) * scale;
            sides.push(cross > 0.0);
        }
        assert!(sides.windows(2).all(|w| w[0] != w[1]), "sides take turns");

        // The picked road is drawn last, the others in order.
        let count = seed.pick(7) as i64;
        let picked = seed.pick(9) as i64 - 1;
        let order: Vec<i64> = route_variety::draw_order(count, picked)
            .iter()
            .map(|x| *x as i64)
            .collect();
        let mut want: Vec<i64> = (0..count).filter(|i| *i != picked).collect();
        if (0..count).contains(&picked) {
            want.push(picked);
        }
        assert_eq!(order, want);
    }
    assert!(legal_seen > 500 && barred_seen > 500);
    // A limit met exactly: the bridge at the rig's height bars, the weight limit at the rig's weight carries.
    let limits = [4.0, 0.3, 30_000.0, 10.0, 0.0, 0.0];
    let fact =
        |clear: f64, grade: f64, weight: f64| [clear, grade, weight, 0.0, 0.0, 1.0, 600.0, 9_000.0];
    assert_eq!(
        route_variety::legal(&fact(4.3, 5.0, 40_000.0), 1, &limits),
        [0.0]
    );
    assert_eq!(
        route_variety::legal(&fact(4.31, 5.0, 30_000.0), 1, &limits),
        [1.0]
    );
    assert_eq!(
        route_variety::legal(&fact(4.31, 10.0, 30_000.0), 1, &limits),
        [0.0]
    );
    assert_eq!(
        route_variety::legal(&fact(4.31, 9.9, 29_999.0), 1, &limits),
        [0.0]
    );
    assert_eq!(
        route_variety::legal(&fact(nan, nan, nan), 1, &limits),
        [1.0]
    );
}

// ---------------------------------------------------------------------------
// The share link (P12): a link rebuilds the same plan.
// ---------------------------------------------------------------------------

use flows_core::share_link::{self, HEAD, MAX_LEN, MAX_NAME_CHARS, MAX_STOPS};

const NAME_BITS: [&str; 10] = [
    "Home",
    "Mom & Dad",
    "Café 9",
    "a;b=c",
    "100%",
    "東京",
    "Rest stop #2",
    "",
    "O'Hare",
    "x y z",
];
const BENT: &[u8] = b" &=;,%_-.0123456789abcxyz";

fn same(a: f64, b: f64, tol: f64) -> bool {
    (a.is_nan() && b.is_nan()) || (a - b).abs() <= tol
}

/// Whatever opens holds only numbers a plan can have.
fn plan_in_range(plan: &share_link::Decoded) {
    let n = &plan.nums;
    assert!(
        n.len() >= HEAD && (n.len() - HEAD).is_multiple_of(2) && (n.len() - HEAD) / 2 <= MAX_STOPS
    );
    let place =
        |lat: f64, lon: f64| (-90.0..=90.0).contains(&lat) && (-180.0..=180.0).contains(&lon);
    assert!((n[0].is_nan() && n[1].is_nan()) || place(n[0], n[1]));
    assert!(place(n[2], n[3]));
    for (slot, top) in [(4, 30.0), (5, 200_000.0), (6, 100.0), (7, 1.0), (8, 99.0)] {
        assert!(n[slot].is_nan() || (0.0..=top).contains(&n[slot]));
    }
    assert!(n[HEAD..].chunks(2).all(|p| place(p[0], p[1])));
    assert!(plan
        .names
        .iter()
        .all(|s| s.chars().count() <= MAX_NAME_CHARS && !s.contains('\u{1f}')));
}

#[test]
fn seeded_share_links_rebuild_the_same_plan() {
    let mut seed = Seed(0x5AA5_C33C_0FF0_9669);
    let nan = f64::NAN;
    let mut dropped = 0;
    for _ in 0..1_500 {
        let count = seed.pick(MAX_STOPS + 4);
        let mut nums = vec![
            seed.range(-89.0, 89.0),
            seed.range(-179.0, 179.0),
            seed.range(-89.0, 89.0),
            seed.range(-179.0, 179.0),
            if seed.flip() {
                nan
            } else {
                seed.range(0.0, 30.0)
            },
            if seed.flip() {
                nan
            } else {
                seed.range(0.0, 200_000.0)
            },
            if seed.flip() {
                nan
            } else {
                seed.range(0.0, 100.0)
            },
            if seed.flip() {
                nan
            } else {
                seed.pick(2) as f64
            },
            if seed.flip() {
                nan
            } else {
                seed.pick(100) as f64
            },
        ];
        if seed.pick(4) == 0 {
            nums[0] = nan;
            nums[1] = nan;
        }
        for _ in 0..count {
            nums.push(seed.range(-89.0, 89.0));
            nums.push(seed.range(-179.0, 179.0));
        }
        let long = seed.pick(12) == 0;
        let mut names: Vec<String> = Vec::new();
        for _ in 0..count + 2 {
            names.push(if long && seed.flip() {
                "東".repeat(100)
            } else {
                NAME_BITS[seed.pick(NAME_BITS.len())].to_string()
            });
        }
        let refs: Vec<&str> = names.iter().map(String::as_str).collect();
        let link = share_link::encode(&nums, &refs, count);
        assert!(
            link.starts_with("flows://plan?v=1&") && link.len() <= MAX_LEN && link.is_ascii(),
            "{link}"
        );
        let plan = share_link::decode(&link).expect("a made link opens");
        plan_in_range(&plan);

        // Stops are only ever dropped from the end, and only to fit.
        let kept = (plan.nums.len() - HEAD) / 2;
        assert!(kept <= count.min(MAX_STOPS));
        if kept < count.min(MAX_STOPS) {
            dropped += 1;
            assert!(long);
        }
        #[allow(clippy::needless_range_loop)] // both sides are indexed, so a short list still fails
        for k in 0..4 {
            assert!(same(plan.nums[k], nums[k], 5.1e-6));
        }
        assert!(same(plan.nums[4], nums[4], 0.005_1));
        assert!(same(plan.nums[5], nums[5], 0.51));
        assert!(same(plan.nums[6], nums[6], 0.051));
        assert!(same(plan.nums[7], nums[7], 0.0) && same(plan.nums[8], nums[8], 0.0));
        #[allow(clippy::needless_range_loop)] // both sides are indexed, so a short list still fails
        for k in HEAD..HEAD + 2 * kept {
            assert!(same(plan.nums[k], nums[k], 5.1e-6));
        }
        assert_eq!(plan.names.len(), kept + 2);
        for (got, sent) in plan.names.iter().zip(&names) {
            assert_eq!(*got, sent.chars().take(MAX_NAME_CHARS).collect::<String>());
        }

        // The opened plan makes the very same link again.
        let again: Vec<&str> = plan.names.iter().map(String::as_str).collect();
        assert_eq!(share_link::encode(&plan.nums, &again, kept), link);
        let flat = share_link::decode_flat(&link);
        assert_eq!(flat.len(), 1 + HEAD + 1 + 2 * kept);
        assert_eq!((flat[0], flat[1 + HEAD]), (share_link::OK, kept as f64));
        assert!(flat[1..=HEAD]
            .iter()
            .zip(&plan.nums)
            .all(|(a, b)| same(*a, *b, 0.0)));
        assert_eq!(flat[2 + HEAD..], plan.nums[HEAD..]);
        assert_eq!(share_link::names_joined(&link), plan.names.join("\u{1f}"));

        // A damaged link is refused or still holds only numbers a plan can have.
        let mut bytes = link.clone().into_bytes();
        let at = seed.pick(bytes.len());
        bytes[at] = BENT[seed.pick(BENT.len())];
        let bent = String::from_utf8(bytes).expect("ascii");
        match share_link::decode(&bent) {
            Ok(p) => plan_in_range(&p),
            Err(code) => {
                assert!((1.0..=5.0).contains(&code));
                assert_eq!(share_link::decode_flat(&bent), [code]);
                assert_eq!(share_link::names_joined(&bent), "-");
            }
        }
    }
    assert!(dropped > 20, "{dropped}");
}

#[test]
fn share_links_refuse_what_is_not_a_plan() {
    use share_link::{decode, BAD_NUMBER, BAD_VERSION, MALFORMED, TOO_LONG, TOO_MANY_STOPS};
    let base = "flows://plan?v=1&e=10.00000,20.00000";
    assert!(decode(base).is_ok());
    let refused = |link: &str| decode(link).err();
    for (link, why) in [
        ("flows://plan?v=2&e=10,20".to_string(), BAD_VERSION),
        ("flows://plan?e=10,20".to_string(), BAD_VERSION),
        ("flows://plan?v=1".to_string(), MALFORMED),
        ("http://plan?v=1&e=10,20".to_string(), MALFORMED),
        ("".to_string(), MALFORMED),
        (format!("{base}&e=1,1"), MALFORMED),
        (format!("{base}&zz=1"), MALFORMED),
        (format!("{base}&novalue"), MALFORMED),
        ("flows://plan?v=1&e=91,20".to_string(), BAD_NUMBER),
        ("flows://plan?v=1&e=-90.1,20".to_string(), BAD_NUMBER),
        ("flows://plan?v=1&e=10,181".to_string(), BAD_NUMBER),
        ("flows://plan?v=1&e=10,-180.5".to_string(), BAD_NUMBER),
        ("flows://plan?v=1&e=abc,1".to_string(), BAD_NUMBER),
        ("flows://plan?v=1&e=nan,1".to_string(), BAD_NUMBER),
        ("flows://plan?v=1&e=10".to_string(), BAD_NUMBER),
        (format!("{base}&s=95,0"), BAD_NUMBER),
        (format!("{base}&w=1,1;2,200"), BAD_NUMBER),
        (format!("{base}&l=31,_,_,_"), BAD_NUMBER),
        (format!("{base}&l=-1,_,_,_"), BAD_NUMBER),
        (format!("{base}&l=inf,_,_,_"), BAD_NUMBER),
        (format!("{base}&l=_,200001,_,_"), BAD_NUMBER),
        (format!("{base}&l=_,_,101,_"), BAD_NUMBER),
        (format!("{base}&l=_,_,_,2"), BAD_NUMBER),
        (format!("{base}&l=_,_,_"), MALFORMED),
        (format!("{base}&l=_,_,_,_,_"), MALFORMED),
        (format!("{base}&r=100"), BAD_NUMBER),
        (format!("{base}&r=-1"), BAD_NUMBER),
        (format!("{base}&n=a;%1F"), MALFORMED),
        (format!("{base}&n=%zz"), MALFORMED),
        (format!("{base}&n=%4"), MALFORMED),
        (format!("{base}&n=%FF"), MALFORMED),
        (
            format!("{base}&n={}", "a".repeat(MAX_NAME_CHARS + 1)),
            MALFORMED,
        ),
        (
            format!("{base}&w={}", vec!["1,1"; MAX_STOPS + 1].join(";")),
            TOO_MANY_STOPS,
        ),
    ] {
        assert_eq!(refused(&link), Some(why), "{link}");
    }
    // The edges that still open.
    for link in [
        format!("{base}&l=30,200000,100,1&r=99"),
        format!("{base}&l=0,0,0,0&r=0"),
        format!("{base}&s=-90,-180"),
        "flows://plan?v=1&e=90,180".to_string(),
        format!("{base}&n={}", "a".repeat(MAX_NAME_CHARS)),
        format!("{base}&w={}", vec!["1,1"; MAX_STOPS].join(";")),
    ] {
        assert!(decode(&link).is_ok(), "{link}");
    }
    // The longest link that opens, and one byte more.
    let mut full = format!("{base}&n=a");
    while full.len() + 2 <= MAX_LEN {
        full.push_str(";a");
    }
    while full.len() < MAX_LEN {
        full.push('a');
    }
    assert!(decode(&full).is_ok());
    full.push('a');
    assert_eq!(refused(&full), Some(TOO_LONG));

    // No link is made without an end, or from a number that is not one.
    let nan = f64::NAN;
    let plan = [1.0, 2.0, 3.0, 4.0, nan, nan, nan, nan, nan, 5.0, 6.0];
    assert!(!share_link::encode(&plan, &["a", "b", "c"], 1).is_empty());
    assert!(share_link::encode(&plan, &["a", "b", "c"], 2).is_empty());
    assert!(share_link::encode(&plan[..8], &[], 0).is_empty());
    for slot in [2, 3] {
        let mut bad = plan;
        bad[slot] = nan;
        assert!(share_link::encode(&bad, &[], 1).is_empty());
    }
    for slot in [0, 1, 2, 3, 9, 10] {
        let mut bad = plan;
        bad[slot] = f64::INFINITY;
        assert!(share_link::encode(&bad, &[], 1).is_empty());
    }
    // No start is fine: the plan starts where the driver is.
    let from_here = [nan, nan, 3.0, 4.0, nan, nan, nan, nan, nan];
    let opened = decode(&share_link::encode(&from_here, &["", "End"], 0)).expect("opens");
    assert!(opened.nums[0].is_nan() && opened.nums[1].is_nan() && opened.nums[2] == 3.0);
}

// ---------------------------------------------------------------------------
// The delivery link: a dispatcher's drops arrive as sent or not at all.
// ---------------------------------------------------------------------------

use flows_core::delivery_link::{self, BAD_PHONE, MAX_DROPS};

const DROP_NAMES: [&str; 8] = ["Dock 4|B", "+1 & -2", "-", "", "   ", "a&p=1", "#?/", "😀"];

/// Whatever opens holds only what a delivery can have, and reads the same
/// through the flat forms the app uses.
fn delivery_holds(link: &str, d: &delivery_link::Delivery) {
    assert!((1..=MAX_DROPS).contains(&d.drops.len()) && d.names.len() == d.drops.len());
    assert!(d
        .drops
        .iter()
        .all(|&(a, b)| (-90.0..=90.0).contains(&a) && (-180.0..=180.0).contains(&b)));
    assert!(d.names.iter().all(|s| !s.trim().is_empty()
        && s.chars().count() <= MAX_NAME_CHARS
        && !s.chars().any(|c| c < ' '
            || c == '\u{7f}'
            || ('\u{202a}'..='\u{202e}').contains(&c)
            || ('\u{2066}'..='\u{2069}').contains(&c))));
    let digits = d.phone.strip_prefix('+').unwrap_or(&d.phone);
    assert!(
        d.phone.is_empty()
            || ((7..=15).contains(&digits.len()) && digits.bytes().all(|b| b.is_ascii_digit()))
    );
    let mut flat = vec![delivery_link::OK, d.drops.len() as f64];
    flat.extend(d.drops.iter().flat_map(|&(a, b)| [a, b]));
    assert_eq!(delivery_link::decode_flat(link), flat);
    assert_eq!(delivery_link::names_joined(link), d.names.join("\u{1f}"));
    assert_eq!(delivery_link::phone(link), d.phone);
}

#[test]
fn seeded_delivery_links_rebuild_the_same_delivery() {
    let mut seed = Seed(0x1D07_D0C5_9E37_79B9);
    let mut too_long = 0;
    for _ in 0..1_500 {
        let count = 1 + seed.pick(MAX_DROPS);
        let drops: Vec<(f64, f64)> = (0..count)
            .map(|_| (seed.range(-89.0, 89.0), seed.range(-179.0, 179.0)))
            .collect();
        let long = seed.pick(10) == 0;
        let names: Vec<String> = (0..if seed.pick(5) == 0 { 0 } else { count })
            .map(|_| match seed.pick(3) {
                _ if long => "東".repeat(100),
                0 => DROP_NAMES[seed.pick(DROP_NAMES.len())].to_string(),
                _ => NAME_BITS[seed.pick(NAME_BITS.len())].to_string(),
            })
            .collect();
        let phone = if seed.flip() {
            String::new()
        } else {
            let plus = if seed.flip() { "+" } else { "" };
            let digits: String = (0..7 + seed.pick(9))
                .map(|_| char::from(b'0' + seed.pick(10) as u8))
                .collect();
            format!("{plus}{digits}")
        };
        let refs: Vec<&str> = names.iter().map(String::as_str).collect();
        let link = delivery_link::encode(&drops, &refs, &phone);
        if link.is_empty() {
            // Only a link too long to open is not made: no drop is left out.
            assert!(long && !names.is_empty(), "{drops:?} {names:?} {phone}");
            too_long += 1;
            continue;
        }
        assert!(
            link.starts_with("flows://delivery?v=1&d=") && link.len() <= MAX_LEN && link.is_ascii(),
            "{link}"
        );
        let d = delivery_link::decode(&link).expect("a made link opens");
        delivery_holds(&link, &d);
        assert_eq!((d.drops.len(), &d.phone), (count, &phone));
        for (got, sent) in d.drops.iter().zip(&drops) {
            assert!(same(got.0, sent.0, 5.1e-6) && same(got.1, sent.1, 5.1e-6));
        }
        for (k, got) in d.names.iter().enumerate() {
            let sent: String = names
                .get(k)
                .map(|s| s.chars().take(MAX_NAME_CHARS).collect())
                .unwrap_or_default();
            assert_eq!(*got, if sent.trim().is_empty() { "-" } else { &sent });
        }

        // A damaged link is refused whole or still holds only a delivery.
        let mut bytes = link.clone().into_bytes();
        let at = seed.pick(bytes.len());
        bytes[at] = BENT[seed.pick(BENT.len())];
        let bent = String::from_utf8(bytes).expect("ascii");
        match delivery_link::decode(&bent) {
            Ok(d) => delivery_holds(&bent, &d),
            Err(code) => {
                assert!((1.0..=BAD_PHONE).contains(&code));
                assert_eq!(delivery_link::decode_flat(&bent), [code]);
                assert_eq!(delivery_link::names_joined(&bent), "-");
                assert_eq!(delivery_link::phone(&bent), "");
            }
        }
        // A second copy of any key, or one drop more than the names, refuses.
        let parts: Vec<&str> = link.split(['?', '&']).skip(1).collect();
        let twice = format!("{link}&{}", parts[seed.pick(parts.len())]);
        assert!(delivery_link::decode(&twice).is_err(), "{twice}");
        if !names.is_empty() {
            let more = link.replacen("&d=", "&d=1,1;", 1);
            assert!(delivery_link::decode(&more).is_err(), "{more}");
        }
    }
    assert!(too_long > 20, "{too_long}");
}

#[test]
fn delivery_links_refuse_what_is_not_a_delivery() {
    use delivery_link::{decode, BAD_NUMBER, BAD_VERSION, MALFORMED, TOO_LONG, TOO_MANY_STOPS};
    let base = "flows://delivery?v=1&d=10.00000,20.00000";
    let two = format!("{base};1,2");
    let mut cases = vec![
        ("flows://delivery?v=2&d=10,20".to_string(), BAD_VERSION),
        ("flows://delivery?d=10,20".to_string(), BAD_VERSION),
        ("flows://delivery?v=1".to_string(), MALFORMED),
        ("flows://plan?v=1&d=10,20".to_string(), MALFORMED),
        ("http://delivery?v=1&d=10,20".to_string(), MALFORMED),
        ("flows://delivery/?v=1&d=10,20".to_string(), MALFORMED),
        (String::new(), MALFORMED),
        (format!("{base}&d=1,1"), MALFORMED),
        (format!("{base}&e=1,1"), MALFORMED),
        (format!("{base}&novalue"), MALFORMED),
        (format!("{two}&n=a"), MALFORMED),
        (format!("{base}&n=a;b"), MALFORMED),
        (format!("{base}&n=%zz"), MALFORMED),
        (format!("{base}&n=%FF"), MALFORMED),
        (
            format!("{base}&n={}", "a".repeat(MAX_NAME_CHARS + 1)),
            MALFORMED,
        ),
        ("flows://delivery?v=1&d=91,20".to_string(), BAD_NUMBER),
        ("flows://delivery?v=1&d=10,181".to_string(), BAD_NUMBER),
        ("flows://delivery?v=1&d=nan,1".to_string(), BAD_NUMBER),
        ("flows://delivery?v=1&d=".to_string(), BAD_NUMBER),
        (format!("{base};"), BAD_NUMBER),
        (
            format!("{base}{}", ";1,1".repeat(MAX_DROPS)),
            TOO_MANY_STOPS,
        ),
    ];
    for mark in [
        "%00",
        "%0A",
        "%1F",
        "%7F",
        "%E2%80%AA",
        "%E2%80%AE",
        "%E2%81%A6",
        "%E2%81%A9",
    ] {
        cases.push((format!("{base}&n=a{mark}b"), MALFORMED));
    }
    for phone in [
        "",
        "+",
        "123456",
        "1234567890123456",
        "++14145550123",
        "1414555012+",
        "414-555-0123",
        "+1 4145550123",
        "%2B14145550123",
        "41455501a3",
        "１２３４５６７",
    ] {
        cases.push((format!("{base}&p={phone}"), BAD_PHONE));
    }
    for (link, why) in cases {
        assert_eq!(decode(&link).err(), Some(why), "{link}");
    }
    // The edges that still open.
    for link in [
        format!("{base}{}", ";1,1".repeat(MAX_DROPS - 1)),
        format!("{base}&p=1234567"),
        format!("{base}&p=+123456789012345"),
        format!("{base}&n={}", "a".repeat(MAX_NAME_CHARS)),
        // The neighbours of the barred marks are ordinary text.
        format!("{base}&n=%20a%E2%80%A9%E2%80%AF%E2%81%A5%E2%81%AA"),
        "flows://delivery?d=-90,-180;90,180&v=1".to_string(),
    ] {
        delivery_holds(&link, &decode(&link).expect(&link));
    }
    // The longest link that opens, and one byte more.
    let padded = format!("flows://delivery?v=1&d={}10,20", "0".repeat(MAX_LEN - 28));
    assert_eq!(padded.len(), MAX_LEN);
    assert!(decode(&padded).is_ok());
    let over = padded.replacen("d=", "d=0", 1);
    assert_eq!(decode(&over).err(), Some(TOO_LONG));

    // No link is made that would not open.
    let one = [(1.0, 2.0)];
    assert!(!delivery_link::encode(&one, &["a"], "1234567").is_empty());
    for (drops, names, phone) in [
        (&one[..0], &[][..], ""),
        (&one[..], &["a", "b"][..], ""),
        (&one[..], &["a\nb"][..], ""),
        (&one[..], &[][..], "123&v=1"),
        (&[(f64::NAN, 2.0)][..], &[][..], ""),
        (&[(1.0, 2.0); MAX_DROPS + 1][..], &[][..], ""),
    ] {
        assert_eq!(delivery_link::encode(drops, names, phone), "");
    }
}

#[test]
fn a_drop_is_reached_within_250_metres() {
    use delivery_link::drop_reached;
    const PER_DEGREE: f64 = 111_320.0;
    // Exactly 250 m counts; a hair more does not.
    let edge = 250.0 / PER_DEGREE;
    assert!(drop_reached(edge, 0.0, 0.0, 0.0));
    assert!(!drop_reached(edge * 1.000_001, 0.0, 0.0, 0.0));

    let mut seed = Seed(0x0FEE_DBAC_2507_13A5);
    let (mut inside, mut outside) = (0, 0);
    for _ in 0..4_000 {
        let (lat, lon) = (seed.range(-60.0, 60.0), seed.range(-170.0, 170.0));
        let r = seed.range(0.0, 500.0);
        if (r - 250.0).abs() < 1.0 {
            continue;
        }
        let turn = seed.range(0.0, std::f64::consts::TAU);
        let end_lat = lat + r * turn.sin() / PER_DEGREE;
        let shrink = ((lat + end_lat) / 2.0).to_radians().cos();
        let end_lon = lon + r * turn.cos() / (PER_DEGREE * shrink);
        assert_eq!(drop_reached(end_lat, end_lon, lat, lon), r < 250.0, "{r}");
        if r < 250.0 {
            inside += 1;
        } else {
            outside += 1;
        }
    }
    assert!(inside > 1_000 && outside > 1_000);

    // A place that is not on the map is never reached, even by itself.
    for bad in [(f64::NAN, 0.0), (0.0, f64::NAN), (91.0, 0.0), (0.0, 181.0)] {
        assert!(!drop_reached(bad.0, bad.1, bad.0, bad.1));
        assert!(!drop_reached(bad.0, bad.1, 0.0, 0.0));
        assert!(!drop_reached(0.0, 0.0, bad.0, bad.1));
    }
    // Just off the map yet within 250 m of a good place: still never reached,
    // whichever side is off. The twin just inside shows the distance is near.
    for (inside, edge, off) in [
        ((89.999, 10.0), (90.0, 10.0), (90.001, 10.0)),
        ((-89.999, 10.0), (-90.0, 10.0), (-90.001, 10.0)),
        ((10.0, 179.999), (10.0, 180.0), (10.0, 180.001)),
        ((10.0, -179.999), (10.0, -180.0), (10.0, -180.001)),
    ] {
        assert!(drop_reached(inside.0, inside.1, edge.0, edge.1));
        assert!(!drop_reached(off.0, off.1, edge.0, edge.1));
        assert!(!drop_reached(edge.0, edge.1, off.0, off.1));
    }
}

// ---------------------------------------------------------------------------
// Spoken lines (V1): no line keeps a unit's short form.
// ---------------------------------------------------------------------------

use flows_core::spoken_text::{self, ROAD_WORDS, ROUTE_PREFIXES, UNITS};

fn digits(s: &str) -> String {
    s.chars().filter(char::is_ascii_digit).collect()
}

#[test]
fn seeded_spoken_lines_keep_no_short_forms() {
    const NUMBERS: [&str; 7] = ["1", "2", "12", "65", "0.5", "1,200", "300"];
    const PLAIN: [&str; 10] = [
        "Turn", "left", "onto", "Main", "then", "keep", "Louis", "Paul", "for", "the",
    ];
    const TAILS: [&str; 6] = ["", "", ".", ",", "!", ")"];
    let mut seed = Seed(0x9E37_79B9_7F4A_7C15);
    let numeric = |s: &str| {
        !s.is_empty()
            && s.chars()
                .all(|c| c.is_ascii_digit() || c == '.' || c == ',')
    };
    for _ in 0..3_000 {
        let mut words: Vec<String> = Vec::new();
        for _ in 0..1 + seed.pick(8) {
            let tail = TAILS[seed.pick(TAILS.len())];
            let number = NUMBERS[seed.pick(NUMBERS.len())];
            let unit = UNITS[seed.pick(UNITS.len())].0;
            match seed.pick(9) {
                0 => words.extend([number.to_string(), format!("{unit}{tail}")]),
                1 => words.push(format!("{number}{unit}{tail}")),
                2 => words.extend([
                    "Main".to_string(),
                    format!("{}{tail}", ROAD_WORDS[seed.pick(ROAD_WORDS.len())].0),
                ]),
                3 => words.extend(["St".to_string(), format!("Paul{tail}")]),
                4 => words.extend(["Main".to_string(), format!("St{tail}")]),
                5 => words.push(format!(
                    "{}-{}{tail}",
                    ROUTE_PREFIXES[seed.pick(ROUTE_PREFIXES.len())].0,
                    1 + seed.pick(400)
                )),
                6 => words.push(format!(
                    "{number}°{}{tail}",
                    if seed.flip() { 'F' } else { 'C' }
                )),
                7 => words.extend([
                    number.to_string(),
                    format!("°{}{tail}", if seed.flip() { 'F' } else { 'C' }),
                ]),
                _ => words.push(format!("{}{tail}", PLAIN[seed.pick(PLAIN.len())])),
            }
        }
        let line = words.join(" ");
        let said = spoken_text::expand(&line);
        // Said twice is said once; every number is still there.
        assert_eq!(spoken_text::expand(&said), said, "{line}");
        assert_eq!(digits(&said), digits(&line), "{line}");
        assert_eq!(said.split(' ').filter(|w| w.is_empty()).count(), 0);
        for word in said.split(' ') {
            let core = word.trim_end_matches(['.', ',', '!', ')']);
            assert!(!UNITS.iter().any(|u| u.0 == core), "{line} -> {said}");
            assert!(
                !UNITS
                    .iter()
                    .any(|u| core.strip_suffix(u.0).is_some_and(numeric)),
                "{line} -> {said}"
            );
            assert!(
                !ROAD_WORDS.iter().any(|r| r.0 == core) && core != "St",
                "{line} -> {said}"
            );
            assert!(
                !ROUTE_PREFIXES
                    .iter()
                    .any(|p| core.starts_with(&format!("{}-", p.0))),
                "{line} -> {said}"
            );
            assert!(!core.contains('°'), "{line} -> {said}");
        }
    }
    for (line, said) in [
        ("Turn left on Main St.", "Turn left on Main Street."),
        ("St Louis", "Saint Louis"),
        ("5th St", "5th Street"),
        (
            "Take I-90 for 12 mi, then US-12.",
            "Take Interstate 90 for 12 miles, then U S 12.",
        ),
        ("SR-20", "State Route 20"),
        ("Oak Ave, then Elm Blvd.", "Oak Avenue, then Elm Boulevard."),
        (
            "Hwy 9 to the Pkwy and Rd.",
            "Highway 9 to the Parkway and Road.",
        ),
        ("1 mi", "1 mile"),
        ("2 mi", "2 miles"),
        ("0.5 mi", "0.5 miles"),
        ("1mph", "1 mile per hour"),
        ("65mph.", "65 miles per hour."),
        ("1 hr 5 min.", "1 hour 5 minutes."),
        ("1 ft", "1 foot"),
        ("10 ft", "10 feet"),
        ("3 kt", "3 knots"),
        ("1,200 ft", "1,200 feet"),
        ("(5 km)", "(5 kilometers)"),
        ("1 km", "1 kilometer"),
        ("72°F", "72 degrees Fahrenheit"),
        ("72 °C.", "72 degrees Celsius."),
        // A short form with no number before it is a word, left alone.
        ("a min of fuss", "a min of fuss"),
        ("the first left", "the first left"),
        ("", ""),
    ] {
        assert_eq!(spoken_text::expand(line), said);
    }
}

// ---------------------------------------------------------------------------
// Voices (V2..V5) and the wake phrase (V6).
// ---------------------------------------------------------------------------

use flows_core::{voice_rules, wake_phrase};

#[test]
fn seeded_voice_picks_and_the_radio_rule() {
    use voice_rules::ROSTER;
    const OTHERS: [&str; 3] = ["Alex", "Fred", "Zoe"];
    let mut seed = Seed(0x1234_5678_9ABC_DEF1);
    let norm = |s: &str| s.replace('_', "-").to_lowercase();
    let (mut found, mut none) = (0, 0);
    for _ in 0..3_000 {
        let n = seed.pick(9);
        let (mut names, mut langs, mut quality) = (Vec::new(), Vec::new(), Vec::new());
        for _ in 0..n {
            let (name, lang) = ROSTER[seed.pick(ROSTER.len())];
            let name = if seed.pick(4) == 0 {
                OTHERS[seed.pick(OTHERS.len())]
            } else {
                name
            };
            names.push(match seed.pick(3) {
                0 => name.to_uppercase(),
                1 => name.to_lowercase(),
                _ => name.to_string(),
            });
            let lang = if seed.pick(5) == 0 {
                ROSTER[seed.pick(ROSTER.len())].1
            } else {
                lang
            };
            langs.push(match seed.pick(3) {
                0 => lang.replace('-', "_"),
                1 => lang.to_lowercase(),
                _ => lang.to_string(),
            });
            quality.push(1.0 + seed.pick(3) as f64);
        }
        let want = seed.pick(9) as i64 - 2;
        let start = if (0..ROSTER.len() as i64).contains(&want) {
            want as usize
        } else {
            0
        };
        let mut expect = (-1i64, -1i64);
        for step in 0..ROSTER.len() {
            let slot = (start + step) % ROSTER.len();
            let mut best: Option<usize> = None;
            for i in 0..n {
                let fits = names[i].to_lowercase() == ROSTER[slot].0.to_lowercase()
                    && norm(&langs[i]) == norm(ROSTER[slot].1);
                if fits && best.is_none_or(|b| quality[i] > quality[b]) {
                    best = Some(i);
                }
            }
            if let Some(b) = best {
                expect = (b as i64, slot as i64);
                break;
            }
        }
        let name_refs: Vec<&str> = names.iter().map(String::as_str).collect();
        let lang_refs: Vec<&str> = langs.iter().map(String::as_str).collect();
        assert_eq!(
            voice_rules::pick(&name_refs, &lang_refs, &quality, want),
            expect.0
        );
        assert_eq!(
            voice_rules::slot_in_use(&name_refs, &lang_refs, want),
            expect.1
        );
        if expect.0 < 0 {
            none += 1;
        } else {
            found += 1;
        }
    }
    assert!(found > 300 && none > 300);
    assert_eq!(ROSTER[voice_rules::DEFAULT_FEMALE_SLOT as usize].0, "Tessa");
    assert_eq!(ROSTER[voice_rules::DEFAULT_MALE_SLOT as usize].0, "Daniel");
    // The best copy of a voice wins; equal copies give the first.
    let two = ["Samantha", "Samantha", "Samantha"];
    let us = ["en-US", "en-US", "en-US"];
    assert_eq!(voice_rules::pick(&two, &us, &[1.0, 3.0, 3.0], 3), 1);
    assert_eq!(voice_rules::pick(&two, &us, &[2.0, 2.0, 2.0], 3), 0);
    // The right name in the wrong language is another voice.
    assert_eq!(voice_rules::pick(&["Samantha"], &["en-GB"], &[3.0], 3), -1);
    // A list cut short is read only as far as it goes.
    assert_eq!(voice_rules::pick(&two, &us, &[], 3), -1);

    for playing in 0..3 {
        for bits in 0..8 {
            let (paused, pinned, monitoring) = (bits & 1 != 0, bits & 2 != 0, bits & 4 != 0);
            let may = match playing {
                0 => false,
                1 => !paused && !pinned,
                _ => !paused && !pinned && monitoring,
            };
            assert_eq!(
                voice_rules::radio_follow_may(playing, paused, pinned, monitoring),
                may
            );
        }
    }
}

/// The listener's next state, said the long way.
fn wake_by_hand(state: i64, event: i64) -> i64 {
    use wake_phrase::*;
    if event == EV_BACKGROUND {
        return OFF;
    }
    if state == OFF {
        return if event == EV_FOREGROUND {
            LISTENING
        } else {
            OFF
        };
    }
    if [EV_DENIED, EV_UNSUPPORTED, EV_MIC_TAKEN].contains(&event) {
        return SUSPENDED;
    }
    let moves = [
        (IDLE, EV_RESTART, LISTENING),
        (LISTENING, EV_SEGMENT_END, IDLE),
        (LISTENING, EV_MATCHED, MATCHED),
        (MATCHED, EV_HANDLED, COOLDOWN),
        (COOLDOWN, EV_COOLDOWN_END, IDLE),
        (SUSPENDED, EV_MIC_FREE, IDLE),
    ];
    moves
        .iter()
        .find(|m| m.0 == state && m.1 == event)
        .map_or(state, |m| m.2)
}

#[test]
fn seeded_wake_phrase_and_listener() {
    use wake_phrase::*;
    const BEFORE: [&str; 6] = [
        "",
        "ok so ",
        "they said, ",
        "é ü — ",
        "hey there ",
        "heyflows ",
    ];
    const CALLS: [&str; 6] = [
        "hey flows",
        "Hey, Flows",
        "HEY FLOW",
        "hey   flow's",
        "Hey\u{2019} flows",
        "hey flow",
    ];
    const AFTER: [&str; 5] = ["", ".", " take me home", "! now", ", please"];
    for before in BEFORE {
        for call in CALLS {
            for after in AFTER {
                let text = format!("{before}{call}{after}");
                let end = before.chars().count() + call.chars().count();
                assert_eq!(wake_match(&text), end as i64, "{text}");
                // What is left after the skip is the request.
                assert_eq!(text.chars().skip(end).collect::<String>(), after);
            }
        }
    }
    for text in [
        "",
        "hey",
        "flows hey",
        "hey flowers",
        "heyflows",
        "hey, there flows",
        "they flows",
        "hey flo ws",
        "say flows",
        "hey flowz",
    ] {
        assert_eq!(wake_match(text), -1, "{text}");
    }
    for name in ["Flows", "flow", "FLOW'S", " flows. ", "Flow\u{2019}s"] {
        assert!(name_is_flows(name), "{name}");
    }
    for name in ["", "flows flows", "flo", "hey flows", "flowers"] {
        assert!(!name_is_flows(name), "{name}");
    }

    for state in -1..8 {
        for event in -1..14 {
            let want = if (OFF..=SUSPENDED).contains(&state) {
                wake_by_hand(state, event)
            } else if event == EV_BACKGROUND {
                OFF
            } else {
                next(state, event)
            };
            assert_eq!(next(state, event), want, "{state} {event}");
        }
    }
    let mut seed = Seed(0x0DDB_A11C_AB1E_F00D);
    let mut seen = [false; 6];
    for _ in 0..2_000 {
        let mut state = OFF;
        for _ in 0..30 {
            let event = seed.pick(12) as i64;
            let before = state;
            state = next(state, event);
            seen[state as usize] = true;
            assert!((OFF..=SUSPENDED).contains(&state));
            // Background closes the listener; a closed one opens only in front.
            assert!(event != EV_BACKGROUND || state == OFF);
            assert!(before != OFF || state == OFF || event == EV_FOREGROUND);
            // A taken or refused mic stops the listening from any open state.
            if before != OFF && [EV_MIC_TAKEN, EV_DENIED, EV_UNSUPPORTED].contains(&event) {
                assert_eq!(state, SUSPENDED);
            }
            // Suspended is left only when the mic is free again, or in the background.
            if before == SUSPENDED && state != SUSPENDED {
                assert!((event == EV_MIC_FREE && state == IDLE) || event == EV_BACKGROUND);
            }
            // The mic is opened only from closed (coming to the front) or from idle (a restart).
            if state == LISTENING && before != LISTENING {
                assert!(
                    (before == OFF && event == EV_FOREGROUND)
                        || (before == IDLE && event == EV_RESTART)
                );
            }
            if state == MATCHED && before != MATCHED {
                assert!(before == LISTENING && event == EV_MATCHED);
            }
        }
    }
    assert!(seen.iter().all(|s| *s), "{seen:?}");
}

// ---------------------------------------------------------------------------
// Wikipedia summaries (E2): whole sentences only.
// ---------------------------------------------------------------------------

use flows_core::wiki_text;

#[test]
fn seeded_summaries_end_on_whole_sentences() {
    const WORDS: [&str; 12] = [
        "the", "river", "runs", "north", "past", "old", "mills", "and", "farms", "near", "town",
        "here",
    ];
    const NAMES: [&str; 5] = [
        "Mt. Hood",
        "St. Paul",
        "U.S. Route 12",
        "Dr. J. Smith",
        "Lt. Col. Day",
    ];
    let mut seed = Seed(0xFACE_FEED_0BAD_F00D);
    let (mut cut_short, mut whole) = (0, 0);
    for _ in 0..3_000 {
        let total = 1 + seed.pick(7);
        let mut sentences: Vec<String> = Vec::new();
        for _ in 0..total {
            let mut words: Vec<&str> = (0..2 + seed.pick(7))
                .map(|_| WORDS[seed.pick(WORDS.len())])
                .collect();
            if seed.pick(3) == 0 {
                // A name with a dot inside, never as the last word.
                let at = seed.pick(words.len());
                words.insert(at, NAMES[seed.pick(NAMES.len())]);
            }
            sentences.push(format!(
                "{}{}",
                words.join(" "),
                [".", "!", "?"][seed.pick(3)]
            ));
        }
        let text = sentences.join(" ");
        let max = 20 + seed.pick(400);
        // The first sentence always; then up to four while they fit.
        let mut k = 1;
        while k < total.min(4) && sentences[..=k].join(" ").chars().count() <= max {
            k += 1;
        }
        let got = wiki_text::trim(&format!("  {text}\n"), max);
        assert_eq!(got, sentences[..k].join(" "), "max {max}: {text}");
        if k < total {
            cut_short += 1;
        } else {
            whole += 1;
        }

        // Text with no sentence end: whole when it fits, else cut at a word.
        let run: Vec<&str> = (0..2 + seed.pick(40))
            .map(|_| WORDS[seed.pick(WORDS.len())])
            .collect();
        let run = run.join(" ");
        let max = 8 + seed.pick(120);
        let got = wiki_text::trim(&run, max);
        if run.chars().count() <= max {
            assert_eq!(got, run);
        } else {
            let body = got.strip_suffix('\u{2026}').expect("a cut is marked");
            assert!(got.chars().count() <= max && !body.is_empty() && !body.ends_with(' '));
            assert!(
                run.strip_prefix(body)
                    .is_some_and(|rest| rest.starts_with(' ')),
                "{body} | {run}"
            );
        }
    }
    assert!(cut_short > 300 && whole > 300);
    assert_eq!(
        wiki_text::trim("He climbed Mt. Hood. Then he went home.", 12),
        "He climbed Mt. Hood."
    );
    assert_eq!(
        wiki_text::trim("One. Two. Three. Four. Five. Six.", 1_000),
        "One. Two. Three. Four."
    );
    assert_eq!(wiki_text::trim("One. Two. Three.", 9), "One. Two.");
    assert_eq!(wiki_text::trim("One. Two. Three.", 8), "One.");
    assert_eq!(
        wiki_text::trim("Version 2.5 is out. Next.", 5),
        "Version 2.5 is out."
    );
    assert_eq!(wiki_text::trim("", 100), "-");
    assert_eq!(wiki_text::trim("   ", 100), "-");
    assert_eq!(wiki_text::trim("Some text.", 0), "-");
}

// ---------------------------------------------------------------------------
// Time zones (P10) and pronunciation (V7): packed tables.
// ---------------------------------------------------------------------------

use flows_core::{pronounce, time_zones};

#[test]
fn seeded_time_zone_tables() {
    use time_zones::{Table, Zone};
    let mut seed = Seed(0x7E57_AB1E_0000_2026);
    let rect = |w: f64, s: f64, e: f64, n: f64| vec![(w, s), (e, s), (e, n), (w, n)];
    for _ in 0..40 {
        // Cells of 10 by 8 degrees; some hold a zone, some zones have a hole.
        let mut cells = [[None::<(i16, bool)>; 6]; 10];
        let mut zones = Vec::new();
        for (col, column) in cells.iter_mut().enumerate() {
            for (row, cell) in column.iter_mut().enumerate() {
                if seed.pick(5) < 3 {
                    let minutes = (col as i16) * 60 - 600 + row as i16;
                    let hole = seed.pick(3) == 0;
                    let (w, s) = (-160.0 + 10.0 * col as f64, 20.0 + 8.0 * row as f64);
                    let mut rings = vec![rect(w, s, w + 10.0, s + 8.0)];
                    if hole {
                        rings.push(rect(w + 3.0, s + 3.0, w + 7.0, s + 5.0));
                    }
                    zones.push(Zone { minutes, rings });
                    *cell = Some((minutes, hole));
                }
            }
        }
        let bytes = time_zones::pack(&zones).expect("packs");
        let table = Table::open(&bytes).expect("opens");
        for _ in 0..400 {
            let (col, row) = (seed.pick(10), seed.pick(6));
            let (fx, fy) = (seed.range(0.02, 9.98), seed.range(0.02, 7.98));
            if [3.0, 7.0].iter().any(|edge| (fx - edge).abs() < 0.02)
                || [3.0, 5.0].iter().any(|edge| (fy - edge).abs() < 0.02)
            {
                continue;
            }
            let (lon, lat) = (
                -160.0 + 10.0 * col as f64 + fx,
                20.0 + 8.0 * row as f64 + fy,
            );
            let in_hole = (3.0..7.0).contains(&fx) && (3.0..5.0).contains(&fy);
            let want = cells[col][row].filter(|c| !(c.1 && in_hole)).map(|c| c.0);
            assert_eq!(table.standard_minutes(lat, lon), want, "{lat} {lon}");
            assert_eq!(table.offset_s(lat, lon, 0.0).is_some(), want.is_some());
        }
        // A damaged table never answers.
        for _ in 0..40 {
            let at = seed.pick(bytes.len());
            if (8..12).contains(&at) {
                continue;
            }
            let mut bad = bytes.clone();
            bad[at] ^= 1 << seed.pick(8);
            assert!(Table::open(&bad).is_none(), "byte {at}");
        }
        assert!(Table::open(&bytes[..bytes.len() - 1]).is_none() || zones.is_empty());
        assert!(Table::open(&bytes[..seed.pick(16)]).is_none());
    }
    // Outside the covered box there is no answer, even inside a zone.
    let wide = time_zones::pack(&[Zone {
        minutes: -300,
        rings: vec![rect(-179.0, 0.0, -30.0, 89.0)],
    }])
    .expect("packs");
    let table = Table::open(&wide).expect("opens");
    assert_eq!(table.standard_minutes(40.0, -90.0), Some(-300));
    for (lat, lon) in [
        (40.0, -170.5),
        (40.0, -49.5),
        (13.5, -90.0),
        (72.5, -90.0),
        (f64::NAN, -90.0),
        (40.0, f64::INFINITY),
    ] {
        assert_eq!(table.standard_minutes(lat, lon), None);
        assert_eq!(table.offset_s(lat, lon, 0.0), None);
    }
    // Where two zones overlap the first one answers.
    let two = time_zones::pack(&[
        Zone {
            minutes: -360,
            rings: vec![rect(-100.0, 30.0, -80.0, 50.0)],
        },
        Zone {
            minutes: -300,
            rings: vec![rect(-90.0, 30.0, -70.0, 50.0)],
        },
    ])
    .expect("packs");
    let table = Table::open(&two).expect("opens");
    assert_eq!(table.standard_minutes(40.0, -85.0), Some(-360));
    assert_eq!(table.standard_minutes(40.0, -75.0), Some(-300));
    assert!(time_zones::pack(&[Zone {
        minutes: 0,
        rings: vec![vec![(0.0, 0.0), (1.0, 1.0)]]
    }])
    .is_err());
    assert!(time_zones::pack(&[Zone {
        minutes: 0,
        rings: vec![vec![(0.0, 0.0), (1.0, 1.0), (f64::NAN, 0.0)]]
    }])
    .is_err());

    // Daylight time: one hour more from the second Sunday of March (2 a.m.)
    // to the first Sunday of November, where the place keeps it.
    let land = time_zones::pack(&[
        Zone {
            minutes: -420,
            rings: vec![rect(-115.0, 15.0, -105.0, 60.0)],
        },
        Zone {
            minutes: -360,
            rings: vec![rect(-105.0, 15.0, -85.0, 60.0)],
        },
    ])
    .expect("packs");
    let table = Table::open(&land).expect("opens");
    let (january, july) = (1_767_225_600.0 + 14.0 * 86_400.0, 1_782_864_000.0);
    let chicago = |utc: f64| table.offset_s(41.9, -87.7, utc);
    assert_eq!(chicago(january), Some(-21_600.0));
    assert_eq!(chicago(july), Some(-18_000.0));
    let (march_8, november_1) = (1_772_928_000.0, 1_793_491_200.0);
    assert_eq!(chicago(march_8 + 7.0 * 3_600.0), Some(-21_600.0));
    assert_eq!(chicago(march_8 + 9.0 * 3_600.0), Some(-18_000.0));
    assert_eq!(chicago(november_1 + 6.0 * 3_600.0), Some(-18_000.0));
    assert_eq!(chicago(november_1 + 8.0 * 3_600.0), Some(-21_600.0));
    // Arizona and Mexico keep standard time all year.
    assert_eq!(table.offset_s(33.4, -112.0, july), Some(-25_200.0));
    assert_eq!(table.offset_s(20.0, -100.0, july), Some(-21_600.0));
    assert_eq!(table.offset_s(39.7, -105.5, july), Some(-21_600.0));
}

const WORD_LIST: &str = ";;; a comment\n\nmadison M AE1 D AH0 S AH0 N # name\ntucson T UW1 S AA2 N # place\nzorbly Z AO1 R B L IY0\nzorbly(2) Z AO1 R B L IY1\nTABLE T EY1 B AH0 L\n";

#[test]
fn seeded_pronunciation_marks() {
    let table = pronounce::pack(WORD_LIST).expect("packs");
    assert_eq!(pronounce::check(&table), 1);
    let open = pronounce::Table::open(&table).expect("opens");
    let ipa_of = |word: &str| {
        open.find(word)
            .and_then(|hit| hit.ipa())
            .expect("in the table")
    };
    assert_eq!(ipa_of("madison"), "ˈmædəsən");
    assert!(
        open.find("madison").is_some_and(|h| h.name_tag)
            && open.find("tucson").is_some_and(|h| h.name_tag)
    );
    assert!(
        open.find("zorbly").is_some_and(|h| !h.name_tag)
            && open.find("table").is_some_and(|h| !h.name_tag)
    );
    // The first way to say a word is kept; the second is dropped.
    assert_eq!(ipa_of("zorbly").matches('ˈ').count(), 1);
    assert!(ipa_of("tucson").starts_with('ˈ') && ipa_of("tucson").contains("ˌs"));
    for missing in ["", "madiso", "madisons", "zorbly(2)", "Madison", "zzz", "a"] {
        assert!(open.find(missing).is_none(), "{missing}");
    }
    assert_eq!(pronounce::phone_ipa(4).as_deref(), Some("ˈæ"));
    assert_eq!(pronounce::phone_ipa(-1), None);
    assert_eq!(
        pronounce::phone_ipa(pronounce::PHONES.len() as i64 * 3),
        None
    );
    for bad in ["word X Y1", "word M1", "word AE", "word", "word AE3"] {
        assert!(pronounce::pack(bad).is_err(), "{bad}");
    }
    let mut seed = Seed(0xB0B0_CAFE_D00D_1E55);
    for _ in 0..200 {
        let mut bad = table.clone();
        let at = pronounce::HEADER_LEN + seed.pick(table.len() - pronounce::HEADER_LEN);
        bad[at] ^= 1 << seed.pick(8);
        assert_eq!(pronounce::check(&bad), 0);
    }
    assert_eq!(pronounce::check(&table[..table.len() - 1]), 0);
    assert_eq!(pronounce::check(&[]), 0);

    // The hand table wins and needs no dictionary.
    let hand_line = format!("verona\t{}", ipa_of("madison"));
    let hand = [hand_line.as_str(), "broken\tnot ipa 123", "noipa"];
    // token, then (start inside the token, length, word) of each mark; `mid` = only inside a sentence.
    type Marks = &'static [(usize, usize, &'static str)];
    const TOKENS: [(&str, Marks, bool); 17] = [
        ("Madison", &[(0, 7, "madison")], false),
        ("Madison's", &[(0, 7, "madison")], false),
        ("Tucson", &[(0, 6, "tucson")], false),
        ("Zorbly", &[(0, 6, "zorbly")], true),
        ("Verona", &[(0, 6, "verona")], false),
        (
            "Madison-Tucson",
            &[(0, 7, "madison"), (8, 6, "tucson")],
            false,
        ),
        ("(Tucson", &[(1, 6, "tucson")], false),
        ("Zorbly-Qqq", &[], false),
        ("madison", &[], false),
        ("MADISON", &[], false),
        // Digits after the word are outside it, like a comma; digits inside make it a code.
        ("Madison2", &[(0, 7, "madison")], false),
        ("Mad1son", &[], false),
        ("MadiSon", &[], false),
        ("Turn", &[], false),
        ("the", &[], false),
        ("9A", &[], false),
        ("🚗", &[], false),
    ];
    const TAILS: [&str; 5] = ["", "", ",", ".", "!"];
    let mut marked = 0;
    for _ in 0..2_000 {
        let mut line = String::new();
        let mut want: Vec<(usize, usize, &str)> = Vec::new();
        let mut sentence_start = true;
        for k in 0..1 + seed.pick(9) {
            if k > 0 {
                line.push(' ');
            }
            let (token, marks, mid_only) = TOKENS[seed.pick(TOKENS.len())];
            let tail = TAILS[seed.pick(TAILS.len())];
            let base = line.encode_utf16().count();
            if !(mid_only && sentence_start) {
                want.extend(marks.iter().map(|m| (base + m.0, m.1, m.2)));
            }
            line.push_str(token);
            line.push_str(tail);
            sentence_start = tail == "." || tail == "!";
        }
        let got = pronounce::marks(&line, &table, &hand);
        assert_eq!(got.len(), want.len(), "{line}");
        let units: Vec<u16> = line.encode_utf16().collect();
        for (mark, (start, len, word)) in got.iter().zip(&want) {
            assert_eq!((mark.start, mark.len), (*start, *len), "{line}");
            // The range is the word itself, in UTF-16 units.
            assert_eq!(
                String::from_utf16(&units[mark.start..mark.start + mark.len])
                    .expect("text")
                    .to_lowercase(),
                *word
            );
            assert_eq!(mark.from_hand, *word == "verona");
            assert_eq!(
                mark.ipa,
                if *word == "verona" {
                    ipa_of("madison")
                } else {
                    ipa_of(word)
                }
            );
        }
        marked += got.len();
        let ranges = pronounce::line_ranges(&line, &table, &hand);
        let said = pronounce::line_ipa(&line, &table, &hand);
        if got.is_empty() {
            assert_eq!((ranges, said.as_str()), (vec![0.0], "-"));
        } else {
            assert_eq!(ranges.len(), 1 + 3 * got.len());
            assert_eq!(ranges[0], got.len() as f64);
            for (row, mark) in ranges[1..].chunks(3).zip(&got) {
                let source = if mark.from_hand {
                    pronounce::SOURCE_HAND
                } else {
                    pronounce::SOURCE_CMU
                };
                assert_eq!(row, [mark.start as f64, mark.len as f64, source]);
            }
            assert_eq!(said.split(pronounce::IPA_JOIN).count(), got.len());
        }
        // With no dictionary only the hand table speaks.
        let alone = pronounce::marks(&line, &[], &hand);
        assert_eq!(alone.len(), want.iter().filter(|w| w.2 == "verona").count());
        assert!(alone.iter().all(|m| m.from_hand));
    }
    assert!(marked > 1_000);
}

// ---------------------------------------------------------------------------
// Off the road (D5): measured to the road itself, not to its points.
// ---------------------------------------------------------------------------

use flows_core::leg_geometry::Leg;

#[test]
fn seeded_fixes_on_the_road_are_never_off_it() {
    let meters = flows_core::geo::meters;
    let mut seed = Seed(0x0FF0_0FF0_ABCD_4321);
    for _ in 0..60 {
        // A road of long stretches (0.3 to 3 km) with gentle bends.
        let mut heading = seed.range(0.0, 360.0_f64).to_radians();
        let mut points = vec![(seed.range(30.0, 47.0), seed.range(-120.0, -75.0))];
        for _ in 0..12 + seed.pick(40) {
            heading += seed.range(-15.0, 15.0_f64).to_radians();
            let step = seed.range(300.0, 3_000.0);
            let (lat, lon): (f64, f64) = *points.last().expect("a point");
            points.push((
                lat + step * heading.cos() / 111_195.0,
                lon + step * heading.sin() / (111_195.0 * lat.to_radians().cos()),
            ));
        }
        let count = points.len();
        let leg = Leg::new(points.clone(), &[count]).expect("a leg");
        let mut last = 0;
        for at in 0..count - 1 {
            for _ in 0..3 {
                // A fix on the stretch after point `at`.
                let t = seed.range(0.0, 1.0);
                let (a, b) = (points[at], points[at + 1]);
                let fix = (a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t);
                let (index, to_point) = leg.match_fix(last, fix).expect("a match");
                let off = leg.off_road_meters(index, fix).expect("a distance");
                assert!(off < 1.0, "{off} m off while on the road");
                assert!(off <= to_point + 1e-6);
                last = index;

                // Beside the road: the distance is the step sideways.
                let side = seed.range(5.0, 200.0);
                let bearing = (b.1 - a.1).atan2((b.0 - a.0) / a.0.to_radians().cos().max(0.1));
                let _ = bearing;
                let length = meters(a.0, a.1, b.0, b.1);
                let north = (b.0 - a.0) * 111_195.0 / length;
                let east = (b.1 - a.1) * 111_195.0 * a.0.to_radians().cos() / length;
                // Mid-stretch only, so the nearest road is this stretch.
                let mid = (a.0 + (b.0 - a.0) * 0.5, a.1 + (b.1 - a.1) * 0.5);
                let beside = (
                    mid.0 - east * side / 111_195.0,
                    mid.1 + north * side / (111_195.0 * mid.0.to_radians().cos()),
                );
                if side < length / 4.0 {
                    let (index, _) = leg.match_fix(last, beside).expect("a match");
                    let off = leg.off_road_meters(index, beside).expect("a distance");
                    assert!(
                        (off - side).abs() < 1.0 + side * 0.02,
                        "{off} for {side} m beside"
                    );
                }
            }
        }
        // Past the end the distance is to the end.
        let end = points[count - 1];
        let past = (end.0 + 0.004, end.1);
        let (index, _) = leg.match_fix(count - 1, past).expect("a match");
        let off = leg.off_road_meters(index, past).expect("a distance");
        assert!(off <= meters(end.0, end.1, past.0, past.1) + 1e-6 && off > 0.0);
        assert!(leg.off_road_meters(count, end).is_none());
    }
}

// ---------------------------------------------------------------------------
// Edges and fixed numbers. Each check here answers a rule that could be
// changed without any test above noticing (found by changing every rule on
// purpose, one at a time).
// ---------------------------------------------------------------------------

/// The numbers Swift and saved data count on. Changing one is a new format.
#[test]
fn the_fixed_numbers_stay_fixed() {
    assert_eq!(
        (link_setup::GREY, link_setup::GREEN, link_setup::RED),
        (0, 1, 2)
    );
    assert_eq!(
        (
            charge_ask::HOME_DWELL_ASK_S,
            charge_ask::HOME_RADIUS_M,
            charge_ask::CHARGED_LEVEL
        ),
        (21_600.0, 150.0, 0.8)
    );
    {
        use plan_run::*;
        assert_eq!(
            [IDLE, RESOLVING, ROUTING, PRESENTING, DONE, FAILED, TIMED_OUT],
            [0, 1, 2, 3, 4, 5, 6]
        );
        assert_eq!(
            [
                EV_START,
                EV_RESOLVED,
                EV_ROUTED,
                EV_PRESENTED,
                EV_FAILED,
                EV_TICK
            ],
            [0, 1, 2, 3, 4, 5]
        );
        assert_eq!(PLAN_BOUND_MS, 30_000.0);
    }
    assert_eq!(
        (
            traffic_ahead::CLEAR_FRACTION,
            traffic_ahead::CLEAR_STEP_MIN,
            traffic_ahead::CLEAR_CAP_MIN
        ),
        (0.25, 15.0, 120.0)
    );
    assert_eq!(
        (
            voice_rules::QUALITY_PREMIUM,
            voice_rules::QUALITY_ENHANCED,
            voice_rules::QUALITY_DEFAULT
        ),
        (3.0, 2.0, 1.0)
    );
    {
        use rest_clock::*;
        assert_eq!(
            (
                BREAK_INTERVAL_S,
                CAR_BREAK_MILES,
                TRUCK_BREAK_S,
                TRUCK_DRIVING_S,
                TRUCK_WINDOW_S
            ),
            (7_200.0, 100.0, 28_800.0, 39_600.0, 50_400.0)
        );
        assert_eq!(
            (
                TRUCK_BREAK_RESET_S,
                CAR_TOO_LONG_WARN_S,
                CAR_TOO_LONG_HARD_S,
                CAR_RESET_REST_S
            ),
            (1_800.0, 34_200.0, 36_000.0, 28_800.0)
        );
        assert_eq!((WARN_FRACTION, TRUCK_TOO_LONG_WARN_S), (0.75, 1_800.0));
    }
    assert_eq!(
        MEALS,
        [
            (27_900.0, 29_700.0),
            (44_100.0, 45_900.0),
            (65_700.0, 67_500.0)
        ]
    );
    assert_eq!((MIN_RUN_S, RUN_STRIDE), (600.0, 5));
    {
        use wake_phrase::*;
        assert_eq!(SEGMENT_SECONDS, 55.0);
        assert_eq!(
            [OFF, IDLE, LISTENING, MATCHED, COOLDOWN, SUSPENDED],
            [0, 1, 2, 3, 4, 5]
        );
        assert_eq!(
            [
                EV_FOREGROUND,
                EV_BACKGROUND,
                EV_DENIED,
                EV_SEGMENT_END,
                EV_TRANSCRIPT,
                EV_MATCHED,
                EV_MIC_TAKEN,
                EV_RESTART,
                EV_COOLDOWN_END,
                EV_MIC_FREE,
                EV_UNSUPPORTED,
                EV_HANDLED
            ],
            [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]
        );
    }
    assert_eq!(
        (
            fuel_points::YELLOW,
            fuel_points::RED,
            fuel_points::TRAFFIC_IDLE_RATIO
        ),
        (1.0 / 3.0, 0.1, 0.4)
    );
    assert_eq!(
        (STATUS_COVERED, STATUS_SHORT, STATUS_UNKNOWN),
        (0.0, 1.0, 2.0)
    );
    {
        use route_variety::*;
        assert_eq!((WANT, MAX_EXTRA, SHOW_CAP, DRY_STREAK_STOP), (3, 6, 5, 3));
        assert_eq!(
            (TRAFFIC_ALLOWANCE, VIA_CAP_M, VIA_OFFSETS),
            (0.3, 80_000.0, [0.08, 0.15, 0.25])
        );
        assert_eq!((FACT_SLOTS, LIMIT_SLOTS), (8, 6));
    }
    {
        use share_link::*;
        assert_eq!(
            (VERSION, MAX_STOPS, MAX_LEN, DECIMALS, MAX_NAME_CHARS, HEAD),
            ("1", 20, 2_000, 5, 80, 9)
        );
        assert_eq!(
            [
                OK,
                BAD_VERSION,
                TOO_LONG,
                BAD_NUMBER,
                TOO_MANY_STOPS,
                MALFORMED
            ],
            [0.0, 1.0, 2.0, 3.0, 4.0, 5.0]
        );
    }
    {
        use time_zones::*;
        assert_eq!(
            (COVER_WEST, COVER_EAST, COVER_SOUTH, COVER_NORTH),
            (-170.0, -50.0, 14.0, 72.0)
        );
    }
    {
        use pronounce::*;
        assert_eq!(
            (VERSION, HEADER_LEN, FLAG_NAME, MAX_LINE_BYTES),
            (1, 16, 1, 4_096)
        );
        assert_eq!((SOURCE_HAND, SOURCE_CMU, IPA_JOIN), (0.0, 1.0, '\u{1f}'));
    }
}

#[test]
fn edges_of_the_small_rules() {
    let nan = f64::NAN;
    // A blank region picks no station, even from a table with a blank row.
    assert_eq!(walkthrough_radio::pick("", &["", "US"]), -1);
    assert_eq!(walkthrough_radio::pick("  ", &["", "US"]), -1);

    // Traffic: a learned delay stands in when the feed shows none at all.
    assert_eq!(traffic_ahead::jam(600.0, 600.0, 10_000.0, 300.0)[1], 5.0);
    assert_eq!(
        traffic_ahead::jam(700.0, 600.0, 10_000.0, 300.0)[1],
        100.0 / 60.0
    );
    // A jam has cleared once it is under a quarter, not at a quarter.
    assert!(traffic_ahead::clear_minutes(&[100.0, 25.0]).is_nan());
    assert_eq!(traffic_ahead::clear_minutes(&[100.0, 24.9]), 15.0);
    let mut later = vec![100.0; 10];
    later[8] = 0.0;
    assert_eq!(traffic_ahead::clear_minutes(&later), 120.0);
    later[8] = 100.0;
    later[9] = 0.0;
    assert!(traffic_ahead::clear_minutes(&later).is_nan());
    // A jam that clears just as the driver gets there has not cleared in time.
    assert_eq!(
        traffic_ahead::choose(1_000.0, 500.0, true, 600.0, 600.0, 0.0),
        1
    );
    assert_eq!(
        traffic_ahead::choose(1_000.0, 500.0, true, 599.0, 600.0, 0.0),
        0
    );
    // The way around must save more than the least worth it.
    assert_eq!(
        traffic_ahead::choose(1_000.0, 700.0, true, nan, nan, 300.0),
        0
    );
    assert_eq!(
        traffic_ahead::choose(1_000.0, 699.0, true, nan, nan, 300.0),
        1
    );

    // Rest clock: [truck, drive, miles, off10, window, road, slider] gives [phase, rule, secs, miles_to, too_long].
    let rest = |inp: [f64; 7]| rest_clock::evaluate(&inp);
    assert_eq!(rest([0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 7_200.0])[1], 1.0);
    assert_eq!(rest([1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 7_200.0])[1], 1.0);
    assert_eq!(rest([0.0, -100.0, 0.0, 0.0, 0.0, 0.0, 7_200.0])[2], 7_200.0);
    assert_eq!(
        rest([0.0, f64::INFINITY, 0.0, 0.0, 0.0, 0.0, 7_200.0])[2],
        7_200.0
    );
    for slider in [0.0, -5.0, f64::INFINITY, nan] {
        assert_eq!(
            rest([0.0, 100.0, 0.0, 0.0, 0.0, 0.0, slider])[2],
            7_100.0,
            "{slider}"
        );
    }
    assert!(rest([0.5, 0.0, 0.0, 0.0, 0.0, 0.0, 7_200.0])[3].is_nan());
    assert_eq!(rest([0.49, 0.0, 0.0, 0.0, 0.0, 0.0, 7_200.0])[3], 100.0);
    assert_eq!(rest([1.0, 0.0, 0.0, 39_600.0, 0.0, 0.0, 7_200.0])[4], 2.0);
    assert_eq!(rest([1.0, 0.0, 0.0, 0.0, 50_400.0, 0.0, 7_200.0])[4], 2.0);
    assert_eq!(
        rest([1.0, 0.0, 0.0, 39_599.0, 50_399.0, 0.0, 7_200.0])[4],
        1.0
    );
    assert_eq!(rest([1.0, 0.0, 0.0, 37_800.0, 0.0, 0.0, 7_200.0])[4], 1.0);
    assert_eq!(rest([1.0, 0.0, 0.0, 0.0, 48_600.0, 0.0, 7_200.0])[4], 1.0);
    assert_eq!(
        rest([1.0, 0.0, 0.0, 37_799.0, 48_599.0, 0.0, 7_200.0])[4],
        0.0
    );

    // Meals: the first and last second of a window count, and ten minutes is enough.
    assert_eq!(
        windows(&[27_900.0, 28_200.0, 28_500.0], &[0.0; 3]),
        [0.0, 0.0, 2.0, 27_900.0, 28_500.0]
    );
    assert_eq!(
        windows(&[29_100.0, 29_400.0, 29_700.0, 30_000.0], &[0.0; 4]),
        [0.0, 0.0, 2.0, 29_100.0, 29_700.0]
    );
    assert!(windows(&[27_901.0, 28_200.0, 28_500.0, 28_500.5], &[0.0; 4]).is_empty());

    // Spoken lines.
    for (line, said) in [
        ("1x mi", "1x mi"),
        ("on Main St Louis", "on Main Street Louis"),
        ("5th St Paul", "5th Street Paul"),
        ("St is closed", "Street is closed"),
        ("the St Paul exit", "the Saint Paul exit"),
        ("I-abc", "I-abc"),
        ("US-based", "US-based"),
        ("I-", "I-"),
        ("I-9b", "Interstate 9b"),
    ] {
        assert_eq!(spoken_text::expand(line), said);
    }

    // Fuel: one known mileage is not enough to blend; the rated range stands in.
    assert_eq!(
        fuel_points::range_miles(&[15.0, 1.0, 400.0, nan, nan, nan, nan, 0.0, 0.0]),
        400.0
    );
    assert_eq!(
        fuel_points::range_miles(&[15.0, 1.0, 400.0, 30.0, nan, nan, nan, 0.0, 0.0]),
        400.0
    );
    assert_eq!(
        fuel_points::range_miles(&[15.0, 1.0, 400.0, nan, 20.0, nan, nan, 0.0, 0.0]),
        400.0
    );
    assert_eq!(
        fuel_points::range_miles(&[nan, 1.0, 400.0, 30.0, 20.0, nan, nan, 0.0, 0.0]),
        400.0
    );
    // A stop at the very start or the very end of the trip is no stop.
    assert_eq!(
        fuel_points::points(100.0, 50.0, 400.0, 120.0, &[100.0]),
        [1.0, 30.0, 1.0, 80.0, 1.0, 0.0]
    );
    assert_eq!(
        fuel_points::points(100.0, 0.0, 400.0, 50.0, &[0.0]),
        [1.0, 50.0, 1.0, 10.0, 1.0, 0.0]
    );
    // A stop right on the red line is still reached in time.
    assert_eq!(
        fuel_points::points(100.0, 0.0, 400.0, 90.0, &[50.0]),
        [0.0, 0.0, 0.0]
    );
    assert_eq!(
        fuel_points::points(100.0, 0.0, 400.0, 90.0, &[50.5])[0],
        1.0
    );
    // A tank that lasts exactly to the end covers the trip.
    assert_eq!(
        fuel_points::points(100.0, 0.0, 400.0, 100.0, &[]),
        [0.0, 0.0, 1.0, 60.0, 1.0, 0.0]
    );
    // A line that falls right on the end of the trip is not drawn.
    let at_end = fuel_points::points(100.0, 0.0, 400.0, 140.0, &[]);
    assert_eq!((at_end[0], at_end[2], at_end[4]), (0.0, 1.0, 0.0));

    // Routes.
    assert!(route_variety::keeps_traffic(&[], &[], 0));
    assert!(route_variety::keeps_traffic(
        &[1.0, 1.0 + route_variety::TRAFFIC_ALLOWANCE],
        &[0.0, 0.0],
        1
    ));
    assert!(!route_variety::keeps_traffic(&[1.0, 1.31], &[0.0, 0.0], 1));
}

#[test]
fn seeded_roads_that_run_east_and_turn() {
    let meters = flows_core::geo::meters;
    let mut seed = Seed(0xEA57_EA57_0000_1111);
    for _ in 0..400 {
        // A road straight east along 40 degrees north, from 90 to 89 west.
        let n = 2 + seed.pick(20);
        let lon_at = |i: usize| -90.0 + i as f64 / (n - 1) as f64;
        let route: Vec<f64> = (0..n).flat_map(|i| [40.0, lon_at(i)]).collect();
        let mut cumulative = vec![0.0];
        for i in 0..n - 1 {
            cumulative.push(cumulative[i] + meters(40.0, lon_at(i), 40.0, lon_at(i + 1)));
        }
        let m = 1 + seed.pick(20);
        let cand: Vec<f64> = (0..m)
            .flat_map(|_| [40.0 + seed.range(-0.1, 0.1), seed.range(-90.1, -88.9)])
            .collect();
        let out = places_along::corridor(&route, n, &cand, m, 1_000.0);
        assert_eq!(out.len(), 3 * m);
        for row in out.chunks(3) {
            let c = row[0] as usize;
            let (lat, lon) = (cand[2 * c], cand[2 * c + 1]);
            let on = lon.clamp(-90.0, -89.0);
            let off = ((lat - 40.0) * DEGREE_M)
                .hypot((lon - on) * DEGREE_M * lat.to_radians().cos())
                / MILE_M;
            assert!(
                (row[1] - off).abs() <= 1e-6 * (1.0 + off),
                "{} {off}",
                row[1]
            );
            let pos = (on + 90.0) * (n - 1) as f64;
            let i = (pos.floor() as usize).min(n - 2);
            let along =
                (cumulative[i] + (pos - i as f64) * (cumulative[i + 1] - cumulative[i])) / MILE_M;
            assert!(
                (row[2] - along).abs() <= 1e-6 * (1.0 + along),
                "{} {along}",
                row[2]
            );
        }

        // A road north, then east: a point on the second part.
        let (a, b, c) = ((40.0, -90.0), (40.5, -90.0), (40.5, -89.5));
        let (s1, s2) = (meters(a.0, a.1, b.0, b.1), meters(b.0, b.1, c.0, c.1));
        let f = seed.range(0.05, 0.95);
        let turn = [a.0, a.1, b.0, b.1, c.0, c.1];
        let at = route_variety::point_at_mile(&turn, 3, (s1 + f * s2) / MILE_M);
        assert!(
            at[0] == 40.5 && (at[1] - (-90.0 + 0.5 * f)).abs() < 1e-9,
            "{at:?}"
        );
        assert!((89.0..90.01).contains(&at[2]), "{at:?}");
    }
    let road = [40.0, -90.0, 41.0, -90.0];
    // Too few numbers for the count told is no road and no list.
    assert!(places_along::corridor(&road, 3, &[40.5, -90.0], 1, 5.0).is_empty());
    assert!(places_along::corridor(&road, 2, &[40.5], 1, 5.0).is_empty());
    assert!(places_along::corridor(&road, 2, &[40.5, -90.0], 1, -1.0).is_empty());
    assert!(route_variety::point_at_mile(&road, 3, 1.0)[0].is_nan());
    // A road that starts with the same point twice still measures from its start.
    let twice = [40.0, -90.0, 40.0, -90.0, 41.0, -90.0];
    let before = places_along::corridor(&twice, 3, &[39.99, -90.0], 1, 5.0);
    assert_eq!((before.len(), before[2]), (3, 0.0));
    let start = route_variety::point_at_mile(&twice, 3, 0.0);
    assert_eq!((start[0], start[1]), (40.0, -90.0));
    assert_eq!(
        route_variety::point_at_mile(&road, 2, 0.0)[..2],
        [40.0, -90.0]
    );

    // The first way around goes to the right of travel on an even seed, left on an odd one.
    let right = route_variety::via(40.0, -90.0, 41.0, -90.0, 0, 0);
    assert!(
        right[1] > -90.0 && (right[0] - 40.5).abs() < 1e-6,
        "{right:?}"
    );
    assert!(route_variety::via(40.0, -90.0, 41.0, -90.0, 0, 1)[1] < -90.0);
    assert!(route_variety::via(40.0, -90.0, 41.0, -90.0, 1, 0)[1] < -90.0);
    let south = route_variety::via(40.0, -90.0, 40.0, -89.0, 0, 0);
    assert!(
        south[0] < 40.0 && (south[1] + 89.5).abs() < 0.01,
        "{south:?}"
    );
    assert!(route_variety::via(40.0, -90.0, 40.0, -89.0, 0, 1)[0] > 40.0);
}

#[test]
fn share_link_text_and_the_longest_link() {
    let nan = f64::NAN;
    let plan = [1.0, 2.0, 3.0, 4.0, nan, nan, nan, nan, nan];
    // Letters, digits and - . _ ~ are written as they are; the rest by code.
    let link = share_link::encode(&plan, &["a-b.c_d~e Z9", "é"], 0);
    assert!(link.contains("n=a-b.c_d~e%20Z9;%C3%A9"), "{link}");
    assert!(
        link.contains("&s=1.00000,2.00000&e=3.00000,4.00000"),
        "{link}"
    );
    // Half a start is no start.
    for half in [[nan, 2.0], [1.0, nan]] {
        let mut nums = plan;
        nums[..2].copy_from_slice(&half);
        let link = share_link::encode(&nums, &[], 0);
        assert!(!link.contains("&s="), "{link}");
        let opened = share_link::decode(&link).expect("opens");
        assert!(opened.nums[0].is_nan() && opened.nums[1].is_nan());
    }

    // A link of exactly the longest length keeps every stop; one byte more drops one.
    let mut nums = plan.to_vec();
    for _ in 0..MAX_STOPS {
        nums.extend([1.0, 2.0]);
    }
    let make = |lens: &[usize]| {
        let names: Vec<String> = lens.iter().map(|l| "a".repeat(*l)).collect();
        let refs: Vec<&str> = names.iter().map(String::as_str).collect();
        share_link::encode(&nums, &refs, MAX_STOPS)
    };
    let stops_in = |link: &str| (share_link::decode(link).expect("opens").nums.len() - HEAD) / 2;
    let mut lens = vec![0usize; MAX_STOPS + 2];
    let mut slot = 0;
    let mut link = make(&lens);
    assert!(link.len() < MAX_LEN);
    while link.len() < MAX_LEN {
        if lens[slot] == MAX_NAME_CHARS {
            slot += 1;
        }
        lens[slot] += 1;
        link = make(&lens);
    }
    assert_eq!((link.len(), stops_in(&link)), (MAX_LEN, MAX_STOPS));
    lens[slot + 1] += 1;
    let over = make(&lens);
    assert!(
        over.len() <= MAX_LEN && stops_in(&over) < MAX_STOPS,
        "{}",
        over.len()
    );
}

/// Whether a point is inside a polygon, by the angles its corners turn through.
fn inside_by_angles(ring: &[(f64, f64)], x: f64, y: f64) -> bool {
    let mut turn = 0.0;
    for k in 0..ring.len() {
        let (a, b) = (ring[k], ring[(k + 1) % ring.len()]);
        let (ax, ay, bx, by) = (a.0 - x, a.1 - y, b.0 - x, b.1 - y);
        turn += (ax * by - ay * bx).atan2(ax * bx + ay * by);
    }
    turn.abs() > std::f64::consts::PI
}

/// Degrees from a point to the nearest edge of a polygon.
fn to_nearest_edge(ring: &[(f64, f64)], x: f64, y: f64) -> f64 {
    let mut best = f64::INFINITY;
    for k in 0..ring.len() {
        let (a, b) = (ring[k], ring[(k + 1) % ring.len()]);
        let (dx, dy) = (b.0 - a.0, b.1 - a.1);
        let len2 = dx * dx + dy * dy;
        let t = if len2 > 0.0 {
            (((x - a.0) * dx + (y - a.1) * dy) / len2).clamp(0.0, 1.0)
        } else {
            0.0
        };
        best = best.min((a.0 + t * dx - x).hypot(a.1 + t * dy - y));
    }
    best
}

#[test]
fn seeded_time_zone_shapes_and_edges() {
    use time_zones::{Table, Zone};
    let round4 = |v: f64| (v * 10_000.0).round() / 10_000.0;
    let rect = |w: f64, s: f64, e: f64, n: f64| vec![(w, s), (e, s), (e, n), (w, n)];
    let mut seed = Seed(0x5A4E_5A4E_7777_0001);
    let (mut inside_seen, mut outside_seen) = (0, 0);
    for _ in 0..300 {
        // A zone of 3 to 8 corners around a middle point.
        let (cx, cy) = (seed.range(-120.0, -80.0), seed.range(30.0, 50.0));
        let corners = 3 + seed.pick(6);
        let ring: Vec<(f64, f64)> = (0..corners)
            .map(|k| {
                let angle =
                    std::f64::consts::TAU * (k as f64 + seed.range(0.0, 0.8)) / corners as f64;
                let reach = seed.range(0.5, 3.0);
                (
                    round4(cx + reach * angle.cos()),
                    round4(cy + reach * angle.sin()),
                )
            })
            .collect();
        let bytes = time_zones::pack(&[Zone {
            minutes: -300,
            rings: vec![ring.clone()],
        }])
        .expect("packs");
        let table = Table::open(&bytes).expect("opens");
        for _ in 0..60 {
            let x = round4(cx + seed.range(-3.5, 3.5));
            // Half the points sit level with a corner, where a careless count goes wrong.
            let y = if seed.flip() {
                ring[seed.pick(corners)].1
            } else {
                round4(cy + seed.range(-3.5, 3.5))
            };
            if to_nearest_edge(&ring, x, y) < 0.001 {
                continue;
            }
            let inside = inside_by_angles(&ring, x, y);
            assert_eq!(
                table.standard_minutes(y, x),
                inside.then_some(-300),
                "{x} {y} in {ring:?}"
            );
            if inside {
                inside_seen += 1;
            } else {
                outside_seen += 1;
            }
        }
    }
    assert!(
        inside_seen > 2_000 && outside_seen > 2_000,
        "{inside_seen} {outside_seen}"
    );

    // The table's bytes: name, version, count, then the zone in whole degrees times 10,000.
    let one = time_zones::pack(&[Zone {
        minutes: -300,
        rings: vec![vec![(-100.0, 30.0), (-90.0, 30.0), (-95.0, 40.0)]],
    }])
    .expect("a triangle packs");
    let word = |at: usize| i32::from_le_bytes(one[at..at + 4].try_into().expect("four bytes"));
    assert_eq!(&one[..4], b"FTZN");
    assert_eq!((word(4), word(8)), (1, 1));
    assert_eq!(
        (
            i16::from_le_bytes([one[16], one[17]]),
            u16::from_le_bytes([one[18], one[19]])
        ),
        (-300, 1)
    );
    assert_eq!(
        [word(20), word(24), word(28), word(32)],
        [-1_000_000, 300_000, -900_000, 400_000]
    );
    assert_eq!([word(36), word(40), word(44)], [3, -1_000_000, 300_000]);
    assert_eq!(one.len(), 16 + 20 + 4 + 24);
    // A coordinate too big to store is refused.
    assert!(time_zones::pack(&[Zone {
        minutes: 0,
        rings: vec![vec![(0.0, 0.0), (1.0, 1.0), (300_000.0, 0.0)]]
    }])
    .is_err());
    assert!(time_zones::pack(&[Zone {
        minutes: 0,
        rings: vec![vec![(0.0, 0.0), (1.0, 1.0), (f64::INFINITY, 0.0)]]
    }])
    .is_err());

    // The west and south edges of a zone belong to it; the east and north edges do not.
    let square = time_zones::pack(&[Zone {
        minutes: -360,
        rings: vec![rect(-100.0, 30.0, -90.0, 40.0)],
    }])
    .expect("packs");
    let table = Table::open(&square).expect("opens");
    assert_eq!(table.standard_minutes(35.0, -100.0), Some(-360));
    assert_eq!(table.standard_minutes(30.0, -95.0), Some(-360));
    assert_eq!(table.standard_minutes(35.0, -90.0), None);
    assert_eq!(table.standard_minutes(40.0, -95.0), None);

    // The covered box includes its own edges.
    let all = |minutes: i16| {
        time_zones::pack(&[Zone {
            minutes,
            rings: vec![rect(-179.0, 0.0, -30.0, 89.0)],
        }])
        .expect("packs")
    };
    let wide = all(-360);
    let table = Table::open(&wide).expect("opens");
    for (lat, lon, held) in [
        (14.0, -90.0, true),
        (13.99, -90.0, false),
        (72.0, -90.0, true),
        (72.01, -90.0, false),
        (40.0, -170.0, true),
        (40.0, -170.01, false),
        (40.0, -50.0, true),
        (40.0, -49.99, false),
    ] {
        assert_eq!(
            table.standard_minutes(lat, lon).is_some(),
            held,
            "{lat} {lon}"
        );
    }

    // Who keeps daylight time, in July.
    let july = 1_782_864_000.0;
    for (lat, lon, daylight) in [
        (31.4, -117.0, true),
        (31.39, -117.0, false),
        (25.8, -100.0, true),
        (25.79, -100.0, false),
        (25.8, -106.6, false),
        (25.8, -106.59, true),
        (31.0, -107.0, false),
        (24.4, -82.0, true),
        (24.39, -82.0, false),
        (24.4, -83.0, false),
        (24.4, -82.99, true),
        (25.0, -84.0, false),
        (21.3, -157.8, false),
        // Arizona
        (33.4, -112.0, false),
        (33.4, -114.9, false),
        (33.4, -114.91, true),
        (33.4, -109.0, false),
        (33.4, -108.99, true),
        (37.0, -112.0, false),
        (37.01, -112.0, true),
        (40.0, -112.0, true),
        (33.4, -100.0, true),
        // Saskatchewan
        (52.0, -106.0, false),
        (52.0, -110.0, false),
        (52.0, -110.01, true),
        (52.0, -102.0, false),
        (52.0, -101.99, true),
        (49.0, -106.0, false),
        (48.99, -106.0, true),
        (60.0, -106.0, false),
        (60.01, -106.0, true),
    ] {
        let want = if daylight { -18_000.0 } else { -21_600.0 };
        assert_eq!(table.offset_s(lat, lon, july), Some(want), "{lat} {lon}");
    }
    // Zones east of the Atlantic zone keep standard time.
    let east = all(-150);
    assert_eq!(
        Table::open(&east)
            .expect("opens")
            .offset_s(40.0, -90.0, july),
        Some(-9_000.0)
    );
    let nearly = all(-151);
    assert_eq!(
        Table::open(&nearly)
            .expect("opens")
            .offset_s(40.0, -90.0, july),
        Some(-9_060.0 + 3_600.0)
    );
    // A moment that is no number is standard time.
    assert_eq!(table.offset_s(41.9, -87.7, f64::NAN), Some(-21_600.0));
    assert_eq!(table.offset_s(41.9, -87.7, f64::INFINITY), Some(-21_600.0));

    // Daylight time for 500 years, against a calendar counted out day by day.
    let leap = |y: i64| y % 4 == 0 && (y % 100 != 0 || y % 400 == 0);
    let year_days = |y: i64| if leap(y) { 366 } else { 365 };
    let mut jan1: i64 = 0; // 1970-01-01
    for y in (1900..1970).rev() {
        jan1 -= year_days(y);
    }
    let sunday_from = |mut day: i64| {
        // 1970-01-01 was a Thursday.
        while (day + 4).rem_euclid(7) != 0 {
            day += 1;
        }
        day
    };
    let chicago = |utc: f64| table.offset_s(41.9, -87.7, utc).expect("in the table");
    for year in 1900..=2400 {
        let feb = if leap(year) { 29 } else { 28 };
        let march1 = jan1 + 31 + feb;
        let november1 = march1 + 31 + 30 + 31 + 30 + 31 + 31 + 30 + 31;
        // 2:00 standard on the second Sunday of March; 1:00 standard on the first Sunday of November.
        let start = (sunday_from(march1) + 7) as f64 * 86_400.0 + 7_200.0 + 21_600.0;
        let end = sunday_from(november1) as f64 * 86_400.0 + 3_600.0 + 21_600.0;
        let want = |utc: f64| {
            if utc >= start && utc < end {
                -18_000.0
            } else {
                -21_600.0
            }
        };
        assert_eq!(chicago(start - 1.0), -21_600.0, "{year}");
        assert_eq!(chicago(start), -18_000.0, "{year}");
        assert_eq!(chicago(end - 1.0), -18_000.0, "{year}");
        assert_eq!(chicago(end), -21_600.0, "{year}");
        for days in -8..=8 {
            for edge in [start, end] {
                let utc = edge + f64::from(days) * 86_400.0 + seed.range(-40_000.0, 40_000.0);
                assert_eq!(chicago(utc), want(utc), "{year} {utc}");
            }
        }
        for day in (0..year_days(year)).step_by(9) {
            let utc = (jan1 + day) as f64 * 86_400.0 + seed.range(0.0, 86_399.0);
            assert_eq!(chicago(utc), want(utc), "{year} day {day}");
        }
        jan1 += year_days(year);
    }
}

#[test]
fn pronunciation_edges() {
    // B is phone 6 (a consonant), AH is phone 2 (a vowel); code = phone x 3 + stress.
    assert_eq!(pronounce::PHONES[6].0, "B");
    assert_eq!(pronounce::PHONES[2].0, "AH");
    assert_eq!(pronounce::phone_ipa(18).as_deref(), Some("b"));
    assert_eq!(pronounce::phone_ipa(19), None);
    assert_eq!(pronounce::phone_ipa(20), None);
    assert_eq!(pronounce::phone_ipa(6).as_deref(), Some("ə"));
    assert_eq!(pronounce::phone_ipa(7).as_deref(), Some("ˈʌ"));
    assert_eq!(pronounce::phone_ipa(8).as_deref(), Some("ˌʌ"));
    assert!(!pronounce::ipa_alphabet_ok(""));
    assert!(!pronounce::ipa_alphabet_ok("abc 123"));
    assert!(pronounce::ipa_alphabet_ok("ˈmædəsən"));

    // The stress mark goes before the longest run of sounds that can start a syllable.
    let list = "\
aplay AH0 P L EY1
aptay AH0 P T EY1
astay AH0 S T EY1
asday AH0 S D EY1
astray AH0 S T R EY1
asdray AH0 S D R EY1
antray AH0 N T R EY1
paris P AE1 R IH0 S # place
madison M AE1 D AH0 S AH0 N # name
tucson T UW1 S AA2 N # place
";
    let table = pronounce::pack(list).expect("packs");
    let open = pronounce::Table::open(&table).expect("opens");
    let before_mark = |word: &str| {
        let ipa = open
            .find(word)
            .and_then(|hit| hit.ipa())
            .expect("in the table");
        ipa.chars().take_while(|c| *c != 'ˈ').count()
    };
    for (word, sounds_before) in [
        ("aplay", 1),
        ("aptay", 2),
        ("astay", 1),
        ("asday", 2),
        ("astray", 1),
        ("asdray", 2),
        ("antray", 2),
        ("paris", 0),
    ] {
        assert_eq!(before_mark(word), sounds_before, "{word}");
    }

    // A changed name, version or count in the header shuts the table.
    for at in 0..8 {
        for bit in 0..8 {
            let mut bad = table.clone();
            bad[at] ^= 1 << bit;
            assert!(pronounce::Table::open(&bad).is_none(), "byte {at}");
            assert_eq!(pronounce::check(&bad), 0);
        }
    }
    // A table with no words is still a table.
    let empty = pronounce::pack(";;; nothing here\n").expect("packs");
    assert_eq!(
        (empty.len(), pronounce::check(&empty)),
        (pronounce::HEADER_LEN, 1)
    );
    assert!(pronounce::Table::open(&empty).is_some_and(|t| t.find("a").is_none()));
    // The longest word and the longest run of sounds that fit.
    let long =
        |letters: usize, sounds: usize| format!("{}{}", "w".repeat(letters), " AH0".repeat(sounds));
    assert!(pronounce::pack(&long(255, 1)).is_ok());
    assert!(pronounce::pack(&long(256, 1)).is_err());
    assert!(pronounce::pack(&long(3, 255)).is_ok());
    assert!(pronounce::pack(&long(3, 256)).is_err());

    let said = |line: &str, hand: &[&str]| pronounce::marks(line, &table, hand);
    // A name that ends in s keeps its s.
    let paris = said("Go to Paris now", &[]);
    assert_eq!((paris.len(), paris[0].start, paris[0].len), (1, 6, 5));
    // A hand line with no sounds, or sounds that cannot be written, is not used.
    for bad in ["tucson\t", "tucson\tnot ipa 123", "tucson"] {
        let marks = said("Go to Tucson", &[bad]);
        assert_eq!((marks.len(), marks[0].from_hand), (1, false), "{bad}");
    }
    // Two letters can be a name; one letter never is.
    let good = "ˈmædəsən";
    let bo = said("Ask Bo now", &[&format!("bo\t{good}")]);
    assert_eq!(
        (bo.len(), bo[0].start, bo[0].len, bo[0].from_hand),
        (1, 4, 2, true)
    );
    assert!(said("Take X now", &[&format!("x\t{good}")]).is_empty());
    // Only the first 4,096 bytes of a line are read.
    let filler = "the ".repeat(1_100);
    assert_eq!(said(&format!("Go to Tucson {filler}"), &[]).len(), 1);
    assert!(said(&format!("{filler}Tucson"), &[]).is_empty());
    assert_eq!(filler.len(), 4_400);
}

#[test]
fn edges_of_the_road_measures() {
    // A road whose first point is given twice still measures to it.
    let leg = Leg::new(vec![(40.0, -90.0), (40.0, -90.0), (40.01, -90.0)], &[3]).expect("a leg");
    let off = leg.off_road_meters(0, (40.0, -90.001)).expect("a distance");
    assert!(
        (off - 0.001 * DEGREE_M * 40.0_f64.to_radians().cos()).abs() < 0.5,
        "{off}"
    );
    // At the start, the whole road is still ahead.
    let at_start = leg.progress(0, 0).expect("progress");
    let total = *leg.cumulative().last().expect("a length");
    assert!(
        total > 1_000.0 && at_start.remaining == total && at_start.to_maneuver == total,
        "{at_start:?}"
    );
    let at_end = leg.progress(2, 0).expect("progress");
    assert_eq!((at_end.remaining, at_end.to_maneuver), (0.0, 0.0));

    // The mile that is exactly the road's length is its last point, not past it.
    let mut checked = 0;
    for k in 1..200 {
        let end_lat = 40.0 + f64::from(k) * 0.01;
        let road = [40.0, -90.0, end_lat, -90.0];
        let mile = flows_core::geo::meters(40.0, -90.0, end_lat, -90.0) / MILE_M;
        if mile * MILE_M != flows_core::geo::meters(40.0, -90.0, end_lat, -90.0) {
            continue;
        }
        let at = route_variety::point_at_mile(&road, 2, mile);
        assert!((at[0] - end_lat).abs() < 1e-12 && at[1] == -90.0, "{at:?}");
        checked += 1;
    }
    assert!(checked > 20, "{checked}");

    // The largest number a table can hold is one too many.
    use time_zones::Zone;
    assert!(time_zones::pack(&[Zone {
        minutes: 0,
        rings: vec![vec![(0.0, 0.0), (1.0, 1.0), (214_748.364_7, 0.0)]]
    }])
    .is_err());
}

#[test]
fn a_road_of_one_spot_still_measures() {
    let spot = Leg::new(vec![(40.0, -90.0), (40.0, -90.0)], &[2]).expect("a leg");
    let off = spot
        .off_road_meters(0, (40.001, -90.0))
        .expect("a distance");
    assert!((off - 0.001 * DEGREE_M).abs() < 0.5, "{off}");
}

// ---------------------------------------------------------------------------
// The tutorial's words and arrow (H1).
// ---------------------------------------------------------------------------

#[test]
fn seeded_tutorial_words_and_arrows() {
    use flows_core::tutorial::{self, ABOVE, AIR, ARROW, BELOW, LEFT, MARGIN, RIGHT};
    let mut seed = Seed(0x7075_7469);
    let (mut below, mut above, mut beside, mut tight) = (0, 0, 0, 0);
    for _ in 0..4_000 {
        let stage = [seed.range(320.0, 1_500.0), seed.range(300.0, 900.0)];
        let w = seed.range(20.0, stage[0] * 0.9);
        let h = seed.range(20.0, stage[1] * 0.9);
        let target = [
            seed.range(0.0, stage[0] - w),
            seed.range(0.0, stage[1] - h),
            w,
            h,
        ];
        let words = [seed.range(120.0, 300.0), seed.range(50.0, 160.0)];
        let out = tutorial::place(stage, target, words);
        assert_eq!(out.len(), 7, "{stage:?} {target:?} {words:?}");
        let (x, y, tail, head, side) = (out[0], out[1], [out[2], out[3]], [out[4], out[5]], out[6]);
        // The words stay inside the picture.
        assert!(
            x >= MARGIN - 1e-9 && x + words[0] <= stage[0] - MARGIN + 1e-9,
            "{out:?}"
        );
        assert!(
            y >= MARGIN - 1e-9 && y + words[1] <= stage[1] - MARGIN + 1e-9,
            "{out:?}"
        );
        // The arrow starts on the words and ends just off the box.
        assert!(
            tail[0] >= x - 1e-9 && tail[0] <= x + words[0] + 1e-9,
            "{out:?}"
        );
        assert!(
            tail[1] >= y - 1e-9 && tail[1] <= y + words[1] + 1e-9,
            "{out:?}"
        );
        let (right, bottom) = (target[0] + w, target[1] + h);
        let fits_tall = words[1] + ARROW + AIR + MARGIN;
        let fits_wide = words[0] + ARROW + AIR + MARGIN;
        let rooms = [stage[1] - bottom, target[1], stage[0] - right, target[0]];
        let apart = |gap: f64| assert!(gap >= ARROW - 1e-9, "arrow too short: {gap} {out:?}");
        if side == BELOW {
            assert_eq!(head[1], bottom + AIR);
            assert!(rooms[0] >= rooms[1]);
            if rooms[0] >= fits_tall {
                apart(y - head[1]);
                below += 1;
            } else {
                tight += 1;
            }
        } else if side == ABOVE {
            assert_eq!(head[1], target[1] - AIR);
            assert!(rooms[1] > rooms[0]);
            if rooms[1] >= fits_tall {
                apart(head[1] - (y + words[1]));
                above += 1;
            } else {
                tight += 1;
            }
        } else {
            // Beside only when neither above nor below holds the words.
            assert!(rooms[0].max(rooms[1]) < fits_tall, "{out:?}");
            assert!(rooms[2].max(rooms[3]) >= fits_wide, "{out:?}");
            if side == RIGHT {
                assert!(rooms[2] >= rooms[3]);
                assert_eq!(head[0], right + AIR);
                apart(x - head[0]);
            } else {
                assert_eq!(side, LEFT);
                assert_eq!(head[0], target[0] - AIR);
                apart(head[0] - (x + words[0]));
            }
            beside += 1;
        }
        // A tight step (no side holds the words) never goes beside when
        // beside does not fit either.
        if rooms[0].max(rooms[1]) < fits_tall && rooms[2].max(rooms[3]) < fits_wide {
            assert!(side == BELOW || side == ABOVE, "{out:?}");
        }
    }
    assert!(
        below > 200 && above > 200 && beside > 20 && tight > 20,
        "{below} {above} {beside} {tight}"
    );

    // Sizes that cannot be used answer nothing, never a guess.
    for bad in [0.0, -5.0, f64::NAN, f64::INFINITY] {
        assert!(tutorial::place([bad, 400.0], [10.0, 10.0, 40.0, 40.0], [100.0, 60.0]).is_empty());
        assert!(tutorial::place([400.0, 400.0], [10.0, 10.0, bad, 40.0], [100.0, 60.0]).is_empty());
        assert!(tutorial::place([400.0, 400.0], [10.0, 10.0, 40.0, 40.0], [100.0, bad]).is_empty());
    }

    // The table: good rows kept in order, bad rows left out.
    let table = "set\tpicture\tx\ty\tw\th\ttitle\twords\n\
        phone\ttut_a\t0.1\t0.2\t0.3\t0.1\tSearch\tType where you want to go.\n\
        wide\ttut_b\t0.5\t0.5\t0.2\t0.2\tRoutes\tPick a road.\n\
        phone\ttut_c\t0.9\t0.2\t0.3\t0.1\tOff the edge\tLeft out.\n\
        phone\t\t0.1\t0.2\t0.3\t0.1\tNo picture\tLeft out.\n\
        phone\ttut_d\tx\t0.2\t0.3\t0.1\tBad number\tLeft out.\n\
        phone\ttut_e\t0.1\t0.2\t0\t0.1\tNo width\tLeft out.\n\
        phone\ttut_f\t0.1\t0.2\t0.3\t0.1\t\tNo title, left out.\n\
        phone\ttut_g\t0\t0\t1\t1\tWhole screen\tKept.\n";
    let steps = tutorial::parse(table);
    assert_eq!(
        steps.iter().map(|s| s.picture.as_str()).collect::<Vec<_>>(),
        ["tut_a", "tut_b", "tut_g"]
    );
    assert_eq!(steps.iter().map(|s| s.line).collect::<Vec<_>>(), [1, 2, 8]);
    assert_eq!(tutorial::rows_of(&steps, "phone"), [0, 2]);
    assert_eq!(tutorial::rows_of(&steps, "wide"), [1]);
    assert!(tutorial::rows_of(&steps, "watch").is_empty());
    assert_eq!(steps[0].boxed, [0.1, 0.2, 0.3, 0.1]);
    assert!(tutorial::parse("").is_empty());
}

// ---------------------------------------------------------------------------
// Wind and a tall vehicle (owner, 2026-11-15): gusts count beside the steady
// wind, and a wind nobody measured is never called calm.
// ---------------------------------------------------------------------------

#[test]
fn seeded_winds_weigh_the_gust_and_the_steady_wind() {
    use flows_core::wind_stability::{
        wind_level, GUST_DANGER_MPH, GUST_HARD_MPH, LEVEL_CALM, LEVEL_DANGER, LEVEL_HARD,
    };
    // The steady cuts are the forecast scorer's own (28 and 45 mph).
    let by_hand = |steady: Option<f64>, gust: Option<f64>| -> Option<f64> {
        if steady.is_none() && gust.is_none() {
            return None;
        }
        let s = steady.map_or(0.0, |v| {
            if v >= 45.0 {
                2.0
            } else if v >= 28.0 {
                1.0
            } else {
                0.0
            }
        });
        let g = gust.map_or(0.0, |v| {
            if v >= 58.0 {
                2.0
            } else if v >= 46.0 {
                1.0
            } else {
                0.0
            }
        });
        Some(if s > g { s } else { g })
    };
    let mut seed = Seed(0x57A8_1E00_0000_2026);
    let (mut calm, mut hard, mut danger, mut unknown) = (0, 0, 0, 0);
    for _ in 0..4_000 {
        let steady = (!seed.next().is_multiple_of(4)).then(|| seed.range(0.0, 70.0));
        let gust = (!seed.next().is_multiple_of(4)).then(|| seed.range(0.0, 90.0));
        let got = wind_level(steady, gust);
        assert_eq!(got, by_hand(steady, gust), "{steady:?} {gust:?}");
        match got {
            None => unknown += 1,
            Some(v) if v == LEVEL_CALM => calm += 1,
            Some(v) if v == LEVEL_HARD => hard += 1,
            Some(v) => {
                assert_eq!(v, LEVEL_DANGER);
                danger += 1;
            }
        }
        // More wind never reads calmer.
        if let (Some(s), Some(g)) = (steady, gust) {
            let more = wind_level(
                Some(s + seed.range(0.0, 20.0)),
                Some(g + seed.range(0.0, 20.0)),
            );
            assert!(more >= got);
        }
    }
    assert!(
        calm > 200 && hard > 200 && danger > 200 && unknown > 100,
        "{calm} {hard} {danger} {unknown}"
    );

    // The edges, to the mile per hour.
    assert_eq!(wind_level(Some(27.9), None), Some(LEVEL_CALM));
    assert_eq!(wind_level(Some(28.0), None), Some(LEVEL_HARD));
    assert_eq!(wind_level(Some(45.0), None), Some(LEVEL_DANGER));
    assert_eq!(
        wind_level(None, Some(GUST_HARD_MPH - 0.1)),
        Some(LEVEL_CALM)
    );
    assert_eq!(wind_level(None, Some(GUST_HARD_MPH)), Some(LEVEL_HARD));
    assert_eq!(wind_level(None, Some(GUST_DANGER_MPH)), Some(LEVEL_DANGER));
    // A light steady wind does not hide a hard gust, nor the other way round.
    assert_eq!(wind_level(Some(10.0), Some(50.0)), Some(LEVEL_HARD));
    assert_eq!(wind_level(Some(30.0), Some(31.0)), Some(LEVEL_HARD));
    // Not a number says nothing; with nothing left the answer is "not known".
    assert_eq!(wind_level(Some(f64::NAN), Some(f64::INFINITY)), None);
    assert_eq!(wind_level(Some(f64::NAN), Some(60.0)), Some(LEVEL_DANGER));
    assert_eq!(wind_level(None, None), None);
}

// ---------------------------------------------------------------------------
// Loading a list ahead (owner, 2026-11-15): only a real habit starts it.
// ---------------------------------------------------------------------------

#[test]
fn seeded_preload_picks_need_a_real_habit() {
    use flows_core::preload::{preload_pick, share_low_end, PRELOAD_CONFIDENCE, PRELOAD_MIN_PICKS};
    let mut seed = Seed(0x0FEE_D000_2026_1115);
    let (mut some, mut none) = (0, 0);
    for _ in 0..4_000 {
        let n = 1 + (seed.next() % 9) as usize;
        let lean = seed.next().is_multiple_of(3);
        let counts: Vec<f64> = (0..n)
            .map(|i| {
                if lean && i == 0 {
                    seed.range(0.0, 40.0).floor()
                } else {
                    seed.range(0.0, 6.0).floor()
                }
            })
            .collect();
        let total: f64 = counts.iter().sum();
        match preload_pick(&counts) {
            Some(i) => {
                some += 1;
                // The pick is the most-picked button, with enough picks behind it.
                assert!(counts.iter().all(|c| *c <= counts[i]));
                assert!(total >= PRELOAD_MIN_PICKS);
                assert!(share_low_end(counts[i], total) >= PRELOAD_CONFIDENCE);
                // The low end never claims more than the plain share.
                assert!(share_low_end(counts[i], total) <= counts[i] / total);
                // One more pick of the same button never loses the pick.
                let mut more = counts.clone();
                more[i] += 1.0;
                assert_eq!(preload_pick(&more), Some(i));
            }
            None => {
                none += 1;
                let top = counts.iter().cloned().fold(0.0, f64::max);
                assert!(
                    total < PRELOAD_MIN_PICKS || share_low_end(top, total) < PRELOAD_CONFIDENCE
                );
            }
        }
    }
    assert!(some > 200 && none > 200, "{some} {none}");

    // The edges by hand.
    assert_eq!(preload_pick(&[3.0, 0.0]), None); // too few picks
    assert_eq!(preload_pick(&[4.0, 0.0]), Some(0)); // four of four
    assert_eq!(preload_pick(&[4.0, 1.0]), None); // four of five
    assert_eq!(preload_pick(&[1.0, 5.0]), Some(1)); // five of six
    assert_eq!(preload_pick(&[10.0, 10.0]), None); // no favourite
    assert_eq!(preload_pick(&[]), None);
    assert_eq!(preload_pick(&[9.0, f64::NAN]), None);
    assert_eq!(preload_pick(&[9.0, -1.0]), None);
    assert_eq!(share_low_end(5.0, 0.0), 0.0);
    assert_eq!(share_low_end(6.0, 5.0), 0.0);
    assert!((share_low_end(4.0, 4.0) - 0.8).abs() < 1e-12);
}

// ---------------------------------------------------------------------------
// Map boxes already looked at (owner, 2026-11-15: Add took over a minute)
// ---------------------------------------------------------------------------

#[test]
fn seeded_held_boxes_cover_only_what_they_really_hold() {
    use flows_core::box_cover::boxes_cover;
    let mut seed = Seed(0x0B0C_5000_2026_1115);
    for _ in 0..2_000 {
        let s = seed.range(-60.0, 60.0);
        let w = seed.range(-170.0, 170.0);
        let n = s + seed.range(0.05, 2.0);
        let e = w + seed.range(0.05, 2.0);
        let need = [s, w, n, e];
        // Tiles that together hold the needed box, each a little wider than
        // its share so the tiles overlap.
        let rows = 1 + (seed.next() % 4) as usize;
        let cols = 1 + (seed.next() % 4) as usize;
        let (dh, dw) = ((n - s) / rows as f64, (e - w) / cols as f64);
        let mut tiles: Vec<[f64; 4]> = Vec::new();
        for r in 0..rows {
            for c in 0..cols {
                let pad = seed.range(0.0, 0.01);
                tiles.push([
                    s + dh * r as f64 - pad,
                    w + dw * c as f64 - pad,
                    s + dh * (r + 1) as f64 + pad,
                    w + dw * (c + 1) as f64 + pad,
                ]);
            }
        }
        // The last tile reaches the far edges whatever the rounding did.
        let last = tiles.len() - 1;
        tiles[last][2] = tiles[last][2].max(n);
        tiles[last][3] = tiles[last][3].max(e);
        for t in tiles.iter_mut() {
            if (t[2] - n).abs() < 0.02 {
                t[2] = t[2].max(n);
            }
            if (t[3] - e).abs() < 0.02 {
                t[3] = t[3].max(e);
            }
        }
        let flat: Vec<f64> = tiles.iter().flatten().copied().collect();
        assert!(boxes_cover(&need, &flat), "tiles hold the box");

        // A point inside the box is inside some tile (the claim, sampled).
        let (plat, plon) = (seed.range(s, n), seed.range(w, e));
        assert!(tiles
            .iter()
            .any(|t| plat >= t[0] && plat <= t[2] && plon >= t[1] && plon <= t[3]));

        // One tile taken away leaves a hole (its middle is in no other tile
        // when the pad is small against the tile).
        if dh > 0.05 && dw > 0.05 {
            let gone = (seed.next() as usize) % tiles.len();
            let rest: Vec<f64> = tiles
                .iter()
                .enumerate()
                .filter(|(i, _)| *i != gone)
                .flat_map(|(_, t)| t.iter().copied())
                .collect();
            assert!(!boxes_cover(&need, &rest), "a missing tile is a hole");
        }

        // A needed box that reaches past what is held is not covered.
        let wider = [s, w, n, e + 0.5];
        assert!(!boxes_cover(&wider, &flat));
        // Two needed boxes: both must be held.
        let both: Vec<f64> = need.iter().chain(wider.iter()).copied().collect();
        assert!(!boxes_cover(&both, &flat));
    }

    // The edges by hand.
    assert!(boxes_cover(&[], &[]));
    assert!(boxes_cover(&[], &[0.0, 0.0, 1.0, 1.0]));
    assert!(!boxes_cover(&[0.0, 0.0, 1.0, 1.0], &[]));
    assert!(boxes_cover(&[0.0, 0.0, 1.0, 1.0], &[0.0, 0.0, 1.0, 1.0]));
    // Two halves that only touch still hold the whole.
    assert!(boxes_cover(
        &[0.0, 0.0, 1.0, 1.0],
        &[0.0, 0.0, 1.0, 0.5, 0.0, 0.5, 1.0, 1.0]
    ));
    // A sliver between the halves is a hole.
    assert!(!boxes_cover(
        &[0.0, 0.0, 1.0, 1.0],
        &[0.0, 0.0, 1.0, 0.49, 0.0, 0.5, 1.0, 1.0]
    ));
    // What cannot be read is not covered.
    assert!(!boxes_cover(&[0.0, 0.0, 1.0], &[0.0, 0.0, 1.0, 1.0]));
    assert!(!boxes_cover(
        &[0.0, 0.0, f64::NAN, 1.0],
        &[0.0, 0.0, 1.0, 1.0]
    ));
    assert!(!boxes_cover(
        &[0.0, 0.0, 1.0, 1.0],
        &[0.0, 0.0, f64::INFINITY, 1.0]
    ));
    assert!(!boxes_cover(&[1.0, 0.0, 0.0, 1.0], &[0.0, 0.0, 1.0, 1.0]));
}

/// "Rest in X mi" (owner, W11): the miles shown are the nearer of the miles
/// rule and the time left at the trip's own pace; nothing known shows no
/// miles at all.
#[test]
fn seeded_rest_miles_are_the_nearer_of_time_and_miles() {
    use flows_core::rest_clock::miles_shown;
    let mut seed = Seed(0x0E57_2026_1115_0001);
    for _ in 0..4_000 {
        let secs = seed.range(0.0, 7_200.0);
        let miles = seed.range(0.0, 100.0);
        let pace = seed.range(1.5, 44.0);
        let trip_s = seed.range(600.0, 40_000.0);
        let trip_m = pace * trip_s;
        let by_time = secs * (trip_m / trip_s) / 1_609.344;

        // A truck has no miles rule: the time left at the trip's pace.
        let truck = miles_shown(secs, f64::NAN, trip_m, trip_s);
        assert!((truck - by_time).abs() < 1e-9, "truck miles come from time");

        // A car shows whichever comes first, never more than either.
        let car = miles_shown(secs, miles, trip_m, trip_s);
        assert!((car - by_time.min(miles)).abs() < 1e-9);
        assert!(car <= miles && car <= by_time + 1e-9);

        // More time left shows more miles; a faster trip never fewer.
        assert!(miles_shown(secs + 60.0, f64::NAN, trip_m, trip_s) > truck);
        if pace < 40.0 {
            assert!(miles_shown(secs, f64::NAN, trip_m * 1.1, trip_s) >= truck);
        }

        // No trip, or a pace nobody drives: the miles rule alone, or nothing.
        for (m, s) in [
            (f64::NAN, trip_s),
            (trip_m, 0.0),
            (0.0, trip_s),
            (trip_s * 60.0, trip_s),
            (-trip_m, trip_s),
        ] {
            assert_eq!(miles_shown(secs, miles, m, s).to_bits(), miles.to_bits());
            assert!(miles_shown(secs, f64::NAN, m, s).is_nan());
        }
        // A broken clock or a broken odometer is left out, not shown.
        assert!(miles_shown(f64::NAN, f64::NAN, trip_m, trip_s).is_nan());
        assert!(miles_shown(-1.0, f64::NAN, trip_m, trip_s).is_nan());
        assert_eq!(
            miles_shown(f64::INFINITY, miles, trip_m, trip_s).to_bits(),
            miles.to_bits()
        );
        assert!((miles_shown(secs, -5.0, trip_m, trip_s) - by_time).abs() < 1e-9);
    }
}

// Rest stops: a garage, a ramp or a station is not one (owner 2026-11-13,
// "No Amtrak, no paid parking"), and a real rest stop is never dropped.
#[test]
fn seeded_rest_stop_names_drop_garages_and_stations() {
    use flows_core::places_text::{is_rest_noise, REST_KEEP, REST_NOISE};
    let plain = [
        "Ovation", "Lake", "Mills", "Downtown", "State", "Street", "North", "I-94", "13", "Center",
    ];
    let mut seed = Seed(0x0E57_2026_1116_0002);
    for _ in 0..4_000 {
        let mut name: Vec<&str> = (0..1 + seed.pick(3))
            .map(|_| plain[seed.pick(plain.len())])
            .collect();
        // Plain words alone say nothing against a place.
        assert!(!is_rest_noise(&name.join(" ")), "{name:?}");
        // One noise word anywhere marks it, in any letter case.
        let noise = REST_NOISE[seed.pick(REST_NOISE.len())];
        let at = seed.pick(name.len() + 1);
        name.insert(at, noise);
        let noisy = name.join(" ");
        assert!(is_rest_noise(&noisy), "{noisy}");
        assert!(is_rest_noise(&noisy.to_uppercase()), "{noisy}");
        // Only as a whole word: glued to another word it is a different word.
        assert!(
            !is_rest_noise(&noisy.replace(noise, &format!("{noise}x"))),
            "{noisy}"
        );
        // A rest-stop word keeps the place whatever else the name says.
        let keep = REST_KEEP[seed.pick(REST_KEEP.len())];
        let at = seed.pick(name.len() + 1);
        name.insert(at, keep);
        assert!(!is_rest_noise(&name.join(" ")), "{name:?}");
    }
    assert!(is_rest_noise("Ovation Parking"));
    assert!(is_rest_noise("Destination Madison"));
    assert!(is_rest_noise("Wisconsin Department of Tourism"));
    assert!(is_rest_noise("Anna Vilas Hall"));
    assert!(!is_rest_noise("Marshall Rest Area"));
    assert!(!is_rest_noise("Downtown Visitor Center"));
    assert!(!is_rest_noise("Travel Wisconsin Welcome Center"));
    assert!(is_rest_noise("Amtrak - Milwaukee Intermodal Station"));
    assert!(!is_rest_noise("Rest Area 13 Truck Parking"));
    assert!(!is_rest_noise("Love's Travel Stop"));
    assert!(!is_rest_noise("Buc-ee's"));
    assert!(!is_rest_noise(""));
}

// Rest stops, the positive side: the searches are broad, so a listing stays
// only when its name says rest stop or the map files it as a stopping
// place, and a garage or an office never stays.
#[test]
fn seeded_rest_stops_need_a_rest_name_or_a_stop_category() {
    use flows_core::places_text::{
        is_rest_noise, is_rest_stop, REST_NAMES, REST_NOISE, TRAVEL_STOPS,
    };
    let plain = [
        "Anna", "Vilas", "Veterans", "Post", "8483", "Lake", "Mills", "Downtown", "North", "I-94",
    ];
    let mut seed = Seed(0x0E57_2026_1116_0003);
    for _ in 0..4_000 {
        let mut name: Vec<&str> = (0..1 + seed.pick(3))
            .map(|_| plain[seed.pick(plain.len())])
            .collect();
        // A plain name is a stop only by its map category.
        assert!(!is_rest_stop(&name.join(" "), false), "{name:?}");
        assert!(is_rest_stop(&name.join(" "), true), "{name:?}");
        // "travel" alone is not a rest name; with a travel-stop word it is.
        let mut travel = name.clone();
        travel.insert(seed.pick(travel.len() + 1), "Travel");
        assert!(!is_rest_stop(&travel.join(" "), false), "{travel:?}");
        travel.push(TRAVEL_STOPS[seed.pick(TRAVEL_STOPS.len())]);
        assert!(is_rest_stop(&travel.join(" "), false), "{travel:?}");
        // One rest word anywhere makes it a stop, in any letter case.
        let word = REST_NAMES[seed.pick(REST_NAMES.len())];
        let mut named = name.clone();
        named.insert(seed.pick(named.len() + 1), word);
        let rest = named.join(" ");
        assert!(is_rest_stop(&rest, false), "{rest}");
        assert!(is_rest_stop(&rest.to_uppercase(), false), "{rest}");
        // Only as a whole word.
        assert!(
            !is_rest_stop(&rest.replace(word, &format!("{word}x")), false),
            "{rest}"
        );
        // A noise word beats the map category, and the answer is the veto's.
        let noise = REST_NOISE[seed.pick(REST_NOISE.len())];
        name.insert(seed.pick(name.len() + 1), noise);
        let noisy = name.join(" ");
        assert!(is_rest_noise(&noisy), "{noisy}");
        assert!(!is_rest_stop(&noisy, true), "{noisy}");
    }
    for (name, category, stays) in [
        ("Downtown Visitor Center", false, true),
        ("Travel Wisconsin Welcome Center", false, true),
        ("Rest Area 13 Truck Parking", false, true),
        ("Love's Travel Stop", false, true),
        ("Buc-ee's", false, true),
        ("Lake Mills Service Plaza", false, true),
        ("Kwik Trip", true, true),
        ("University of Wisconsin-Madison Arboretum", true, true),
        ("Travel Wisconsin", false, false),
        ("Anna Vilas Hall", false, false),
        (
            "Veterans of Foreign Wars Truax-Longmire Post 8483",
            false,
            false,
        ),
        ("Ovation Parking", true, false),
        ("Amtrak - Milwaukee Intermodal Station", true, false),
        ("", false, false),
    ] {
        assert_eq!(is_rest_stop(name, category), stays, "{name}");
    }
}

// Shelter labels: a hazard word in the name wins, then one in the search;
// with neither, the search says what the place is. A cafe found by the
// ordinary-building search is "Indoors", never an "Emergency shelter".
#[test]
fn seeded_shelter_labels_follow_the_search_that_found_them() {
    use flows_core::places_text::{shelter_type, SHELTER_TYPE_NAMES};
    let plain = [
        "Steenbock's",
        "Orchard",
        "Open",
        "Book",
        "Cafe",
        "Fresh",
        "Madison",
        "Market",
        "Civic",
        "Lincoln",
    ];
    let hazards = [
        ("Tornado", 0u8),
        ("Storm", 0),
        ("Flood", 1),
        ("Tsunami", 1),
        ("Cooling", 2),
        ("Warming", 3),
    ];
    let searches = [
        ("restaurant", 5u8),
        ("public library", 5),
        ("rest area", 6),
        ("emergency shelter", 4),
        ("", 4),
    ];
    let mut seed = Seed(0x0E57_2026_1116_0004);
    for _ in 0..4_000 {
        let mut name: Vec<&str> = (0..1 + seed.pick(3))
            .map(|_| plain[seed.pick(plain.len())])
            .collect();
        let (query, code) = searches[seed.pick(searches.len())];
        // A plain name takes the label of the search that found it.
        assert_eq!(
            shelter_type(&name.join(" "), query),
            code,
            "{name:?} {query}"
        );
        // A hazard word in the name beats every search, in any letter case.
        let (hazard, kind) = hazards[seed.pick(hazards.len())];
        name.insert(seed.pick(name.len() + 1), hazard);
        let named = name.join(" ");
        assert_eq!(shelter_type(&named, query), kind, "{named} {query}");
        assert_eq!(shelter_type(&named.to_lowercase(), query), kind, "{named}");
    }
    // A hazard word in the search beats what the search is for.
    assert_eq!(
        shelter_type("Community Center", "tornado shelter storm shelter"),
        0
    );
    assert_eq!(shelter_type("Open Book Cafe", "restaurant"), 5);
    assert_eq!(shelter_type("Lincoln High School Gymnasium", ""), 4);
    assert_eq!(SHELTER_TYPE_NAMES[5], "Indoors");
    assert_eq!(SHELTER_TYPE_NAMES[6], "Place to park");
}

// Stop picks (owner, 2026-11-16): the fuel stretch, the bands, the order of
// a list, a stop's special worth and the driver's usual cost.

fn band_by_hand(mile: f64, from: f64, yellow: f64, red: f64, end: f64) -> f64 {
    let past_red = red.is_finite() && mile > red;
    if mile < from || mile > end || past_red {
        return 0.0;
    }
    let near = |line: f64| mile >= line - (line - from) * 0.381_966_011_250_105;
    if yellow.is_finite() {
        if mile > yellow {
            3.0
        } else if near(yellow) {
            2.0
        } else {
            1.0
        }
    } else if red.is_finite() && near(red) {
        3.0
    } else {
        1.0
    }
}

#[test]
fn seeded_fuel_lists_stop_at_the_red_line() {
    use flows_core::stop_picks::{
        fuel_band, fuel_order, fuel_window, rank, score, BAND_GREEN, BAND_HIDDEN, BAND_RED,
        BAND_YELLOW, CLOSED_COST, ROW_STRIDE,
    };
    let mut seed = Seed(0x0E57_2026_1116_0016);
    for round in 0..3_000 {
        let end = seed.range(40.0, 1_500.0);
        let here = if seed.flip() {
            0.0
        } else {
            seed.range(0.0, end * 0.5)
        };
        // Fuel stops already chosen: some behind the driver, some ahead.
        let stops: Vec<f64> = (0..seed.pick(4)).map(|_| seed.range(0.0, end)).collect();
        let from_hand = stops
            .iter()
            .copied()
            .filter(|m| *m >= here)
            .fold(here, f64::max);
        // The plan's lines: yellow then red, a pair for each tank.
        let mut marks = Vec::new();
        let mut at = seed.range(0.0, end * 0.3);
        while at < end && marks.len() < 12 {
            let yellow = at + seed.range(20.0, 300.0);
            let red = yellow + seed.range(5.0, 80.0);
            marks.extend([yellow, 0.0, red, 1.0]);
            at = red;
        }
        if seed.pick(6) == 0 {
            marks.clear();
        }
        let first = |colour: f64| {
            marks
                .chunks(2)
                .filter(|m| m[1] == colour && m[0] > from_hand)
                .map(|m| m[0])
                .fold(f64::NAN, f64::min)
        };
        let window = fuel_window(here, &stops, &marks);
        assert_eq!(window[0], from_hand, "round {round}");
        assert_eq!(window[1].to_bits(), first(0.0).to_bits(), "round {round}");
        assert_eq!(window[2].to_bits(), first(1.0).to_bits(), "round {round}");
        let [from, yellow, red] = window;

        let n = 1 + seed.pick(30);
        let mut rows = Vec::with_capacity(n * ROW_STRIDE);
        for _ in 0..n {
            let unknown = seed.pick(3) == 0;
            rows.extend([
                seed.range(-5.0, end + 30.0),
                seed.range(0.0, 3.0),
                seed.pick(3) as f64,
                seed.pick(30) as f64,
                if unknown {
                    f64::NAN
                } else {
                    seed.range(1.0, 5.0)
                },
                if unknown {
                    f64::NAN
                } else {
                    seed.range(0.0, 900.0).floor()
                },
                if seed.flip() {
                    f64::NAN
                } else {
                    (1 + seed.pick(5)) as f64
                },
                [0.0, 1.0, f64::NAN][seed.pick(3)],
            ]);
        }
        let budget = if seed.flip() {
            f64::NAN
        } else {
            (1 + seed.pick(5)) as f64
        };
        for row in rows.chunks(ROW_STRIDE) {
            assert_eq!(
                fuel_band(row[0], from, yellow, red, end),
                band_by_hand(row[0], from, yellow, red, end),
                "round {round} mile {} window {window:?} end {end}",
                row[0]
            );
        }
        let order = fuel_order(window, end, budget, &rows);
        let pairs: Vec<(usize, f64)> = order.chunks(2).map(|p| (p[0] as usize, p[1])).collect();
        // Every station in the stretch is offered once; none outside it is.
        let mut shown = vec![false; n];
        for (i, band) in &pairs {
            assert!(!shown[*i], "round {round}: station {i} twice");
            shown[*i] = true;
            let mile = rows[i * ROW_STRIDE];
            assert_eq!(*band, band_by_hand(mile, from, yellow, red, end));
            assert_ne!(*band, BAND_HIDDEN);
            assert!(mile >= from && mile <= end);
            assert!(!(red.is_finite() && mile > red), "past the red line");
        }
        for (i, row) in rows.chunks(ROW_STRIDE).enumerate() {
            let hidden = band_by_hand(row[0], from, yellow, red, end) == BAND_HIDDEN;
            assert_eq!(shown[i], !hidden, "round {round} station {i}");
        }
        // Yellow first, then green, then red.
        let place = |b: f64| {
            [BAND_YELLOW, BAND_GREEN, BAND_RED]
                .iter()
                .position(|x| *x == b)
        };
        for pair in pairs.windows(2) {
            assert!(
                place(pair[0].1) <= place(pair[1].1),
                "round {round}: {pairs:?}"
            );
        }
        // In the yellow band a station that beats another on every count
        // (nearer the line, a better score) is never listed after it.
        for (a, first) in pairs.iter().enumerate() {
            for second in &pairs[a + 1..] {
                if first.1 != BAND_YELLOW || second.1 != BAND_YELLOW {
                    continue;
                }
                let (ra, rb) = (
                    &rows[first.0 * ROW_STRIDE..][..ROW_STRIDE],
                    &rows[second.0 * ROW_STRIDE..][..ROW_STRIDE],
                );
                let wins = rb[0] > ra[0] && score(rb, budget) > score(ra, budget);
                assert!(!wins, "round {round}: {rb:?} listed after {ra:?}");
            }
        }

        // Any other list: every row once, the better score first, and equal
        // scores in road order.
        let ranked: Vec<usize> = rank(budget, &rows).iter().map(|i| *i as usize).collect();
        let mut sorted = ranked.clone();
        sorted.sort_unstable();
        assert_eq!(sorted, (0..n).collect::<Vec<_>>());
        for pair in ranked.windows(2) {
            let (a, b) = (
                &rows[pair[0] * ROW_STRIDE..][..ROW_STRIDE],
                &rows[pair[1] * ROW_STRIDE..][..ROW_STRIDE],
            );
            let (sa, sb) = (score(a, budget), score(b, budget));
            assert!(sa >= sb, "round {round}: {sa} before {sb}");
            if sa == sb {
                assert!(a[0] <= b[0]);
            }
        }

        // What moves a score, one number at a time.
        let base: Vec<f64> = rows[..ROW_STRIDE].to_vec();
        let with = |at: usize, v: f64| {
            let mut r = base.clone();
            r[at] = v;
            score(&r, budget)
        };
        assert!(with(2, 2.0) > with(2, 1.0) && with(2, 1.0) > with(2, 0.0));
        assert!(with(3, 5.0) > with(3, 1.0) && with(3, 1.0) > with(3, 0.0));
        assert_eq!(
            with(3, 20.0),
            with(3, 500.0),
            "picks past twenty add nothing"
        );
        assert!(with(1, 0.5) > with(1, 2.5), "a mile off the road costs");
        let stars = |s: f64, reviews: f64| {
            let mut r = base.clone();
            r[4] = s;
            r[5] = reviews;
            score(&r, budget)
        };
        assert!(
            stars(4.8, 400.0) > stars(4.8, 3.0),
            "reviews back the stars"
        );
        assert!(
            stars(2.0, 400.0) < stars(2.0, 3.0),
            "and back poor stars too"
        );
        assert!(stars(4.8, 50.0) > stars(4.0, 50.0));
        assert_eq!(stars(4.8, 200.0), stars(4.8, 9_000.0));
        if budget.is_finite() {
            assert!(with(6, budget) > with(6, budget + 2.0));
            assert!(with(6, budget) > with(6, budget - 2.0));
            assert_eq!(with(6, budget), with(6, f64::NAN), "no cost known");
        }
        // A place known to be closed falls below any open one, whatever
        // else is said for it; not known counts as open.
        assert_eq!(with(7, 0.0), with(7, f64::NAN));
        assert!(with(7, 1.0) < with(7, 0.0) - CLOSED_COST / 2.0);
        let best_closed = [0.0, 0.0, 2.0, 20.0, 5.0, 900.0, budget, 1.0];
        let worst_open = [0.0, 3.0, 0.0, 0.0, 1.0, 900.0, budget + 4.0, 0.0];
        assert!(score(&worst_open, budget) > score(&best_closed, budget));
    }
    // The owner's example: a stop chosen before the yellow line starts the
    // next stretch, and the next lines are the ones after it.
    let marks = [300.0, 0.0, 340.0, 1.0, 590.0, 0.0, 630.0, 1.0];
    assert_eq!(fuel_window(0.0, &[], &marks), [0.0, 300.0, 340.0]);
    assert_eq!(fuel_window(0.0, &[280.0], &marks), [280.0, 300.0, 340.0]);
    assert_eq!(
        fuel_window(0.0, &[280.0], &[570.0, 0.0, 610.0, 1.0]),
        [280.0, 570.0, 610.0]
    );
    // A stop behind the driver does not start a stretch.
    assert_eq!(fuel_window(100.0, &[40.0], &marks)[0], 100.0);
    // A tank that reaches the end: no lines, every station ahead is green.
    let open = fuel_window(0.0, &[], &[]);
    assert!(open[1].is_nan() && open[2].is_nan());
    assert_eq!(fuel_band(60.0, 0.0, f64::NAN, f64::NAN, 90.0), BAND_GREEN);
    assert_eq!(fuel_band(91.0, 0.0, f64::NAN, f64::NAN, 90.0), BAND_HIDDEN);
    // The bands of the first stretch.
    assert_eq!(fuel_band(20.0, 0.0, 300.0, 340.0, 900.0), BAND_GREEN);
    assert_eq!(fuel_band(290.0, 0.0, 300.0, 340.0, 900.0), BAND_YELLOW);
    assert_eq!(fuel_band(300.0, 0.0, 300.0, 340.0, 900.0), BAND_YELLOW);
    assert_eq!(fuel_band(320.0, 0.0, 300.0, 340.0, 900.0), BAND_RED);
    assert_eq!(fuel_band(340.0, 0.0, 300.0, 340.0, 900.0), BAND_RED);
    assert_eq!(fuel_band(340.5, 0.0, 300.0, 340.0, 900.0), BAND_HIDDEN);
    assert_eq!(fuel_band(-1.0, 0.0, 300.0, 340.0, 900.0), BAND_HIDDEN);
    assert_eq!(fuel_band(f64::NAN, 0.0, 300.0, 340.0, 900.0), BAND_HIDDEN);
    // A short row is never the best.
    assert_eq!(score(&[1.0, 2.0], 2.0), f64::NEG_INFINITY);
    // A large family stop near the yellow line leads a plain one nearer it.
    let nan = f64::NAN;
    let two = [
        296.0, 0.2, 0.0, 0.0, nan, nan, nan, nan, 280.0, 0.2, 2.0, 0.0, nan, nan, nan, nan,
    ];
    let order = fuel_order([0.0, 300.0, 340.0], 900.0, nan, &two);
    assert_eq!(order, [1.0, BAND_YELLOW, 0.0, BAND_YELLOW]);
}

#[test]
fn seeded_stop_worth_and_the_usual_cost() {
    use flows_core::rest_filter::{classify, KIND_GYM, KIND_SHOWER, KIND_TRUCK_STOP};
    use flows_core::stop_picks::{fuel_stop_worth, usual_cost_tier};
    let large = ["Buc-ee's", "BUC-EE'S #34", "Bucees Travel Center"];
    let centers = [
        "Love's Travel Stop",
        "Loves",
        "Pilot Travel Center",
        "Flying J",
        "TA Travel Center",
        "Petro Stopping Center",
        "TravelCenters of America",
        "Sapp Bros",
        "Iowa 80 Truckstop",
        "Little America",
    ];
    let plain = [
        "Shell",
        "Kwik Trip",
        "Casey's",
        "BP",
        "Costco Gas",
        "Tate's Fuel",
        "Pilothouse Marina",
        "Lovesick Cafe",
    ];
    let town = ["Madison", "#412", "Exit 87", "East", "I-90"];
    let mut seed = Seed(0x0E57_2026_1116_0017);
    for _ in 0..3_000 {
        let tail = town[seed.pick(town.len())];
        let worth = |name: &str| {
            let full = format!("{name} {tail}");
            let a = fuel_stop_worth(&full);
            assert_eq!(fuel_stop_worth(&full.to_uppercase()), a, "{full}");
            a
        };
        assert_eq!(worth(large[seed.pick(large.len())]), 2.0);
        let center = centers[seed.pick(centers.len())];
        assert_eq!(worth(center), 1.0, "{center}");
        let station = plain[seed.pick(plain.len())];
        assert_eq!(worth(station), 0.0, "{station}");

        // The usual cost is the middle pick; fewer than three picks set none.
        let tiers: Vec<f64> = (1..=5).map(f64::from).collect();
        let counts: Vec<f64> = (0..5).map(|_| seed.pick(6) as f64).collect();
        let mut picks = Vec::new();
        for (tier, n) in tiers.iter().zip(&counts) {
            picks.extend(std::iter::repeat_n(*tier, *n as usize));
        }
        let usual = usual_cost_tier(&tiers, &counts);
        if picks.len() < 3 {
            assert!(usual.is_nan(), "{counts:?}");
        } else {
            assert_eq!(usual, picks[(picks.len() - 1) / 2], "{counts:?}");
        }

        // Showers: the sure truck stops, and member gyms where showers are
        // the chain's standard.
        let fuel = format!("amenity=fuel;want=shower;brand={center}");
        assert_eq!(
            classify(center, &fuel),
            [1.0, KIND_TRUCK_STOP, 0.0],
            "{center}"
        );
        // The map saying "no shower" beats the brand.
        assert_eq!(classify(center, &format!("{fuel};shower=no"))[0], 0.0);
        // A plain station is not a shower.
        let other = format!("amenity=fuel;want=shower;brand={station}");
        assert_eq!(classify(station, &other)[0], 0.0, "{station}");
    }
    assert!(usual_cost_tier(&[2.0], &[2.0]).is_nan());
    assert_eq!(usual_cost_tier(&[2.0], &[3.0]), 2.0);
    assert_eq!(usual_cost_tier(&[1.0, 4.0], &[1.0, 5.0]), 4.0);
    assert!(usual_cost_tier(&[f64::NAN, 2.0], &[9.0, 2.0]).is_nan());
    assert!(usual_cost_tier(&[], &[]).is_nan());

    let gym = "leisure=fitness_centre;want=shower";
    for name in [
        "Planet Fitness",
        "LA Fitness",
        "YMCA of Dane County",
        "24 Hour Fitness",
    ] {
        assert_eq!(classify(name, gym), [1.0, KIND_GYM, 0.0], "{name}");
    }
    // The brand tag counts as the name does.
    assert_eq!(
        classify(
            "Fitness Club",
            "leisure=sports_centre;want=shower;brand=Planet Fitness"
        ),
        [1.0, KIND_GYM, 0.0]
    );
    // Not every Anytime Fitness has showers; Curves has none; an unknown gym
    // is not offered; a gym brand that is not a gym on the map is not either.
    for name in ["Anytime Fitness", "Curves", "Corner Gym", "Iron Works"] {
        assert_eq!(classify(name, gym), [0.0, KIND_SHOWER, 0.0], "{name}");
    }
    // A chain's child care site is not its gym.
    for name in [
        "YMCA Child Care",
        "YMCA Early Learning Center",
        "YMCA Preschool",
    ] {
        assert_eq!(classify(name, gym), [0.0, KIND_SHOWER, 0.0], "{name}");
    }
    assert_eq!(
        classify("Planet Fitness", "shop=sports;want=shower")[0],
        0.0
    );
    assert_eq!(
        classify("Planet Fitness", &format!("{gym};shower=no"))[0],
        0.0
    );
    // A gym is only on the shower list.
    assert_eq!(classify("Planet Fitness", "leisure=fitness_centre")[0], 0.0);
}

/// The Rest button's two lists (owner, 2026-11-17): Visitor Centers and
/// Campgrounds, and the campgrounds with showers on the Showers list.
#[test]
fn seeded_visitor_centers_and_campgrounds() {
    use flows_core::rest_filter::{
        classify, KIND_CAMP, KIND_SHOWER, KIND_VISITOR, NOTE_CAMPERS_ONLY,
    };
    let places = ["Badlands", "Lolo Pass", "Dane County", "Pool Creek", "I-90"];
    let centers = [
        "Visitor Center",
        "Visitors Center",
        "Welcome Center",
        "Information Center",
        "Tourist Information",
        "Interpretive Center",
        "Ranger Station",
    ];
    let camps = ["Campground", "RV Park", "RV Resort", "KOA", "Camping"];
    let others = [
        "Cafe",
        "Museum Store",
        "Rest Area",
        "Motel",
        "Summer Camp",
        "Camp Store",
    ];
    let mut seed = Seed(0x0E57_2026_1117_0001);
    for _ in 0..3_000 {
        let place = places[seed.pick(places.len())];
        let center = format!("{place} {}", centers[seed.pick(centers.len())]);
        let camp = format!("{place} {}", camps[seed.pick(camps.len())]);
        let other = format!("{place} {}", others[seed.pick(others.len())]);
        // Each list takes its own kind by name and no other.
        assert_eq!(
            classify(&center, "want=visitor"),
            [1.0, KIND_VISITOR, 0.0],
            "{center}"
        );
        assert_eq!(
            classify(&camp, "want=camp"),
            [1.0, KIND_CAMP, 0.0],
            "{camp}"
        );
        assert_eq!(classify(&camp, "want=visitor")[0], 0.0, "{camp}");
        assert_eq!(classify(&center, "want=camp")[0], 0.0, "{center}");
        for want in ["want=visitor", "want=camp"] {
            assert_eq!(classify(&other, want)[0], 0.0, "{other} {want}");
        }
        // A place that keeps people out is on neither list.
        let closed = ["private", "no", "customers"][seed.pick(3)];
        assert_eq!(
            classify(&center, &format!("want=visitor;access={closed}"))[0],
            0.0
        );
        assert_eq!(
            classify(&camp, &format!("want=camp;access={closed}"))[0],
            0.0
        );
        // A fuel stop that calls itself a welcome center is not one.
        assert_eq!(classify(&center, "amenity=fuel;want=visitor")[0], 0.0);
        // The tags alone say it, whatever the name.
        assert_eq!(
            classify(place, "information=office;tourism=information;want=visitor"),
            [1.0, KIND_VISITOR, 0.0]
        );
        assert_eq!(
            classify(place, "tourism=camp_site;want=camp"),
            [1.0, KIND_CAMP, 0.0]
        );
        // A storage lot or a dealer the map files with the RV parks is not one.
        let shops = ["Storage", "Sales", "Dealer", "Repair", "Rentals"];
        let shop = format!("{place} RV {}", shops[seed.pick(shops.len())]);
        assert_eq!(
            classify(&shop, "tourism=caravan_site;want=camp")[0],
            0.0,
            "{shop}"
        );
        // The phone map's campground category alone is not enough: a camp
        // for children or a retreat sits in it too. A real campground's
        // name still passes, and so does one the tags (not that category)
        // vouch for.
        let youth = ["Scout Camp", "Bible Camp", "Youth Camp", "Retreat"];
        let from_map = "tourism=camp_site;source=map;want=camp";
        for name in [
            format!("Camp {place}"),
            format!("{place} {}", youth[seed.pick(youth.len())]),
        ] {
            assert_eq!(classify(&name, from_map)[0], 0.0, "{name}");
        }
        assert_eq!(classify(&camp, from_map), [1.0, KIND_CAMP, 0.0], "{camp}");
        assert_eq!(
            classify(&format!("Camp {place} RV Resort"), from_map),
            [1.0, KIND_CAMP, 0.0]
        );
        assert_eq!(
            classify(&format!("Camp {place}"), "tourism=camp_site;want=camp"),
            [1.0, KIND_CAMP, 0.0]
        );
        // Showers: only a campground whose sites list them, for campers only.
        let listed = seed.flip();
        let tags = if listed {
            "shower=yes;tourism=camp_site;want=shower"
        } else {
            "tourism=camp_site;want=shower"
        };
        assert_eq!(
            classify(&camp, tags),
            [if listed { 1.0 } else { 0.0 }, KIND_CAMP, NOTE_CAMPERS_ONLY],
            "{camp} {tags}"
        );
        // On the Campgrounds list the same row says its showers are for campers.
        assert_eq!(
            classify(&camp, "shower=yes;tourism=camp_site;want=camp"),
            [1.0, KIND_CAMP, NOTE_CAMPERS_ONLY]
        );
        // A visitor center is not a shower.
        assert_eq!(classify(&center, "want=shower"), [0.0, KIND_SHOWER, 0.0]);
    }
    // Neither kind is on the plain rest list by name alone.
    assert_eq!(classify("Badlands Campground", "")[0], 0.0);
    assert_eq!(classify("Badlands Visitor Center", "")[0], 0.0);
}

#[test]
fn seeded_risk_spread_from_the_season() {
    use flows_core::risk_spread::{seasonal_sigma, stand_in_family};
    // A hazard the records do not keep by name borrows a family they do.
    assert_eq!(stand_in_family("Rain chance"), "qpf_flood");
    assert_eq!(stand_in_family("Tornado"), "convective");
    assert_eq!(stand_in_family("Ice"), "winter");
    assert_eq!(stand_in_family("Fog"), "");
    assert_eq!(stand_in_family(""), "");
    let mut seed = Seed(0x51C4_2026_1117_0001);
    for _ in 0..2_000 {
        // The records: the spread of the thirteen weeks around now, by hand.
        let weekly: Vec<f64> = (0..52).map(|_| seed.range(0.0, 1.0)).collect();
        let week = seed.pick(52) as i64;
        let near: Vec<f64> = (-6..=6)
            .map(|d: i64| weekly[(week + d).rem_euclid(52) as usize])
            .collect();
        let mean = near.iter().sum::<f64>() / 13.0;
        let by_hand = (near.iter().map(|x| (x - mean).powi(2)).sum::<f64>() / 13.0).sqrt();
        let sigma0 = seasonal_sigma(&weekly, week);
        assert!((sigma0 - by_hand).abs() < 1e-9, "{sigma0} {by_hand}");
        assert!((0.0..=0.5).contains(&sigma0));
        // A week far from now changes nothing.
        let mut far = weekly.clone();
        let far_week = (week + 20).rem_euclid(52) as usize;
        far[far_week] = 1.0 - far[far_week];
        assert_eq!(seasonal_sigma(&far, week), sigma0);
        // The same year a year later reads the same.
        assert_eq!(seasonal_sigma(&weekly, week + 52), sigma0);
    }
    // Records that are not numbers count as no spread.
    assert_eq!(seasonal_sigma(&[], 3), 0.0);
    assert_eq!(seasonal_sigma(&[0.4], 3), 0.0);
}

#[test]
fn seeded_lane_reminders_leave_time_to_move_over() {
    use flows_core::lane_timing::{
        distances, exits_ahead, kind_and_side, line, mean_gap, phase, side_from_lanes,
        DEFAULT_START_M, KIND_EXIT, KIND_NONE, KIND_TURN, LOOK_AHEAD_M, METERS_PER_MILE,
        PHASE_IN_LANE, PHASE_MOVE, PHASE_NONE,
    };
    use flows_core::places_text::{SIDE_LEFT, SIDE_NONE, SIDE_RIGHT};
    let (left, right, none) = (
        i64::from(SIDE_LEFT),
        i64::from(SIDE_RIGHT),
        i64::from(SIDE_NONE),
    );
    let mile = METERS_PER_MILE;
    let close = |a: f64, b: f64| (a - b).abs() < 1e-6;

    // The owner's default: start two miles out, in the lane one mile out.
    // It holds wherever exits are two miles apart or more, and when the
    // exits ahead are not known.
    for exits in [-1, 0, 1, 2] {
        for speed in [f64::NAN, 0.0, 25.0, 29.0, 35.0] {
            let d = distances(KIND_EXIT, speed, mean_gap(exits, 4.0 * mile), 0);
            assert!(close(d[0], 2.0 * mile) && close(d[1], mile), "{d:?}");
        }
    }
    // The owner's city example: an exit each quarter mile for four miles,
    // so start a quarter mile out and be in the lane for the last eighth.
    let d = distances(KIND_EXIT, 24.5, mean_gap(16, 4.0 * mile), 0);
    assert!(
        close(d[0], 0.25 * mile) && close(d[1], 0.125 * mile),
        "{d:?}"
    );
    // Between the two it is the mean gap, with no jump: an exit a mile.
    let d = distances(KIND_EXIT, 29.0, mean_gap(4, 4.0 * mile), 3);
    assert!(close(d[0], mile) && close(d[1], 0.5 * mile), "{d:?}");
    // Packed tighter than a lane change takes, time sets the floor: five
    // seconds in the lane, four for each lane crossed.
    let d = distances(KIND_EXIT, 30.0, mean_gap(64, 4.0 * mile), 4);
    assert!(
        close(d[1], 150.0) && close(d[0], 150.0 + 3.0 * 4.0 * 30.0),
        "{d:?}"
    );

    let mut seed = Seed(0x1A4E_2026_1117_0001);
    for _ in 0..4_000 {
        let speed = seed.range(0.5, 50.0);
        let v = speed.min(45.0);
        let exits = seed.pick(48) as i64;
        let lanes = seed.pick(9) as i64;
        let d = distances(KIND_EXIT, speed, mean_gap(exits, LOOK_AHEAD_M), lanes);
        let (start, in_lane) = (d[0], d[1]);
        // Never past the default, never the lane after the exit.
        assert!(start <= DEFAULT_START_M + 1e-9 && in_lane <= start && in_lane > 0.0);
        // The gap rule, by hand.
        let gap = if exits >= 1 {
            DEFAULT_START_M.min(LOOK_AHEAD_M / exits as f64)
        } else {
            DEFAULT_START_M
        };
        assert!(start >= gap - 1e-9 && in_lane >= gap / 2.0 - 1e-9);
        // Time in the lane, and time to cross to it.
        assert!(in_lane >= 5.0 * v - 1e-9);
        let cross = if lanes >= 1 {
            ((lanes - 1) as f64).clamp(1.0, 3.0)
        } else {
            2.0
        };
        assert!(
            start - in_lane >= cross * 4.0 * v - 1e-9,
            "{d:?} {speed} {lanes}"
        );
        // More exits ahead never start the move sooner.
        let more = distances(KIND_EXIT, speed, mean_gap(exits + 1, LOOK_AHEAD_M), lanes);
        assert!(more[0] <= start + 1e-9 && more[1] <= in_lane + 1e-9);

        // The phases: nothing, then move, then be in the lane, in that order.
        let at = seed.range(0.0, 2.5 * mile);
        let p = phase(at, start, in_lane);
        let by_hand = if at <= in_lane {
            PHASE_IN_LANE
        } else if at <= start {
            PHASE_MOVE
        } else {
            PHASE_NONE
        };
        assert_eq!(p, by_hand);
        assert!(
            phase(at * 0.5, start, in_lane) >= p,
            "nearer is never an earlier phase"
        );

        // A street turn: thirty seconds out, never under 200 m. On a road
        // not known to have a second lane there is no lane to move to.
        let t = distances(KIND_TURN, speed, mean_gap(exits, LOOK_AHEAD_M), lanes);
        if lanes >= 2 {
            assert!(t[0] <= DEFAULT_START_M && t[1] <= t[0] && t[1] > 0.0);
            assert!(t[0] >= (30.0 * v).clamp(200.0, 800.0) - 1e-9);
        } else {
            assert_eq!(t, [0.0, 0.0]);
        }
        // Nothing to remind: no distances, no phase.
        assert_eq!(distances(KIND_NONE, speed, 400.0, lanes), [0.0, 0.0]);
        assert_eq!(phase(at, 0.0, 0.0), PHASE_NONE);
    }
    assert_eq!(phase(f64::NAN, 3_000.0, 1_500.0), PHASE_NONE);
    assert_eq!(phase(-1.0, 3_000.0, 1_500.0), PHASE_NONE);

    // Which rule, and which side. FLOWS names the side of the exit or the
    // turn; with no side known it says nothing.
    let highway = 29.0;
    let street = 11.0;
    for (words, speed, want) in [
        ("Take exit 142B toward Madison", highway, [KIND_EXIT, right]),
        (
            "Take exit 5 on the left toward Loop 1",
            highway,
            [KIND_EXIT, left],
        ),
        ("Take the ramp on the left", street, [KIND_EXIT, left]),
        ("Take the ramp onto I-94 W", highway, [KIND_EXIT, right]),
        ("Take the ramp onto I-94 W", street, [KIND_NONE, none]),
        (
            "Keep left at the fork onto I-39 S",
            highway,
            [KIND_EXIT, left],
        ),
        ("Keep right to stay on US-12", highway, [KIND_EXIT, right]),
        ("Keep left at the fork", street, [KIND_TURN, left]),
        ("Turn right onto State St", street, [KIND_TURN, right]),
        ("Turn left onto Right Fork Rd", street, [KIND_TURN, left]),
        ("Continue onto Main St", street, [KIND_NONE, none]),
        ("Merge onto I-90 E", highway, [KIND_NONE, none]),
        ("Make a U-turn at Park St", street, [KIND_NONE, none]),
        (
            "At the roundabout, take the second exit",
            street,
            [KIND_NONE, none],
        ),
        (
            "Arrive at your destination on the right",
            street,
            [KIND_NONE, none],
        ),
        ("", highway, [KIND_NONE, none]),
    ] {
        assert_eq!(kind_and_side(words, speed), want, "{words}");
        // A speed that is not known is not highway speed.
        if speed == street {
            assert_eq!(kind_and_side(words, f64::NAN), want, "{words}");
        }
    }
    // The side from a tagged road's lit lanes, when the words gave none.
    assert_eq!(side_from_lanes(&[0], 4), left);
    assert_eq!(side_from_lanes(&[0, 1], 4), left);
    assert_eq!(side_from_lanes(&[3], 4), right);
    assert_eq!(side_from_lanes(&[1, 2], 4), none);
    assert_eq!(side_from_lanes(&[0, 3], 4), none);
    assert_eq!(side_from_lanes(&[0], 1), none);
    assert_eq!(side_from_lanes(&[], 3), none);

    // The words. A fast lane is never named: only the exit's or turn's side.
    assert_eq!(
        line(PHASE_MOVE, right, KIND_EXIT),
        "Start moving to the right lane for your exit."
    );
    assert_eq!(
        line(PHASE_IN_LANE, left, KIND_TURN),
        "Be in the left lane for your turn."
    );
    for (p, s, k) in [
        (PHASE_NONE, right, KIND_EXIT),
        (PHASE_MOVE, none, KIND_EXIT),
        (PHASE_IN_LANE, left, KIND_NONE),
    ] {
        assert_eq!(line(p, s, k), "");
    }

    // Exits ahead: the junctions on this road's own line in the next four
    // miles. A road running north, a point each tenth of a mile for six.
    let lat_per_mile = mile / 111_194.93;
    let lat0: f64 = 43.0;
    let lon0 = -89.4;
    let route: Vec<f64> = (0..=60)
        .flat_map(|i| [lat0 + f64::from(i) * 0.1 * lat_per_mile, lon0])
        .collect();
    let east_30m = 30.0 / (111_320.0 * lat0.to_radians().cos());
    for _ in 0..300 {
        // An exit each `gap` miles, the first a little way on.
        let gap = [0.25, 0.5, 1.0, 2.0][seed.pick(4)];
        let first = seed.range(0.05, gap - 0.05);
        let mut junctions = Vec::new();
        let mut want = 0;
        let mut at = first;
        let mut sure = true;
        while at < 5.9 {
            junctions.extend([lat0 + at * lat_per_mile, lon0]);
            // The lanes going the other way, 30 m over and a little way
            // on: not this road's, and not a second mapping of its exit.
            junctions.extend([lat0 + (at + 0.03) * lat_per_mile, lon0 + east_30m]);
            // The same exit mapped twice a few metres on: counted once.
            if seed.flip() {
                junctions.extend([lat0 + at * lat_per_mile + 0.000_05, lon0]);
            }
            if at < 3.97 {
                want += 1;
            } else if at < 4.03 {
                // Too near the four-mile line to say by hand.
                sure = false;
            }
            at += gap;
        }
        if !sure {
            continue;
        }
        let got = exits_ahead(
            &route,
            route.len() / 2,
            &junctions,
            junctions.len() / 2,
            LOOK_AHEAD_M,
        );
        assert_eq!(got, want, "gap {gap} first {first}");
        // The count gives the gap back: with sixteen exits in the four
        // miles the reminder starts a quarter mile out.
        if got == 16 {
            let d = distances(KIND_EXIT, 24.5, mean_gap(got, LOOK_AHEAD_M), 0);
            assert!(close(d[0], 0.25 * mile), "{d:?}");
        }
    }
    // No junctions, or no road: none.
    assert_eq!(
        exits_ahead(&route, route.len() / 2, &[], 0, LOOK_AHEAD_M),
        0
    );
    assert_eq!(exits_ahead(&[], 0, &[43.0, -89.4], 1, LOOK_AHEAD_M), 0);
    // Only the road up to the driver's own exit is counted, and the gap is
    // that road over its exits: three exits in six tenths of a mile.
    let near = [0.2, 0.4, 0.6, 0.9, 1.3]
        .iter()
        .flat_map(|at| [lat0 + at * lat_per_mile, lon0])
        .collect::<Vec<f64>>();
    let counted = exits_ahead(&route, route.len() / 2, &near, 5, 0.6 * mile + 50.0);
    assert_eq!(counted, 3);
    assert!(close(mean_gap(counted, 0.6 * mile), 0.2 * mile));
    // A stretch longer than four miles counts as four; nothing known is 0.
    assert!(close(mean_gap(4, 9.0 * mile), mile));
    assert_eq!(mean_gap(0, mile), 0.0);
    assert_eq!(mean_gap(3, f64::NAN), 0.0);
    assert_eq!(exits_ahead(&route, route.len() / 2, &near, 5, f64::NAN), 0);
}

use flows_core::bridges::{self, Bridge, Hit, Role, Verdict};

fn room_by_hand(cm: u16, need_cm: u32) -> u8 {
    if cm == 0 {
        0
    } else if cm == bridges::UNKNOWN {
        1
    } else if u32::from(cm) <= need_cm {
        2
    } else {
        0
    }
}

fn weight_by_hand(flags: u8, inv: u16, opr: u16, dt: u32) -> u8 {
    let known = |v: u16| v != 0 && v != bridges::UNKNOWN;
    if flags & bridges::FLAG_CLOSED != 0 {
        2
    } else if flags & bridges::FLAG_POSTED == 0 || dt == 0 {
        0
    } else if known(opr) && dt > u32::from(opr) {
        2
    } else if known(inv) && dt <= u32::from(inv) {
        0
    } else {
        1
    }
}

fn bridge_fields(b: &Bridge) -> (i32, i32, u16, u16, u16, u16, u16, u16, u8, u16) {
    (
        b.lat_e6,
        b.lon_e6,
        b.deck_cm,
        b.under_cm,
        b.inv_dt,
        b.opr_dt,
        b.on_num,
        b.under_num,
        b.flags,
        b.under_num2,
    )
}

#[test]
fn seeded_bridges_fit_fail_or_stay_unchecked() {
    let mut seed = Seed(0x0B51_D6E5_2026_1117);
    let lon0 = -104.8;
    // A road straight north through Colorado, a point every hundredth of a
    // degree, and bridges scattered up to 140 m either side of it.
    let lat: Vec<f64> = (0..=100).map(|i| 38.0 + f64::from(i) * 0.01).collect();
    let lon = vec![lon0; lat.len()];
    let pick = |seed: &mut Seed| -> u16 {
        match seed.next() % 4 {
            0 => 0,
            1 => bridges::UNKNOWN,
            _ => 300 + (seed.next() % 300) as u16,
        }
    };
    let mut all: Vec<Bridge> = Vec::new();
    let mut near = 0usize;
    while all.len() < 600 {
        let at = seed.range(38.02, 38.98);
        let east_m = seed.range(-140.0, 140.0);
        // Too near the 50 m line to say by hand.
        if (east_m.abs() - bridges::MATCH_METERS).abs() < 4.0 {
            continue;
        }
        let east = lon0 + east_m / (111_320.0 * at.to_radians().cos());
        all.push(Bridge {
            lat_e6: bridges::scaled(at).unwrap(),
            lon_e6: bridges::scaled(east).unwrap(),
            deck_cm: pick(&mut seed),
            under_cm: pick(&mut seed),
            inv_dt: 100 + (seed.next() % 300) as u16,
            opr_dt: 400 + (seed.next() % 300) as u16,
            on_num: 0,
            under_num: 0,
            flags: (seed.next() % 8) as u8,
            under_num2: (seed.next() % 1000) as u16,
        });
        if east_m.abs() < bridges::MATCH_METERS {
            near += 1;
        }
    }
    let bytes = bridges::pack(&all).unwrap();
    let table = bridges::Table::open(&bytes).unwrap();
    assert_eq!(table.len(), all.len());
    assert!(!table.is_empty());
    assert!(table.get(all.len()).is_none());
    // Every bridge that went in comes out, each once.
    let mut went_in: Vec<_> = all.iter().map(bridge_fields).collect();
    let mut came_out: Vec<_> = (0..table.len())
        .map(|i| bridge_fields(&table.get(i).unwrap()))
        .collect();
    went_in.sort_unstable();
    came_out.sort_unstable();
    assert_eq!(went_in, came_out);

    // The bridges within 50 m of the road, and only those, in road order.
    let hits = table.along(&lat, &lon, &[]);
    assert_eq!(hits.len(), near);
    assert!(near > 100, "the scatter put {near} bridges on the road");
    for pair in hits.windows(2) {
        assert!(pair[0].at <= pair[1].at);
    }
    for hit in &hits {
        let beneath = hit.bridge.flags & bridges::FLAG_ROAD_BENEATH != 0;
        assert_eq!(hit.role, if beneath { Role::Either } else { Role::On });
        let here = (hit.bridge.lat() - 38.0) / 0.01;
        assert!((here - hit.at as f64).abs() < 1.01, "{hit:?}");
    }

    // The same bridges through the two calls the app makes.
    let rows =
        bridges::route_rows(&bytes, &lat, &lon, &[lat.len()], "Head north on I-25 N").unwrap();
    assert_eq!(rows[0], bridges::COVER_ALL);
    let rows = &rows[1..];
    assert_eq!(rows.len(), near * bridges::ROW_LEN);
    for _ in 0..200 {
        let need_cm = 250 + (seed.next() % 400) as u32;
        let dt = (seed.next() % 800) as u32;
        // Half a tenth of a ton under the mark rounds up to the mark.
        let lbs = if dt == 0 {
            0.0
        } else {
            (f64::from(dt) - 0.5) / 0.004_535_923_7
        };
        assert_eq!(bridges::pounds_to_dt(lbs), dt);
        let got = bridges::verdicts(rows, f64::from(need_cm) / 100.0, lbs);
        assert_eq!(got.len(), 2 + 3 * near);
        let (mut worst_h, mut worst_w) = (0u8, 0u8);
        for (row, each) in rows.chunks(bridges::ROW_LEN).zip(got[2..].chunks(3)) {
            let (deck, under) = (row[3] as u16, row[4] as u16);
            let flags = row[7] as u8;
            let beneath = flags & bridges::FLAG_ROAD_BENEATH != 0;
            let on_h = room_by_hand(deck, need_cm);
            let under_h = if beneath {
                room_by_hand(under, need_cm)
            } else {
                0
            };
            let on_w = weight_by_hand(flags, row[5] as u16, row[6] as u16, dt);
            let (h, w) = if row[2] == 0.0 {
                (on_h, on_w)
            } else {
                assert_eq!(row[2], 2.0);
                (
                    if on_h == under_h { on_h } else { 1 },
                    if on_w == 0 { 0 } else { 1 },
                )
            };
            assert_eq!(each[0], f64::from(h), "height {row:?} need {need_cm}");
            assert_eq!(each[1], f64::from(w), "weight {row:?} tons {dt}");
            worst_h = worst_h.max(h);
            worst_w = worst_w.max(w);
        }
        assert_eq!(got[0], f64::from(worst_h));
        assert_eq!(got[1], f64::from(worst_w));
    }

    // A table that is damaged, cut short or not a table never answers.
    let mut bad = bytes.clone();
    let last = bad.len() - 1;
    bad[last] ^= 1;
    assert!(bridges::Table::open(&bad).is_none());
    assert!(bridges::Table::open(&bytes[..bytes.len() - 1]).is_none());
    let mut bad = bytes.clone();
    bad[0] = b'X';
    assert!(bridges::Table::open(&bad).is_none());
    let mut bad = bytes.clone();
    bad[4] = 2;
    assert!(bridges::Table::open(&bad).is_none());
    assert!(bridges::Table::open(&[]).is_none());
    assert!(bridges::route_rows(&[0], &lat, &lon, &[lat.len()], "").is_none());
}

#[test]
fn bridge_rules_at_their_edges() {
    let bridge = |on: u16, under: u16, flags: u8| Bridge {
        lat_e6: 38_500_000,
        lon_e6: -104_800_000,
        deck_cm: 0,
        under_cm: 411,
        inv_dt: 200,
        opr_dt: 300,
        on_num: on,
        under_num: under,
        flags,
        under_num2: 0,
    };
    let beneath = bridges::FLAG_ROAD_BENEATH;
    // The road numbers say which way the route meets the bridge.
    // The second road beneath counts as much as the first ("I 35 & I 80").
    let two = Bridge {
        under_num2: 80,
        ..bridge(6, 35, beneath)
    };
    assert_eq!(bridges::role(&two, 80), Some(Role::Under));
    assert_eq!(bridges::role(&two, 35), Some(Role::Under));
    assert_eq!(bridges::role(&two, 6), Some(Role::On));
    assert_eq!(bridges::role(&two, 70), None);
    assert_eq!(bridges::role(&bridge(6, 35, beneath), 80), None);
    // Tied or not: the route's number is known, the bridge is another
    // road's, and the road beneath it has no number on record.
    let local = bridges::FLAG_LOCAL_ON;
    for (b, signed, want) in [
        (bridge(0, 0, beneath | local), [25, 0, 0, 0], true),
        (bridge(70, 0, beneath), [25, 0, 0, 0], true),
        (bridge(70, 0, beneath), [36, 25, 0, 0], true),
        (bridge(25, 0, beneath), [25, 0, 0, 0], false),
        (bridge(0, 0, beneath), [25, 0, 0, 0], false),
        (bridge(0, 0, beneath | local), [0; 4], false),
        (bridge(0, 0, local), [25, 0, 0, 0], false),
        (bridge(0, 24, beneath | local), [25, 0, 0, 0], false),
        (two, [25, 0, 0, 0], false),
        (
            Bridge {
                under_num: 0,
                ..two
            },
            [25, 0, 0, 0],
            false,
        ),
    ] {
        assert_eq!(bridges::not_tied(&b, &signed), want, "{b:?} {signed:?}");
    }
    assert_eq!(bridges::ROW_NOT_TIED, 16);
    // A row not tied to the route: too little room over the other road is
    // "not known" here, never a refusal and never a number to show; enough
    // room under the whole bridge is enough here; weight never counts.
    let loose = |flags: f64, under: f64| [38.5, -104.8, 2.0, 0.0, under, 200.0, 300.0, flags];
    assert_eq!(
        bridges::verdicts(&loose(20.0, 358.0), 4.2, 0.0),
        [1.0, 0.0, 1.0, 0.0, 0.0]
    );
    assert_eq!(
        bridges::verdicts(&loose(20.0, 358.0), 3.5, 0.0),
        [0.0, 0.0, 0.0, 0.0, 0.0]
    );
    assert_eq!(
        bridges::verdicts(&loose(20.0, f64::from(bridges::UNKNOWN)), 3.5, 0.0),
        [1.0, 0.0, 1.0, 0.0, 0.0]
    );
    assert_eq!(
        bridges::verdicts(&loose(23.0, 358.0), 3.5, 900_000.0),
        [0.0, 0.0, 0.0, 0.0, 0.0]
    );
    // The same row tied: closed is closed, and the room shows.
    assert_eq!(
        bridges::verdicts(&loose(7.0, 358.0), 3.5, 900_000.0),
        [0.0, 1.0, 0.0, 1.0, 3.58]
    );
    let b = bridge(25, 24, beneath);
    assert_eq!(bridges::role(&b, 25), Some(Role::On));
    assert_eq!(bridges::role(&b, 24), Some(Role::Under));
    assert_eq!(bridges::role(&b, 70), None);
    assert_eq!(bridges::role(&b, 0), Some(Role::Either));
    assert_eq!(bridges::role(&bridge(25, 0, 0), 70), None);
    assert_eq!(bridges::role(&bridge(25, 0, 0), 0), Some(Role::On));
    // A bridge on another numbered road, over a road with no number on
    // record: the records do not say the route drives under it. (Read as
    // "under", I-76 over a farm track in Colorado refused every tall truck.)
    assert_eq!(
        bridges::role(&bridge(25, 0, beneath), 70),
        Some(Role::Either)
    );
    // A road signed with two numbers at once.
    assert_eq!(bridges::role_signed(&b, &[35, 25, 0, 0]), Some(Role::On));
    assert_eq!(bridges::role_signed(&b, &[70, 24, 0, 0]), Some(Role::Under));
    assert_eq!(
        bridges::role_signed(&b, &[25, 24, 0, 0]),
        Some(Role::Either)
    );
    assert_eq!(bridges::role_signed(&b, &[70, 36, 0, 0]), None);
    assert_eq!(bridges::role_signed(&b, &[0; 4]), Some(Role::Either));
    assert_eq!(
        bridges::road_numbers("Keep right to stay on I-35 S/I-80 W, follow signs for US-6"),
        [35, 80, 6, 0]
    );
    assert_eq!(
        bridges::road_numbers("Merge onto I-80 W/I-80 W"),
        [80, 0, 0, 0]
    );
    assert_eq!(bridges::road_numbers("Turn right onto Main St"), [0; 4]);
    assert_eq!(
        bridges::role(&bridge(0, 0, beneath), 25),
        Some(Role::Either)
    );
    assert_eq!(
        bridges::role(&bridge(0, 25, beneath), 25),
        Some(Role::Under)
    );
    assert_eq!(bridges::role(&bridge(0, 0, 0), 25), Some(Role::On));
    // A county road or city street on the bridge: a numbered highway is
    // never on it. Over the route's own number the route passes under; over
    // another number, over a road with no number on record (a street over a
    // street beside the highway: Yosemite Street over Parkview Avenue by
    // I-25 read as an 11'9" bridge on I-25), or on a stretch with no
    // number, the records do not say.
    let local = bridges::FLAG_LOCAL_ON;
    assert_eq!(bridges::FLAG_LOCAL_ON, 8);
    assert_eq!(
        bridges::role(&bridge(0, 0, beneath | local), 25),
        Some(Role::Either)
    );
    assert_eq!(
        bridges::role(&bridge(0, 25, beneath | local), 25),
        Some(Role::Under)
    );
    assert_eq!(
        bridges::role(&bridge(0, 24, beneath | local), 25),
        Some(Role::Either)
    );
    assert_eq!(bridges::role(&bridge(0, 0, local), 25), None);
    assert_eq!(
        bridges::role(&bridge(0, 0, beneath | local), 0),
        Some(Role::Either)
    );
    assert_eq!(bridges::role(&bridge(0, 0, local), 0), Some(Role::On));

    // A roof as tall as the need does not fit: "or smaller", as on a sign.
    let hit = |b: Bridge, role: Role| Hit {
        bridge: b,
        at: 0,
        role,
    };
    let under = hit(bridge(25, 24, beneath), Role::Under);
    assert_eq!(bridges::height_verdict(&under, 411), Verdict::Fail);
    assert_eq!(bridges::height_verdict(&under, 410), Verdict::Pass);
    // Driving over it, the roof beneath is somebody else's.
    let over = hit(bridge(25, 24, beneath), Role::On);
    assert_eq!(bridges::height_verdict(&over, 900), Verdict::Pass);
    // Not known which: a low roof beneath is "not checked", never "fits".
    let which = hit(bridge(0, 0, beneath), Role::Either);
    assert_eq!(bridges::height_verdict(&which, 411), Verdict::Unknown);
    assert_eq!(bridges::height_verdict(&which, 410), Verdict::Pass);
    // A roof with no number is not checked.
    let mut blank = bridge(25, 24, beneath);
    blank.under_cm = bridges::UNKNOWN;
    assert_eq!(
        bridges::height_verdict(&hit(blank, Role::Under), 100),
        Verdict::Unknown
    );
    // No flag for a road beneath: the under number is not read.
    assert_eq!(
        bridges::height_verdict(&hit(bridge(0, 0, 0), Role::Under), 900),
        Verdict::Pass
    );

    // Weight: free under the inventory rating, refused over the operating
    // rating, and between the two only the sign knows.
    let posted = hit(bridge(25, 0, bridges::FLAG_POSTED), Role::On);
    assert_eq!(bridges::weight_verdict(&posted, 200), Verdict::Pass);
    assert_eq!(bridges::weight_verdict(&posted, 201), Verdict::Unknown);
    assert_eq!(bridges::weight_verdict(&posted, 300), Verdict::Unknown);
    assert_eq!(bridges::weight_verdict(&posted, 301), Verdict::Fail);
    assert_eq!(bridges::weight_verdict(&posted, 0), Verdict::Pass);
    let free = hit(bridge(25, 0, 0), Role::On);
    assert_eq!(bridges::weight_verdict(&free, 9_000), Verdict::Pass);
    let closed = bridge(25, 0, bridges::FLAG_CLOSED);
    assert_eq!(
        bridges::weight_verdict(&hit(closed, Role::On), 0),
        Verdict::Fail
    );
    assert_eq!(
        bridges::weight_verdict(&hit(closed, Role::Under), 0),
        Verdict::Pass
    );
    assert_eq!(
        bridges::weight_verdict(&hit(closed, Role::Either), 0),
        Verdict::Unknown
    );
    let mut no_numbers = bridge(25, 0, bridges::FLAG_POSTED);
    no_numbers.inv_dt = bridges::UNKNOWN;
    no_numbers.opr_dt = 0;
    assert_eq!(
        bridges::weight_verdict(&hit(no_numbers, Role::On), 1),
        Verdict::Unknown
    );

    // What the table keeps.
    assert!(bridge(25, 24, beneath).matters());
    assert!(!bridge(25, 24, 0).matters());
    assert!(bridge(25, 24, bridges::FLAG_POSTED).matters());
    let mut tall = bridge(25, 24, beneath);
    tall.under_cm = bridges::TALL_ENOUGH_CM;
    assert!(!tall.matters());
    tall.deck_cm = bridges::TALL_ENOUGH_CM - 1;
    assert!(tall.matters());

    // Road numbers out of the spoken directions.
    for (words, want) in [
        ("Merge onto I-25 S toward Colorado Springs", 25),
        ("Take exit 141 for US-24 W", 24),
        ("Turn right onto CO-115", 115),
        ("Continue on Highway 24", 24),
        ("Keep left for Interstate 70", 70),
        ("Turn left onto County Road 12", 0),
        ("Turn left onto CR-12", 0),
        ("Turn right onto County Highway 5", 0),
        ("Turn right onto Main St", 0),
        ("Merge onto I-12345", 0),
        ("", 0),
    ] {
        assert_eq!(bridges::road_number(words), want, "{words}");
    }
    for (words, want) in [
        ("I 25 ML", 25),
        ("SH115", 115),
        ("US-24 EB", 24),
        ("STATE HWY 115", 115),
        ("CHERRY CREEK", 0),
        ("", 0),
    ] {
        assert_eq!(bridges::feature_road_number(words), want, "{words}");
    }
    // The states' own ways of writing a highway, and two roads at once.
    for (words, want) in [
        ("IS 70", [70, 0]),
        ("USH 151 NB", [151, 0]),
        ("STH 29", [29, 0]),
        ("USR 30", [30, 0]),
        ("FAI-57", [57, 0]),
        ("M-10", [10, 0]),
        ("NJ 17", [17, 0]),
        ("NH101", [101, 0]),
        ("RTE 908M", [908, 0]),
        ("US HIGHWAY 101", [101, 0]),
        ("U.S. 69 UNDER", [69, 0]),
        ("S.H. 74 UNDER", [74, 0]),
        ("ST  2", [2, 0]),
        ("I 35 & I 80", [35, 80]),
        ("USH 18/151 (VERONA ROAD)", [18, 151]),
        ("USH 18 & 151", [18, 151]),
        ("USH 61/151-STH 35", [61, 151]),
        ("US 6 12 MI EAST", [6, 0]),
        ("I 70 / 32ND AVE", [70, 0]),
        ("I-80 WB, I-80 EB", [80, 0]),
        ("I 25, US 85, SH 87", [25, 85]),
        ("EAST 45TH STREET", [0, 0]),
        ("ST 1ST AVE", [0, 0]),
        ("COUNTY ROAD 12", [0, 0]),
        ("COUNTY HWY 5", [0, 0]),
        ("CO RD 5", [0, 0]),
        ("COUNTY STATE AID HIGHWAY 5", [0, 0]),
        ("BIKE PATH IN 2 PLACES", [0, 0]),
        ("PEAKVIEW AVENUE", [0, 0]),
        ("I 12345", [0, 0]),
    ] {
        assert_eq!(bridges::feature_road_numbers(words), want, "{words}");
    }
    // A step's points lead up to its turn: the road its words name is the
    // road of the points after it. A step that names no road changes nothing.
    assert_eq!(
        bridges::roads_of(
            &[2, 3, 1, 2, 1],
            "Merge onto I-25 S\nContinue straight\nTurn right onto Main St\nKeep left"
        ),
        [0, 0, 25, 25, 25, 25, 0, 0, 0].map(|n| [n, 0, 0, 0])
    );
    // An exit that names no road leaves the next stretch not known; the
    // long stretch after "Merge onto I-80 W" is I-80, not the exit's.
    assert_eq!(
        bridges::roads_of(
            &[1, 2, 3, 2, 1],
            "\nMerge onto I\u{2011}80 W\nTake exit 102 toward Lincoln\nTurn left onto US-6 W\nArrive"
        ),
        [0, 0, 0, 80, 80, 80, 0, 0, 6].map(|n| [n, 0, 0, 0])
    );
    assert_eq!(
        bridges::roads_of(&[], "Merge onto I-25 S"),
        Vec::<bridges::Signed>::new()
    );

    // Pounds to tenths of a ton, rounded up.
    assert_eq!(bridges::pounds_to_dt(0.0), 0);
    assert_eq!(bridges::pounds_to_dt(f64::NAN), 0);
    assert_eq!(bridges::pounds_to_dt(-5.0), 0);
    assert_eq!(bridges::pounds_to_dt(1.0), 1);
    assert_eq!(bridges::pounds_to_dt(80_000.0), 363);

    // An empty table still opens; where the road goes says how much of it
    // the table could check.
    let empty = bridges::pack(&[]).unwrap();
    assert!(bridges::Table::open(&empty).unwrap().is_empty());
    let rows = |lat: &[f64], lon: &[f64]| bridges::route_rows(&empty, lat, lon, &[], "").unwrap();
    assert_eq!(rows(&[38.0, 38.8], &[-104.8, -104.8]), [bridges::COVER_ALL]);
    assert_eq!(
        rows(&[48.9, 51.0], &[-114.0, -114.0]),
        [bridges::COVER_PART]
    );
    assert_eq!(
        rows(&[31.8, 28.6], &[-106.4, -106.1]),
        [bridges::COVER_PART]
    );

    // Rows that do not read are "not checked", never "fits".
    assert_eq!(bridges::verdicts(&[], 4.1, 80_000.0), [0.0, 0.0]);
    let row = [
        38.5,
        -104.8,
        1.0,
        0.0,
        411.0,
        200.0,
        300.0,
        f64::from(beneath),
    ];
    assert_eq!(
        bridges::verdicts(&row, 4.11, 0.0),
        [2.0, 0.0, 2.0, 0.0, 4.11]
    );
    assert_eq!(
        bridges::verdicts(&row, 4.10, 0.0),
        [0.0, 0.0, 0.0, 0.0, 4.11]
    );
    assert_eq!(
        bridges::verdicts(&row[..7], 4.1, 0.0),
        [1.0, 1.0, 1.0, 1.0, 0.0]
    );
    let mut odd = row;
    odd[2] = f64::NAN;
    assert_eq!(bridges::verdicts(&odd, 4.1, 0.0), [1.0, 1.0, 1.0, 1.0, 0.0]);
    odd = row;
    odd[4] = 70_000.0;
    assert_eq!(bridges::verdicts(&odd, 4.1, 0.0), [1.0, 1.0, 1.0, 1.0, 0.0]);

    // What cannot be packed.
    assert!(bridges::scaled(200.0).is_err());
    assert!(bridges::scaled(f64::NAN).is_err());
    let mut pole = bridge(0, 0, 0);
    pole.lat_e6 = 90_000_000;
    assert!(bridges::pack(&[pole]).is_err());
}

// ---- The wind detour point (route_variety::wind_via) ----

/// Metres north and east from `a` to `b` on a flat patch, by hand.
fn north_east_m(a: (f64, f64), b: (f64, f64)) -> (f64, f64) {
    const M: f64 = 111_195.0;
    ((b.0 - a.0) * M, (b.1 - a.1) * M * a.0.to_radians().cos())
}

#[test]
fn seeded_wind_detours_clear_the_windy_stretch() {
    use flows_core::route_variety as rv;
    let mut seed = Seed(0x5717_D0E5_9E37_79B9);
    for _ in 0..400 {
        // A trip across the plains and a windy stretch somewhere on it.
        let from = (seed.range(33.0, 45.0), seed.range(-110.0, -85.0));
        let to = (
            from.0 + seed.range(-4.0, 4.0),
            from.1
                + seed.range(3.0, 12.0)
                    * if seed.next().is_multiple_of(2) {
                        1.0
                    } else {
                        -1.0
                    },
        );
        let n = 1 + (seed.next() % 6) as usize;
        let start = seed.range(0.1, 0.6);
        let step = seed.range(0.01, 0.06);
        let mut windy = Vec::new();
        for i in 0..n {
            let t = start + step * i as f64;
            windy.push(from.0 + (to.0 - from.0) * t);
            windy.push(from.1 + (to.1 - from.1) * t);
        }
        let centre = (
            windy.iter().step_by(2).sum::<f64>() / n as f64,
            windy.iter().skip(1).step_by(2).sum::<f64>() / n as f64,
        );
        let (sn, se) = north_east_m((windy[0], windy[1]), (windy[2 * n - 2], windy[2 * n - 1]));
        let stretch = sn.hypot(se);
        let (tn, te) = north_east_m(from, to);
        let trip = tn.hypot(te);
        let mut sides = Vec::new();
        for attempt in 0..rv::WIND_TRIES {
            let v = rv::wind_via(from.0, from.1, to.0, to.1, &windy, attempt);
            assert_eq!(v.len(), 2);
            assert!(v[0].is_finite() && v[1].is_finite(), "try {attempt}");
            let (pn, pe) = north_east_m(centre, (v[0], v[1]));
            let push = pn.hypot(pe);
            let want = if attempt < 2 {
                stretch / 2.0 + rv::WIND_NEAR_M
            } else {
                stretch + rv::WIND_FAR_M
            }
            .min(trip * rv::WIND_CAP_FRAC);
            assert!(
                (push - want).abs() <= want * 0.04 + 500.0,
                "try {attempt}: pushed {push}, wanted {want}"
            );
            // Past the edge of the wind (when the cap leaves room), and never
            // further than the cap.
            assert!(push <= trip * rv::WIND_CAP_FRAC * 1.04 + 500.0);
            if want < trip * rv::WIND_CAP_FRAC {
                assert!(push > stretch / 2.0, "try {attempt} stays inside the wind");
            }
            // Sideways of the trip: nearly square to its heading.
            let along = (pn * tn + pe * te) / trip;
            assert!(
                along.abs() <= push * 0.12 + 500.0,
                "try {attempt}: {along} m along the trip of a {push} m push"
            );
            sides.push((pn * te - pe * tn).signum());
        }
        // Left, right, left, right.
        assert_eq!(sides[0], -sides[1]);
        assert_eq!(sides[0], sides[2]);
        assert_eq!(sides[1], sides[3]);
        // The later tries go further out than the first two.
        let far = rv::wind_via(from.0, from.1, to.0, to.1, &windy, 2);
        let near = rv::wind_via(from.0, from.1, to.0, to.1, &windy, 0);
        let d = |v: &[f64]| {
            let (a, b) = north_east_m(centre, (v[0], v[1]));
            a.hypot(b)
        };
        assert!(d(&far) >= d(&near) - 1.0);
    }
}

#[test]
fn wind_detour_gives_no_point_rather_than_a_wild_one() {
    use flows_core::route_variety as rv;
    let none = |v: Vec<f64>| v.len() == 2 && v[0].is_nan() && v[1].is_nan();
    let windy = [41.0, -100.0, 41.0, -101.0];
    assert!(!none(rv::wind_via(43.0, -89.4, 38.8, -104.8, &windy, 0)));
    // No windy point, half a point, a try past the last or before the first.
    assert!(none(rv::wind_via(43.0, -89.4, 38.8, -104.8, &[], 0)));
    assert!(none(rv::wind_via(43.0, -89.4, 38.8, -104.8, &[41.0], 0)));
    assert!(none(rv::wind_via(
        43.0,
        -89.4,
        38.8,
        -104.8,
        &windy[..3],
        0
    )));
    assert!(none(rv::wind_via(
        43.0,
        -89.4,
        38.8,
        -104.8,
        &windy,
        rv::WIND_TRIES
    )));
    assert!(none(rv::wind_via(43.0, -89.4, 38.8, -104.8, &windy, -1)));
    // A number that is not a number, or a trip of no length.
    assert!(none(rv::wind_via(f64::NAN, -89.4, 38.8, -104.8, &windy, 0)));
    assert!(none(rv::wind_via(
        43.0,
        -89.4,
        38.8,
        f64::INFINITY,
        &windy,
        0
    )));
    assert!(none(rv::wind_via(
        43.0,
        -89.4,
        38.8,
        -104.8,
        &[41.0, f64::NAN],
        0
    )));
    assert!(none(rv::wind_via(43.0, -89.4, 43.0, -89.4, &windy, 0)));
    // The numbers the rule is built on.
    assert_eq!(rv::WIND_TRIES, 4);
    assert_eq!(rv::WIND_NEAR_M, 40_000.0);
    assert_eq!(rv::WIND_FAR_M, 80_000.0);
    assert_eq!(rv::WIND_CAP_FRAC, 0.6);
}

// ---- "Either" settled by the mapped bridge (bridges::settle_roles) ----

/// A point `along` metres down a heading and `side` metres to its right,
/// from `origin`, on a flat patch, by hand.
fn offset_point(origin: (f64, f64), heading_deg: f64, along: f64, side: f64) -> (f64, f64) {
    const M: f64 = 111_320.0;
    let h = heading_deg.to_radians();
    let north = along * h.cos() - side * h.sin();
    let east = along * h.sin() + side * h.cos();
    (
        origin.0 + north / M,
        origin.1 + east / (M * origin.0.to_radians().cos()),
    )
}

#[test]
fn seeded_mapped_bridges_settle_over_or_under() {
    use flows_core::bridges as br;
    let mut seed = Seed(0xB21D_6E5E_771E_0001);
    for _ in 0..300 {
        let origin = (seed.range(30.0, 47.0), seed.range(-120.0, -75.0));
        let heading = seed.range(0.0, 360.0);
        // A straight road, a point every 100 m for 2 km; the bridge at 1 km.
        let (mut lat, mut lon) = (Vec::new(), Vec::new());
        for i in 0..=20 {
            let p = offset_point(origin, heading, f64::from(i) * 100.0, 0.0);
            lat.push(p.0);
            lon.push(p.1);
        }
        let mid = offset_point(origin, heading, 1_000.0, seed.range(-8.0, 8.0));
        let row = |role: f64| vec![mid.0, mid.1, role, 0.0, 411.0, 200.0, 300.0, 4.0];
        // A mapped bridge as a flat way: from..to metres along, at a turn to
        // the road, shifted sideways.
        let way = |turn: f64, half: f64, side: f64| -> Vec<f64> {
            let centre = offset_point(origin, heading, 1_000.0, side);
            let a = offset_point(centre, heading + turn, -half, 0.0);
            let b = offset_point(centre, heading + turn, half, 0.0);
            vec![3.0, a.0, a.1, centre.0, centre.1, b.0, b.1]
        };
        let role = |ways: &[f64]| br::settle_roles(&row(2.0), &lat, &lon, ways)[2];
        let own = way(
            seed.range(-3.0, 3.0),
            seed.range(10.0, 80.0),
            seed.range(-4.0, 4.0),
        );
        let across = way(
            seed.range(55.0, 125.0),
            seed.range(15.0, 40.0),
            seed.range(-5.0, 5.0),
        );
        let twin = way(
            seed.range(-3.0, 3.0),
            seed.range(10.0, 80.0),
            seed.range(14.0, 40.0),
        );
        let shallow = way(seed.range(30.0, 45.0), 40.0, 0.0);
        // Along the road: driven over. Across it: driven under.
        assert_eq!(role(&own), 0.0);
        assert_eq!(role(&across), 1.0);
        // The twin beside the road says nothing, alone or with another.
        assert_eq!(role(&twin), 2.0);
        assert_eq!(role(&[own.clone(), twin.clone()].concat()), 0.0);
        assert_eq!(role(&[twin.clone(), across.clone()].concat()), 1.0);
        // Both at once: not known.
        assert_eq!(role(&[own.clone(), across.clone()].concat()), 2.0);
        // A bridge whose line crosses the road's line at a slant passes
        // over it (owner 2026-11-18: fill the bridge gap; real overpasses
        // cross at 30 to 45 degrees): driven under.
        assert_eq!(role(&shallow), 1.0);
        assert_eq!(role(&[across.clone(), shallow.clone()].concat()), 1.0);
        assert_eq!(role(&[own.clone(), shallow.clone()].concat()), 2.0);
        // An overpass drawn with only its two ends, both well clear of the
        // road line, still crosses it: driven under, never left out.
        let ends_only = {
            let centre = offset_point(origin, heading, 1_000.0, seed.range(-5.0, 5.0));
            let turn = heading + seed.range(30.0, 150.0);
            let half = seed.range(30.0, 45.0);
            let a = offset_point(centre, turn, -half, 0.0);
            let b = offset_point(centre, turn, half, 0.0);
            vec![2.0, a.0, a.1, b.0, b.1]
        };
        assert_eq!(role(&ends_only), 1.0);
        // A long bridge that runs with the road, touches it and leaves it
        // (a flyover): not known.
        let flyover = way(seed.range(12.0, 24.0), 300.0, 0.0);
        assert_eq!(role(&flyover), 2.0);
        // A mapped bridge too far from the federal point is another bridge.
        let far = {
            let centre = offset_point(origin, heading, 1_000.0 + seed.range(150.0, 600.0), 0.0);
            let a = offset_point(centre, heading + 90.0, -20.0, 0.0);
            let b = offset_point(centre, heading + 90.0, 20.0, 0.0);
            vec![2.0, a.0, a.1, b.0, b.1]
        };
        assert_eq!(role(&far), 2.0);
        // A short bridge by the federal point that never reaches the road
        // is some other road's bridge: the row is left out. With the twin
        // beside the road it stays; with a real answer the answer wins.
        let other = way(
            seed.range(55.0, 125.0),
            seed.range(8.0, 10.0),
            seed.range(30.0, 38.0),
        );
        let slanted = way(seed.range(30.0, 45.0), 8.0, seed.range(30.0, 38.0));
        assert!(br::settle_roles(&row(2.0), &lat, &lon, &other).is_empty());
        assert!(br::settle_roles(&row(2.0), &lat, &lon, &slanted).is_empty());
        assert_eq!(role(&[other.clone(), twin.clone()].concat()), 2.0);
        assert_eq!(role(&[other.clone(), across.clone()].concat()), 1.0);
        assert_eq!(role(&[own.clone(), other.clone()].concat()), 0.0);
        assert_eq!(role(&[other.clone(), shallow.clone()].concat()), 1.0);
        assert_eq!(role(&[other.clone(), flyover.clone()].concat()), 2.0);
        // A long bridge that only comes near says nothing: part of it is
        // out of sight.
        let long_apart = way(seed.range(85.0, 95.0), 100.0, 130.0);
        assert_eq!(role(&long_apart), 2.0);
        // A settled row is never left out, and only the open row goes.
        for settled in [0.0, 1.0] {
            let two = [row(settled), row(2.0)].concat();
            assert_eq!(br::settle_roles(&two, &lat, &lon, &other), row(settled));
        }
        // A row the records do not tie to the route (its low point is over
        // another road): where the map shows the bridge crossing the route,
        // or is not clear, it stays "not known"; where every mapped bridge
        // by the point keeps clear of the route it is left out; with no
        // mapped bridge it stays.
        let loose = {
            let mut r = row(2.0);
            r[7] = f64::from(br::ROW_NOT_TIED | 4);
            r
        };
        let settle = |ways: &[f64]| br::settle_roles(&loose, &lat, &lon, ways);
        assert_eq!(settle(&across), loose);
        assert_eq!(settle(&shallow), loose);
        assert_eq!(settle(&[own.clone(), across.clone()].concat()), loose);
        assert_eq!(settle(&[other.clone(), across.clone()].concat()), loose);
        assert_eq!(settle(&far), loose);
        assert_eq!(settle(&[]), loose);
        assert!(settle(&own).is_empty());
        assert!(settle(&twin).is_empty());
        assert!(settle(&other).is_empty());
        assert!(settle(&long_apart).is_empty());
        // A row already settled is never changed.
        for settled in [0.0, 1.0] {
            let ways = if settled == 0.0 { &across } else { &own };
            assert_eq!(
                br::settle_roles(&row(settled), &lat, &lon, ways)[2],
                settled
            );
        }
        // Everything but the role stays as it was.
        let out = br::settle_roles(&row(2.0), &lat, &lon, &across);
        let was = row(2.0);
        assert_eq!(out.len(), was.len());
        for i in (0..was.len()).filter(|i| *i != 2) {
            assert_eq!(out[i].to_bits(), was[i].to_bits());
        }
        // Ways that do not read change nothing.
        let mut cut = across.clone();
        cut.pop();
        assert_eq!(role(&cut), 2.0);
        let mut wild = across.clone();
        wild[1] = f64::NAN;
        assert_eq!(role(&wild), 2.0);
        let mut miscount = across.clone();
        miscount[0] = 1.0;
        assert_eq!(role(&miscount), 2.0);
        assert_eq!(role(&[]), 2.0);
    }
    // Rows of the wrong length come back untouched.
    assert_eq!(
        br::settle_roles(&[1.0, 2.0, 2.0], &[], &[], &[]),
        vec![1.0, 2.0, 2.0]
    );
    assert_eq!(br::WAY_METERS, 60.0);
    assert_eq!(br::WITH_DEG, 25.0);
    assert_eq!(br::ACROSS_DEG, 50.0);
    assert_eq!(br::OWN_METERS, 12.0);
    assert_eq!(br::BESIDE_METERS, 6.0);
}

/// The five-year spread table (owner, 2026-11-17: the starting spread comes
/// from the last five years, and only the spread is kept): every stored
/// value reads back for its ZIP, family and season, and a table that does
/// not read answers nothing rather than a number.
#[test]
fn seeded_five_year_spread_table_reads_back() {
    use flows_core::risk_spread::year_sigma;
    let mut seed = Seed(0x51C4_2026_1118_0005);
    for _ in 0..300 {
        let families: Vec<String> = (0..1 + seed.pick(8)).map(|i| format!("fam{i}")).collect();
        let seasons = 4usize;
        let mut zips: Vec<String> = (0..1 + seed.pick(40))
            .map(|_| format!("{:05}", seed.pick(99_999)))
            .collect();
        zips.sort();
        zips.dedup();
        let body: Vec<u8> = (0..zips.len() * seasons * families.len())
            .map(|_| seed.pick(256) as u8)
            .collect();
        let mut table = b"FLHS".to_vec();
        for word in [1, zips.len(), seasons, families.len(), 5] {
            table.extend_from_slice(&(word as u32).to_le_bytes());
        }
        for f in &families {
            table.push(f.len() as u8);
            table.extend_from_slice(f.as_bytes());
        }
        for z in &zips {
            table.extend_from_slice(z.as_bytes());
        }
        table.extend_from_slice(&body);
        // Every cell, by hand: the byte over 500, never over a half.
        for (zi, z) in zips.iter().enumerate() {
            for (fi, f) in families.iter().enumerate() {
                let week = seed.pick(52) as i64;
                let season = (week / 13) as usize;
                let byte = body[zi * seasons * families.len() + season * families.len() + fi];
                let by_hand = (f64::from(byte) / 500.0).min(0.5);
                assert_eq!(year_sigma(&table, z, f, week), Some(by_hand));
                // A year later, and a year before, is the same season.
                assert_eq!(year_sigma(&table, z, f, week + 52), Some(by_hand));
                assert_eq!(year_sigma(&table, z, f, week - 52), Some(by_hand));
            }
            assert_eq!(year_sigma(&table, z, "no such family", 0), None);
        }
        // A ZIP the table does not keep, and a ZIP that is not five bytes.
        let absent = format!("{:05}", seed.pick(99_999));
        if !zips.contains(&absent) {
            assert_eq!(year_sigma(&table, &absent, &families[0], 0), None);
        }
        assert_eq!(year_sigma(&table, "", &families[0], 0), None);
        assert_eq!(year_sigma(&table, "5370", &families[0], 0), None);
        // Cut short anywhere, or with the wrong lead or version: no answer.
        let cut = seed.pick(table.len());
        assert_eq!(year_sigma(&table[..cut], &zips[0], &families[0], 0), None);
        let mut wrong = table.clone();
        wrong[seed.pick(8)] ^= 0x40;
        assert_eq!(year_sigma(&wrong, &zips[0], &families[0], 0), None);
    }
    assert_eq!(year_sigma(&[], "53703", "winter", 0), None);
    assert_eq!(year_sigma(&[0], "53703", "winter", 0), None);
}

/// The shipped five-year table opens and answers for a known ZIP in every
/// family and season; no stored spread is over a half.
#[test]
fn the_shipped_five_year_spread_table_reads() {
    use flows_core::risk_spread::year_sigma;
    let path = concat!(
        env!("CARGO_MANIFEST_DIR"),
        "/../../apple/FLOWS/Resources/history_spread.bin"
    );
    let table = std::fs::read(path).expect("the shipped spread table");
    let families = [
        "convective",
        "qpf_flood",
        "winter",
        "wind",
        "heat",
        "cold",
        "fire",
        "air",
    ];
    let mut moved = 0;
    for family in families {
        for season in 0..4 {
            let s = year_sigma(&table, "53703", family, season * 13 + 6)
                .expect("Madison is in the table, in every family");
            assert!((0.0..=0.5).contains(&s), "{family} {season} {s}");
            moved += usize::from(s > 0.0);
        }
    }
    // Storms there came in some years and not in others.
    assert!(moved >= 4, "{moved}");
    assert_eq!(year_sigma(&table, "00000", "winter", 0), None);
}

/// The records file's two tables (owner, 2026-11-17). Table two keeps a ZIP's
/// last thirty days and hands every older day on exactly once; table one
/// folds those days into the five years' spread, which one day cannot swing.
/// The file's size is fixed by its lead and every cell sits where the row
/// arithmetic says.
#[test]
fn seeded_records_tables_keep_thirty_days_and_fold_the_rest() {
    use flows_core::records::{
        day_of_year, fold, head, layout, note, recent, same_head, season_of_day, sigma, slot_byte,
        slot_score, Cell, CELL, DAYS, HEADER, MAX_FILE, READINGS_AT,
    };
    use std::collections::BTreeMap;

    // The calendar, by hand from 1970-01-01, through 2038.
    let (mut year, mut doy) = (1970i64, 1i64);
    for day in 0..25_000i64 {
        assert_eq!(day_of_year(day), doy, "day {day}");
        let week = ((doy - 1) / 7).min(51);
        assert_eq!(season_of_day(day), (week / 13) as usize);
        let leap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0);
        doy += 1;
        if doy > 365 + i64::from(leap) {
            doy = 1;
            year += 1;
        }
    }
    // The day before 1970 is the last of 1969.
    assert_eq!(day_of_year(-1), 365);

    // A day's reading in one byte: never the empty byte, back within a step.
    assert_eq!(slot_score(0), None);
    assert_eq!(slot_score(slot_byte(0.0)), Some(0.0));
    assert_eq!(slot_score(slot_byte(1.0)), Some(1.0));

    let mut seed = Seed(0x51C4_2026_1118_0022);
    for _ in 0..200 {
        // A small five-year table.
        let families = 1 + seed.pick(6);
        let names: Vec<String> = (0..families).map(|i| format!("f{i}")).collect();
        let mut zips: Vec<String> = (0..1 + seed.pick(30))
            .map(|_| format!("{:05}", seed.pick(99_999)))
            .collect();
        zips.sort();
        zips.dedup();
        let years = 1 + seed.pick(9);
        let mut table = b"FLHS".to_vec();
        for word in [1, zips.len(), 4, families, years] {
            table.extend_from_slice(&(word as u32).to_le_bytes());
        }
        let names_at = table.len();
        for f in &names {
            table.push(f.len() as u8);
            table.extend_from_slice(f.as_bytes());
        }
        let names_len = table.len() - names_at;
        for z in &zips {
            table.extend_from_slice(z.as_bytes());
        }
        table.extend((0..zips.len() * 4 * families).map(|_| seed.pick(256) as u8));

        // The file's lead and its size, by hand.
        let lead = head(&table).expect("a lead from a good table");
        let lay = layout(&lead).expect("a layout from its own lead");
        assert_eq!(lead.len(), HEADER + names_len + zips.len() * 5);
        assert_eq!(&lead[..4], b"FLRC");
        assert_eq!(
            &lead[HEADER + names_len..],
            &table[names_at + names_len..][..zips.len() * 5]
        );
        assert_eq!(
            (lay.zips, lay.seasons, lay.families, lay.names_len),
            (zips.len(), 4, families, names_len)
        );
        assert_eq!(lay.seed_days as usize, years * 91);
        let cells_at = lead.len();
        let rings_at = cells_at + zips.len() * 4 * families * CELL;
        let ring_len = 4 + DAYS * families;
        assert_eq!(lay.ring_len(), ring_len);
        assert_eq!(lay.file_len() as usize, rings_at + zips.len() * ring_len);
        assert!(lay.file_len() <= MAX_FILE);
        let (row, season, column) = (seed.pick(zips.len()), seed.pick(4), seed.pick(families));
        assert_eq!(
            lay.cell_at(row, season, column),
            Some((cells_at + ((row * 4 + season) * families + column) * CELL) as u64)
        );
        assert_eq!(lay.ring_at(row), Some((rings_at + row * ring_len) as u64));
        assert_eq!(lay.cell_at(zips.len(), season, column), None);
        assert_eq!(lay.cell_at(row, 4, column), None);
        assert_eq!(lay.cell_at(row, season, families), None);
        assert_eq!(lay.ring_at(zips.len()), None);
        // The count of readings may differ; nothing else in the lead may.
        let mut counted = lead.clone();
        counted[READINGS_AT as usize + seed.pick(8)] ^= 0x5A;
        assert!(same_head(&counted, &lead));
        let mut other = lead.clone();
        let at = seed.pick(lead.len() - 8);
        other[if at >= READINGS_AT as usize {
            at + 8
        } else {
            at
        }] ^= 0x01;
        assert!(!same_head(&other, &lead));
        assert!(!same_head(&lead[..lead.len() - 1], &lead));
        // A lead that is not one, or a table cut short: nothing.
        let mut wrong = lead.clone();
        wrong[seed.pick(8)] ^= 0x40;
        assert_eq!(layout(&wrong), None);
        assert_eq!(layout(&lead[..seed.pick(32)]), None);
        assert_eq!(head(&table[..seed.pick(table.len())]), None);

        // Table two against a plain model: what is kept, by (day, family).
        let mut ring = vec![0u8; ring_len];
        let mut kept: BTreeMap<(i64, usize), f64> = BTreeMap::new();
        let (mut fresh_count, mut dropped_count) = (0usize, 0usize);
        let mut day = 20_000 + seed.pick(2_000) as i64;
        assert!(recent(&ring, families, day, 0).is_empty());
        for _ in 0..120 {
            // Mostly the same day or the next; now and then weeks later.
            day += match seed.pick(10) {
                0..=3 => 0,
                4..=7 => 1,
                8 => seed.pick(12) as i64,
                _ => seed.pick(70) as i64,
            };
            let column = seed.pick(families);
            let x = seed.range(0.0, 1.0);
            let stepped = (x * 254.0).round() / 254.0;
            let noted = note(&mut ring, families, day, column, x).expect("a good reading is kept");
            // Every reading thirty days old or more leaves, once, as it was.
            let old: Vec<((i64, usize), f64)> = kept
                .iter()
                .filter(|((d, _), _)| d + DAYS as i64 <= day)
                .map(|(k, v)| (*k, *v))
                .collect();
            let mut gone: Vec<((i64, usize), f64)> = noted
                .dropped
                .iter()
                .map(|d| ((d.day, d.column), d.x))
                .collect();
            gone.sort_by(|a, b| a.0.cmp(&b.0));
            assert_eq!(gone, old);
            for (k, _) in &old {
                kept.remove(k);
            }
            dropped_count += old.len();
            assert_eq!(noted.fresh, !kept.contains_key(&(day, column)));
            fresh_count += usize::from(noted.fresh);
            // The day keeps its highest reading.
            let slot = kept.entry((day, column)).or_insert(0.0);
            *slot = slot.max(stepped);
            assert!((stepped - x).abs() <= 0.5 / 254.0 + 1e-12);
            // What reads back is the model, today, later and earlier.
            for (at, col) in [
                (day, column),
                (day, seed.pick(families)),
                (day + seed.pick(40) as i64, column),
                (day - seed.pick(40) as i64, column),
            ] {
                let mut got = recent(&ring, families, at, col);
                got.sort_by(f64::total_cmp);
                let mut want: Vec<f64> = kept
                    .iter()
                    .filter(|((d, c), _)| *c == col && *d <= at && d + DAYS as i64 > at)
                    .map(|(_, v)| *v)
                    .collect();
                want.sort_by(f64::total_cmp);
                assert_eq!(got, want);
            }
            // Refused, and nothing changed: a clock set back, a score that is
            // not one, a family or a row that is not there.
            let before = ring.clone();
            assert_eq!(
                note(
                    &mut ring,
                    families,
                    day - 1 - seed.pick(50) as i64,
                    column,
                    x
                ),
                None
            );
            for bad in [-0.01, 1.01, f64::NAN, f64::INFINITY] {
                assert_eq!(note(&mut ring, families, day, column, bad), None);
            }
            assert_eq!(note(&mut ring, families, day, families, x), None);
            assert_eq!(note(&mut ring, families + 1, day, column, x), None);
            assert_eq!(ring, before);
        }
        // Nothing was lost and nothing was counted twice.
        assert_eq!(fresh_count, dropped_count + kept.len());
        let mut blank = vec![0u8; ring_len];
        assert_eq!(note(&mut blank, families, 0, 0, 0.5), None);
        assert_eq!(note(&mut blank, families, -3, 0, 0.5), None);
        assert_eq!(note(&mut blank, families, i64::MAX, 0, 0.5), None);

        // Table one: the five years, then readings, against two passes by hand.
        let seed_sigma = seed.range(0.0, 0.5);
        let seed_days = lay.seed_days;
        let history = seed_sigma * seed_sigma * f64::from(seed_days);
        assert_eq!(
            sigma(Cell::default(), seed_sigma, seed_days, &[]),
            seed_sigma
        );
        let xs: Vec<f64> = (0..1 + seed.pick(80))
            .map(|_| seed.range(0.0, 1.0))
            .collect();
        let mut cell = Cell::default();
        for (i, x) in xs.iter().enumerate() {
            let was = sigma(cell, seed_sigma, seed_days, &[]);
            let next = fold(cell, *x, seed_sigma, seed_days);
            assert_eq!((next.seed_days, next.readings as usize), (seed_days, i + 1));
            // The five years hold it steady: one day moves the spread's
            // square by less than one part in the days of history.
            let now = sigma(next, seed_sigma, seed_days, &[]);
            assert!(
                (now * now - was * was).abs() <= 1.0 / f64::from(seed_days) + 1e-6,
                "{was} {now}"
            );
            // The bytes carry the whole cell.
            assert_eq!(Cell::read(&next.bytes()), next);
            // A reading that is not a score changes nothing.
            for bad in [-0.01, 1.01, f64::NAN, f64::NEG_INFINITY] {
                assert_eq!(fold(next, bad, seed_sigma, seed_days), next);
            }
            cell = next;
        }
        let n = xs.len() as f64;
        let mean = xs.iter().sum::<f64>() / n;
        let scatter = history + xs.iter().map(|x| (x - mean).powi(2)).sum::<f64>();
        assert!(
            (f64::from(cell.mean) - mean).abs() < 1e-4,
            "{} {mean}",
            cell.mean
        );
        assert!(
            (f64::from(cell.scatter) - scatter).abs() < 1e-3 * (1.0 + scatter),
            "{} {scatter}",
            cell.scatter
        );
        let by_hand = (scatter / (f64::from(seed_days) + n)).sqrt().min(0.5);
        let got = sigma(cell, seed_sigma, seed_days, &[]);
        assert!((got - by_hand).abs() < 1e-3, "{got} {by_hand}");
        // Readings still in the thirty days count as if already folded in.
        let split = seed.pick(xs.len() + 1);
        let part = xs[..split]
            .iter()
            .fold(Cell::default(), |c, x| fold(c, *x, seed_sigma, seed_days));
        assert_eq!(sigma(part, seed_sigma, seed_days, &xs[split..]), got);
        // A spread that is not a number counts as none.
        assert_eq!(sigma(Cell::default(), f64::NAN, seed_days, &[]), 0.0);
    }
    // Bytes that cannot be a cell read as an empty one.
    let mut bad = Cell {
        seed_days: 455,
        readings: 3,
        mean: 0.4,
        scatter: 1.5,
    }
    .bytes();
    assert_eq!(Cell::read(&bad).readings, 3);
    bad[8..12].copy_from_slice(&f32::NAN.to_le_bytes());
    assert_eq!(Cell::read(&bad), Cell::default());
    bad[8..12].copy_from_slice(&1.5f32.to_le_bytes());
    assert_eq!(Cell::read(&bad), Cell::default());
    bad[8..12].copy_from_slice(&0.4f32.to_le_bytes());
    bad[12..].copy_from_slice(&(-1.0f32).to_le_bytes());
    assert_eq!(Cell::read(&bad), Cell::default());
    assert_eq!(Cell::read(&bad[..15]), Cell::default());
    // Readings that swing the most a score can: the spread tops out at 0.5.
    let mut swing = Cell::default();
    for i in 0..20_000 {
        swing = fold(swing, f64::from(i % 2), 0.5, 455);
    }
    let top = sigma(swing, 0.5, 455, &[]);
    assert!(top <= 0.5 && top > 0.49, "{top}");
}

/// The shipped five-year table gives a records file of a real, fixed size.
#[test]
fn the_shipped_table_gives_a_records_file() {
    use flows_core::records::{head, layout, DAYS, MAX_FILE};
    let path = concat!(
        env!("CARGO_MANIFEST_DIR"),
        "/../../apple/FLOWS/Resources/history_spread.bin"
    );
    let table = std::fs::read(path).expect("the shipped spread table");
    let lay = layout(&head(&table).expect("a lead")).expect("a layout");
    assert_eq!((lay.seasons, lay.families, lay.seed_days), (4, 8, 5 * 91));
    assert!(lay.zips > 30_000);
    assert_eq!(lay.ring_len(), 4 + DAYS * 8);
    assert!(
        lay.file_len() > 1 << 20 && lay.file_len() <= MAX_FILE,
        "{}",
        lay.file_len()
    );
}

/// A ZIP's old summary line names one hazard family; the map's card shows
/// the line only on that hazard's card (owner, 2026-11-17). The family is
/// read from the line whatever its case or lead space, and a line already
/// in plain words names none.
#[test]
fn seeded_summary_lines_name_their_family() {
    use flows_core::risk_summary::{family, historical, plain, seasonal};
    let names = [
        "air",
        "cold",
        "convective",
        "fire",
        "flood",
        "heat",
        "qpf_flood",
        "wind",
        "winter",
        "a family of two words",
    ];
    let mut seed = Seed(0x51C4_2026_1118_0023);
    for _ in 0..2_000 {
        let name = names[seed.pick(names.len())];
        let (lead, tail) = if seed.flip() {
            ("Seasonal baseline:", " risk (climatology)")
        } else {
            ("Historical baseline:", " risk (20-yr storm climatology)")
        };
        let gap = " ".repeat(seed.pick(3));
        let pad = " ".repeat(seed.pick(3));
        let mut line = format!("{pad}{lead}{gap}elevated {name}{tail}");
        if seed.flip() {
            line = line.to_uppercase();
        }
        assert_eq!(family(&line).as_deref(), Some(name), "{line}");
        // The plain line it becomes names no family: it shows as it is.
        assert_eq!(family(&plain(&line)), None);
        assert_eq!(family(&seasonal(name)), None);
        assert_eq!(family(&historical(name)), None);
        // An old line that does not say what is elevated names none.
        assert_eq!(family(&format!("{lead} elevated {tail}")), None);
        assert_eq!(family(&format!("{lead} {name}{tail}")), None);
        assert_eq!(family(&format!("{lead} elevated {name}")), None);
        // The lead must come first.
        assert_eq!(family(&format!("Note. {line}")), None);
    }
    assert_eq!(family(""), None);
    assert_eq!(family("Storms are common here in some seasons."), None);
}

#[test]
fn live_warning_words_and_traffic_stretch() {
    use flows_core::live_warning as lw;
    // The storm comes FROM 245 degrees, so it moves toward 65 (northeast).
    let m = lw::storm_motion("TORNADO...RADAR INDICATED...STORM...245DEG...30KT...34.5N 98.1W");
    assert_eq!(m[0], 65.0);
    assert_eq!(m[1], 35.0);
    assert_eq!(lw::compass_word(m[0]), "northeast");
    assert_eq!(lw::compass_word(0.0), "north");
    assert_eq!(lw::compass_word(359.0), "north");
    assert_eq!(lw::compass_word(180.0), "south");
    assert_eq!(lw::compass_word(f64::NAN), "");
    assert_eq!(lw::storm_motion("...090DEG...10KT...")[0], 270.0);
    assert_eq!(lw::storm_motion("...270DEG...10KT...")[0], 90.0);
    for none in [
        "",
        "no motion here",
        "...245DEG...",
        "...30KT...",
        "...400DEG...30KT...",
        "...245DEG...0KT...",
    ] {
        let n = lw::storm_motion(none);
        assert!(n[0].is_nan() && n[1].is_nan(), "{none}");
    }
    assert_eq!(
        lw::live_line("Tornado Warning", false, 6.2, 65.0, 35.0, "2:15pm"),
        "Tornado warning 6 miles ahead, moving northeast at 35mph, shelter until 2:15pm."
    );
    assert_eq!(
        lw::live_line("TORNADO WARNING", true, 1.0, f64::NAN, f64::NAN, ""),
        "Tornado warning 1 mile ahead."
    );
    assert_eq!(
        lw::live_line("Flash Flood Warning", true, 0.2, 90.0, 12.0, "5:00pm"),
        "Flash flood warning less than a mile ahead, moving east at 12mph, wait until 5:00pm."
    );
    assert_eq!(
        lw::live_line(
            "Tornado Warning",
            false,
            f64::NAN,
            f64::NAN,
            f64::NAN,
            "2:15pm"
        ),
        "Tornado warning ahead, shelter until 2:15pm."
    );
    assert_eq!(
        lw::shelter_top_line(2, 2),
        "Take shelter, NOW in a sturdy building. Do NOT stay in your truck."
    );
    assert_eq!(
        lw::shelter_top_line(2, 0),
        "Take shelter, NOW in a sturdy building. Do NOT stay in your car."
    );
    assert_eq!(
        lw::shelter_top_line(2, 99),
        "Take shelter, NOW in a sturdy building."
    );
    assert_eq!(lw::shelter_top_line(0, 0), "");
    assert_eq!(lw::shelter_top_line(1, 0), "");
    assert_eq!(
        lw::shelter_chosen_line("Library", 3218.688),
        "Going to Library, 2 miles ahead."
    );
    assert_eq!(
        lw::shelter_chosen_line(" ", f64::NAN),
        "Going to the nearest shelter."
    );

    // Traffic ahead: the spoken notice and the jammed stretch.
    assert_eq!(
        traffic_ahead::spoken_notice(8.2, 3.0),
        "Traffic ahead, expect to slow down to 8 miles per hour in three minutes."
    );
    assert_eq!(
        traffic_ahead::spoken_notice(1.0, 1.0),
        "Traffic ahead, expect to slow down to 1 mile per hour in one minute."
    );
    assert_eq!(
        traffic_ahead::spoken_notice(20.0, 45.0),
        "Traffic ahead, expect to slow down to 20 miles per hour in forty-five minutes."
    );
    let typical = traffic_ahead::typical_mph(600.0, 10_000.0);
    assert!((typical - 37.28).abs() < 0.01);
    assert!(traffic_ahead::typical_mph(0.0, 10_000.0).is_nan());
    let l = traffic_ahead::stretch_length_m(300.0, 10.0, typical);
    let (v, big_v) = (10.0 * 0.44704, typical * 0.44704);
    assert!((l / v - l / big_v - 300.0).abs() < 1e-6);
    assert!(traffic_ahead::stretch_length_m(300.0, 40.0, 30.0).is_nan());
    assert!(traffic_ahead::stretch_length_m(0.0, 10.0, 30.0).is_nan());
    assert!(traffic_ahead::stretch_length_m(300.0, f64::NAN, 30.0).is_nan());
}
