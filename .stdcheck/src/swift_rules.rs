//! Swift 6 rules: tools version, language mode, weakening flags and escape hatches outside islands.

use std::collections::BTreeSet;

use crate::lex::{Dialect, Masked, identifiers, mask};
use crate::repo::Repo;
use crate::rules::Finding;

/// Flags that weaken a Swift safety check.
const WEAKENING: &[&str] = &[
    "-strict-concurrency=minimal",
    "-strict-concurrency=targeted",
    "-enforce-exclusivity=unchecked",
    "-Ounchecked",
];

/// Runs every Swift rule over the repository.
pub fn check(repo: &Repo, islands: &BTreeSet<String>, out: &mut Vec<Finding>) {
    for (rel, lines) in &repo.changed {
        let name = rel.rsplit('/').next().unwrap_or(rel);
        let config = name == "Package.swift"
            || name.ends_with(".xcconfig")
            || name == "project.pbxproj"
            || name == "project.yml"
            || name == "project.yaml";
        let is_swift = name.ends_with(".swift");
        if !config && !is_swift {
            continue;
        }
        let Some(text) = repo.read(rel) else {
            continue;
        };
        if name == "Package.swift" {
            check_tools_version(rel, &text, out);
        }
        if config {
            for (at, line) in text.lines().enumerate() {
                if lines.contains(at + 1) {
                    check_config_line(rel, at + 1, line, name == "Package.swift", out);
                }
            }
        }
        if is_swift {
            let masked = mask(&text, Dialect::Swift);
            check_hatches(rel, &masked, lines, islands.contains(rel), out);
        }
    }
}

// Reads the leading number of `text` (as in "5.10" or "6"), ignoring what follows.
fn leading_major(text: &str) -> Option<u32> {
    let digits: String = text.chars().take_while(char::is_ascii_digit).collect();
    digits.parse().ok()
}

// Checks the swift-tools-version comment on the first line of Package.swift.
fn check_tools_version(rel: &str, text: &str, out: &mut Vec<Finding>) {
    let first = text.lines().next().unwrap_or("");
    let squeezed: String = first.chars().filter(|c| !c.is_whitespace()).collect();
    let version = squeezed
        .strip_prefix("//swift-tools-version:")
        .and_then(leading_major);
    match version {
        Some(major) if major >= 6 => {}
        Some(_) => out.push(Finding::new(
            "SC-S01",
            rel,
            1,
            format!(
                "{}; Swift 6 needs swift-tools-version 6.0 or later",
                first.trim()
            ),
        )),
        None => out.push(Finding::new(
            "SC-S01",
            rel,
            1,
            "first line is not a // swift-tools-version: declaration",
        )),
    }
}

// Returns the version number written after `key` and any spacing, `=`, `:`, quotes or commas.
fn value_after(line: &str, key: &str) -> Vec<u32> {
    line.match_indices(key)
        .filter_map(|(at, _)| {
            let rest =
                line[at + key.len()..].trim_start_matches([' ', '\t', '=', ':', '"', '\'', ',']);
            leading_major(rest)
        })
        .collect()
}

// Checks one changed line of a Swift build configuration for old language modes and weakening flags.
fn check_config_line(rel: &str, n: usize, line: &str, package: bool, out: &mut Vec<Finding>) {
    for key in ["SWIFT_VERSION", "-swift-version"] {
        if let Some(v) = value_after(line, key).into_iter().find(|v| *v < 6) {
            out.push(Finding::new(
                "SC-S02",
                rel,
                n,
                format!("{key} {v}: Swift language mode below 6"),
            ));
        }
    }
    if package && line.contains("swiftLanguage") {
        let old = identifiers(line)
            .into_iter()
            .find(|(prev, w)| *prev == Some('.') && (*w == "v4" || *w == "v4_2" || *w == "v5"));
        if let Some((_, w)) = old {
            out.push(Finding::new(
                "SC-S02",
                rel,
                n,
                format!("Swift language mode .{w} below 6"),
            ));
        }
    }
    for flag in WEAKENING {
        if line.contains(flag) {
            out.push(Finding::new(
                "SC-S03",
                rel,
                n,
                format!("{flag} weakens a Swift safety check"),
            ));
        }
    }
    if line.contains("SWIFT_STRICT_CONCURRENCY") {
        let lower = line.to_ascii_lowercase();
        if lower.contains("minimal") || lower.contains("targeted") {
            out.push(Finding::new(
                "SC-S03",
                rel,
                n,
                "SWIFT_STRICT_CONCURRENCY below complete weakens concurrency checking",
            ));
        }
    }
}

// Names the escape hatch an identifier is, if any.
fn hatch(prev: Option<char>, word: &str) -> Option<String> {
    let at = prev == Some('@');
    let found = match word {
        "unsafe" | "assumeIsolated" | "unsafeBitCast" => true,
        "unchecked" | "preconcurrency" => at,
        _ => word.starts_with("Unsafe") || word.starts_with("withUnsafe"),
    };
    found.then(|| {
        if at {
            format!("@{word}")
        } else {
            word.to_owned()
        }
    })
}

// Reports whether line `idx` or the comment lines just above it carry a SAFETY: [UI- marker.
fn marked(masked: &Masked, idx: usize) -> bool {
    let has = |i: usize| masked.comments[i].contains("SAFETY: [UI-");
    if has(idx) {
        return true;
    }
    let mut i = idx;
    while i > 0 {
        i -= 1;
        if !masked.code[i].trim().is_empty() || masked.comments[i].trim().is_empty() {
            return false;
        }
        if has(i) {
            return true;
        }
    }
    false
}

// Checks the changed lines of a Swift file for escape hatches.
fn check_hatches(
    rel: &str,
    masked: &Masked,
    lines: &crate::repo::Lines,
    island: bool,
    out: &mut Vec<Finding>,
) {
    for (at, code) in masked.code.iter().enumerate() {
        if !lines.contains(at + 1) {
            continue;
        }
        let Some(name) = identifiers(code).into_iter().find_map(|(p, w)| hatch(p, w)) else {
            continue;
        };
        if !island {
            out.push(Finding::new(
                "SC-S04",
                rel,
                at + 1,
                format!("{name} outside a declared island file"),
            ));
        } else if !marked(masked, at) {
            out.push(Finding::new(
                "SC-S04",
                rel,
                at + 1,
                format!("{name} in an island file without a // SAFETY: [UI-n.k] marker"),
            ));
        }
    }
}

#[cfg(test)]
#[path = "../tests/unit/swift_rules.rs"]
mod tests;
