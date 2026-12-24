// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! The delivery link a dispatcher sends a driver:
//! `flows://delivery?v=1&d=lat,lon;..&n=name;..&p=phone`.
//!
//! - `v`: required, `1`.
//! - `d`: required, 1 to 12 drops in order, read by the share link's place
//!   rules.
//! - `n`: optional, one name per drop, encoded and separated as the share
//!   link's names are (`;` between, each percent-encoded, 80 characters).
//!   `-`, empty or blank means no name. No control or bidi-override marks.
//! - `p`: optional, the dock's phone for an arrival text: an optional `+`,
//!   then 7 to 15 digits.
//!
//! The link is at most 2,000 bytes. Keys may come in any order; a repeated
//! or unknown key refuses the link. A hostile link is refused whole. It
//! never carries the driver's name, plate or position.
//!
//! A dispatcher's tool makes links with [`encode`]; the app reads them with
//! [`decode`].

use crate::geo;
use crate::share_link::{coord, pair, pct_decode, pct_encode};

pub const VERSION: &str = "1";
pub const MAX_DROPS: usize = 12;
pub const MAX_LEN: usize = crate::share_link::MAX_LEN;
pub const MIN_PHONE_DIGITS: usize = 7;
pub const MAX_PHONE_DIGITS: usize = 15;
/// A route that ends this close to a drop ends at it.
pub const REACHED_METERS: f64 = 250.0;
const PREFIX: &str = "flows://delivery?";
const NO_NAME: &str = "-";

pub use crate::share_link::{BAD_NUMBER, BAD_VERSION, MALFORMED, OK, TOO_LONG, TOO_MANY_STOPS};
pub const BAD_PHONE: f64 = 6.0;

/// A delivery: the drops in order, a name for each (`-` = none) and the
/// dock's phone (empty = none).
#[derive(Debug, Clone, PartialEq)]
pub struct Delivery {
    pub drops: Vec<(f64, f64)>,
    pub names: Vec<String>,
    pub phone: String,
}

fn hidden_mark(c: char) -> bool {
    matches!(c, '\0'..='\u{1f}' | '\u{7f}' | '\u{202a}'..='\u{202e}' | '\u{2066}'..='\u{2069}')
}

/// A decoded name as the delivery holds it, or `None` when it is refused.
fn clean_name(name: String) -> Option<String> {
    if name.chars().any(hidden_mark) {
        None
    } else if name.trim().is_empty() {
        Some(NO_NAME.to_string())
    } else {
        Some(name)
    }
}

fn phone_ok(p: &str) -> bool {
    let digits = p.strip_prefix('+').unwrap_or(p);
    (MIN_PHONE_DIGITS..=MAX_PHONE_DIGITS).contains(&digits.len())
        && digits.bytes().all(|b| b.is_ascii_digit())
}

/// The link for a delivery. `names` is empty or one per drop; `phone` is
/// empty for none. Names are cut at 80 characters. Empty when the result
/// would not open: a drop is never left out to make it fit.
#[must_use]
pub fn encode(drops: &[(f64, f64)], names: &[&str], phone: &str) -> String {
    if !(names.is_empty() || names.len() == drops.len()) {
        return String::new();
    }
    let places: Vec<String> = drops.iter().map(|&(a, b)| pair(a, b)).collect();
    let mut link = format!("{PREFIX}v={VERSION}&d={}", places.join(";"));
    if !names.is_empty() {
        let n: Vec<String> = names.iter().map(|s| pct_encode(s)).collect();
        link.push_str(&format!("&n={}", n.join(";")));
    }
    if !phone.is_empty() {
        // Checked before it is written: a `&` in it would start a new key.
        if !phone_ok(phone) {
            return String::new();
        }
        link.push_str(&format!("&p={phone}"));
    }
    if decode(&link).is_ok() {
        link
    } else {
        String::new()
    }
}

/// The delivery a link holds, or its refusal code.
pub fn decode(link: &str) -> Result<Delivery, f64> {
    if link.len() > MAX_LEN {
        return Err(TOO_LONG);
    }
    let query = link.strip_prefix(PREFIX).ok_or(MALFORMED)?;
    let mut seen: Vec<&str> = Vec::new();
    let mut drops: Vec<(f64, f64)> = Vec::new();
    let mut names: Option<Vec<String>> = None;
    let mut phone = String::new();
    let mut version_ok = false;
    for part in query.split('&') {
        let (k, v) = part.split_once('=').ok_or(MALFORMED)?;
        if seen.contains(&k) {
            return Err(MALFORMED);
        }
        seen.push(k);
        match k {
            "v" => {
                if v != VERSION {
                    return Err(BAD_VERSION);
                }
                version_ok = true;
            }
            "d" => {
                for p in v.split(';') {
                    drops.push(coord(p).ok_or(BAD_NUMBER)?);
                    if drops.len() > MAX_DROPS {
                        return Err(TOO_MANY_STOPS);
                    }
                }
            }
            "n" => {
                let mut list = Vec::new();
                for p in v.split(';') {
                    list.push(pct_decode(p).and_then(clean_name).ok_or(MALFORMED)?);
                }
                names = Some(list);
            }
            "p" => {
                if !phone_ok(v) {
                    return Err(BAD_PHONE);
                }
                phone = v.to_string();
            }
            _ => return Err(MALFORMED),
        }
    }
    if !version_ok {
        return Err(BAD_VERSION);
    }
    if drops.is_empty() {
        return Err(MALFORMED);
    }
    let names = names.unwrap_or_else(|| vec![NO_NAME.to_string(); drops.len()]);
    if names.len() != drops.len() {
        return Err(MALFORMED);
    }
    Ok(Delivery {
        drops,
        names,
        phone,
    })
}

/// `[OK, count, lat0, lon0, ...]`; a refusal is `[code]`.
#[must_use]
pub fn decode_flat(link: &str) -> Vec<f64> {
    match decode(link) {
        Err(code) => vec![code],
        Ok(d) => {
            let mut out = vec![OK, d.drops.len() as f64];
            out.extend(d.drops.iter().flat_map(|&(a, b)| [a, b]));
            out
        }
    }
}

/// One name per drop joined by U+001F, `-` for none; `-` when refused.
#[must_use]
pub fn names_joined(link: &str) -> String {
    decode(link).map_or_else(|_| NO_NAME.to_string(), |d| d.names.join("\u{1f}"))
}

/// The dock's phone; empty when there is none or the link is refused.
#[must_use]
pub fn phone(link: &str) -> String {
    decode(link).map_or_else(|_| String::new(), |d| d.phone)
}

/// Whether a route that ends at `dest` ends at the drop: within
/// [`REACHED_METERS`]. A coordinate off the map (or not a number) is not.
#[must_use]
pub fn drop_reached(dest_lat: f64, dest_lon: f64, drop_lat: f64, drop_lon: f64) -> bool {
    let on_map =
        |lat: f64, lon: f64| (-90.0..=90.0).contains(&lat) && (-180.0..=180.0).contains(&lon);
    on_map(dest_lat, dest_lon)
        && on_map(drop_lat, drop_lon)
        && geo::meters(dest_lat, dest_lon, drop_lat, drop_lon) <= REACHED_METERS
}
