// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! Wind and a tall vehicle (owner, 2026-11-15): "No high winds" has to weigh
//! the gusts as well as the steady wind, at the point where a loaded
//! 18-wheeler or a box truck starts fighting to hold its lane.
//!
//! No public body publishes a wind speed that guarantees a truck stays put
//! (Wyoming DOT says so of its own blow-over closures), so the cuts are the
//! National Weather Service's own, which it words for exactly this case: a
//! Wind Advisory "can make driving difficult, especially for high profile
//! vehicles".
//!
//! - Steady wind: 28 mph, the yellow cut `scoring::wind_risk` already holds
//!   (three under the advisory's 31 mph), and 45 mph, its red cut.
//! - Gusts: 46 mph, where a Wind Advisory begins, and 58 mph, where a High
//!   Wind Warning begins.
//!
//! The wind's angle to the road is not used to let a road pass: gusts swing,
//! and a road turns between two check points.

use crate::risk::{RISK_RED_MIN, RISK_YELLOW_MIN};
use crate::scoring::wind_risk;

/// A gust at or over this makes a tall vehicle hard to hold in its lane
/// (NWS Wind Advisory: gusts of 46 to 57 mph).
pub const GUST_HARD_MPH: f64 = 46.0;
/// A gust at or over this is dangerous to a tall vehicle (NWS High Wind
/// Warning: gusts of 58 mph or more).
pub const GUST_DANGER_MPH: f64 = 58.0;

/// The wind is no trouble.
pub const LEVEL_CALM: f64 = 0.0;
/// The driver of a tall vehicle fights the wind: "No high winds" fails.
pub const LEVEL_HARD: f64 = 1.0;
/// Dangerous to a tall vehicle.
pub const LEVEL_DANGER: f64 = 2.0;

/// How hard the wind is on a tall vehicle, from the steady wind and the
/// gust, each in mph. A value that is missing (`None`) or not a number says
/// nothing; with neither, the answer is `None` (not known), never "calm".
#[must_use]
pub fn wind_level(sustained_mph: Option<f64>, gust_mph: Option<f64>) -> Option<f64> {
    let sustained = sustained_mph.filter(|v| v.is_finite());
    let gust = gust_mph.filter(|v| v.is_finite());
    if sustained.is_none() && gust.is_none() {
        return None;
    }
    let from_sustained = sustained.map_or(LEVEL_CALM, |mph| {
        let score = wind_risk(mph);
        if score >= RISK_RED_MIN {
            LEVEL_DANGER
        } else if score >= RISK_YELLOW_MIN {
            LEVEL_HARD
        } else {
            LEVEL_CALM
        }
    });
    let from_gust = gust.map_or(LEVEL_CALM, |mph| {
        if mph >= GUST_DANGER_MPH {
            LEVEL_DANGER
        } else if mph >= GUST_HARD_MPH {
            LEVEL_HARD
        } else {
            LEVEL_CALM
        }
    });
    Some(from_sustained.max(from_gust))
}
