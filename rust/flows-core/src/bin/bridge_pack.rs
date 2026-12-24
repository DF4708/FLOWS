// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! `bridge_pack` — turns the National Bridge Inventory state files (FHWA, a
//! US government work; `https://www.fhwa.dot.gov/bridge/nbi/ascii.cfm`, the
//! delimited `XX25.txt` files) into the packed, read-only `bridges.fbr` the
//! app maps. Never ships on-device. Pure std.
//!
//! ```text
//! bridge_pack <folder of state files> <out.fbr>
//! ```
//!
//! Keeps only the bridges that could stop some vehicle
//! (`flows_core::bridges::Bridge::matters`), packs them, then reads the file
//! back and checks it opens, so a bad write never leaves a table behind.

use flows_core::bridges::{self, Bridge};
use std::process::ExitCode;

/// The columns read, by the name on the file's first line.
const COLUMNS: [&str; 12] = [
    "RECORD_TYPE_005A",
    "ROUTE_PREFIX_005B",
    "ROUTE_NUMBER_005D",
    "FEATURES_DESC_006A",
    "LAT_016",
    "LONG_017",
    "OPEN_CLOSED_POSTED_041",
    "SERVICE_ON_042A",
    "VERT_CLR_OVER_MT_053",
    "VERT_CLR_UND_REF_054A",
    "VERT_CLR_UND_054B",
    "OPERATING_RATING_064",
];
const INVENTORY: &str = "INVENTORY_RATING_066";

/// Splits one line: commas between fields, text fields in single quotes. A
/// quote closes its field only before a comma or the line's end, so an
/// apostrophe inside a name stays in the name.
fn fields(line: &str) -> Vec<String> {
    let b = line.as_bytes();
    let mut out = Vec::new();
    let mut at = 0;
    loop {
        if b.get(at) == Some(&b'\'') {
            let mut end = at + 1;
            while end < b.len() && !(b[end] == b'\'' && (end + 1 == b.len() || b[end + 1] == b','))
            {
                end += 1;
            }
            out.push(String::from_utf8_lossy(&b[(at + 1).min(end)..end.min(b.len())]).into_owned());
            at = end + 1;
        } else {
            let end = b[at.min(b.len())..]
                .iter()
                .position(|c| *c == b',')
                .map_or(b.len(), |p| at + p);
            out.push(String::from_utf8_lossy(&b[at.min(end)..end]).into_owned());
            at = end;
        }
        if at >= b.len() {
            break;
        }
        at += 1; // the comma
        if at == b.len() {
            out.push(String::new());
            break;
        }
    }
    out
}

/// Degrees from the file's packed degrees, minutes, seconds and hundredths.
fn degrees(text: &str, degree_digits: usize) -> Option<f64> {
    let t = text.trim();
    if t.len() != degree_digits + 6 || !t.bytes().all(|c| c.is_ascii_digit()) {
        return None;
    }
    let d: f64 = t[..degree_digits].parse().ok()?;
    let m: f64 = t[degree_digits..degree_digits + 2].parse().ok()?;
    let s: f64 = t[degree_digits + 2..].parse::<f64>().ok()? / 100.0;
    (m < 60.0 && s < 60.0).then_some(d + m / 60.0 + s / 3600.0)
}

/// A clearance in centimetres: 0 for "no limit" (99.99 and up), `UNKNOWN`
/// for a blank or a zero.
fn clearance_cm(text: &str) -> u16 {
    match text.trim().parse::<f64>() {
        Ok(m) if m >= 99.0 => 0,
        Ok(m) if m > 0.0 => {
            #[allow(clippy::cast_possible_truncation, clippy::cast_sign_loss)]
            let cm = (m * 100.0).round() as u16;
            cm
        }
        _ => bridges::UNKNOWN,
    }
}

/// A rating in tenths of a metric ton; `UNKNOWN` for a blank, a zero or a
/// number no bridge has.
fn rating_dt(text: &str) -> u16 {
    match text.trim().parse::<f64>() {
        Ok(t) if t > 0.0 && t < 900.0 => {
            #[allow(clippy::cast_possible_truncation, clippy::cast_sign_loss)]
            let dt = (t * 10.0).round() as u16;
            dt
        }
        _ => bridges::UNKNOWN,
    }
}

struct Tally {
    rows: usize,
    kept: usize,
    no_place: usize,
}

fn read_state(
    path: &std::path::Path,
    out: &mut Vec<Bridge>,
    tally: &mut Tally,
) -> Result<(), String> {
    let raw = std::fs::read(path).map_err(|e| format!("read {}: {e}", path.display()))?;
    let text = String::from_utf8_lossy(&raw);
    let mut lines = text.lines();
    let head = fields(lines.next().ok_or("an empty file")?);
    let find = |name: &str| -> Result<usize, String> {
        head.iter()
            .position(|h| h.trim() == name)
            .ok_or_else(|| format!("{}: no column {name}", path.display()))
    };
    let mut col = [0usize; 12];
    for (slot, name) in col.iter_mut().zip(COLUMNS) {
        *slot = find(name)?;
    }
    let inventory = find(INVENTORY)?;
    for line in lines {
        if line.trim().is_empty() {
            continue;
        }
        let f = fields(line);
        let get = |i: usize| f.get(i).map_or("", String::as_str).trim();
        // Only the record for the road ON the bridge carries the numbers.
        if get(col[0]) != "1" {
            continue;
        }
        tally.rows += 1;
        let place = degrees(get(col[4]), 2).zip(degrees(get(col[5]), 3));
        let Some((lat, west)) =
            place.filter(|(lat, west)| *lat > 10.0 && *lat < 75.0 && *west > 60.0 && *west < 180.0)
        else {
            tally.no_place += 1;
            continue;
        };
        // The file counts longitude westward.
        let lon = -west;
        // 1, 5, 6, 7, 8: a road for cars is on the bridge.
        let carries_road = matches!(get(col[7]), "1" | "4" | "5" | "6" | "7" | "8");
        if !carries_road {
            continue;
        }
        let status = get(col[6]);
        let mut flags = 0u8;
        if status == "K" {
            flags |= bridges::FLAG_CLOSED;
        }
        if matches!(status, "P" | "R" | "B" | "D" | "E") {
            flags |= bridges::FLAG_POSTED;
        }
        let beneath = get(col[9]) == "H";
        if beneath {
            flags |= bridges::FLAG_ROAD_BENEATH;
        }
        // 4 and 5: a county highway or a city street is on the bridge.
        if matches!(get(col[1]), "4" | "5") {
            flags |= bridges::FLAG_LOCAL_ON;
        }
        // Interstate, US and state numbers only: the rest repeat by county.
        // Some states add a letter ("0076A"): the digits are the number.
        let on_num = if matches!(get(col[1]), "1" | "2" | "3") {
            let digits: String = get(col[2])
                .chars()
                .take_while(char::is_ascii_digit)
                .collect();
            digits.parse::<u16>().unwrap_or(0)
        } else {
            0
        };
        let unders = if beneath {
            bridges::feature_road_numbers(get(col[3]))
        } else {
            [0, 0]
        };
        let under_num = u16::try_from(unders[0]).unwrap_or(0);
        let under_num2 = u16::try_from(unders[1]).unwrap_or(0);
        let deck = get(col[8]);
        let bridge = Bridge {
            lat_e6: bridges::scaled(lat)?,
            lon_e6: bridges::scaled(lon)?,
            // A blank deck clearance on an open deck is the common case, and
            // the file writes it as 99.99; a true blank stays unknown.
            deck_cm: clearance_cm(deck),
            under_cm: if beneath {
                clearance_cm(get(col[10]))
            } else {
                0
            },
            inv_dt: rating_dt(get(inventory)),
            opr_dt: rating_dt(get(col[11])),
            on_num,
            under_num,
            flags,
            under_num2,
        };
        if bridge.matters() {
            tally.kept += 1;
            out.push(bridge);
        }
    }
    Ok(())
}

fn run(src: &str, dst: &str) -> Result<(Tally, usize, usize), String> {
    let mut files: Vec<std::path::PathBuf> = std::fs::read_dir(src)
        .map_err(|e| format!("read {src}: {e}"))?
        .filter_map(Result::ok)
        .map(|e| e.path())
        .filter(|p| p.extension().is_some_and(|x| x == "txt"))
        .collect();
    files.sort();
    if files.is_empty() {
        return Err("no state files in the folder".to_string());
    }
    let mut all: Vec<Bridge> = Vec::new();
    let mut tally = Tally {
        rows: 0,
        kept: 0,
        no_place: 0,
    };
    for path in &files {
        read_state(path, &mut all, &mut tally)?;
    }
    let packed = bridges::pack(&all)?;
    std::fs::write(dst, &packed).map_err(|e| format!("write {dst}: {e}"))?;
    let back = std::fs::read(dst).map_err(|e| format!("read back {dst}: {e}"))?;
    let opened = bridges::Table::open(&back).map(|t| t.len());
    if back != packed || opened != Some(all.len()) {
        return Err("the file written does not read back".to_string());
    }
    Ok((tally, files.len(), packed.len()))
}

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().collect();
    let [_, src, dst] = args.as_slice() else {
        eprintln!("usage: bridge_pack <folder of state files> <out.fbr>");
        return ExitCode::from(2);
    };
    match run(src, dst) {
        Ok((t, files, bytes)) => {
            println!(
                "bridge_pack: wrote {dst} ({files} files, {} bridges read, {} kept, {} with no place, {bytes} bytes)",
                t.rows, t.kept, t.no_place
            );
            ExitCode::SUCCESS
        }
        Err(e) => {
            eprintln!("bridge_pack: {e}");
            ExitCode::FAILURE
        }
    }
}
