// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! Local time zones from the Natural Earth time-zone polygons (public domain),
//! for the meal windows (P10).
//!
//! The shipped table `time_zones.ftz` holds the polygons that touch North
//! America (longitude -170 to -50, latitude 14 to 72), each with its standard
//! UTC offset in minutes. A point inside gets that offset, plus one hour
//! between the second Sunday of March and the first Sunday of November where
//! the US and Canada keep daylight time. A point outside the table has no
//! answer here and the caller uses the device's own offset.
//!
//! ```text
//! "FTZN", version u32, polygon count u32, checksum u32 (FNV-1a over the body)
//! per polygon: offset minutes i16, ring count u16,
//!              bounding box i32 x4 (min lon, min lat, max lon, max lat),
//!              per ring: point count u32, then lon i32, lat i32 per point
//! ```
//!
//! Coordinates are whole degrees times 10,000 (about 11 m). Rings of one
//! polygon use the even-odd rule, so holes work.

const MAGIC: [u8; 4] = *b"FTZN";
const VERSION: u32 = 1;
const HEADER_LEN: usize = 16;
const SCALE: f64 = 10_000.0;

/// The box the table covers; outside it the table has no answer.
pub const COVER_WEST: f64 = -170.0;
pub const COVER_EAST: f64 = -50.0;
pub const COVER_SOUTH: f64 = 14.0;
pub const COVER_NORTH: f64 = 72.0;

/// One zone as the packer takes it.
pub struct Zone {
    pub minutes: i16,
    pub rings: Vec<Vec<(f64, f64)>>,
}

fn fnv1a(bytes: &[u8]) -> u32 {
    let mut h: u32 = 0x811c_9dc5;
    for b in bytes {
        h ^= u32::from(*b);
        h = h.wrapping_mul(0x0100_0193);
    }
    h
}

fn scaled(v: f64) -> Result<i32, String> {
    let s = (v * SCALE).round();
    if s.is_finite() && s.abs() < f64::from(i32::MAX) {
        #[allow(clippy::cast_possible_truncation)]
        Ok(s as i32)
    } else {
        Err(format!("coordinate {v} out of range"))
    }
}

/// Packs zones into the table bytes.
///
/// # Errors
/// A ring with fewer than three points, or a coordinate that does not fit.
pub fn pack(zones: &[Zone]) -> Result<Vec<u8>, String> {
    let mut body: Vec<u8> = Vec::new();
    for z in zones {
        let rings = u16::try_from(z.rings.len()).map_err(|_| "too many rings".to_string())?;
        let (mut w, mut s, mut e, mut n) = (i32::MAX, i32::MAX, i32::MIN, i32::MIN);
        for &(lon, lat) in z.rings.iter().flatten() {
            let (x, y) = (scaled(lon)?, scaled(lat)?);
            w = w.min(x);
            e = e.max(x);
            s = s.min(y);
            n = n.max(y);
        }
        body.extend_from_slice(&z.minutes.to_le_bytes());
        body.extend_from_slice(&rings.to_le_bytes());
        for v in [w, s, e, n] {
            body.extend_from_slice(&v.to_le_bytes());
        }
        for ring in &z.rings {
            if ring.len() < 3 {
                return Err("a ring needs three points".to_string());
            }
            let count = u32::try_from(ring.len()).map_err(|_| "ring too long".to_string())?;
            body.extend_from_slice(&count.to_le_bytes());
            for &(lon, lat) in ring {
                body.extend_from_slice(&scaled(lon)?.to_le_bytes());
                body.extend_from_slice(&scaled(lat)?.to_le_bytes());
            }
        }
    }
    let count = u32::try_from(zones.len()).map_err(|_| "too many zones".to_string())?;
    let mut out = Vec::with_capacity(HEADER_LEN + body.len());
    out.extend_from_slice(&MAGIC);
    out.extend_from_slice(&VERSION.to_le_bytes());
    out.extend_from_slice(&count.to_le_bytes());
    out.extend_from_slice(&fnv1a(&body).to_le_bytes());
    out.extend_from_slice(&body);
    Ok(out)
}

/// A cursor over the bytes; every read is checked.
struct Cursor<'a> {
    b: &'a [u8],
    at: usize,
}

impl Cursor<'_> {
    fn take<const N: usize>(&mut self) -> Option<[u8; N]> {
        let end = self.at.checked_add(N)?;
        let s: [u8; N] = self.b.get(self.at..end)?.try_into().ok()?;
        self.at = end;
        Some(s)
    }
    fn u16(&mut self) -> Option<u16> {
        self.take::<2>().map(u16::from_le_bytes)
    }
    fn i16(&mut self) -> Option<i16> {
        self.take::<2>().map(i16::from_le_bytes)
    }
    fn u32(&mut self) -> Option<u32> {
        self.take::<4>().map(u32::from_le_bytes)
    }
    fn i32(&mut self) -> Option<i32> {
        self.take::<4>().map(i32::from_le_bytes)
    }
}

/// A packed table, read in place.
pub struct Table<'a> {
    bytes: &'a [u8],
    count: u32,
}

impl<'a> Table<'a> {
    /// Opens and checks the header and the checksum. `None` when anything is
    /// off, so a damaged table never answers.
    #[must_use]
    pub fn open(bytes: &'a [u8]) -> Option<Self> {
        let mut c = Cursor { b: bytes, at: 0 };
        if c.take::<4>()? != MAGIC || c.u32()? != VERSION {
            return None;
        }
        let count = c.u32()?;
        let sum = c.u32()?;
        (sum == fnv1a(bytes.get(HEADER_LEN..)?)).then_some(Self { bytes, count })
    }

    /// The standard offset in minutes of the first zone holding the point.
    #[must_use]
    pub fn standard_minutes(&self, lat: f64, lon: f64) -> Option<i16> {
        // A NaN or infinite coordinate is in no range, so it answers nothing.
        if !(COVER_SOUTH..=COVER_NORTH).contains(&lat) || !(COVER_WEST..=COVER_EAST).contains(&lon)
        {
            return None;
        }
        let (px, py) = (scaled(lon).ok()?, scaled(lat).ok()?);
        let mut c = Cursor {
            b: self.bytes,
            at: HEADER_LEN,
        };
        for _ in 0..self.count {
            let minutes = c.i16()?;
            let rings = c.u16()?;
            let (w, s, e, n) = (c.i32()?, c.i32()?, c.i32()?, c.i32()?);
            let inside_box = px >= w && px <= e && py >= s && py <= n;
            let mut odd = false;
            for _ in 0..rings {
                let len = c.u32()?;
                let size = usize::try_from(len).ok()?.checked_mul(8)?;
                let end = c.at.checked_add(size)?;
                let area = self.bytes.get(c.at..end)?;
                c.at = end;
                if inside_box && ring_has(area, px, py) {
                    odd = !odd;
                }
            }
            if odd {
                return Some(minutes);
            }
        }
        None
    }

    /// The local offset in seconds at that place and UTC moment, daylight time
    /// included; `None` outside the table.
    #[must_use]
    pub fn offset_s(&self, lat: f64, lon: f64, utc_s: f64) -> Option<f64> {
        let minutes = f64::from(self.standard_minutes(lat, lon)?);
        let standard = minutes * 60.0;
        let shift = if keeps_daylight_time(lat, lon, minutes) && in_daylight_time(utc_s, standard) {
            3600.0
        } else {
            0.0
        };
        Some(standard + shift)
    }
}

/// Even-odd test of one ring (packed `lon, lat` pairs).
fn ring_has(area: &[u8], px: i32, py: i32) -> bool {
    let point = |i: usize| -> Option<(i64, i64)> {
        let at = i.checked_mul(8)?;
        let x = i32::from_le_bytes(area.get(at..at + 4)?.try_into().ok()?);
        let y = i32::from_le_bytes(area.get(at + 4..at + 8)?.try_into().ok()?);
        Some((i64::from(x), i64::from(y)))
    };
    let n = area.len() / 8;
    let (px, py) = (i64::from(px), i64::from(py));
    let mut inside = false;
    let mut j = n.saturating_sub(1);
    for i in 0..n {
        let (Some((xi, yi)), Some((xj, yj))) = (point(i), point(j)) else {
            return false;
        };
        if (yi > py) != (yj > py) {
            // x of the edge at this latitude, compared without division.
            let lhs = (px - xi) * (yj - yi);
            let rhs = (xj - xi) * (py - yi);
            if (yj - yi > 0 && lhs < rhs) || (yj - yi < 0 && lhs > rhs) {
                inside = !inside;
            }
        }
        j = i;
    }
    inside
}

/// Whether this place keeps daylight time: the US and Canada, minus Hawaii,
/// most of Arizona, Saskatchewan and everything south of the border (Mexico
/// ended daylight time in 2022; the Caribbean differs place by place).
/// Boxes are approximate; Arizona's Navajo Nation keeps daylight time and is
/// treated like the rest of the state.
fn keeps_daylight_time(lat: f64, lon: f64, standard_minutes: f64) -> bool {
    let north_enough = lat >= 31.4 || (lon > -106.6 && lat >= 25.8) || (lon > -83.0 && lat >= 24.4);
    let hawaii = lon < -154.0 && lat < 23.0;
    let arizona = (-114.9..=-109.0).contains(&lon) && (31.3..=37.0).contains(&lat);
    let saskatchewan = (-110.0..=-102.0).contains(&lon) && (49.0..=60.0).contains(&lat);
    north_enough && !hawaii && !arizona && !saskatchewan && standard_minutes < -150.0
}

/// Days since 1970-01-01 of a civil date.
fn days_from_civil(y: i64, m: i64, d: i64) -> i64 {
    let y = if m <= 2 { y - 1 } else { y };
    let era = y.div_euclid(400);
    let yoe = y - era * 400;
    let mp = (m + 9) % 12;
    let doy = (153 * mp + 2) / 5 + d - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    era * 146_097 + doe - 719_468
}

/// The civil year of a day count.
fn year_of_days(z: i64) -> i64 {
    let z = z + 719_468;
    let era = z.div_euclid(146_097);
    let doe = z - era * 146_097;
    let yoe = (doe - doe / 1_460 + doe / 36_524 - doe / 146_096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let m = if mp < 10 { mp + 3 } else { mp - 9 };
    yoe + era * 400 + i64::from(m <= 2)
}

/// The first Sunday on or after a day count (1970-01-01 was a Thursday).
fn sunday_on_or_after(day: i64) -> i64 {
    day + (7 - (day + 4).rem_euclid(7)) % 7
}

/// Whether the UTC moment is inside US/Canada daylight time for a place with
/// this standard offset: from 2:00 standard on the second Sunday of March to
/// 2:00 daylight (1:00 standard) on the first Sunday of November.
fn in_daylight_time(utc_s: f64, standard_s: f64) -> bool {
    if !utc_s.is_finite() {
        return false;
    }
    #[allow(clippy::cast_possible_truncation)]
    let day = (utc_s / 86_400.0).floor() as i64;
    let year = year_of_days(day);
    let start_day = sunday_on_or_after(days_from_civil(year, 3, 1)) + 7;
    let end_day = sunday_on_or_after(days_from_civil(year, 11, 1));
    #[allow(clippy::cast_precision_loss)]
    let start = start_day as f64 * 86_400.0 + 7_200.0 - standard_s;
    #[allow(clippy::cast_precision_loss)]
    let end = end_day as f64 * 86_400.0 + 3_600.0 - standard_s;
    utc_s >= start && utc_s < end
}
