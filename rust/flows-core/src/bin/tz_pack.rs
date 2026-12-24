// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! `tz_pack` — turns the Natural Earth `ne_10m_time_zones.geojson` (public
//! domain) into the packed, read-only `time_zones.ftz` the app maps (P10).
//! Never ships on-device. Pure std.
//!
//! ```text
//! tz_pack <ne_10m_time_zones.geojson> <out.ftz>
//! ```
//!
//! Keeps the zones whose bounding box meets the table's North America box,
//! packs them with `flows_core::time_zones::pack`, then reads the file back
//! and checks it opens, so a bad write never leaves a table behind.

use flows_core::time_zones::{self, Zone};
use std::process::ExitCode;

enum Json {
    Null,
    Num(f64),
    Text(String),
    List(Vec<Json>),
    Map(Vec<(String, Json)>),
}

struct Parser<'a> {
    b: &'a [u8],
    at: usize,
}

impl Parser<'_> {
    fn skip(&mut self) {
        while self.b.get(self.at).is_some_and(u8::is_ascii_whitespace) {
            self.at += 1;
        }
    }

    fn eat(&mut self, c: u8) -> Result<(), String> {
        self.skip();
        if self.b.get(self.at) == Some(&c) {
            self.at += 1;
            Ok(())
        } else {
            Err(format!("expected {} at byte {}", c as char, self.at))
        }
    }

    fn word(&mut self, w: &str, v: Json) -> Result<Json, String> {
        if self.b.get(self.at..self.at + w.len()) == Some(w.as_bytes()) {
            self.at += w.len();
            Ok(v)
        } else {
            Err(format!("bad word at byte {}", self.at))
        }
    }

    fn text(&mut self) -> Result<String, String> {
        self.eat(b'"')?;
        let mut out: Vec<u8> = Vec::new();
        loop {
            let c = *self.b.get(self.at).ok_or("string never ends")?;
            self.at += 1;
            match c {
                b'"' => break,
                b'\\' => {
                    let e = *self.b.get(self.at).ok_or("string never ends")?;
                    self.at += 1;
                    match e {
                        b'n' => out.push(b'\n'),
                        b't' => out.push(b'\t'),
                        b'u' => {
                            let hex = self.b.get(self.at..self.at + 4).ok_or("short escape")?;
                            let hex = std::str::from_utf8(hex).map_err(|e| e.to_string())?;
                            let code = u32::from_str_radix(hex, 16).map_err(|e| e.to_string())?;
                            self.at += 4;
                            let ch = char::from_u32(code).unwrap_or('?');
                            let mut buf = [0u8; 4];
                            out.extend_from_slice(ch.encode_utf8(&mut buf).as_bytes());
                        }
                        other => out.push(other),
                    }
                }
                other => out.push(other),
            }
        }
        String::from_utf8(out).map_err(|e| e.to_string())
    }

    fn value(&mut self) -> Result<Json, String> {
        self.skip();
        match self.b.get(self.at).copied() {
            Some(b'{') => {
                self.at += 1;
                let mut items = Vec::new();
                self.skip();
                if self.b.get(self.at) == Some(&b'}') {
                    self.at += 1;
                    return Ok(Json::Map(items));
                }
                loop {
                    let k = self.text()?;
                    self.eat(b':')?;
                    items.push((k, self.value()?));
                    self.skip();
                    match self.b.get(self.at) {
                        Some(b',') => self.at += 1,
                        Some(b'}') => {
                            self.at += 1;
                            return Ok(Json::Map(items));
                        }
                        _ => return Err(format!("bad object at byte {}", self.at)),
                    }
                }
            }
            Some(b'[') => {
                self.at += 1;
                let mut items = Vec::new();
                self.skip();
                if self.b.get(self.at) == Some(&b']') {
                    self.at += 1;
                    return Ok(Json::List(items));
                }
                loop {
                    items.push(self.value()?);
                    self.skip();
                    match self.b.get(self.at) {
                        Some(b',') => self.at += 1,
                        Some(b']') => {
                            self.at += 1;
                            return Ok(Json::List(items));
                        }
                        _ => return Err(format!("bad array at byte {}", self.at)),
                    }
                }
            }
            Some(b'"') => Ok(Json::Text(self.text()?)),
            Some(b'n') => self.word("null", Json::Null),
            Some(b't') => self.word("true", Json::Null),
            Some(b'f') => self.word("false", Json::Null),
            Some(_) => {
                let start = self.at;
                while self
                    .b
                    .get(self.at)
                    .is_some_and(|c| c.is_ascii_digit() || b"+-.eE".contains(c))
                {
                    self.at += 1;
                }
                let s = std::str::from_utf8(&self.b[start..self.at]).map_err(|e| e.to_string())?;
                s.parse::<f64>()
                    .map(Json::Num)
                    .map_err(|e| format!("{s}: {e}"))
            }
            None => Err("the file ends early".to_string()),
        }
    }
}

impl Json {
    fn get(&self, key: &str) -> Option<&Json> {
        match self {
            Json::Map(items) => items.iter().find(|(k, _)| k == key).map(|(_, v)| v),
            _ => None,
        }
    }
    fn num(&self) -> Option<f64> {
        match self {
            Json::Num(v) => Some(*v),
            _ => None,
        }
    }
    fn list(&self) -> &[Json] {
        match self {
            Json::List(v) => v,
            _ => &[],
        }
    }
}

fn ring_of(j: &Json) -> Result<Vec<(f64, f64)>, String> {
    j.list()
        .iter()
        .map(|p| match p.list() {
            [x, y, ..] => x.num().zip(y.num()).ok_or_else(|| "bad point".to_string()),
            _ => Err("bad point".to_string()),
        })
        .collect()
}

fn zones_of(root: &Json) -> Result<Vec<Zone>, String> {
    let mut zones = Vec::new();
    for f in root.get("features").map_or(&[][..], Json::list) {
        let hours = f
            .get("properties")
            .and_then(|p| p.get("zone"))
            .and_then(Json::num)
            .ok_or("a feature has no zone number")?;
        let geometry = f.get("geometry").ok_or("a feature has no geometry")?;
        let kind = match geometry.get("type") {
            Some(Json::Text(t)) => t.as_str(),
            _ => return Err("a geometry has no type".to_string()),
        };
        let coordinates = geometry.get("coordinates").ok_or("no coordinates")?;
        let polygons: Vec<&Json> = match kind {
            "Polygon" => vec![coordinates],
            "MultiPolygon" => coordinates.list().iter().collect(),
            other => return Err(format!("geometry {other} is not a polygon")),
        };
        let minutes = (hours * 60.0).round();
        if minutes.abs() > 1_000.0 {
            return Err(format!("zone {hours} is not an offset"));
        }
        for polygon in polygons {
            let rings = polygon
                .list()
                .iter()
                .map(ring_of)
                .collect::<Result<Vec<_>, _>>()?;
            let meets = rings.iter().flatten().any(|&(lon, lat)| {
                (time_zones::COVER_WEST..=time_zones::COVER_EAST).contains(&lon)
                    && (time_zones::COVER_SOUTH..=time_zones::COVER_NORTH).contains(&lat)
            });
            if meets {
                #[allow(clippy::cast_possible_truncation)]
                zones.push(Zone {
                    minutes: minutes as i16,
                    rings,
                });
            }
        }
    }
    Ok(zones)
}

fn run(src: &str, dst: &str) -> Result<(usize, usize), String> {
    let text = std::fs::read(src).map_err(|e| format!("read {src}: {e}"))?;
    let root = Parser { b: &text, at: 0 }.value()?;
    let zones = zones_of(&root)?;
    if zones.is_empty() {
        return Err("no zone meets the North America box".to_string());
    }
    let packed = time_zones::pack(&zones)?;
    std::fs::write(dst, &packed).map_err(|e| format!("write {dst}: {e}"))?;
    let back = std::fs::read(dst).map_err(|e| format!("read back {dst}: {e}"))?;
    if back != packed || time_zones::Table::open(&back).is_none() {
        return Err("the file written does not read back".to_string());
    }
    Ok((zones.len(), packed.len()))
}

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().collect();
    let [_, src, dst] = args.as_slice() else {
        eprintln!("usage: tz_pack <ne_10m_time_zones.geojson> <out.ftz>");
        return ExitCode::from(2);
    };
    match run(src, dst) {
        Ok((zones, bytes)) => {
            println!("tz_pack: wrote {dst} ({zones} polygons, {bytes} bytes)");
            ExitCode::SUCCESS
        }
        Err(e) => {
            eprintln!("tz_pack: {e}");
            ExitCode::FAILURE
        }
    }
}
