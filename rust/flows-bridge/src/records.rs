// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! Swift boundary for `flows_core::records`: the records file on the device,
//! its two lookup tables per ZIP.
//!
//! This side owns the file. Every read and write is a few bytes at an offset
//! worked out from the ZIP's row, so nothing walks the table. The file is
//! made once, at its full fixed size, from the shipped five-year table, and
//! never grows. A file that is not the one this seed gives (another app
//! version's ZIP list, a cut-short file) is made again.
//!
//! The seed (`history_spread.bin`, mapped by Swift) is lent on every call; it
//! is never empty, so nothing hands Rust an empty buffer.

use crate::contain;
use flows_core::records as rc;
use flows_core::risk_spread::{family_column, zip_row, YearTable};
use std::fs::{File, OpenOptions};
use std::io::Write;
use std::os::unix::fs::FileExt;
use std::path::Path;
use std::sync::Mutex;

#[swift_bridge::bridge]
mod ffi {
    extern "Rust" {
        type FlowsRecords;
        fn flows_records_open(path: &str, seed: &[u8]) -> Option<FlowsRecords>;
        fn note(
            self: &FlowsRecords,
            seed: &[u8],
            zip: &str,
            family: &str,
            day: i64,
            score: f64,
        ) -> bool;
        fn sigma(self: &FlowsRecords, seed: &[u8], zip: &str, family: &str, day: i64) -> f64;
        fn readings(self: &FlowsRecords) -> i64;
    }
}

/// The open records file behind Swift's `RiskRecords`.
pub struct FlowsRecords {
    file: File,
    layout: rc::Layout,
    /// One writer at a time: a reading is a read, a change and a write.
    lock: Mutex<()>,
}

/// Opens the records file at `path`, making it from the seed when it is
/// missing or is not this seed's file. `None` when the seed does not read or
/// the file cannot be made.
pub fn flows_records_open(path: &str, seed: &[u8]) -> Option<FlowsRecords> {
    contain(None, || open(Path::new(path), seed))
}

fn open(path: &Path, seed: &[u8]) -> Option<FlowsRecords> {
    let fresh = rc::head(seed)?;
    let layout = rc::layout(&fresh)?;
    let file = match existing(path, &fresh, layout) {
        Some(file) => file,
        None => create(path, &fresh, layout)?,
    };
    Some(FlowsRecords {
        file,
        layout,
        lock: Mutex::new(()),
    })
}

fn existing(path: &Path, fresh: &[u8], layout: rc::Layout) -> Option<File> {
    let file = OpenOptions::new().read(true).write(true).open(path).ok()?;
    if file.metadata().ok()?.len() != layout.file_len() {
        return None;
    }
    let mut found = vec![0u8; fresh.len()];
    file.read_exact_at(&mut found, 0).ok()?;
    rc::same_head(&found, fresh).then_some(file)
}

/// Writes the lead to a side file, stretches it to the full size (the rest
/// reads as zeros and takes no room until written) and moves it into place,
/// so a half-made file is never opened as the records.
fn create(path: &Path, fresh: &[u8], layout: rc::Layout) -> Option<File> {
    let mut side = path.as_os_str().to_owned();
    side.push(".new");
    let side = Path::new(&side);
    let mut file = File::create(side).ok()?;
    file.write_all(fresh).ok()?;
    file.set_len(layout.file_len()).ok()?;
    file.sync_all().ok()?;
    drop(file);
    std::fs::rename(side, path).ok()?;
    OpenOptions::new().read(true).write(true).open(path).ok()
}

/// A ZIP's row, a family's column and the seed, checked against this file.
struct Place<'a> {
    seed: YearTable<'a>,
    row: usize,
    column: usize,
}

impl FlowsRecords {
    fn place<'a>(&self, seed: &'a [u8], zip: &str, family: &str) -> Option<Place<'a>> {
        let seed = YearTable::read(seed)?;
        if seed.zips != self.layout.zips
            || seed.families != self.layout.families
            || seed.seasons != self.layout.seasons
        {
            return None;
        }
        let row = zip_row(seed.index, zip)?;
        let column = family_column(seed.names, family)?;
        Some(Place { seed, row, column })
    }

    fn season(&self, day: i64) -> usize {
        rc::season_of_day(day).min(self.layout.seasons - 1)
    }

    fn ring(&self, row: usize) -> Option<(u64, Vec<u8>)> {
        let at = self.layout.ring_at(row)?;
        let mut ring = vec![0u8; self.layout.ring_len()];
        self.file.read_exact_at(&mut ring, at).ok()?;
        Some((at, ring))
    }

    fn cell(&self, row: usize, season: usize, column: usize) -> Option<(u64, rc::Cell)> {
        let at = self.layout.cell_at(row, season, column)?;
        let mut bytes = [0u8; rc::CELL];
        self.file.read_exact_at(&mut bytes, at).ok()?;
        Some((at, rc::Cell::read(&bytes)))
    }

    fn counter(&self) -> Option<u64> {
        let mut bytes = [0u8; 8];
        self.file.read_exact_at(&mut bytes, rc::READINGS_AT).ok()?;
        Some(u64::from_le_bytes(bytes))
    }

    fn note_in(&self, seed: &[u8], zip: &str, family: &str, day: i64, score: f64) -> Option<()> {
        let place = self.place(seed, zip, family)?;
        let _one = self.lock.lock().unwrap_or_else(|held| held.into_inner());
        let (at, mut ring) = self.ring(place.row)?;
        let noted = rc::note(&mut ring, self.layout.families, day, place.column, score)?;
        // The thirty days first: were the app to stop between the two writes,
        // an aged-out day would be lost, never counted twice.
        self.file.write_all_at(&ring, at).ok()?;
        for gone in &noted.dropped {
            let season = self.season(gone.day);
            let (cell_at, cell) = self.cell(place.row, season, gone.column)?;
            let seed_sigma = place
                .seed
                .sigma_at(place.row, season, gone.column)
                .unwrap_or(0.0);
            let cell = rc::fold(cell, gone.x, seed_sigma, self.layout.seed_days);
            self.file.write_all_at(&cell.bytes(), cell_at).ok()?;
        }
        if noted.fresh {
            let count = self.counter()?.saturating_add(1);
            self.file
                .write_all_at(&count.to_le_bytes(), rc::READINGS_AT)
                .ok()?;
        }
        Some(())
    }

    fn sigma_in(&self, seed: &[u8], zip: &str, family: &str, day: i64) -> Option<f64> {
        let place = self.place(seed, zip, family)?;
        let season = self.season(day);
        let seed_sigma = place.seed.sigma_at(place.row, season, place.column)?;
        let _one = self.lock.lock().unwrap_or_else(|held| held.into_inner());
        let (_, ring) = self.ring(place.row)?;
        let (_, cell) = self.cell(place.row, season, place.column)?;
        let recent = rc::recent(&ring, self.layout.families, day, place.column);
        Some(rc::sigma(cell, seed_sigma, self.layout.seed_days, &recent))
    }

    /// Files one reading of a family's score (0..1) for a ZIP under `day`
    /// (whole days since 1970). False when it was not kept: a ZIP or family
    /// the records do not hold, a score that is not one, a clock set back.
    pub fn note(&self, seed: &[u8], zip: &str, family: &str, day: i64, score: f64) -> bool {
        contain(false, || {
            self.note_in(seed, zip, family, day, score).is_some()
        })
    }

    /// The spread of a family's score for a ZIP in the day's season, 0..0.5:
    /// the five years, the days folded in since, and the last thirty days.
    /// -1 when the records hold no such ZIP or family.
    pub fn sigma(&self, seed: &[u8], zip: &str, family: &str, day: i64) -> f64 {
        contain(-1.0, || {
            self.sigma_in(seed, zip, family, day).unwrap_or(-1.0)
        })
    }

    /// How many day readings the file has taken; -1 when it cannot be read.
    pub fn readings(&self) -> i64 {
        contain(-1, || {
            self.counter()
                .and_then(|n| i64::try_from(n).ok())
                .unwrap_or(-1)
        })
    }
}
