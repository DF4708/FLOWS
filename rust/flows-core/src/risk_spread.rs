// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! How much a place's risk score moves around (owner, 2026-11-17: the risk
//! card shows "47% | σ2%").
//!
//! The spread starts from the records: the 20-year climatology gives a score
//! for each week of the year, and the standard deviation of those scores over
//! the weeks around now is how much the risk here moves in this season. That
//! is the default. The last five years then say how much each season moved
//! from year to year ([`YearTable`]), and the readings the device takes are
//! kept in the two records tables (`records`).
//!
//! Scores are 0..1 throughout; the card shows them times 100.

/// Weeks on each side of now that count as "this season".
pub const SEASON_HALF_WEEKS: i64 = 6;

/// The standard deviation of the weekly scores within [`SEASON_HALF_WEEKS`]
/// of `week`, wrapping at the year's end. 0 for an empty year; a score that
/// is not a number is left out.
#[must_use]
pub fn seasonal_sigma(weekly: &[f64], week: i64) -> f64 {
    let n = weekly.len() as i64;
    if n == 0 {
        return 0.0;
    }
    let half = SEASON_HALF_WEEKS.min((n - 1) / 2);
    let mut count = 0.0;
    let mut sum = 0.0;
    let mut sum_sq = 0.0;
    for d in -half..=half {
        let x = weekly[(week + d).rem_euclid(n) as usize];
        if x.is_finite() {
            count += 1.0;
            sum += x;
            sum_sq += x * x;
        }
    }
    if count < 1.0 {
        return 0.0;
    }
    let mean = sum / count;
    (sum_sq / count - mean * mean).max(0.0).sqrt()
}

/// The family in the twenty-year records that stands in for a hazard the
/// records do not keep under its own name: rain rides the same wet weeks as
/// the rain-driven flood family, a tornado comes with the storm family, ice
/// with the winter one. Empty for a hazard with no stand-in; its card then
/// shows the spread only once the device has readings of its own.
#[must_use]
pub fn stand_in_family(kind_name: &str) -> &'static str {
    match kind_name {
        "Rain chance" => "qpf_flood",
        "Tornado" => "convective",
        "Ice" => "winter",
        _ => "",
    }
}

/// The five-year table's lead bytes and the step of its stored spreads.
const YEAR_MAGIC: &[u8; 4] = b"FLHS";
const YEAR_STEP: f64 = 500.0;

/// The shipped five-year table `history_spread.bin`, read in place:
///
/// `"FLHS" | u32 version=1 | u32 zips | u32 seasons | u32 families | u32 years
/// | per family: u8 length + name | zips × 5 ZIP bytes, ascending
/// | zips × seasons × families u8` (a spread times 500; little-endian).
#[derive(Clone, Copy, Debug)]
pub struct YearTable<'a> {
    pub zips: usize,
    pub seasons: usize,
    pub families: usize,
    pub years: usize,
    /// Per family: one length byte, then the name.
    pub names: &'a [u8],
    /// Five bytes a ZIP, ascending.
    pub index: &'a [u8],
    body: &'a [u8],
}

impl<'a> YearTable<'a> {
    /// The table's parts; `None` when it does not read.
    #[must_use]
    pub fn read(table: &'a [u8]) -> Option<YearTable<'a>> {
        let word = |at: usize| {
            let b = table.get(at..at.checked_add(4)?)?;
            Some(u32::from_le_bytes([b[0], b[1], b[2], b[3]]) as usize)
        };
        if table.get(..4)? != YEAR_MAGIC || word(4)? != 1 {
            return None;
        }
        let (zips, seasons, families, years) = (word(8)?, word(12)?, word(16)?, word(20)?);
        if seasons == 0 || families == 0 || families > 64 || seasons > 64 {
            return None;
        }
        let mut at = 24usize;
        for _ in 0..families {
            at += 1 + usize::from(*table.get(at)?);
        }
        let names = table.get(24..at)?;
        let index = table.get(at..at.checked_add(zips.checked_mul(5)?)?)?;
        let cells = zips.checked_mul(seasons.checked_mul(families)?)?;
        let body_at = at + index.len();
        let body = table.get(body_at..body_at.checked_add(cells)?)?;
        Some(YearTable {
            zips,
            seasons,
            families,
            years,
            names,
            index,
            body,
        })
    }

    /// The spread kept for a ZIP's row, season and family column, 0..0.5.
    #[must_use]
    pub fn sigma_at(&self, row: usize, season: usize, column: usize) -> Option<f64> {
        if row >= self.zips || season >= self.seasons || column >= self.families {
            return None;
        }
        let byte = *self
            .body
            .get((row * self.seasons + season) * self.families + column)?;
        Some((f64::from(byte) / YEAR_STEP).min(0.5))
    }
}

/// The column of a family in a names block (per family: one length byte,
/// then the name); the first one of that name.
#[must_use]
pub fn family_column(names: &[u8], family: &str) -> Option<usize> {
    let mut at = 0usize;
    let mut column = 0usize;
    while at < names.len() {
        let len = usize::from(names[at]);
        if names.get(at + 1..at + 1 + len)? == family.as_bytes() {
            return Some(column);
        }
        at += 1 + len;
        column += 1;
    }
    None
}

/// The row of a ZIP in an index of five bytes a ZIP, ascending.
#[must_use]
pub fn zip_row(index: &[u8], zip: &str) -> Option<usize> {
    let want = zip.as_bytes();
    if want.len() != 5 {
        return None;
    }
    let (mut lo, mut hi) = (0usize, index.len() / 5);
    while lo < hi {
        let mid = lo + (hi - lo) / 2;
        match index[mid * 5..mid * 5 + 5].cmp(want) {
            std::cmp::Ordering::Less => lo = mid + 1,
            std::cmp::Ordering::Greater => hi = mid,
            std::cmp::Ordering::Equal => return Some(mid),
        }
    }
    None
}

/// How much this ZIP's score for one hazard family has moved from year to
/// year in this season, 0..0.5 (owner, 2026-11-17: the starting spread comes
/// from the last five years of records, and only the spread is kept, not the
/// years). `table` is the shipped file `history_spread.bin` ([`YearTable`]).
///
/// `None` when the table does not read, or keeps no such ZIP or family: the
/// caller then falls back to the season's own spread. A ZIP the table keeps
/// with a 0 is a real "it did not move".
#[must_use]
pub fn year_sigma(table: &[u8], zip: &str, family: &str, week: i64) -> Option<f64> {
    let t = YearTable::read(table)?;
    let column = family_column(t.names, family);
    let row = zip_row(t.index, zip)?;
    let season = usize::try_from(week.rem_euclid(52) / 13)
        .ok()?
        .min(t.seasons - 1);
    t.sigma_at(row, season, column?)
}
