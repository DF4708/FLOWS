// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! The records file on the device: two lookup tables per ZIP (owner,
//! 2026-11-17).
//!
//! Table one is the history, summed: for each ZIP, season and hazard family
//! one cell of a count, a mean and a scatter. It starts from the last five
//! years (the shipped [`YearTable`]), whose days count as readings already
//! taken, so one new day cannot swing it.
//!
//! Table two is the last thirty days: for each ZIP and family one slot a
//! day, holding the day's highest reading. A new day takes the slot of the
//! day that is now thirty-one days old, and that old day's reading is folded
//! into table one.
//!
//! The file never grows: no row or column is added, only numbers change, and
//! every cell sits at an offset worked out from its ZIP row, so a read or a
//! write touches a few bytes and no loop walks the table. This module is the
//! layout and the math over bytes; opening the file is the bridge's.
//!
//! Layout (little-endian):
//!
//! `"FLRC" | u32 version=1 | u32 zips | u32 seasons | u32 families | u32 days
//! | u32 names length | u32 seed years | u64 readings taken
//! | names (per family: u8 length + name) | zips × 5 ZIP bytes, ascending
//! | zips × seasons × families cells of 16 bytes
//!   (u32 seed days, u32 readings, f32 mean, f32 scatter)
//! | zips × (u32 last day + days × families u8)`.
//!
//! Scores are 0..1; days are whole days since 1970 on the device's clock.

use crate::risk_spread::YearTable;

const MAGIC: &[u8; 4] = b"FLRC";
const VERSION: u32 = 1;
/// The days table two keeps.
pub const DAYS: usize = 30;
/// The fixed lead of the file.
pub const HEADER: usize = 40;
/// Where the count of readings taken sits in the lead (a u64).
pub const READINGS_AT: u64 = 32;
/// One cell of table one.
pub const CELL: usize = 16;
/// Days in one season of one year.
pub const SEASON_DAYS: u32 = 91;
/// The most readings one cell counts.
pub const MAX_READINGS: u32 = 1_000_000;
/// The largest file this layout will describe.
pub const MAX_FILE: u64 = 64 << 20;

/// Where everything sits in one records file.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Layout {
    pub zips: usize,
    pub seasons: usize,
    pub families: usize,
    pub names_len: usize,
    /// The days of history a fresh cell starts with: seed years × 91.
    pub seed_days: u32,
}

impl Layout {
    /// Where the ZIP index starts.
    #[must_use]
    pub fn index_at(&self) -> u64 {
        (HEADER + self.names_len) as u64
    }

    fn cells_at(&self) -> u64 {
        self.index_at() + (self.zips * 5) as u64
    }

    fn rings_at(&self) -> u64 {
        self.cells_at() + (self.zips * self.seasons * self.families * CELL) as u64
    }

    /// The bytes of one ZIP's row in table two.
    #[must_use]
    pub fn ring_len(&self) -> usize {
        4 + DAYS * self.families
    }

    /// The whole file's length. It never changes.
    #[must_use]
    pub fn file_len(&self) -> u64 {
        self.rings_at() + (self.zips * self.ring_len()) as u64
    }

    /// Where the table-one cell of a ZIP row, season and family sits.
    #[must_use]
    pub fn cell_at(&self, row: usize, season: usize, column: usize) -> Option<u64> {
        (row < self.zips && season < self.seasons && column < self.families).then(|| {
            self.cells_at()
                + (((row * self.seasons + season) * self.families + column) * CELL) as u64
        })
    }

    /// Where a ZIP row's thirty days sit.
    #[must_use]
    pub fn ring_at(&self, row: usize) -> Option<u64> {
        (row < self.zips).then(|| self.rings_at() + (row * self.ring_len()) as u64)
    }
}

fn word(bytes: &[u8], at: usize) -> Option<u32> {
    let b = bytes.get(at..at.checked_add(4)?)?;
    Some(u32::from_le_bytes([b[0], b[1], b[2], b[3]]))
}

/// The layout a file's lead describes; `None` when it is not a records file
/// or describes one too large to be real.
#[must_use]
pub fn layout(header: &[u8]) -> Option<Layout> {
    if header.get(..4)? != MAGIC || word(header, 4)? != VERSION {
        return None;
    }
    let zips = word(header, 8)? as usize;
    let seasons = word(header, 12)? as usize;
    let families = word(header, 16)? as usize;
    let names_len = word(header, 24)? as usize;
    let years = word(header, 28)?;
    if word(header, 20)? as usize != DAYS
        || zips == 0
        || zips > 200_000
        || seasons == 0
        || seasons > 64
        || families == 0
        || families > 64
        || names_len > 64 * 256
        || years > 100
    {
        return None;
    }
    let lay = Layout {
        zips,
        seasons,
        families,
        names_len,
        seed_days: years * SEASON_DAYS,
    };
    (lay.file_len() <= MAX_FILE).then_some(lay)
}

/// The lead, names and ZIP index of a fresh records file, taken from the
/// shipped five-year table: the same ZIPs in the same order, the same
/// families. The rest of the file is zeros. `None` when the table does not
/// read.
#[must_use]
pub fn head(seed: &[u8]) -> Option<Vec<u8>> {
    let t = YearTable::read(seed)?;
    let mut out = Vec::with_capacity(HEADER + t.names.len() + t.index.len());
    out.extend_from_slice(MAGIC);
    for v in [
        VERSION as usize,
        t.zips,
        t.seasons,
        t.families,
        DAYS,
        t.names.len(),
        t.years,
    ] {
        out.extend_from_slice(&u32::try_from(v).ok()?.to_le_bytes());
    }
    out.extend_from_slice(&0u64.to_le_bytes());
    out.extend_from_slice(t.names);
    out.extend_from_slice(t.index);
    layout(&out)?;
    Some(out)
}

/// Whether a file's lead is the one this seed gives, the count of readings
/// taken aside.
#[must_use]
pub fn same_head(found: &[u8], fresh: &[u8]) -> bool {
    let counter = READINGS_AT as usize..HEADER;
    found.len() == fresh.len()
        && found.len() >= HEADER
        && found[..counter.start] == fresh[..counter.start]
        && found[counter.end..] == fresh[counter.end..]
}

/// The day of the year, 1..=366, of a day counted from 1970.
#[must_use]
pub fn day_of_year(day: i64) -> i64 {
    let z = day + 719_468;
    let era = z.div_euclid(146_097);
    let doe = z.rem_euclid(146_097);
    let yoe = (doe - doe / 1_460 + doe / 36_524 - doe / 146_096) / 365;
    // Days since March 1 of the year that began in March.
    let since_march = doe - (365 * yoe + yoe / 4 - yoe / 100);
    if since_march >= 306 {
        // January and February belong to the next calendar year.
        return since_march - 305;
    }
    let year = yoe + era * 400;
    let leap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0);
    since_march + 60 + i64::from(leap)
}

/// The season a day is filed under: thirteen weeks each from the year's
/// start, the weeks counted as the rest of the app counts them.
#[must_use]
pub fn season_of_day(day: i64) -> usize {
    let week = ((day_of_year(day) - 1) / 7).clamp(0, 51);
    (week / 13) as usize
}

/// One cell of table one.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Cell {
    /// Days of history counted as readings already taken; 0 until the cell
    /// is first written.
    pub seed_days: u32,
    /// Readings folded in from table two.
    pub readings: u32,
    /// The mean of those readings.
    pub mean: f32,
    /// The summed squared distance from the mean, the history's included.
    pub scatter: f32,
}

impl Cell {
    /// A cell from its sixteen bytes. Numbers that cannot be a cell's (not
    /// finite, a mean outside 0..1, a negative scatter) read as an empty
    /// cell: the history then starts it again.
    #[must_use]
    pub fn read(bytes: &[u8]) -> Cell {
        let (Some(seed_days), Some(readings), Some(mean), Some(scatter)) = (
            word(bytes, 0),
            word(bytes, 4),
            word(bytes, 8),
            word(bytes, 12),
        ) else {
            return Cell::default();
        };
        let (mean, scatter) = (f32::from_bits(mean), f32::from_bits(scatter));
        if !mean.is_finite()
            || !(0.0..=1.0).contains(&mean)
            || !scatter.is_finite()
            || scatter < 0.0
        {
            return Cell::default();
        }
        Cell {
            seed_days,
            readings,
            mean,
            scatter,
        }
    }

    /// The cell's sixteen bytes.
    #[must_use]
    pub fn bytes(&self) -> [u8; CELL] {
        let mut out = [0u8; CELL];
        out[..4].copy_from_slice(&self.seed_days.to_le_bytes());
        out[4..8].copy_from_slice(&self.readings.to_le_bytes());
        out[8..12].copy_from_slice(&self.mean.to_le_bytes());
        out[12..].copy_from_slice(&self.scatter.to_le_bytes());
        out
    }
}

fn spread_cap(sigma: f64) -> f64 {
    if sigma.is_finite() {
        sigma.clamp(0.0, 0.5)
    } else {
        0.0
    }
}

/// A cell with one more day's reading folded in. A cell not written yet
/// first takes the history: `seed_days` days with the five-year spread
/// `seed_sigma`. A reading outside 0..1 or not a number changes nothing, and
/// a cell at [`MAX_READINGS`] takes no more.
#[must_use]
pub fn fold(cell: Cell, x: f64, seed_sigma: f64, seed_days: u32) -> Cell {
    if !x.is_finite() || !(0.0..=1.0).contains(&x) {
        return cell;
    }
    let mut c = cell;
    if c.seed_days == 0 && c.readings == 0 {
        let s = spread_cap(seed_sigma);
        c = Cell {
            seed_days,
            readings: 0,
            mean: 0.0,
            scatter: (s * s * f64::from(seed_days)) as f32,
        };
    }
    if c.readings >= MAX_READINGS {
        return c;
    }
    let n = f64::from(c.readings + 1);
    let before = f64::from(c.mean);
    let after = before + (x - before) / n;
    c.readings += 1;
    c.mean = after.clamp(0.0, 1.0) as f32;
    c.scatter = (f64::from(c.scatter) + (x - before) * (x - after)).max(0.0) as f32;
    c
}

/// The spread a cell gives, 0..0.5, with the readings still in table two
/// counted as if folded in: `sqrt(scatter / (history days + readings))`. A
/// cell never written, with nothing recent, is the five-year spread itself.
#[must_use]
pub fn sigma(cell: Cell, seed_sigma: f64, seed_days: u32, recent: &[f64]) -> f64 {
    let c = recent
        .iter()
        .fold(cell, |c, x| fold(c, *x, seed_sigma, seed_days));
    if c.seed_days == 0 && c.readings == 0 {
        return spread_cap(seed_sigma);
    }
    let total = f64::from(c.seed_days) + f64::from(c.readings);
    spread_cap((f64::from(c.scatter) / total).sqrt())
}

/// A day's reading as one byte of table two: 0 is "no reading", 1..=255 the
/// score in steps of 1/254.
#[must_use]
pub fn slot_byte(x: f64) -> u8 {
    1 + (x.clamp(0.0, 1.0) * 254.0).round() as u8
}

/// The score a slot byte stands for; `None` for an empty slot.
#[must_use]
pub fn slot_score(byte: u8) -> Option<f64> {
    (byte > 0).then(|| f64::from(byte - 1) / 254.0)
}

/// A reading that has left table two and is owed to table one.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Dropped {
    /// The day it was taken.
    pub day: i64,
    pub column: usize,
    pub x: f64,
}

/// What one reading did to a ZIP's thirty days.
#[derive(Clone, Debug, PartialEq)]
pub struct Noted {
    /// The readings that are now thirty-one days old or more.
    pub dropped: Vec<Dropped>,
    /// Whether this is the family's first reading of the day.
    pub fresh: bool,
}

/// The newest day at or before `last` that lands in `slot`.
fn slot_day(last: i64, slot: usize) -> i64 {
    last - (last - slot as i64).rem_euclid(DAYS as i64)
}

fn ring_last(ring: &[u8], families: usize) -> Option<i64> {
    (families > 0 && ring.len() == 4 + DAYS * families)
        .then(|| i64::from(word(ring, 0).unwrap_or(0)))
}

/// Files one reading of a family's score under `day` in a ZIP's thirty days
/// (`ring`, one row of table two, changed in place). The day's slot keeps
/// the highest reading. Days that have aged out are emptied and handed back
/// to be folded into table one.
///
/// `None`, and nothing changed, when the reading cannot be filed: a row of
/// the wrong length, no such family, a score outside 0..1, a day before the
/// row's newest (a clock set back), or a day that is not one.
#[must_use]
pub fn note(ring: &mut [u8], families: usize, day: i64, column: usize, x: f64) -> Option<Noted> {
    let last = ring_last(ring, families)?;
    let stamp = u32::try_from(day).ok().filter(|d| *d > 0)?;
    if column >= families || !x.is_finite() || !(0.0..=1.0).contains(&x) || day < last {
        return None;
    }
    let mut dropped = Vec::new();
    for slot in 0..DAYS {
        let taken = slot_day(last, slot);
        // A row never written has no days; whatever it holds is not a reading.
        let aged = last == 0 || taken + DAYS as i64 <= day;
        if !aged {
            continue;
        }
        for c in 0..families {
            let at = 4 + slot * families + c;
            if let (true, Some(x)) = (last != 0, slot_score(ring[at])) {
                dropped.push(Dropped {
                    day: taken,
                    column: c,
                    x,
                });
            }
            ring[at] = 0;
        }
    }
    ring[..4].copy_from_slice(&stamp.to_le_bytes());
    let at = 4 + (day.rem_euclid(DAYS as i64) as usize) * families + column;
    let fresh = ring[at] == 0;
    ring[at] = ring[at].max(slot_byte(x));
    Some(Noted { dropped, fresh })
}

/// A family's readings from the thirty days up to `day`, without changing
/// the row: the ones not yet aged out and not after `day`.
#[must_use]
pub fn recent(ring: &[u8], families: usize, day: i64, column: usize) -> Vec<f64> {
    let Some(last) = ring_last(ring, families) else {
        return Vec::new();
    };
    if last == 0 || column >= families {
        return Vec::new();
    }
    (0..DAYS)
        .filter_map(|slot| {
            let taken = slot_day(last, slot);
            (taken <= day && taken + DAYS as i64 > day)
                .then(|| slot_score(ring[4 + slot * families + column]))
                .flatten()
        })
        .collect()
}
