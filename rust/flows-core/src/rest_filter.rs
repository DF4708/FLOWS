// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! The truck-parking and rest-stop rules (E1, W12): what an Overpass element
//! or a federal row must be to be offered.

/// Kind codes.
pub const KIND_REST_AREA: f64 = 0.0;
pub const KIND_SERVICES: f64 = 1.0;
pub const KIND_TOILETS: f64 = 2.0;
pub const KIND_FEDERAL: f64 = 3.0;
pub const KIND_PARKING: f64 = 4.0;
/// An OSM shower (amenity=shower, shower=yes).
pub const KIND_SHOWER: f64 = 5.0;
/// A major-brand truck stop (Pilot, Flying J, Love's, TA, Petro): showers and parking.
pub const KIND_TRUCK_STOP: f64 = 6.0;
/// A state weigh station or weighbridge.
pub const KIND_WEIGH: f64 = 7.0;
/// A gym of a chain where showers are the standard: members only.
pub const KIND_GYM: f64 = 8.0;
/// Note codes.
pub const NOTE_NONE: f64 = 0.0;
pub const NOTE_ASK_STORE: f64 = 1.0;
pub const NOTE_CHECK_OPEN: f64 = 2.0;
pub const NOTE_RESTROOMS_ONLY: f64 = 3.0;

fn tag<'a>(tags: &'a str, key: &str) -> Option<&'a str> {
    tags.split(';').find_map(|kv| {
        kv.split_once('=')
            .filter(|(k, _)| k.trim() == key)
            .map(|(_, v)| v.trim())
    })
}

fn chain_note(lower_name: &str) -> f64 {
    if lower_name.contains("buc-ee") || lower_name.contains("bucee") {
        NOTE_RESTROOMS_ONLY
    } else if lower_name.starts_with("love's") || lower_name.starts_with("loves") {
        NOTE_ASK_STORE
    } else {
        NOTE_NONE
    }
}

/// Words of a name, lower case, apostrophes dropped ("Love's" is "loves").
fn words(text: &str) -> Vec<String> {
    text.to_lowercase()
        .replace(['\'', '\u{2019}'], "")
        .split(|c: char| !c.is_alphanumeric())
        .filter(|w| !w.is_empty())
        .map(str::to_string)
        .collect()
}

/// A fuel stop of a major truck-stop brand (Pilot, Flying J, Love's, TA,
/// Petro), read from its name and brand tags.
fn is_truck_stop(name: &str, tags: &str) -> bool {
    if tag(tags, "amenity") != Some("fuel") {
        return false;
    }
    let text = format!(
        "{} {} {}",
        name,
        tag(tags, "brand").unwrap_or(""),
        tag(tags, "operator").unwrap_or("")
    );
    let w = words(&text);
    let joined = w.join(" ");
    w.iter()
        .any(|x| matches!(x.as_str(), "pilot" | "loves" | "petro" | "ta"))
        || joined.contains("flying j")
        || joined.contains("travelcenters")
        || joined.contains("travel centers of america")
        // Truck stops where showers are certain (owner, 2026-11-16).
        || joined.contains("sapp bros")
        || joined.contains("iowa 80")
        || joined.contains("little america")
}

/// A Buc-ee's: restrooms and a place to stretch for the rest list only. Its
/// lots do not allow overnight parking and it has no driver showers.
fn is_bucees(name: &str, tags: &str) -> bool {
    tag(tags, "amenity") == Some("fuel") && named_bucees(name, tags)
}

/// Whether the name, brand or operator says Buc-ee's, whatever the amenity.
fn named_bucees(name: &str, tags: &str) -> bool {
    let text = format!(
        "{} {} {}",
        name,
        tag(tags, "brand").unwrap_or(""),
        tag(tags, "operator").unwrap_or("")
    );
    words(&text).join(" ").contains("buc ee")
}

/// A swimming pool, bath house, spa or the like: not a shower for a driver.
fn is_bathing_place(name: &str, tags: &str) -> bool {
    let w = words(name);
    let joined = w.join(" ");
    let by_name = w.iter().any(|x| {
        matches!(
            x.as_str(),
            "pool"
                | "pools"
                | "spa"
                | "spas"
                | "bathhouse"
                | "bathhouses"
                | "swim"
                | "swimming"
                | "aquatic"
                | "aquatics"
                | "natatorium"
                | "sauna"
                | "waterpark"
        )
    }) || joined.contains("bath house");
    let by_tag = matches!(
        tag(tags, "leisure"),
        Some("swimming_pool" | "water_park" | "sauna" | "swimming_area")
    ) || tag(tags, "amenity") == Some("public_bath");
    by_name || by_tag
}

fn access_ok(tags: &str) -> bool {
    !matches!(tag(tags, "access"), Some("private" | "no" | "customers"))
}

/// A gym with showers a member can use (owner, 2026-11-16): a fitness centre
/// of a chain where showers are the standard in every club. Anytime Fitness
/// is left out: most clubs have showers, not all.
fn is_shower_gym(name: &str, tags: &str) -> bool {
    if !matches!(
        tag(tags, "leisure"),
        Some("fitness_centre" | "sports_centre")
    ) {
        return false;
    }
    let text = format!("{} {}", name, tag(tags, "brand").unwrap_or(""));
    if words(&text).join(" ").contains("anytime fitness") {
        return false;
    }
    crate::places_text::gym_has_showers(&text) == Some(true)
}

/// A shower for a driver (D-N): a truck stop of a major brand, or an OSM
/// shower that is not a pool, bath house or spa.
fn classify_shower(name: &str, tags: &str) -> [f64; 3] {
    // A stop the map itself says has no shower is not a shower, brand or not.
    if tag(tags, "shower") == Some("no") {
        return [0.0, KIND_SHOWER, NOTE_NONE];
    }
    if is_truck_stop(name, tags) {
        return [1.0, KIND_TRUCK_STOP, NOTE_NONE];
    }
    if is_shower_gym(name, tags) {
        return [1.0, KIND_GYM, NOTE_NONE];
    }
    if is_bathing_place(name, tags) || !access_ok(tags) {
        return [0.0, KIND_SHOWER, NOTE_NONE];
    }
    if tag(tags, "amenity") == Some("shower") || tag(tags, "shower") == Some("yes") {
        return [1.0, KIND_SHOWER, NOTE_NONE];
    }
    [0.0, KIND_SHOWER, NOTE_NONE]
}

/// A state weigh station or weighbridge (D-M) that is open to the public.
fn classify_weigh(tags: &str) -> [f64; 3] {
    let is = tag(tags, "highway") == Some("weigh_station")
        || tag(tags, "amenity") == Some("weighbridge");
    [
        if is && access_ok(tags) { 1.0 } else { 0.0 },
        KIND_WEIGH,
        NOTE_NONE,
    ]
}

/// One element: `[keep 0/1, kind, note]`. `tags` is `key=value` pairs joined
/// by `;`; the federal table rows carry `source=federal`.
#[must_use]
pub fn classify(name: &str, tags: &str) -> [f64; 3] {
    let drop = [0.0, KIND_PARKING, NOTE_NONE];
    let lower = name.to_lowercase();
    // The caller says which list the row is for (`want=` in the tags): showers and
    // weigh stations have their own rules, and truck parking also takes the
    // major truck stops, which the rest rules drop as fuel stops.
    match tag(tags, "want") {
        Some("shower") => return classify_shower(name, tags),
        Some("weigh") => return classify_weigh(tags),
        Some("parking") if is_truck_stop(name, tags) => {
            return [1.0, KIND_TRUCK_STOP, chain_note(&lower)];
        }
        // Buc-ee's lots allow no overnight parking: not truck parking.
        Some("parking") if named_bucees(name, tags) => return drop,
        _ => {}
    }
    // The rest list also takes the big travel centers (Love's, Buc-ee's):
    // free restrooms and room to stop and stretch.
    if tag(tags, "fee") != Some("yes") && (is_truck_stop(name, tags) || is_bucees(name, tags)) {
        return [1.0, KIND_SERVICES, chain_note(&lower)];
    }
    if tag(tags, "fee") == Some("yes") || tag(tags, "amenity") == Some("fuel") {
        return drop;
    }
    if tag(tags, "source") == Some("federal") {
        let note = if chain_note(&lower) == NOTE_RESTROOMS_ONLY {
            NOTE_RESTROOMS_ONLY
        } else {
            NOTE_CHECK_OPEN
        };
        return [1.0, KIND_FEDERAL, note];
    }
    let amenity = tag(tags, "amenity");
    match tag(tags, "highway") {
        Some("rest_area") => return [1.0, KIND_REST_AREA, NOTE_NONE],
        Some("services") => return [1.0, KIND_SERVICES, chain_note(&lower)],
        _ => {}
    }
    if amenity == Some("toilets") {
        let open = !matches!(tag(tags, "access"), Some("private" | "no" | "customers"));
        return [if open { 1.0 } else { 0.0 }, KIND_TOILETS, NOTE_NONE];
    }
    if amenity == Some("parking") {
        let hgv = matches!(tag(tags, "hgv"), Some("yes" | "designated"));
        let access = tag(tags, "access");
        let access_ok = !matches!(access, Some("private" | "no" | "customers"));
        if (hgv || access.is_some()) && access_ok {
            return [1.0, KIND_PARKING, chain_note(&lower)];
        }
    }
    drop
}

/// All elements: `[keep, kind, note]` each.
#[must_use]
pub fn filter(names: &[&str], tags: &[&str]) -> Vec<f64> {
    let n = names.len().min(tags.len());
    let mut out = Vec::with_capacity(n * 3);
    for i in 0..n {
        out.extend(classify(names[i], tags[i]));
    }
    out
}
