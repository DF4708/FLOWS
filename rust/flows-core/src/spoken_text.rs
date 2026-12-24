// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! Spoken text (V3): units, road names and degrees written out as the voice
//! should say them. Idempotent; digits are untouched; never longer than 3x.

/// Unit token -> (plural, singular).
pub const UNITS: [(&str, &str, &str); 7] = [
    ("mph", "miles per hour", "mile per hour"),
    ("mi", "miles", "mile"),
    ("km", "kilometers", "kilometer"),
    ("ft", "feet", "foot"),
    ("min", "minutes", "minute"),
    ("hr", "hours", "hour"),
    ("kt", "knots", "knot"),
];

/// Road word -> spoken.
pub const ROAD_WORDS: [(&str, &str); 5] = [
    ("Rd", "Road"),
    ("Ave", "Avenue"),
    ("Blvd", "Boulevard"),
    ("Hwy", "Highway"),
    ("Pkwy", "Parkway"),
];

/// Route prefix -> spoken (a number follows after the hyphen).
pub const ROUTE_PREFIXES: [(&str, &str); 3] =
    [("I", "Interstate"), ("US", "U S"), ("SR", "State Route")];

fn is_number(s: &str) -> bool {
    !s.is_empty()
        && s.chars().next().is_some_and(|c| c.is_ascii_digit())
        && s.chars()
            .all(|c| c.is_ascii_digit() || c == '.' || c == ',')
}

fn unit_word(unit: &str, singular: bool) -> Option<&'static str> {
    UNITS
        .iter()
        .find(|(u, _, _)| *u == unit)
        .map(|(_, p, s)| if singular { *s } else { *p })
}

fn degrees_word(rest: &str) -> Option<&'static str> {
    match rest {
        "°F" => Some("degrees Fahrenheit"),
        "°C" => Some("degrees Celsius"),
        _ => None,
    }
}

fn split_edges(word: &str) -> (&str, &str, &str) {
    let lead_len = word.len() - word.trim_start_matches(['(', '"', '\'']).len();
    let rest = &word[lead_len..];
    let core_len = rest
        .trim_end_matches(['.', ',', ';', ':', '!', '?', ')', '"', '\''])
        .len();
    // A word that is only punctuation has no core.
    (&word[..lead_len], &rest[..core_len], &rest[core_len..])
}

fn capitalised(s: &str) -> bool {
    s.chars().next().is_some_and(|c| c.is_uppercase())
}

fn rewrite(core: &str, prev: Option<&str>, next: Option<&str>) -> Option<String> {
    // "65mph", "12km", "72°F": a number with its unit stuck on.
    let split = core.find(|c: char| !(c.is_ascii_digit() || c == '.' || c == ','))?;
    if split > 0 {
        let (num, rest) = core.split_at(split);
        if is_number(num) {
            if let Some(w) = unit_word(rest, num == "1") {
                return Some(format!("{num} {w}"));
            }
            if let Some(w) = degrees_word(rest) {
                return Some(format!("{num} {w}"));
            }
        }
        return None;
    }
    if let Some(w) = unit_word(core, prev == Some("1")) {
        return prev.filter(|p| is_number(p)).map(|_| w.to_string());
    }
    if let Some(w) = degrees_word(core) {
        return prev.filter(|p| is_number(p)).map(|_| w.to_string());
    }
    if let Some((_, w)) = ROAD_WORDS.iter().find(|(k, _)| *k == core) {
        return Some((*w).to_string());
    }
    if core == "St" {
        let after_name = prev.is_some_and(|p| {
            capitalised(p) || p.chars().next().is_some_and(|c| c.is_ascii_digit())
        });
        if !after_name && next.is_some_and(capitalised) {
            return Some("Saint".to_string());
        }
        return Some("Street".to_string());
    }
    if let Some((prefix, num)) = core.split_once('-') {
        if !num.is_empty()
            && num.chars().next().is_some_and(|c| c.is_ascii_digit())
            && num.chars().all(|c| c.is_ascii_alphanumeric())
        {
            if let Some((_, w)) = ROUTE_PREFIXES.iter().find(|(k, _)| *k == prefix) {
                return Some(format!("{w} {num}"));
            }
        }
    }
    None
}

/// The line as it should be said. Never empty for a non-empty line.
#[must_use]
pub fn expand(line: &str) -> String {
    let words: Vec<&str> = line.split(' ').collect();
    let cores: Vec<&str> = words.iter().map(|w| split_edges(w).1).collect();
    let mut out: Vec<String> = Vec::with_capacity(words.len());
    for (i, w) in words.iter().enumerate() {
        let (lead, core, trail) = split_edges(w);
        let prev = i.checked_sub(1).map(|p| cores[p]);
        let next = cores.get(i + 1).copied();
        match rewrite(core, prev, next) {
            Some(r) => out.push(format!("{lead}{r}{trail}")),
            None => out.push((*w).to_string()),
        }
    }
    let joined = out.join(" ");
    if joined.is_empty() {
        line.to_string()
    } else {
        joined
    }
}
