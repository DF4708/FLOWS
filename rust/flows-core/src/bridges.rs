// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! Low and weak bridges from the federal National Bridge Inventory (FHWA, a
//! US government work), for the "No low bridges" and "No weak bridges"
//! filters (owner, 2026-11-17: a route FLOWS cannot check must not be shown
//! as fitting, and the map marks the exact bridge it could not check).
//!
//! The shipped table `bridges.fbr` keeps only the bridges that could matter:
//! a low roof over the bridge's own road, a road beneath with less than
//! 5.5 m of room (or room nobody wrote down), or a weight posting.
//!
//! ```text
//! "FBR1", version u32, record count u32, checksum u32 (FNV-1a over the body)
//! per record (24 bytes, little-endian), sorted by cell then lat then lon:
//!   lat i32, lon i32          degrees times 1,000,000
//!   deck_cm u16               room over the bridge's own road; 0 = open sky
//!   under_cm u16              room over the road beneath; 0 = no road beneath
//!   inv_dt u16, opr_dt u16    inventory and operating rating, 0.1 metric ton
//!   on_num u16, under_num u16 road number on it and beneath it; 0 = not known
//!   flags u8
//!   under_num2 u16            a second number the road beneath carries
//!                             ("I 35 & I 80"); 0 = none
//!   one zero byte
//! ```
//!
//! `0xFFFF` in a clearance or rating means "there is one, the number is not
//! known". A cell is 0.05 degrees on a side.

const MAGIC: [u8; 4] = *b"FBR1";
const VERSION: u32 = 1;
const HEADER_LEN: usize = 16;
const RECORD_LEN: usize = 24;
const SCALE: f64 = 1_000_000.0;
const CELL_DEG: f64 = 0.05;
const CELLS_ACROSS: u32 = 7_200;

/// "There is one, the number is not known."
pub const UNKNOWN: u16 = 0xFFFF;

/// The bridge is closed to all traffic.
pub const FLAG_CLOSED: u8 = 1;
/// The bridge carries a weight posting (or should).
pub const FLAG_POSTED: u8 = 2;
/// A road runs beneath the bridge.
pub const FLAG_ROAD_BENEATH: u8 = 4;
/// The road on the bridge is a county road or a city street (the federal
/// record's own class), never a numbered highway.
pub const FLAG_LOCAL_ON: u8 = 8;

/// A bridge is matched when it lies this close to the route line. Federal
/// coordinates are often tens of metres off the deck.
pub const MATCH_METERS: f64 = 50.0;

/// A clearance of this much or more can stop no road vehicle.
pub const TALL_ENOUGH_CM: u16 = 550;

/// One bridge of the table.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Bridge {
    pub lat_e6: i32,
    pub lon_e6: i32,
    pub deck_cm: u16,
    pub under_cm: u16,
    pub inv_dt: u16,
    pub opr_dt: u16,
    pub on_num: u16,
    pub under_num: u16,
    pub flags: u8,
    /// A second number the road beneath carries; 0 = none.
    pub under_num2: u16,
}

impl Bridge {
    #[must_use]
    pub fn lat(&self) -> f64 {
        f64::from(self.lat_e6) / SCALE
    }
    #[must_use]
    pub fn lon(&self) -> f64 {
        f64::from(self.lon_e6) / SCALE
    }
    fn has(&self, flag: u8) -> bool {
        self.flags & flag != 0
    }
    /// True when the bridge could stop some vehicle, so the table keeps it.
    #[must_use]
    pub fn matters(&self) -> bool {
        let low_deck =
            self.deck_cm != 0 && (self.deck_cm < TALL_ENOUGH_CM || self.deck_cm == UNKNOWN);
        let low_under = self.has(FLAG_ROAD_BENEATH)
            && self.under_cm != 0
            && (self.under_cm < TALL_ENOUGH_CM || self.under_cm == UNKNOWN);
        low_deck || low_under || self.has(FLAG_POSTED) || self.has(FLAG_CLOSED)
    }
}

fn fnv1a(bytes: &[u8]) -> u32 {
    let mut h: u32 = 0x811c_9dc5;
    for b in bytes {
        h ^= u32::from(*b);
        h = h.wrapping_mul(0x0100_0193);
    }
    h
}

/// The cell a point falls in; `None` for a point off the globe or NaN.
fn cell_of(lat: f64, lon: f64) -> Option<u32> {
    if !(-90.0..90.0).contains(&lat) || !(-180.0..180.0).contains(&lon) {
        return None;
    }
    let (row, col) = (
        ((lat + 90.0) / CELL_DEG).floor(),
        ((lon + 180.0) / CELL_DEG).floor(),
    );
    #[allow(clippy::cast_possible_truncation, clippy::cast_sign_loss)]
    let (row, col) = (row as u32, (col as u32).min(CELLS_ACROSS - 1));
    Some(row * CELLS_ACROSS + col)
}

fn key_of(b: &Bridge) -> (u32, i32, i32) {
    (
        cell_of(b.lat(), b.lon()).unwrap_or(u32::MAX),
        b.lat_e6,
        b.lon_e6,
    )
}

/// A coordinate as the table stores it.
///
/// # Errors
/// A value that is not a finite number of degrees.
pub fn scaled(v: f64) -> Result<i32, String> {
    let s = (v * SCALE).round();
    if s.is_finite() && s.abs() <= 180.0 * SCALE {
        #[allow(clippy::cast_possible_truncation)]
        Ok(s as i32)
    } else {
        Err(format!("coordinate {v} out of range"))
    }
}

/// Packs the bridges into the table bytes, sorted the way the reader needs.
///
/// # Errors
/// A bridge off the globe, or more bridges than the count holds.
pub fn pack(bridges: &[Bridge]) -> Result<Vec<u8>, String> {
    let mut sorted: Vec<Bridge> = bridges.to_vec();
    if sorted.iter().any(|b| key_of(b).0 == u32::MAX) {
        return Err("a bridge is off the globe".to_string());
    }
    sorted.sort_by_key(key_of);
    let count = u32::try_from(sorted.len()).map_err(|_| "too many bridges".to_string())?;
    let mut body: Vec<u8> = Vec::with_capacity(sorted.len() * RECORD_LEN);
    for b in &sorted {
        body.extend_from_slice(&b.lat_e6.to_le_bytes());
        body.extend_from_slice(&b.lon_e6.to_le_bytes());
        for v in [
            b.deck_cm,
            b.under_cm,
            b.inv_dt,
            b.opr_dt,
            b.on_num,
            b.under_num,
        ] {
            body.extend_from_slice(&v.to_le_bytes());
        }
        body.push(b.flags);
        body.extend_from_slice(&b.under_num2.to_le_bytes());
        body.push(0);
    }
    let mut out = Vec::with_capacity(HEADER_LEN + body.len());
    out.extend_from_slice(&MAGIC);
    out.extend_from_slice(&VERSION.to_le_bytes());
    out.extend_from_slice(&count.to_le_bytes());
    out.extend_from_slice(&fnv1a(&body).to_le_bytes());
    out.extend_from_slice(&body);
    Ok(out)
}

/// How the route meets a bridge.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Role {
    /// The route drives over the bridge.
    On,
    /// The route drives beneath the bridge.
    Under,
    /// The records do not say which.
    Either,
}

/// What a check found.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum Verdict {
    Pass = 0,
    /// The records lack the number: the vehicle could not be checked.
    Unknown = 1,
    Fail = 2,
}

/// A bridge the route meets.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Hit {
    pub bridge: Bridge,
    /// The route point that starts the nearest stretch of the line.
    pub at: usize,
    pub role: Role,
}

/// How the route, on road number `road` (0 = not known), meets the bridge;
/// `None` when the numbers say the bridge belongs to another road.
#[must_use]
pub fn role(b: &Bridge, road: u32) -> Option<Role> {
    role_signed(b, &[road, 0, 0, 0])
}

/// The numbers one stretch of road is signed with: a road can carry several
/// at once ("I-35 S/I-80 W"). All zero = not known.
pub type Signed = [u32; 4];

/// `role` for a stretch signed with several numbers. A bridge that carries
/// one of them is driven over; one whose road beneath is one of them is
/// driven under; both at once, or a bridge on another numbered road over a
/// road with no number on record, is not known, never guessed.
#[must_use]
pub fn role_signed(b: &Bridge, signed: &Signed) -> Option<Role> {
    let beneath = b.has(FLAG_ROAD_BENEATH);
    let (on, under) = (u32::from(b.on_num), u32::from(b.under_num));
    let has = |n: u32| n != 0 && signed.contains(&n);
    let known = signed.iter().any(|n| *n != 0);
    let is_under = beneath && (has(under) || has(u32::from(b.under_num2)));
    if known && b.has(FLAG_LOCAL_ON) && !is_under {
        // The route is on a numbered highway here and the bridge carries a
        // county road or city street: the route is not on it. With nothing
        // beneath it is some other road's bridge. Over a road the records
        // do not tie to the route it may be a street over a street beside
        // the highway ("Yosemite Street over Parkview Avenue, just west of
        // I-25"): not known, never guessed.
        return if beneath { Some(Role::Either) } else { None };
    }
    if !known || (on == 0 && !is_under) {
        return Some(if beneath { Role::Either } else { Role::On });
    }
    match (has(on), is_under) {
        (true, true) => Some(Role::Either),
        (true, false) => Some(Role::On),
        (false, true) => Some(Role::Under),
        (false, false) if beneath && under == 0 => Some(Role::Either),
        (false, false) => None,
    }
}

fn room(cm: u16, need_cm: u32) -> Verdict {
    match cm {
        0 => Verdict::Pass,
        UNKNOWN => Verdict::Unknown,
        // "Or smaller" is inclusive, as on a posted sign.
        c if u32::from(c) <= need_cm => Verdict::Fail,
        _ => Verdict::Pass,
    }
}

fn either(on: Verdict, under: Verdict) -> Verdict {
    if on == under {
        on
    } else {
        Verdict::Unknown
    }
}

/// Whether a vehicle needing `need_cm` of room (its height plus the margin)
/// gets past the bridge.
#[must_use]
pub fn height_verdict(hit: &Hit, need_cm: u32) -> Verdict {
    let b = &hit.bridge;
    if b.has(ROW_NOT_TIED) {
        // The room on record is the least under the whole bridge, measured
        // over a road that is not the route's: enough room there is enough
        // room here, and too little there says nothing about here.
        return match room(b.under_cm, need_cm) {
            Verdict::Fail => Verdict::Unknown,
            other => other,
        };
    }
    let on = room(b.deck_cm, need_cm);
    let under = if b.has(FLAG_ROAD_BENEATH) {
        room(b.under_cm, need_cm)
    } else {
        Verdict::Pass
    };
    match hit.role {
        Role::On => on,
        Role::Under => under,
        Role::Either => either(on, under),
    }
}

/// Whether a rig of `weight_dt` (0.1 metric ton; 0 = no weight entered, which
/// excludes nothing) may cross the bridge. Under the inventory rating a load
/// may cross for ever; over the operating rating it may not cross at all;
/// between them only the posted sign knows, and the federal table does not
/// carry the sign.
#[must_use]
pub fn weight_verdict(hit: &Hit, weight_dt: u32) -> Verdict {
    let b = &hit.bridge;
    if b.has(ROW_NOT_TIED) {
        // The route is not on this bridge, whatever else is not known.
        return Verdict::Pass;
    }
    let on = if b.has(FLAG_CLOSED) {
        Verdict::Fail
    } else if !b.has(FLAG_POSTED) || weight_dt == 0 {
        Verdict::Pass
    } else if b.opr_dt != 0 && b.opr_dt != UNKNOWN && weight_dt > u32::from(b.opr_dt) {
        Verdict::Fail
    } else if b.inv_dt != 0 && b.inv_dt != UNKNOWN && weight_dt <= u32::from(b.inv_dt) {
        Verdict::Pass
    } else {
        Verdict::Unknown
    };
    match hit.role {
        Role::On => on,
        Role::Under => Verdict::Pass,
        Role::Either => either(on, Verdict::Pass),
    }
}

/// The road number an instruction puts the driver on ("Merge onto I-25 S" is
/// 25); 0 when it names no numbered highway. County and local numbers are
/// left out: they repeat from county to county.
#[must_use]
pub fn road_number(instruction: &str) -> u32 {
    road_numbers(instruction)[0]
}

/// Every numbered highway an instruction names, first named first (up to
/// four): "Keep right to stay on I-35 S/I-80 W" is 35 and 80.
#[must_use]
pub fn road_numbers(instruction: &str) -> Signed {
    let mut out: Signed = [0; 4];
    let mut put = |n: u32| {
        if !out.contains(&n) {
            if let Some(slot) = out.iter_mut().find(|s| **s == 0) {
                *slot = n;
            }
        }
    };
    // MapKit writes "I\u{2011}80" with a hyphen that does not break.
    let plain = instruction.replace(['\u{2010}', '\u{2011}', '\u{2012}', '\u{2013}'], "-");
    let words: Vec<&str> = plain
        .split(|c: char| c.is_whitespace() || c == ',' || c == '/' || c == '(' || c == ')')
        .filter(|w| !w.is_empty())
        .collect();
    let digits = |w: &str| -> u32 {
        let d: String = w.chars().take_while(char::is_ascii_digit).collect();
        if d.is_empty() || d.len() > 4 {
            0
        } else {
            d.parse().unwrap_or(0)
        }
    };
    for (i, w) in words.iter().enumerate() {
        let upper = w.to_ascii_uppercase();
        // "I-25", "US-24", "CO-115", "SR-9".
        if let Some((head, tail)) = upper.split_once('-') {
            let highway = head == "I"
                || head == "US"
                || head == "SR"
                || head == "SH"
                || (head.len() == 2
                    && head.chars().all(|c| c.is_ascii_uppercase())
                    && head != "CR");
            if highway && digits(tail) != 0 {
                put(digits(tail));
            }
        }
        // "Highway 24", "Route 9", "Interstate 25".
        if matches!(
            upper.as_str(),
            "HIGHWAY" | "HWY" | "ROUTE" | "RTE" | "INTERSTATE"
        ) && i
            .checked_sub(1)
            .and_then(|p| words.get(p))
            .is_none_or(|p| !p.eq_ignore_ascii_case("county"))
        {
            if let Some(n) = words.get(i + 1).map(|n| digits(n)).filter(|n| *n != 0) {
                put(n);
            }
        }
    }
    out
}

/// The road number in a federal "feature beneath" text ("I 25 ML", "SH115",
/// "US-24 EB"); 0 when it names no numbered highway.
#[must_use]
pub fn feature_road_number(text: &str) -> u32 {
    feature_road_numbers(text)[0]
}

/// Up to two different highway numbers a federal "feature beneath" text
/// names, first named first: "I 35 & I 80" is 35 and 80. The states write
/// them many ways ("IS 70", "USH 151", "STH 29", "FAI-57", "M-10", "NJ 17",
/// "U.S. HIGHWAY 101", "S.H. 74"). County and township numbers are left
/// out (they repeat from county to county), and so are street ordinals
/// ("EAST 45TH STREET").
#[must_use]
pub fn feature_road_numbers(text: &str) -> [u32; 2] {
    // "U.S. 69", "S.H. 74": the dots go and the letters join.
    let upper = text.to_ascii_uppercase().replace('.', "");
    // The words, and for each whether a "/", "&" or "-" stands before it.
    let mut words: Vec<&str> = Vec::new();
    let mut joined: Vec<bool> = Vec::new();
    let (mut start, mut joiner) = (None, false);
    for (at, c) in upper.char_indices().chain([(upper.len(), ' ')]) {
        if c.is_ascii_alphanumeric() {
            start = start.or(Some(at));
        } else {
            if let Some(from) = start.take() {
                words.push(&upper[from..at]);
                joined.push(joiner);
                joiner = false;
            }
            joiner |= matches!(c, '/' | '&' | '-');
        }
    }
    const HEADS: [&str; 24] = [
        "I",
        "IH",
        "IR",
        "IS",
        "INT",
        "INTERSTATE",
        "US",
        "USH",
        "USR",
        "SH",
        "SR",
        "ST",
        "STH",
        "STATE",
        "HWY",
        "HIGHWAY",
        "RT",
        "RTE",
        "ROUTE",
        "FAI",
        "M",
        "K",
        "TH",
        "SSH",
    ];
    // The states' own two letters ("NJ 17", "NH101"). "CO" is left out: it
    // is "county" far more often than Colorado, which writes "SH".
    // "IN", "OR", "ME", "HI" and "OK" are plain words too often.
    const STATES: &str = "AL AK AZ AR CA CT DE FL GA ID IL IA KS KY LA MD MA MI MN MS MO \
                          MT NE NV NH NJ NM NY NC ND OH PA RI SC SD TN TX UT VT VA WA WV WI WY";
    const LOCAL: [&str; 9] = [
        "COUNTY", "CO", "CNTY", "CTY", "TOWNSHIP", "TWP", "PARISH", "FOREST", "AID",
    ];
    let head = |w: &str| HEADS.contains(&w) || (w.len() == 2 && STATES.split(' ').any(|s| s == w));
    let number = |w: &str| -> u32 {
        let d: String = w.chars().take_while(char::is_ascii_digit).collect();
        let tail = &w[d.len()..];
        if d.is_empty() || d.len() > 4 || matches!(tail, "TH" | "ST" | "ND" | "RD") {
            0
        } else {
            d.parse().unwrap_or(0)
        }
    };
    let mut out = [0u32; 2];
    // The word last read as a highway number: "USH 18/151" goes on to 151.
    let mut chain: Option<usize> = None;
    let mut put = |n: u32| {
        if n != 0 && !out.contains(&n) {
            if let Some(slot) = out.iter_mut().find(|s| **s == 0) {
                *slot = n;
            }
        }
    };
    for (i, w) in words.iter().enumerate() {
        let local = i
            .checked_sub(1)
            .and_then(|p| words.get(p))
            .is_some_and(|p| LOCAL.contains(p));
        if local {
            continue;
        }
        if joined[i] && i > 0 && chain == Some(i - 1) && number(w) != 0 {
            put(number(w));
            chain = Some(i);
        }
        if head(w) {
            // "STATE HWY 115", "US HIGHWAY 101" step over the second head.
            let next = words.get(i + 1).copied().unwrap_or("");
            let next = if head(next) {
                words.get(i + 2).copied().unwrap_or("")
            } else {
                next
            };
            put(number(next));
            if number(next) != 0 {
                chain = Some(if head(words.get(i + 1).copied().unwrap_or("")) {
                    i + 2
                } else {
                    i + 1
                });
            }
        }
        // "SH115", "NH101", "I80".
        let letters = w.chars().take_while(char::is_ascii_alphabetic).count();
        if letters > 0 && letters < w.len() && head(&w[..letters]) {
            put(number(&w[letters..]));
        }
    }
    out
}

/// Set in a row's flags by `route_rows`: the route is on a numbered highway,
/// the bridge carries some other road, and the road the records name beneath
/// it has no highway number. The room on record is over that named road
/// ("Yosemite Street over Peakview Avenue": one long bridge that also
/// crosses I-25, 11'9" over the avenue), so it is never read as the room
/// over the route's road: the row stays "not known" even when the map shows
/// the bridge crossing the route.
pub const ROW_NOT_TIED: u8 = 16;

/// Whether the records fail to tie the bridge's road beneath to the route
/// (see [`ROW_NOT_TIED`]).
#[must_use]
pub fn not_tied(b: &Bridge, signed: &Signed) -> bool {
    let has = |n: u32| n != 0 && signed.contains(&n);
    let known = signed.iter().any(|n| *n != 0);
    let on = u32::from(b.on_num);
    known
        && b.has(FLAG_ROAD_BENEATH)
        && b.under_num == 0
        && b.under_num2 == 0
        && (b.has(FLAG_LOCAL_ON) || (on != 0 && !has(on)))
}

/// Metres from a point to a stretch of the line, on a flat patch around the
/// point (good to well under a metre at these distances).
fn meters_to_segment(p: (f64, f64), a: (f64, f64), b: (f64, f64)) -> f64 {
    const M_PER_DEG: f64 = 111_320.0;
    let k = p.0.to_radians().cos();
    let ax = (a.1 - p.1) * k * M_PER_DEG;
    let ay = (a.0 - p.0) * M_PER_DEG;
    let bx = (b.1 - p.1) * k * M_PER_DEG;
    let by = (b.0 - p.0) * M_PER_DEG;
    let (dx, dy) = (bx - ax, by - ay);
    let len2 = dx * dx + dy * dy;
    let t = if len2 > 0.0 {
        (-(ax * dx + ay * dy) / len2).clamp(0.0, 1.0)
    } else {
        0.0
    };
    let (x, y) = (ax + t * dx, ay + t * dy);
    (x * x + y * y).sqrt()
}

/// A packed table, read in place.
pub struct Table<'a> {
    body: &'a [u8],
    count: usize,
}

impl<'a> Table<'a> {
    /// Opens and checks the header, the length and the checksum. `None` when
    /// anything is off, so a damaged table never answers.
    #[must_use]
    pub fn open(bytes: &'a [u8]) -> Option<Self> {
        if bytes.get(..4)? != MAGIC {
            return None;
        }
        let word = |at: usize| -> Option<u32> {
            Some(u32::from_le_bytes(bytes.get(at..at + 4)?.try_into().ok()?))
        };
        if word(4)? != VERSION {
            return None;
        }
        let count = usize::try_from(word(8)?).ok()?;
        let body = bytes.get(HEADER_LEN..)?;
        (body.len() == count.checked_mul(RECORD_LEN)? && word(12)? == fnv1a(body))
            .then_some(Self { body, count })
    }

    /// How many bridges the table holds.
    #[must_use]
    pub fn len(&self) -> usize {
        self.count
    }

    #[must_use]
    pub fn is_empty(&self) -> bool {
        self.count == 0
    }

    /// The bridge at a position; `None` past the end.
    #[must_use]
    pub fn get(&self, i: usize) -> Option<Bridge> {
        let r = self
            .body
            .get(i.checked_mul(RECORD_LEN)?..)?
            .get(..RECORD_LEN)?;
        let i32_at = |at: usize| Some(i32::from_le_bytes(r.get(at..at + 4)?.try_into().ok()?));
        let u16_at = |at: usize| Some(u16::from_le_bytes(r.get(at..at + 2)?.try_into().ok()?));
        Some(Bridge {
            lat_e6: i32_at(0)?,
            lon_e6: i32_at(4)?,
            deck_cm: u16_at(8)?,
            under_cm: u16_at(10)?,
            inv_dt: u16_at(12)?,
            opr_dt: u16_at(14)?,
            on_num: u16_at(16)?,
            under_num: u16_at(18)?,
            flags: *r.get(20)?,
            under_num2: u16_at(21)?,
        })
    }

    fn cell_at(&self, i: usize) -> u32 {
        self.get(i).map_or(u32::MAX, |b| key_of(&b).0)
    }

    /// The first position whose cell is not before `cell`.
    fn lower_bound(&self, cell: u32) -> usize {
        let (mut lo, mut hi) = (0, self.count);
        while lo < hi {
            let mid = lo + (hi - lo) / 2;
            if self.cell_at(mid) < cell {
                lo = mid + 1
            } else {
                hi = mid
            }
        }
        lo
    }

    /// The bridges the route meets, in route order. `road[i]` is the road
    /// number the route is on at point `i` (0 = not known); a short or empty
    /// `road` reads as not known.
    #[must_use]
    pub fn along(&self, lat: &[f64], lon: &[f64], road: &[Signed]) -> Vec<Hit> {
        use std::collections::BTreeMap;
        // The most cells one stretch may sweep: a stretch that long is a
        // ferry or a broken line, not a road with bridges to check.
        const MOST_CELLS: f64 = 4_000.0;
        let n = lat.len().min(lon.len());
        // Table position -> (metres, route point).
        let mut best: BTreeMap<usize, (f64, usize)> = BTreeMap::new();
        for i in 0..n.saturating_sub(1) {
            let (a, b) = ((lat[i], lon[i]), (lat[i + 1], lon[i + 1]));
            let pad = MATCH_METERS / 111_320.0;
            let lon_pad = pad / a.0.to_radians().cos().abs().max(0.05);
            let (south, north) = (a.0.min(b.0) - pad, a.0.max(b.0) + pad);
            let (west, east) = (a.1.min(b.1) - lon_pad, a.1.max(b.1) + lon_pad);
            let rows = ((north - south) / CELL_DEG).ceil() + 1.0;
            let cols = ((east - west) / CELL_DEG).ceil() + 1.0;
            if !(rows * cols).is_finite() || rows * cols > MOST_CELLS {
                continue;
            }
            let mut y = south;
            while y < north + CELL_DEG {
                let mut x = west;
                while x < east + CELL_DEG {
                    if let Some(cell) = cell_of(y.min(north), x.min(east)) {
                        let mut at = self.lower_bound(cell);
                        while let Some(bridge) = self.get(at).filter(|br| key_of(br).0 == cell) {
                            let d = meters_to_segment((bridge.lat(), bridge.lon()), a, b);
                            if d <= MATCH_METERS && best.get(&at).is_none_or(|old| d < old.0) {
                                best.insert(at, (d, i));
                            }
                            at += 1;
                        }
                    }
                    x += CELL_DEG;
                }
                y += CELL_DEG;
            }
        }
        let mut hits: Vec<Hit> = best
            .into_iter()
            .filter_map(|(pos, (_, at))| {
                let bridge = self.get(pos)?;
                let signed = road.get(at).copied().unwrap_or([0; 4]);
                role_signed(&bridge, &signed).map(|role| Hit { bridge, at, role })
            })
            .collect();
        hits.sort_by_key(|h| h.at);
        hits
    }
}

/// The road number at each route point, from the steps of the directions:
/// `step_points[i]` points lead up to the turn that line `i` of
/// `instructions` describes, so the road those words name ("Merge onto
/// I-80 W") is the road of the NEXT step's points. The points before the
/// first named road are not known. A step that names no road ("Continue
/// straight") leaves the road as it was; a step onto a road with no highway
/// number is 0.
#[must_use]
pub fn roads_of(step_points: &[usize], instructions: &str) -> Vec<Signed> {
    let mut out = Vec::new();
    let mut last: Signed = [0; 4];
    let mut lines = instructions.split('\n');
    for &points in step_points {
        let words = lines.next().unwrap_or("");
        let number = road_numbers(words);
        let lower = words.to_ascii_lowercase();
        let names_a_road =
            lower.contains(" onto ") || lower.contains(" on ") || lower.contains("exit");
        // A route is bounded by MapKit; this guards a wild count all the same.
        out.extend(std::iter::repeat_n(last, points.min(4_000_000)));
        if number[0] != 0 || names_a_road {
            last = number;
        }
    }
    out
}

/// Pounds as tenths of a metric ton, rounded up; 0 for no weight.
#[must_use]
pub fn pounds_to_dt(lbs: f64) -> u32 {
    if !lbs.is_finite() || lbs <= 0.0 {
        return 0;
    }
    #[allow(clippy::cast_possible_truncation, clippy::cast_sign_loss)]
    let dt = (lbs * 0.004_535_923_7).ceil().min(1_000_000.0) as u32;
    dt.max(1)
}

/// How many numbers one row of `route_rows` holds.
pub const ROW_LEN: usize = 8;

/// The route never leaves the table's ground, so the table checked it all.
pub const COVER_ALL: f64 = 1.0;
/// Part of the route lies outside the United States, where the table is blank.
pub const COVER_PART: f64 = 2.0;

/// The table's bridges on a route, whatever the vehicle: the first number
/// says how much of the route the table covers (`COVER_ALL`, `COVER_PART`),
/// then one row per bridge of `[lat, lon, role (0 on, 1 under, 2 either),
/// deck_cm, under_cm, inv_dt, opr_dt, flags]`. `None` when the table does
/// not open, so the caller treats the whole route as not checked.
#[must_use]
pub fn route_rows(
    table: &[u8],
    lat: &[f64],
    lon: &[f64],
    step_points: &[usize],
    instructions: &str,
) -> Option<Vec<f64>> {
    let table = Table::open(table)?;
    let roads = roads_of(step_points, instructions);
    let inside = lat.iter().zip(lon).all(|(la, lo)| {
        (17.0..=49.5).contains(la)
            && (-125.0..=-64.0).contains(lo)
            && crate::places_text::country_for_coordinate(*la, *lo) == 0
    });
    let mut out = vec![if inside { COVER_ALL } else { COVER_PART }];
    for hit in table.along(lat, lon, &roads) {
        let b = &hit.bridge;
        let signed = roads.get(hit.at).copied().unwrap_or([0; 4]);
        let loose = hit.role == Role::Either && not_tied(b, &signed);
        let row_flags = b.flags | if loose { ROW_NOT_TIED } else { 0 };
        let role = match hit.role {
            Role::On => 0.0,
            Role::Under => 1.0,
            Role::Either => 2.0,
        };
        out.extend([
            b.lat(),
            b.lon(),
            role,
            f64::from(b.deck_cm),
            f64::from(b.under_cm),
            f64::from(b.inv_dt),
            f64::from(b.opr_dt),
            f64::from(row_flags),
        ]);
    }
    Some(out)
}

fn hit_of(row: &[f64]) -> Option<Hit> {
    let whole = |v: f64, most: f64| {
        (v.is_finite() && v >= 0.0 && v <= most && v.fract() == 0.0).then_some(v)
    };
    #[allow(clippy::cast_possible_truncation, clippy::cast_sign_loss)]
    let u16_of = |v: f64| whole(v, 65_535.0).map(|v| v as u16);
    let role = match whole(*row.get(2)?, 2.0)? {
        0.0 => Role::On,
        1.0 => Role::Under,
        _ => Role::Either,
    };
    #[allow(clippy::cast_possible_truncation, clippy::cast_sign_loss)]
    let flags = whole(*row.get(7)?, 255.0)? as u8;
    Some(Hit {
        bridge: Bridge {
            lat_e6: scaled(*row.first()?).ok()?,
            lon_e6: scaled(*row.get(1)?).ok()?,
            deck_cm: u16_of(*row.get(3)?)?,
            under_cm: u16_of(*row.get(4)?)?,
            inv_dt: u16_of(*row.get(5)?)?,
            opr_dt: u16_of(*row.get(6)?)?,
            on_num: 0,
            under_num: 0,
            flags,
            under_num2: 0,
        },
        at: 0,
        role,
    })
}

/// The verdicts for one vehicle over the rows of `route_rows` (without its
/// first number): `[worst height verdict, worst weight verdict]`, then per
/// bridge `[height verdict, weight verdict, clearance metres]` (verdict 0
/// fits, 1 could not be checked, 2 does not fit; the clearance is the low
/// roof the height verdict looked at, 0 when it has no number). A row that
/// does not read counts as not checked, never as fitting.
#[must_use]
pub fn verdicts(rows: &[f64], need_m: f64, weight_lbs: f64) -> Vec<f64> {
    #[allow(clippy::cast_possible_truncation, clippy::cast_sign_loss)]
    let need_cm = if need_m.is_finite() && need_m > 0.0 {
        (need_m * 100.0).round().min(100_000.0) as u32
    } else {
        0
    };
    let weight_dt = pounds_to_dt(weight_lbs);
    let mut out = vec![0.0, 0.0];
    let (mut worst_h, mut worst_w) = (Verdict::Pass, Verdict::Pass);
    for row in rows.chunks(ROW_LEN) {
        let Some(hit) = hit_of(row).filter(|_| row.len() == ROW_LEN) else {
            worst_h = worst_h.max(Verdict::Unknown);
            worst_w = worst_w.max(Verdict::Unknown);
            out.extend([1.0, 1.0, 0.0]);
            continue;
        };
        let (h, w) = (
            height_verdict(&hit, need_cm),
            weight_verdict(&hit, weight_dt),
        );
        worst_h = worst_h.max(h);
        worst_w = worst_w.max(w);
        let b = &hit.bridge;
        let roof = match hit.role {
            // Not the room over the route's road: no number to show.
            _ if b.has(ROW_NOT_TIED) => 0,
            Role::On => b.deck_cm,
            Role::Under => b.under_cm,
            Role::Either => match (b.deck_cm, b.under_cm) {
                (0, u) => u,
                (d, 0) => d,
                (d, u) => d.min(u),
            },
        };
        let roof_m = if roof == 0 || roof == UNKNOWN {
            0.0
        } else {
            f64::from(roof) / 100.0
        };
        out.extend([f64::from(h as u8), f64::from(w as u8), roof_m]);
    }
    out[0] = f64::from(worst_h as u8);
    out[1] = f64::from(worst_w as u8);
    out
}

// ---- "Either" settled by the mapped shape of the bridge ----

/// A mapped bridge within this many metres of the federal point is that
/// bridge (or its twin beside it).
pub const WAY_METERS: f64 = 60.0;
/// A mapped bridge up to this many degrees off the route's heading runs with
/// the route.
pub const WITH_DEG: f64 = 25.0;
/// From this many degrees off, it crosses the route.
pub const ACROSS_DEG: f64 = 50.0;
/// A bridge that runs with the route is the route's own when every point of
/// it lies this close to the route line.
pub const OWN_METERS: f64 = 12.0;
/// A bridge that runs with the route and never comes this close is the twin
/// beside it (the other direction's bridge) and says nothing.
pub const BESIDE_METERS: f64 = 6.0;

/// The heading of a stretch with no direction, degrees in `0..180`.
fn axis_degrees(a: (f64, f64), b: (f64, f64)) -> Option<f64> {
    let k = a.0.to_radians().cos();
    let (dx, dy) = ((b.1 - a.1) * k, b.0 - a.0);
    if !(dx.is_finite() && dy.is_finite()) || (dx == 0.0 && dy == 0.0) {
        return None;
    }
    Some(dx.atan2(dy).to_degrees().rem_euclid(180.0))
}

/// The nearest stretch of a line to a point: metres and the stretch's axis.
fn nearest_stretch(p: (f64, f64), lat: &[f64], lon: &[f64]) -> Option<(f64, f64)> {
    let n = lat.len().min(lon.len());
    let mut best: Option<(f64, f64)> = None;
    for i in 0..n.saturating_sub(1) {
        let (a, b) = ((lat[i], lon[i]), (lat[i + 1], lon[i + 1]));
        let d = meters_to_segment(p, a, b);
        if d.is_finite() && best.is_none_or(|old| d < old.0) {
            if let Some(axis) = axis_degrees(a, b) {
                best = Some((d, axis));
            }
        }
    }
    best
}

/// What one mapped bridge says about how the route meets it.
#[derive(Clone, Copy, PartialEq, Eq)]
enum Shape {
    /// The route drives along it.
    Own,
    /// It crosses over the route.
    Across,
    /// The twin beside the route: says nothing.
    Beside,
    /// It crosses the route's heading and never reaches the route.
    Apart,
    /// It runs at a slant to the route and never reaches it.
    ApartSlant,
    /// Not clear enough to say.
    Murky,
}

/// Whether stretch `a`-`b` crosses stretch `c`-`d`.
fn stretches_cross(a: (f64, f64), b: (f64, f64), c: (f64, f64), d: (f64, f64)) -> bool {
    let side = |p: (f64, f64), q: (f64, f64), r: (f64, f64)| {
        (q.1 - p.1) * (r.0 - p.0) - (q.0 - p.0) * (r.1 - p.1)
    };
    let (s1, s2, s3, s4) = (side(c, d, a), side(c, d, b), side(a, b, c), side(a, b, d));
    [s1, s2, s3, s4].iter().all(|s| s.is_finite())
        && (s1 > 0.0) != (s2 > 0.0)
        && (s3 > 0.0) != (s4 > 0.0)
}

/// Whether the mapped bridge's line crosses the route's line: a bridge drawn
/// with only its two ends still crosses the road it spans.
fn way_crosses(way_lat: &[f64], way_lon: &[f64], route: (&[f64], &[f64])) -> bool {
    let low = |v: &[f64]| v.iter().copied().fold(f64::INFINITY, f64::min);
    let high = |v: &[f64]| v.iter().copied().fold(f64::NEG_INFINITY, f64::max);
    let (south, north) = (low(way_lat), high(way_lat));
    let (west, east) = (low(way_lon), high(way_lon));
    let n = route.0.len().min(route.1.len());
    let m = way_lat.len().min(way_lon.len());
    (0..n.saturating_sub(1)).any(|i| {
        let (a, b) = ((route.0[i], route.1[i]), (route.0[i + 1], route.1[i + 1]));
        a.0.max(b.0) >= south
            && a.0.min(b.0) <= north
            && a.1.max(b.1) >= west
            && a.1.min(b.1) <= east
            && (0..m.saturating_sub(1)).any(|j| {
                let c = (way_lat[j], way_lon[j]);
                let d = (way_lat[j + 1], way_lon[j + 1]);
                stretches_cross(a, b, c, d)
            })
    })
}

fn shape_of(way_lat: &[f64], way_lon: &[f64], way_axis: f64, route: (&[f64], &[f64])) -> Shape {
    let mut nearest = f64::INFINITY;
    let mut furthest: f64 = 0.0;
    let mut off: f64 = 0.0;
    for (la, lo) in way_lat.iter().zip(way_lon) {
        let Some((d, axis)) = nearest_stretch((*la, *lo), route.0, route.1) else {
            return Shape::Murky;
        };
        nearest = nearest.min(d);
        furthest = furthest.max(d);
        let turn = (way_axis - axis).abs();
        off = off.max(turn.min(180.0 - turn));
    }
    if !nearest.is_finite() {
        Shape::Murky
    } else if off <= WITH_DEG && furthest <= OWN_METERS {
        Shape::Own
    } else if off <= WITH_DEG && nearest >= BESIDE_METERS {
        Shape::Beside
    } else if off > WITH_DEG && way_crosses(way_lat, way_lon, route) {
        // Its line crosses the route's line at a real angle, square or at a
        // slant: it passes over the route.
        Shape::Across
    } else if off >= ACROSS_DEG && nearest <= OWN_METERS {
        Shape::Across
    } else if off >= ACROSS_DEG {
        Shape::Apart
    } else if off > WITH_DEG && nearest > OWN_METERS {
        Shape::ApartSlant
    } else {
        Shape::Murky
    }
}

/// The rows of `route_rows` (without its first number) with each "either"
/// settled where the map shows the bridge's shape. `ways` holds the mapped
/// bridges near the route: for each, its point count, then that many
/// `lat, lon` pairs. A bridge that runs along the route line is driven over;
/// one whose line really crosses it, square or at a slant, even when drawn
/// with only its two ends, is driven under. A short bridge that lies wholly by
/// the federal point, is not the twin beside the route and never reaches the
/// route line is some other road's bridge (a street over a street beside the
/// highway): its row is left out. The twin beside the route says nothing;
/// anything else, both at once, or no mapped bridge near, leaves the row as
/// it was. Rows that do not read, and ways that do not read, change nothing:
/// a guess never replaces "not known".
#[must_use]
pub fn settle_roles(rows: &[f64], lat: &[f64], lon: &[f64], ways: &[f64]) -> Vec<f64> {
    if !rows.len().is_multiple_of(ROW_LEN) || !ways.iter().all(|v| v.is_finite()) {
        return rows.to_vec();
    }
    // Split the ways once.
    let mut split: Vec<(Vec<f64>, Vec<f64>)> = Vec::new();
    let mut at = 0;
    while at < ways.len() {
        let count = ways[at];
        if count < 2.0 || count.fract() != 0.0 || count > 10_000.0 {
            return rows.to_vec();
        }
        #[allow(clippy::cast_possible_truncation, clippy::cast_sign_loss)]
        let count = count as usize;
        let Some(points) = ways.get(at + 1..at + 1 + 2 * count) else {
            return rows.to_vec();
        };
        split.push((
            points.iter().step_by(2).copied().collect(),
            points.iter().skip(1).step_by(2).copied().collect(),
        ));
        at += 1 + 2 * count;
    }
    let mut out = Vec::with_capacity(rows.len());
    for row in rows.chunks(ROW_LEN) {
        if row[2] != 2.0 || !(row[0].is_finite() && row[1].is_finite()) {
            out.extend_from_slice(row);
            continue;
        }
        let p = (row[0], row[1]);
        let (mut own, mut across, mut murky) = (false, false, false);
        let (mut twin, mut apart, mut passes) = (false, false, false);
        #[allow(clippy::cast_possible_truncation, clippy::cast_sign_loss)]
        let loose = row[7].is_finite()
            && (0.0..=255.0).contains(&row[7])
            && (row[7] as u8) & ROW_NOT_TIED != 0;
        for (wla, wlo) in &split {
            let Some((d, axis)) = nearest_stretch(p, wla, wlo) else {
                continue;
            };
            if d > WAY_METERS {
                continue;
            }
            // Wholly by the federal point: every piece joined to it is in
            // reach too, so none of the bridge is out of sight.
            let whole = wla
                .iter()
                .zip(wlo)
                .all(|(la, lo)| meters_to_segment((*la, *lo), p, p) <= WAY_METERS);
            match shape_of(wla, wlo, axis, (lat, lon)) {
                Shape::Own => own = true,
                Shape::Across => across = true,
                Shape::Beside => twin = true,
                Shape::Apart | Shape::ApartSlant if whole => apart = true,
                Shape::Apart => passes = true,
                Shape::ApartSlant | Shape::Murky => murky = true,
            }
        }
        if loose {
            // The records say the route is not on this bridge and tie its
            // low point to another road. Where the map shows it crossing
            // the route, or is not clear, the row stays "not known". Where
            // every mapped bridge by the point keeps clear of the route
            // (the route's own bridge is another record), it is left out.
            if across || murky || !(own || twin || apart || passes) {
                out.extend_from_slice(row);
            }
        } else if !murky && own != across {
            out.extend_from_slice(&row[..2]);
            out.push(if own { 0.0 } else { 1.0 });
            out.extend_from_slice(&row[3..]);
        } else if !murky && !own && !across && apart && !twin {
            // Some other road's bridge: not on this road.
        } else {
            out.extend_from_slice(row);
        }
    }
    out
}
