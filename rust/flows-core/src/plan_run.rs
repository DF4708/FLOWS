// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! The planning run's state machine (T1). Every plan ends: any state past
//! the bound goes to `TIMED_OUT`, and a terminal state never leaves.

pub const IDLE: i64 = 0;
pub const RESOLVING: i64 = 1;
pub const ROUTING: i64 = 2;
pub const PRESENTING: i64 = 3;
pub const DONE: i64 = 4;
pub const FAILED: i64 = 5;
pub const TIMED_OUT: i64 = 6;

pub const EV_START: i64 = 0;
pub const EV_RESOLVED: i64 = 1;
pub const EV_ROUTED: i64 = 2;
pub const EV_PRESENTED: i64 = 3;
pub const EV_FAILED: i64 = 4;
pub const EV_TICK: i64 = 5;

/// The whole plan's bound, in milliseconds.
pub const PLAN_BOUND_MS: f64 = 30_000.0;

#[must_use]
pub fn is_terminal(state: i64) -> bool {
    matches!(state, DONE | FAILED | TIMED_OUT)
}

/// The next state. A terminal state stays; a run at or past the bound (or
/// with a clock that is not a number) times out; an event out of order
/// leaves the state as it was.
#[must_use]
pub fn next(state: i64, event: i64, elapsed_ms: f64) -> i64 {
    if is_terminal(state) {
        return state;
    }
    if elapsed_ms.is_nan() || elapsed_ms >= PLAN_BOUND_MS {
        return TIMED_OUT;
    }
    match (state, event) {
        (_, EV_FAILED) => FAILED,
        (IDLE, EV_START) => RESOLVING,
        (RESOLVING, EV_RESOLVED) => ROUTING,
        (ROUTING, EV_ROUTED) => PRESENTING,
        (PRESENTING, EV_PRESENTED) => DONE,
        _ => state,
    }
}
