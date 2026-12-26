//! Reads recorded exceptions and the declared unsafe islands of a repository.

use std::collections::BTreeSet;

use crate::repo::Repo;
use crate::rules::{Finding, rule};

/// The exception file at the repository root.
pub const EXCEPTIONS_FILE: &str = ".stdcheck-exceptions.tsv";

/// The folder that holds user-approved island records.
pub const ISLANDS_DIR: &str = ".assurance/sqa/islands/";

/// One recorded exception: a rule (or `*` for every exceptable rule) relaxed below a path.
#[derive(Debug, Clone)]
pub struct Exception {
    pub rule: String,
    pub path: String,
    pub line: usize,
}

impl Exception {
    /// Reports whether this exception relaxes `finding`.
    pub fn covers(&self, finding: &Finding) -> bool {
        let exceptable = rule(finding.rule).is_some_and(|r| r.exceptable);
        let rule_matches = self.rule == "*" || self.rule == finding.rule;
        exceptable && rule_matches && path_under(&finding.path, &self.path)
    }
}

/// Reports whether `path` is `prefix` itself or lies below it; `.` covers the whole repository.
pub fn path_under(path: &str, prefix: &str) -> bool {
    let prefix = prefix.trim_end_matches('/');
    prefix == "."
        || path == prefix
        || path
            .strip_prefix(prefix)
            .is_some_and(|rest| rest.starts_with('/'))
}

/// Parses the exception file, returning the valid records and a finding for each malformed one.
pub fn load(repo: &Repo) -> (Vec<Exception>, Vec<Finding>) {
    let mut records = Vec::new();
    let mut findings = Vec::new();
    let Some(text) = repo.read(EXCEPTIONS_FILE) else {
        return (records, findings);
    };
    for (at, line) in text.lines().enumerate() {
        let line_no = at + 1;
        if line.trim().is_empty() || line.trim_start().starts_with('#') {
            continue;
        }
        match parse_record(line) {
            Ok((rule_id, path)) => records.push(Exception {
                rule: rule_id,
                path,
                line: line_no,
            }),
            Err(why) => findings.push(Finding::new("SC-X01", EXCEPTIONS_FILE, line_no, why)),
        }
    }
    (records, findings)
}

// Validates one TAB-separated record: RULE, PATH_PREFIX, REASON, DECIDED_BY, DATE.
fn parse_record(line: &str) -> Result<(String, String), String> {
    let fields: Vec<&str> = line.split('\t').map(str::trim).collect();
    if fields.len() != 5 {
        return Err(format!(
            "an exception needs 5 TAB-separated fields (RULE, PATH_PREFIX, REASON, DECIDED_BY, DATE); found {}",
            fields.len()
        ));
    }
    let (rule_id, path, reason, decided_by, date) =
        (fields[0], fields[1], fields[2], fields[3], fields[4]);
    if rule_id != "*" {
        match rule(rule_id) {
            None => return Err(format!("unknown rule {rule_id}")),
            Some(r) if !r.exceptable => {
                return Err(format!(
                    "{rule_id} cannot be relaxed by an exception (RUST-CG-AE 1.7, 3.15, 3.15.2 or fail-closed rule)"
                ));
            }
            Some(_) => {}
        }
    }
    if path.is_empty() || path.starts_with('/') || path.split('/').any(|c| c == "..") {
        return Err(format!(
            "PATH_PREFIX `{path}` must be a repository-relative path or `.`"
        ));
    }
    if reason.len() < 10 {
        return Err("REASON must state why the setting is kept".to_owned());
    }
    if decided_by.is_empty() {
        return Err("DECIDED_BY must name who decided".to_owned());
    }
    if !valid_date(date) {
        return Err(format!("DATE `{date}` must be a calendar date YYYY-MM-DD"));
    }
    Ok((rule_id.to_owned(), path.trim_end_matches('/').to_owned()))
}

/// Reports whether `text` is a real calendar date written YYYY-MM-DD.
pub fn valid_date(text: &str) -> bool {
    let parts: Vec<&str> = text.split('-').collect();
    if parts.len() != 3 || parts[0].len() != 4 || parts[1].len() != 2 || parts[2].len() != 2 {
        return false;
    }
    if !parts.iter().all(|p| p.chars().all(|c| c.is_ascii_digit())) {
        return false;
    }
    let (Ok(year), Ok(month), Ok(day)) = (
        parts[0].parse::<u32>(),
        parts[1].parse::<u32>(),
        parts[2].parse::<u32>(),
    ) else {
        return false;
    };
    let leap = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0;
    let days = match month {
        1 | 3 | 5 | 7 | 8 | 10 | 12 => 31,
        4 | 6 | 9 | 11 => 30,
        2 if leap => 29,
        2 => 28,
        _ => return false,
    };
    (1..=days).contains(&day)
}

/// Collects the files that island records under `.assurance/sqa/islands/` declare.
pub fn islands(repo: &Repo) -> BTreeSet<String> {
    let mut files = BTreeSet::new();
    for rel in &repo.files {
        let Some(name) = rel.strip_prefix(ISLANDS_DIR) else {
            continue;
        };
        if !(name.starts_with("UI-") && name.ends_with(".md") && !name.contains('/')) {
            continue;
        }
        let Some(text) = repo.read(rel) else {
            continue;
        };
        for line in text.lines() {
            let line = line.trim().trim_start_matches(['-', '*', ' ']);
            if let Some(value) = line.strip_prefix("island_file:") {
                let value = value.trim().trim_matches(['`', '"', '\'']);
                let value = value.strip_prefix("./").unwrap_or(value);
                if !value.is_empty() {
                    files.insert(value.to_owned());
                }
            }
        }
    }
    files
}

#[cfg(test)]
#[path = "../tests/unit/exceptions.rs"]
mod tests;
