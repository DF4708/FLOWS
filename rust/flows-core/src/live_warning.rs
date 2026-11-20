// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! The words of the red (imminent) warning banner: the storm's motion read
//! from the NWS `eventMotionDescription`, the short line shown during a live
//! drive, the bold shelter line at the top, and the line said when "Find
//! Shelter" has chosen a place.

pub const MPH_PER_KNOT: f64 = 1.15078;
const COMPASS: [&str; 8] = [
    "north",
    "northeast",
    "east",
    "southeast",
    "south",
    "southwest",
    "west",
    "northwest",
];
const METERS_PER_MILE: f64 = 1609.344;

/// The first number written straight before `suffix` in a "..." part of the
/// description ("245DEG"), when the whole part is that number and suffix.
fn tagged_number(description: &str, suffix: &str) -> Option<f64> {
    description.split("...").find_map(|part| {
        let part = part.trim().to_ascii_uppercase();
        let digits = part.strip_suffix(suffix)?;
        let n: f64 = digits.parse().ok()?;
        n.is_finite().then_some(n)
    })
}

/// `[toward_degrees, mph]`, both NaN when the storm's motion is not given.
/// The description's DEG is where the storm comes FROM, so the way it moves
/// is that plus 180 turns; knots become whole miles per hour. A storm
/// reported as not moving has no direction to say.
#[must_use]
pub fn storm_motion(description: &str) -> [f64; 2] {
    let unknown = [f64::NAN, f64::NAN];
    let (Some(deg), Some(kt)) = (
        tagged_number(description, "DEG"),
        tagged_number(description, "KT"),
    ) else {
        return unknown;
    };
    if !(0.0..=360.0).contains(&deg) || kt <= 0.0 {
        return unknown;
    }
    [(deg + 180.0) % 360.0, (kt * MPH_PER_KNOT).round()]
}

/// The eight-point compass word for a heading in degrees; empty when it is
/// not a number.
#[must_use]
pub fn compass_word(degrees: f64) -> &'static str {
    if !degrees.is_finite() {
        return "";
    }
    let index = (degrees.rem_euclid(360.0) / 45.0).round() as usize % 8;
    COMPASS[index]
}

/// "Tornado Warning" and "TORNADO WARNING" both read "Tornado warning".
fn sentence_case(event: &str) -> String {
    let mut chars = event.trim().chars();
    match chars.next() {
        Some(first) => first.to_uppercase().collect::<String>() + &chars.as_str().to_lowercase(),
        None => String::new(),
    }
}

fn miles_phrase(miles: f64) -> String {
    let whole = miles.round().max(0.0) as i64;
    match whole {
        0 => "less than a mile".to_string(),
        1 => "1 mile".to_string(),
        n => format!("{n} miles"),
    }
}

/// The smaller line of a live drive: "Tornado warning 6 miles ahead, moving
/// northeast at 35mph, shelter until 2:15pm." Every clause that is not known
/// (distance NaN, motion NaN, no end time) is left out. `wait` says "wait
/// until" for a hazard whose answer is the parked vehicle.
#[must_use]
pub fn live_line(
    event: &str,
    wait: bool,
    miles: f64,
    toward_degrees: f64,
    mph: f64,
    until: &str,
) -> String {
    let mut line = sentence_case(event);
    if miles.is_finite() {
        line = format!("{line} {} ahead", miles_phrase(miles));
    } else {
        line.push_str(" ahead");
    }
    let way = compass_word(toward_degrees);
    if !way.is_empty() && mph.is_finite() && mph > 0.0 {
        line = format!("{line}, moving {way} at {}mph", mph.round() as i64);
    }
    let until = until.trim();
    if !until.is_empty() {
        let verb = if wait { "wait" } else { "shelter" };
        line = format!("{line}, {verb} until {until}");
    }
    line.push('.');
    line
}

/// Code for the driver's vehicle word: 0 car, 1 SUV, 2 pickup, 3 van, 4 box
/// truck, 5 semi, 6 motorcycle, 7 bus; anything else (on foot) is none.
#[must_use]
pub fn vehicle_word(code: i64) -> &'static str {
    match code {
        0 => "car",
        1 => "SUV",
        2 | 4 | 5 => "truck",
        3 => "van",
        6 => "motorcycle",
        7 => "bus",
        _ => "",
    }
}

/// The bold line right under the title when the hazard needs a real
/// building: "Take shelter, NOW in a sturdy building. Do NOT stay in your
/// truck." `kind` is the shelter kind's code (0 vehicle, 1 any building, 2
/// sturdy, 3 official); empty for 0 and 1, whose own plain advice stands.
#[must_use]
pub fn shelter_top_line(kind: i64, vehicle: i64) -> String {
    let place = match kind {
        2 => "a sturdy building",
        3 => "an official shelter",
        _ => return String::new(),
    };
    let vehicle = vehicle_word(vehicle);
    if vehicle.is_empty() {
        format!("Take shelter, NOW in {place}.")
    } else {
        format!("Take shelter, NOW in {place}. Do NOT stay in your {vehicle}.")
    }
}

/// What is said and shown once "Find Shelter" has picked a place:
/// "Going to Library, 2 miles ahead."
#[must_use]
pub fn shelter_chosen_line(name: &str, meters: f64) -> String {
    let name = name.trim();
    let name = if name.is_empty() {
        "the nearest shelter"
    } else {
        name
    };
    if meters.is_finite() && meters >= 0.0 {
        format!(
            "Going to {name}, {} ahead.",
            miles_phrase(meters / METERS_PER_MILE)
        )
    } else {
        format!("Going to {name}.")
    }
}
