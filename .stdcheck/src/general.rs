//! Rules that apply to every source language: placeholder markers and file-size decisions.

use crate::lex::{Dialect, mask, word_ends};
use crate::repo::Repo;
use crate::rules::Finding;

/// Comment markers that mark unfinished work.
const MARKERS: &[&str] = &["TODO", "FIXME", "XXX"];

/// Line and byte limits above which a file needs a recorded size decision.
const MAX_LINES: usize = 3000;
const MAX_BYTES: usize = 120 * 1024;

/// The file that records split/next/keep size decisions.
pub const FILE_SIZE_TSV: &str = ".assurance/FILE_SIZE.tsv";

/// Checks the changed lines of every lexed source file for unfinished-work markers in comments.
pub fn check_markers(repo: &Repo, out: &mut Vec<Finding>) {
    for (rel, lines) in &repo.changed {
        let Some(dialect) = Dialect::for_path(rel) else {
            continue;
        };
        let Some(text) = repo.read(rel) else {
            continue;
        };
        let masked = mask(&text, dialect);
        for (at, comment) in masked.comments.iter().enumerate() {
            if !lines.contains(at + 1) {
                continue;
            }
            if let Some(marker) = marker_in(comment) {
                out.push(Finding::new(
                    "SC-G01",
                    rel,
                    at + 1,
                    format!("{marker} marker in a comment: finish the work or record it outside the code"),
                ));
            }
        }
    }
}

/// Warns about each changed source file over the size limits that has no recorded decision.
pub fn check_sizes(repo: &Repo, out: &mut Vec<Finding>) {
    let decisions = repo.read(FILE_SIZE_TSV).unwrap_or_default();
    for rel in repo.changed.keys() {
        if Dialect::for_path(rel).is_none() {
            continue;
        }
        let Some(text) = repo.read(rel) else {
            continue;
        };
        let lines = text.lines().count();
        if lines <= MAX_LINES && text.len() <= MAX_BYTES {
            continue;
        }
        if has_decision(&decisions, rel) {
            continue;
        }
        out.push(Finding::new(
            "SC-G02",
            rel,
            0,
            format!(
                "{lines} lines, {} KB: over 3000 lines or 120 KB with no split/next/keep row in {FILE_SIZE_TSV}",
                text.len() / 1024
            ),
        ));
    }
}

/// Finds a marker used as one: first word of the comment text, or followed by `:` or `(`.
/// A sentence that names a marker in passing ("the TODO file") or quotes one is not a marker.
pub fn marker_in(comment: &str) -> Option<&'static str> {
    MARKERS.iter().copied().find(|m| {
        word_ends(comment, m).into_iter().any(|end| {
            let before = comment[..end - m.len()].trim_matches(|c: char| {
                c.is_whitespace() || matches!(c, '/' | '*' | '#' | '!' | '-' | '<')
            });
            let after = comment[end..].chars().next();
            let quoted = comment[..end - m.len()]
                .chars()
                .next_back()
                .is_some_and(|c| matches!(c, '`' | '"' | '\''));
            !quoted && (before.is_empty() || matches!(after, Some(':' | '(')))
        })
    })
}

// Reports whether the size-decision table has a split, next or keep row for `rel`.
fn has_decision(table: &str, rel: &str) -> bool {
    table.lines().any(|row| {
        let fields: Vec<&str> = row.split('\t').map(str::trim).collect();
        let names_file = fields.iter().any(|f| f.trim_start_matches("./") == rel);
        let decided = fields
            .iter()
            .any(|f| matches!(f.to_ascii_lowercase().as_str(), "split" | "next" | "keep"));
        names_file && decided
    })
}

#[cfg(test)]
#[path = "../tests/unit/general.rs"]
mod tests;
