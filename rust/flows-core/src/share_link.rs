// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! The share link (P5): `flows://plan?v=1&s=lat,lon&e=lat,lon&w=lat,lon;..&n=names&l=h,w,g,a&r=idx`.
//! A link carries places and rig limits only: never a plate, a person or a
//! contact. Hostile links are refused whole.

pub const VERSION: &str = "1";
pub const MAX_STOPS: usize = 20;
pub const MAX_LEN: usize = 2_000;
pub const DECIMALS: usize = 5;
pub const MAX_NAME_CHARS: usize = 80;
const PREFIX: &str = "flows://plan?";

pub const OK: f64 = 0.0;
pub const BAD_VERSION: f64 = 1.0;
pub const TOO_LONG: f64 = 2.0;
pub const BAD_NUMBER: f64 = 3.0;
pub const TOO_MANY_STOPS: f64 = 4.0;
pub const MALFORMED: f64 = 5.0;

/// Slots of the plan: start lat, lon, end lat, lon, rig height m, rig
/// weight lbs, grade %, avoid highways (0/1), route index; NaN = absent.
pub const HEAD: usize = 9;

fn unreserved(b: u8) -> bool {
    b.is_ascii_alphanumeric() || matches!(b, b'-' | b'.' | b'_' | b'~')
}

pub(crate) fn pct_encode(s: &str) -> String {
    let mut out = String::new();
    for ch in s.chars().take(MAX_NAME_CHARS) {
        let mut buf = [0u8; 4];
        for &b in ch.encode_utf8(&mut buf).as_bytes() {
            if unreserved(b) {
                out.push(char::from(b));
            } else {
                out.push_str(&format!("%{b:02X}"));
            }
        }
    }
    out
}

pub(crate) fn pct_decode(s: &str) -> Option<String> {
    let bytes = s.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%' {
            let hex = s.get(i + 1..i + 3)?;
            out.push(u8::from_str_radix(hex, 16).ok()?);
            i += 3;
        } else {
            out.push(bytes[i]);
            i += 1;
        }
    }
    let text = String::from_utf8(out).ok()?;
    (text.chars().count() <= MAX_NAME_CHARS && !text.contains('\u{1f}')).then_some(text)
}

pub(crate) fn pair(lat: f64, lon: f64) -> String {
    format!("{lat:.5},{lon:.5}", lat = lat, lon = lon)
}

fn num(x: f64, places: usize) -> String {
    if x.is_nan() {
        "_".to_string()
    } else {
        format!("{x:.places$}")
    }
}

fn build(nums: &[f64], names: &[&str], stops: usize) -> String {
    let mut link = format!("{PREFIX}v={VERSION}");
    if !nums[0].is_nan() && !nums[1].is_nan() {
        link.push_str(&format!("&s={}", pair(nums[0], nums[1])));
    }
    link.push_str(&format!("&e={}", pair(nums[2], nums[3])));
    if stops > 0 {
        let w: Vec<String> = (0..stops)
            .map(|i| pair(nums[HEAD + 2 * i], nums[HEAD + 2 * i + 1]))
            .collect();
        link.push_str(&format!("&w={}", w.join(";")));
    }
    let n: Vec<String> = names
        .iter()
        .take(stops + 2)
        .map(|s| pct_encode(s))
        .collect();
    link.push_str(&format!("&n={}", n.join(";")));
    link.push_str(&format!(
        "&l={},{},{},{}",
        num(nums[4], 2),
        num(nums[5], 0),
        num(nums[6], 1),
        num(nums[7], 0)
    ));
    if !nums[8].is_nan() {
        link.push_str(&format!("&r={}", num(nums[8], 0)));
    }
    link
}

/// The link for a plan. `nums` is `HEAD` slots then `count` stop pairs;
/// `names` are start, end, then the stops. Stops are dropped from the end
/// until the link fits `MAX_LEN` and `MAX_STOPS`. Empty when the end is
/// missing or a coordinate is not a number.
#[must_use]
pub fn encode(nums: &[f64], names: &[&str], count: usize) -> String {
    if nums.len() < HEAD + count.saturating_mul(2) || nums[2].is_nan() || nums[3].is_nan() {
        return String::new();
    }
    let used = &nums[..HEAD + count * 2];
    if used[..4]
        .iter()
        .chain(used[HEAD..].iter())
        .any(|x| x.is_infinite())
    {
        return String::new();
    }
    let mut stops = count.min(MAX_STOPS);
    loop {
        let link = build(nums, names, stops);
        if link.len() <= MAX_LEN || stops == 0 {
            return link;
        }
        stops -= 1;
    }
}

pub(crate) fn coord(s: &str) -> Option<(f64, f64)> {
    let (a, b) = s.split_once(',')?;
    let lat: f64 = a.parse().ok()?;
    let lon: f64 = b.parse().ok()?;
    ((-90.0..=90.0).contains(&lat) && (-180.0..=180.0).contains(&lon)).then_some((lat, lon))
}

fn ranged(s: &str, lo: f64, hi: f64) -> Option<f64> {
    if s == "_" {
        return Some(f64::NAN);
    }
    let x: f64 = s.parse().ok()?;
    (x.is_finite() && (lo..=hi).contains(&x)).then_some(x)
}

/// The decoded plan, or its refusal.
pub struct Decoded {
    pub nums: Vec<f64>,
    pub names: Vec<String>,
}

pub fn decode(link: &str) -> Result<Decoded, f64> {
    if link.len() > MAX_LEN {
        return Err(TOO_LONG);
    }
    let query = link.strip_prefix(PREFIX).ok_or(MALFORMED)?;
    let mut seen: Vec<&str> = Vec::new();
    let mut nums = vec![f64::NAN; HEAD];
    let mut names: Vec<String> = Vec::new();
    let mut stops: Vec<(f64, f64)> = Vec::new();
    let mut version_ok = false;
    let mut has_end = false;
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
            "s" => {
                let (a, b) = coord(v).ok_or(BAD_NUMBER)?;
                nums[0] = a;
                nums[1] = b;
            }
            "e" => {
                let (a, b) = coord(v).ok_or(BAD_NUMBER)?;
                nums[2] = a;
                nums[3] = b;
                has_end = true;
            }
            "w" => {
                for p in v.split(';') {
                    stops.push(coord(p).ok_or(BAD_NUMBER)?);
                    if stops.len() > MAX_STOPS {
                        return Err(TOO_MANY_STOPS);
                    }
                }
            }
            "n" => {
                for p in v.split(';') {
                    names.push(pct_decode(p).ok_or(MALFORMED)?);
                }
            }
            "l" => {
                let f: Vec<&str> = v.split(',').collect();
                if f.len() != 4 {
                    return Err(MALFORMED);
                }
                nums[4] = ranged(f[0], 0.0, 30.0).ok_or(BAD_NUMBER)?;
                nums[5] = ranged(f[1], 0.0, 200_000.0).ok_or(BAD_NUMBER)?;
                nums[6] = ranged(f[2], 0.0, 100.0).ok_or(BAD_NUMBER)?;
                nums[7] = ranged(f[3], 0.0, 1.0).ok_or(BAD_NUMBER)?;
            }
            "r" => nums[8] = ranged(v, 0.0, 99.0).ok_or(BAD_NUMBER)?,
            _ => return Err(MALFORMED),
        }
    }
    if !version_ok {
        return Err(BAD_VERSION);
    }
    if !has_end {
        return Err(MALFORMED);
    }
    for (a, b) in &stops {
        nums.push(*a);
        nums.push(*b);
    }
    Ok(Decoded { nums, names })
}

/// `[status, ...slots]`: status `OK` then `HEAD` slots, the stop count, then
/// the pairs; a refusal is `[status]`.
#[must_use]
pub fn decode_flat(link: &str) -> Vec<f64> {
    match decode(link) {
        Err(code) => vec![code],
        Ok(d) => {
            let stops = (d.nums.len() - HEAD) / 2;
            let mut out = vec![OK];
            out.extend_from_slice(&d.nums[..HEAD]);
            out.push(stops as f64);
            out.extend_from_slice(&d.nums[HEAD..]);
            out
        }
    }
}

/// The names joined by U+001F; one `-` when the link has none or is refused.
#[must_use]
pub fn names_joined(link: &str) -> String {
    match decode(link) {
        Ok(d) if !d.names.is_empty() => d.names.join("\u{1f}"),
        _ => "-".to_string(),
    }
}
