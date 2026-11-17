// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! recreation-table — the federal campgrounds and visitor centers, from the
//! Recreation Information Database, as the small table the app bundles
//! (`apple/FLOWS/Resources/federal_recreation.tsv`).
//!
//! WHY: the Rest button splits into Visitor Centers and Campgrounds (owner,
//! 2026-11-17), and a campground whose sites list showers is a shower for a
//! camper. The federal list is known at once on the phone, with no key and
//! no call, so those rows show before the map answers.
//!
//! SOURCE: RIDB, <https://ridb.recreation.gov>, the daily full export
//! (`RIDBFullExport_V1_CSV.zip`, no key). The owner accepted the RIDB access
//! agreement on 2026-11-17: the source is named in the app, nothing implies
//! the government endorses FLOWS, and the data is offered as it is.
//!
//! Inputs (the unpacked export):
//!   Facilities_API_v1.csv          every facility, with its type and place
//!   Campsites_API_v1.csv           campsite → facility
//!   CampsiteAttributes_API_v1.csv  what each campsite offers
//!   RecAreas_API_v1.csv            the park a facility sits in
//!
//! Usage: recreation-table <dir with the CSVs> <YYYY-MM-DD of the export> <out.tsv>

#![forbid(unsafe_code)]

use std::collections::{BTreeMap, HashMap, HashSet};
use std::env;
use std::fs;
use std::path::Path;
use std::process;

/// Every record of a CSV file. A quoted field can hold commas, doubled
/// quotes and line breaks (the facility descriptions are pages of HTML), so
/// the file is read as one text, not line by line.
fn records(path: &Path) -> Result<Vec<Vec<String>>, String> {
    let text =
        fs::read_to_string(path).map_err(|e| format!("cannot read {}: {e}", path.display()))?;
    let text = text.trim_start_matches('\u{feff}');
    let mut out = Vec::new();
    let mut row: Vec<String> = Vec::new();
    let mut cur = String::new();
    let mut in_quotes = false;
    let mut chars = text.chars().peekable();
    while let Some(c) = chars.next() {
        if in_quotes {
            match c {
                '"' if chars.peek() == Some(&'"') => {
                    cur.push('"');
                    chars.next();
                }
                '"' => in_quotes = false,
                _ => cur.push(c),
            }
            continue;
        }
        match c {
            '"' => in_quotes = true,
            ',' => row.push(std::mem::take(&mut cur)),
            '\n' => {
                row.push(std::mem::take(&mut cur));
                out.push(std::mem::take(&mut row));
            }
            '\r' => {}
            _ => cur.push(c),
        }
    }
    if !cur.is_empty() || !row.is_empty() {
        row.push(cur);
        out.push(row);
    }
    Ok(out)
}

/// Header name → column number, and the rows under the header.
type Table = (HashMap<String, usize>, Vec<Vec<String>>);

/// A file's rows as header name → column number, and the rows under it.
fn table(dir: &Path, name: &str) -> Result<Table, String> {
    let mut rows = records(&dir.join(name))?;
    if rows.is_empty() {
        return Err(format!("{name} is empty"));
    }
    let header = rows
        .remove(0)
        .into_iter()
        .enumerate()
        .map(|(i, h)| (h.trim().to_ascii_lowercase(), i))
        .collect();
    Ok((header, rows))
}

fn column(header: &HashMap<String, usize>, file: &str, name: &str) -> Result<usize, String> {
    header
        .get(&name.to_ascii_lowercase())
        .copied()
        .ok_or(format!("{file} has no {name} column"))
}

fn field(row: &[String], at: usize) -> &str {
    row.get(at).map_or("", |s| s.trim())
}

/// The campsite attributes that mean a shower a camper can use. "Shower/Bath
/// Type" is left out: it describes the bathroom inside a cabin.
fn is_shower_attribute(name: &str) -> bool {
    matches!(
        name.trim().to_ascii_uppercase().as_str(),
        "SHOWERS"
            | "ACCESSIBLE SHOWERS"
            | "SHOWERS (SEASONAL)"
            | "COIN SHOWERS"
            | "OUTDOOR SHOWERS"
    )
}

/// Words that stay in capitals in a name written all in capitals.
const KEPT_UPPER: [&str; 12] = [
    "RV", "OHV", "ATV", "NF", "NP", "NRA", "BLM", "USFS", "II", "III", "IV", "KOA",
];
/// Words that go lower case inside such a name.
const SMALL: [&str; 9] = ["of", "the", "and", "at", "in", "on", "for", "to", "a"];

/// "BLACK CANYON CAMPGROUND" → "Black Canyon Campground". A name that
/// already has lower-case letters is left as it was written.
fn tidy_name(name: &str) -> String {
    let name = name.split_whitespace().collect::<Vec<_>>().join(" ");
    if name.chars().any(char::is_lowercase) {
        return name;
    }
    name.split(' ')
        .enumerate()
        .map(|(i, word)| {
            if KEPT_UPPER.contains(&word) {
                return word.to_string();
            }
            let lower = word.to_lowercase();
            if i > 0 && SMALL.contains(&lower.as_str()) {
                return lower;
            }
            // Each part after a break ("-", "/", "(", ".") starts with a capital.
            let mut out = String::with_capacity(lower.len());
            let mut start = true;
            for c in lower.chars() {
                if start && c.is_alphabetic() {
                    out.extend(c.to_uppercase());
                    start = false;
                } else {
                    out.push(c);
                    if !c.is_alphanumeric() && c != '\'' {
                        start = true;
                    }
                }
            }
            out
        })
        .collect::<Vec<_>>()
        .join(" ")
}

/// A facility of the plain "Facility" type whose name says it is a visitor
/// center (the type "Visitor Center" is used for under half of them).
fn named_visitor_center(name: &str) -> bool {
    let lower = name.to_lowercase();
    [
        "visitor center",
        "visitors center",
        "visitor centre",
        "welcome center",
        "information center",
        "interpretive center",
        "visitor contact station",
    ]
    .iter()
    .any(|w| lower.contains(w))
}

/// A name that says only what the place is: the park's name is added, so
/// the row reads "Visitor Center, Badlands National Park".
fn is_bare(name: &str) -> bool {
    matches!(
        name.to_lowercase().as_str(),
        "visitor center"
            | "visitors center"
            | "welcome center"
            | "information center"
            | "interpretive center"
            | "education center"
            | "campground"
    )
}

struct Place {
    kind: char,
    showers: bool,
    lat: f64,
    lon: f64,
    name: String,
}

fn run(dir: &Path, day: &str, output: &str) -> Result<(), String> {
    // Campsites that list a shower, then the facilities they belong to.
    let (head, rows) = table(dir, "CampsiteAttributes_API_v1.csv")?;
    let name_at = column(&head, "CampsiteAttributes", "AttributeName")?;
    let entity_at = column(&head, "CampsiteAttributes", "EntityID")?;
    let shower_sites: HashSet<String> = rows
        .iter()
        .filter(|r| is_shower_attribute(field(r, name_at)))
        .map(|r| field(r, entity_at).to_string())
        .collect();
    let (head, rows) = table(dir, "Campsites_API_v1.csv")?;
    let site_at = column(&head, "Campsites", "CampsiteID")?;
    let facility_at = column(&head, "Campsites", "FacilityID")?;
    let shower_facilities: HashSet<String> = rows
        .iter()
        .filter(|r| shower_sites.contains(field(r, site_at)))
        .map(|r| field(r, facility_at).to_string())
        .collect();

    let (head, rows) = table(dir, "RecAreas_API_v1.csv")?;
    let area_at = column(&head, "RecAreas", "RecAreaID")?;
    let area_name_at = column(&head, "RecAreas", "RecAreaName")?;
    let areas: HashMap<String, String> = rows
        .iter()
        .map(|r| {
            (
                field(r, area_at).to_string(),
                tidy_name(field(r, area_name_at)),
            )
        })
        .filter(|(_, name)| !name.is_empty())
        .collect();

    let (head, rows) = table(dir, "Facilities_API_v1.csv")?;
    let parent_at = column(&head, "Facilities", "ParentRecAreaID")?;
    let id_at = column(&head, "Facilities", "FacilityID")?;
    let fname_at = column(&head, "Facilities", "FacilityName")?;
    let type_at = column(&head, "Facilities", "FacilityTypeDescription")?;
    let lon_at = column(&head, "Facilities", "FacilityLongitude")?;
    let lat_at = column(&head, "Facilities", "FacilityLatitude")?;
    let enabled_at = column(&head, "Facilities", "Enabled")?;

    // Sorted by place then name, so two builds of one export are the same bytes.
    let mut places: BTreeMap<(i64, i64, String), Place> = BTreeMap::new();
    for row in &rows {
        if field(row, enabled_at) != "true" {
            continue;
        }
        let mut name = tidy_name(field(row, fname_at));
        if is_bare(&name) {
            if let Some(area) = areas.get(field(row, parent_at)) {
                name = format!("{name}, {area}");
            }
        }
        let kind = match field(row, type_at) {
            "Campground" => 'C',
            "Visitor Center" => 'V',
            "Facility" if named_visitor_center(&name) => 'V',
            _ => continue,
        };
        let (Ok(lat), Ok(lon)) = (
            field(row, lat_at).parse::<f64>(),
            field(row, lon_at).parse::<f64>(),
        ) else {
            continue;
        };
        // A row with no position is filed at 0, 0.
        if name.is_empty()
            || !lat.is_finite()
            || !lon.is_finite()
            || lat.abs() > 90.0
            || lon.abs() > 180.0
            || (lat.abs() < 0.01 && lon.abs() < 0.01)
            || name.contains('\t')
        {
            continue;
        }
        let key = (
            (lat * 1e5).round() as i64,
            (lon * 1e5).round() as i64,
            format!("{kind}{name}"),
        );
        places.insert(
            key,
            Place {
                kind,
                showers: kind == 'C' && shower_facilities.contains(field(row, id_at)),
                lat,
                lon,
                name,
            },
        );
    }
    let camps = places.values().filter(|p| p.kind == 'C').count();
    let centers = places.len() - camps;
    let showers = places.values().filter(|p| p.showers).count();
    if camps < 1000 || centers < 100 {
        return Err(format!(
            "only {camps} campgrounds and {centers} visitor centers: the export looks broken"
        ));
    }

    let mut out = String::new();
    out.push_str(
        "# Federal campgrounds and visitor centers, from the Recreation Information Database (RIDB), https://ridb.recreation.gov.\n",
    );
    out.push_str(&format!(
        "# Built from RIDBFullExport_V1_CSV.zip of {day} by rust/flows-train/src/bin/recreation-table.rs: {camps} campgrounds ({showers} with showers), {centers} visitor centers.\n"
    ));
    out.push_str(
        "# Columns (tab): kind (C campground, V visitor center), showers (1 when a campsite there lists showers), latitude, longitude, name. Offered as it is; FLOWS is not endorsed by the US Government.\n",
    );
    for p in places.values() {
        out.push_str(&format!(
            "{}\t{}\t{:.5}\t{:.5}\t{}\n",
            p.kind,
            u8::from(p.showers),
            p.lat,
            p.lon,
            p.name
        ));
    }
    fs::write(output, out).map_err(|e| format!("cannot write {output}: {e}"))?;
    eprintln!(
        "recreation-table: {camps} campgrounds ({showers} with showers), {centers} visitor centers → {output}"
    );
    Ok(())
}

fn main() {
    let args: Vec<String> = env::args().collect();
    if args.len() != 4 {
        eprintln!(
            "usage: recreation-table <dir with the CSVs> <YYYY-MM-DD of the export> <out.tsv>"
        );
        process::exit(2);
    }
    if let Err(why) = run(Path::new(&args[1]), &args[2], &args[3]) {
        eprintln!("recreation-table: {why}");
        process::exit(1);
    }
}
