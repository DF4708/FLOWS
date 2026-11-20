// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! Swift boundary for `flows_core::live_warning`: the red banner's live-drive
//! line, its bold shelter line and the "Going to ..." line. Functions are
//! named `flows_live_warning_...`.
//!
//! - The storm motion crosses as `[toward_degrees, mph]` (never empty), both
//!   NaN when not given.
//! - A line that has nothing to say, or a panic, crosses as `"-"`.

use crate::contain;
use flows_core::live_warning as lw;

#[swift_bridge::bridge]
mod ffi {
    extern "Rust" {
        fn flows_live_warning_motion(description: &str) -> Vec<f64>;
        fn flows_live_warning_line(
            event: &str,
            wait: bool,
            miles: f64,
            toward_degrees: f64,
            mph: f64,
            until: &str,
        ) -> String;
        fn flows_live_warning_top_line(kind: i64, vehicle: i64) -> String;
        fn flows_live_warning_chosen_line(name: &str, meters: f64) -> String;
    }
}

fn dash_if_empty(line: String) -> String {
    if line.is_empty() {
        "-".to_string()
    } else {
        line
    }
}

pub fn flows_live_warning_motion(description: &str) -> Vec<f64> {
    contain(vec![f64::NAN, f64::NAN], || {
        lw::storm_motion(description).to_vec()
    })
}

pub fn flows_live_warning_line(
    event: &str,
    wait: bool,
    miles: f64,
    toward_degrees: f64,
    mph: f64,
    until: &str,
) -> String {
    contain("-".to_string(), || {
        dash_if_empty(lw::live_line(
            event,
            wait,
            miles,
            toward_degrees,
            mph,
            until,
        ))
    })
}

pub fn flows_live_warning_top_line(kind: i64, vehicle: i64) -> String {
    contain("-".to_string(), || {
        dash_if_empty(lw::shelter_top_line(kind, vehicle))
    })
}

pub fn flows_live_warning_chosen_line(name: &str, meters: f64) -> String {
    contain("-".to_string(), || {
        dash_if_empty(lw::shelter_chosen_line(name, meters))
    })
}
