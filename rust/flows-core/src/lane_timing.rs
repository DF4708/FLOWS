// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! When to remind a driver to move over for the next exit or turn (owner,
//! 2026-11-17).
//!
//! The owner's rule: with an off-ramp two miles ahead the driver starts
//! moving to the exit lane, and is in it for the last mile. Where exits come
//! closer together than that, the two distances shrink with the mean gap
//! between exits on the road ahead, up to four miles of it: one exit each
//! quarter mile gives "start moving" at a quarter mile and "be in the lane" for the
//! last eighth. The aim is enough time and road to cross over safely, with no
//! more time in the slow lane than that takes.
//!
//! The math here: `start = min(2 miles, mean gap)` and `in lane = start / 2`,
//! which is the owner's default wherever exits are two miles apart or more
//! and the owner's city example at a quarter mile, with no jump between the
//! two. Under both sits a floor by time, because a lane change takes seconds,
//! not feet: [`IN_LANE_SECONDS`] in the lane, and [`SECONDS_PER_LANE`] for
//! each lane to cross before it. The floor only bites where the gap rule
//! would give less time than the lane changes take.
//!
//! FLOWS never sends a driver to a fast lane. A reminder names the side the
//! next exit or turn is on, and nothing is said when the side is not known.

use crate::maneuver;
use crate::places_along;
use crate::places_text::{SIDE_LEFT, SIDE_NONE, SIDE_RIGHT};
use crate::swift_text;

pub const METERS_PER_MILE: f64 = 1_609.344;
/// The owner's default: start moving over two miles out.
pub const DEFAULT_START_M: f64 = 2.0 * METERS_PER_MILE;
/// The road ahead the mean gap between exits is taken over.
pub const LOOK_AHEAD_M: f64 = 4.0 * METERS_PER_MILE;
/// The share of the start distance spent in the lane: the last half.
pub const IN_LANE_SHARE: f64 = 0.5;
/// The least time in the exit lane before the exit.
pub const IN_LANE_SECONDS: f64 = 5.0;
/// The time one lane change takes.
pub const SECONDS_PER_LANE: f64 = 4.0;
/// Lanes to cross when the road's lanes are not known.
pub const LANES_TO_CROSS_UNKNOWN: f64 = 2.0;
/// The most lanes counted as needing a crossing.
pub const LANES_TO_CROSS_MAX: f64 = 3.0;
/// A turn off a street: start this many seconds out, within these limits.
pub const TURN_START_SECONDS: f64 = 30.0;
pub const TURN_START_MIN_M: f64 = 200.0;
pub const TURN_START_MAX_M: f64 = 800.0;
/// Speeds used when the car's is not known.
pub const EXIT_SPEED_MPS: f64 = 29.0;
pub const TURN_SPEED_MPS: f64 = 13.0;
/// At or over this speed a fork ("keep left") is a highway one.
pub const HIGHWAY_SPEED_MPS: f64 = 20.0;
/// How near the route's line a junction must be to be an exit of this road
/// and not of the lanes going the other way.
pub const EXIT_MATCH_M: f64 = 12.0;

/// Nothing to remind.
pub const KIND_NONE: i64 = 0;
/// A highway off-ramp or fork: the owner's exit rule.
pub const KIND_EXIT: i64 = 1;
/// A turn off a street.
pub const KIND_TURN: i64 = 2;

pub const PHASE_NONE: i64 = 0;
/// "Start moving over."
pub const PHASE_MOVE: i64 = 1;
/// "Be in the lane."
pub const PHASE_IN_LANE: i64 = 2;

fn exit_words(lower: &str) -> bool {
    swift_text::contains(lower, "exit") || swift_text::contains(lower, "ramp")
}

fn fork_words(lower: &str) -> bool {
    ["keep ", "stay ", "bear "]
        .iter()
        .any(|w| swift_text::contains(lower, w))
}

fn skipped(lower: &str) -> bool {
    [
        "arrive",
        "you have arrived",
        "u-turn",
        "make a u turn",
        "roundabout",
        "traffic circle",
        "rotary",
        "merge",
    ]
    .iter()
    .any(|w| swift_text::contains(lower, w))
}

/// `[kind, side]` for an instruction at a speed: which rule times the
/// reminder, and the side to be on (`places_text` side codes). An arrival, a
/// U-turn, a roundabout and a merge get none. "Exit" with no side word is a
/// right exit; a ramp with no side word is a right one only at highway
/// speed, since a ramp reached from a street can be on either side. A fork
/// is an exit at highway speed and a turn below it. A plain turn needs its
/// side said.
#[must_use]
pub fn kind_and_side(instruction: &str, speed_mps: f64) -> [i64; 2] {
    let lower = swift_text::lowercased(instruction);
    let none = [KIND_NONE, i64::from(SIDE_NONE)];
    if lower.is_empty() || skipped(&lower) {
        return none;
    }
    let side = maneuver::side(&lower);
    let fast = speed_mps.is_finite() && speed_mps >= HIGHWAY_SPEED_MPS;
    if exit_words(&lower) {
        if side != SIDE_NONE {
            return [KIND_EXIT, i64::from(side)];
        }
        if swift_text::contains(&lower, "exit") || fast {
            return [KIND_EXIT, i64::from(SIDE_RIGHT)];
        }
        return none;
    }
    if side == SIDE_NONE {
        return none;
    }
    if fork_words(&lower) && fast {
        return [KIND_EXIT, i64::from(side)];
    }
    [KIND_TURN, i64::from(side)]
}

/// The side the lit lanes of a tagged road sit on, when the instruction did
/// not say: left when they reach the left edge and not the right, right the
/// other way round, none when they reach both or neither.
#[must_use]
pub fn side_from_lanes(recommended: &[i64], total: i64) -> i64 {
    if total < 2 {
        return i64::from(SIDE_NONE);
    }
    let left = recommended.contains(&0);
    let right = recommended.contains(&(total - 1));
    match (left, right) {
        (true, false) => i64::from(SIDE_LEFT),
        (false, true) => i64::from(SIDE_RIGHT),
        _ => i64::from(SIDE_NONE),
    }
}

/// The mean gap between exits, in metres: the road from the car to the
/// driver's own exit (`stretch_m`, at most [`LOOK_AHEAD_M`] of it) over the
/// exits on it, the driver's own included. 0 when it is not known: no exits
/// counted, or no stretch.
#[must_use]
pub fn mean_gap(exits: i64, stretch_m: f64) -> f64 {
    if exits < 1 || !stretch_m.is_finite() || stretch_m <= 0.0 {
        return 0.0;
    }
    stretch_m.min(LOOK_AHEAD_M) / exits as f64
}

/// `[start_m, in_lane_m]`: how far out to start moving over, and how far
/// out to be in the lane. `gap_m` is the mean gap between exits
/// ([`mean_gap`]; 0 or less: not known, the default stands). `lanes` is the
/// road's lane count (below 1: not known). `[0, 0]` for [`KIND_NONE`], and
/// for a turn on a road not known to have a second lane: there is no lane
/// to move to, so nothing is said.
#[must_use]
pub fn distances(kind: i64, speed_mps: f64, gap_m: f64, lanes: i64) -> [f64; 2] {
    if kind != KIND_EXIT && kind != KIND_TURN {
        return [0.0, 0.0];
    }
    if kind == KIND_TURN && lanes < 2 {
        return [0.0, 0.0];
    }
    let known = speed_mps.is_finite() && speed_mps > 0.0;
    let v = if known {
        speed_mps.min(45.0)
    } else if kind == KIND_EXIT {
        EXIT_SPEED_MPS
    } else {
        TURN_SPEED_MPS
    };
    let mut start = if kind == KIND_EXIT {
        if gap_m.is_finite() && gap_m > 0.0 {
            DEFAULT_START_M.min(gap_m)
        } else {
            DEFAULT_START_M
        }
    } else {
        (TURN_START_SECONDS * v).clamp(TURN_START_MIN_M, TURN_START_MAX_M)
    };
    let cross = if lanes >= 1 {
        ((lanes - 1) as f64).clamp(1.0, LANES_TO_CROSS_MAX)
    } else {
        LANES_TO_CROSS_UNKNOWN
    };
    let in_lane = (start * IN_LANE_SHARE).max(IN_LANE_SECONDS * v);
    start = start.max(in_lane + cross * SECONDS_PER_LANE * v);
    start = start.min(DEFAULT_START_M);
    [start, in_lane.min(start)]
}

/// The phase at a distance from the exit or turn. A distance that is not a
/// number, or a start of 0, is no phase.
#[must_use]
pub fn phase(distance_m: f64, start_m: f64, in_lane_m: f64) -> i64 {
    if !distance_m.is_finite() || !start_m.is_finite() || start_m <= 0.0 || distance_m < 0.0 {
        return PHASE_NONE;
    }
    if distance_m <= in_lane_m {
        PHASE_IN_LANE
    } else if distance_m <= start_m {
        PHASE_MOVE
    } else {
        PHASE_NONE
    }
}

/// The exits of this road in the road ahead: the junctions (`m` lat/lon
/// pairs) within [`EXIT_MATCH_M`] of the line `route` (`n` lat/lon pairs
/// from the car on) and within `within_m` along it, [`LOOK_AHEAD_M`] at
/// most. Two junctions within 30 m along count once.
#[must_use]
pub fn exits_ahead(route: &[f64], n: usize, junctions: &[f64], m: usize, within_m: f64) -> i64 {
    if !within_m.is_finite() {
        return 0;
    }
    let within = within_m.min(LOOK_AHEAD_M);
    let rows = places_along::corridor(route, n, junctions, m, EXIT_MATCH_M / METERS_PER_MILE);
    let mut count = 0;
    let mut last = f64::NEG_INFINITY;
    for row in rows.chunks_exact(3) {
        let along_m = row[2] * METERS_PER_MILE;
        if along_m > within {
            break;
        }
        if along_m - last > 30.0 {
            count += 1;
            last = along_m;
        }
    }
    count
}

/// The reminder's words, shown and spoken; empty when there is none.
#[must_use]
pub fn line(phase: i64, side: i64, kind: i64) -> String {
    let side = if side == i64::from(SIDE_LEFT) {
        "left"
    } else if side == i64::from(SIDE_RIGHT) {
        "right"
    } else {
        return String::new();
    };
    let what = match kind {
        KIND_EXIT => "exit",
        KIND_TURN => "turn",
        _ => return String::new(),
    };
    match phase {
        PHASE_MOVE => format!("Start moving to the {side} lane for your {what}."),
        PHASE_IN_LANE => format!("Be in the {side} lane for your {what}."),
        _ => String::new(),
    }
}
