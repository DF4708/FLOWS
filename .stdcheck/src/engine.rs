//! Runs the rules over one repository and applies recorded exceptions.

use crate::exceptions::{self, Exception};
use crate::repo::Repo;
use crate::rules::{Finding, Severity, rule};
use crate::{ci_rules, general, rust_rules, swift_rules};

/// What a finding does to the run.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum Status {
    Fail,
    Warn,
    Excepted,
}

impl Status {
    /// The label printed for this status.
    pub fn label(self) -> &'static str {
        match self {
            Status::Fail => "FAIL",
            Status::Warn => "WARN",
            Status::Excepted => "EXCEPTED",
        }
    }
}

/// A finding with the status it ends up with.
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub struct Outcome {
    pub status: Status,
    pub finding: Finding,
}

impl Outcome {
    /// Formats the outcome as one output line.
    pub fn line(&self) -> String {
        let f = &self.finding;
        format!(
            "{:<8}  {}  {}:{}  {}",
            self.status.label(),
            f.rule,
            f.path,
            f.line,
            f.message
        )
    }
}

/// Run options.
#[derive(Clone, Copy, Debug)]
pub struct Options {
    pub fmt: bool,
}

/// Runs every rule over the repository and returns the sorted, de-duplicated outcomes.
pub fn run(repo: &Repo, opts: Options) -> Vec<Outcome> {
    let (records, mut findings) = exceptions::load(repo);
    let islands = exceptions::islands(repo);
    rust_rules::check(
        repo,
        &islands,
        rust_rules::Options { fmt: opts.fmt },
        &mut findings,
    );
    swift_rules::check(repo, &islands, &mut findings);
    general::check_markers(repo, &mut findings);
    general::check_sizes(repo, &mut findings);
    if repo.full {
        ci_rules::check(repo, &mut findings);
    }
    findings.sort();
    findings.dedup();
    let mut outcomes: Vec<Outcome> = findings
        .into_iter()
        .map(|f| Outcome {
            status: status_of(&f, &records),
            finding: f,
        })
        .collect();
    outcomes.sort_by(|a, b| a.finding.cmp(&b.finding));
    outcomes
}

// Decides the status of one finding under the recorded exceptions.
fn status_of(finding: &Finding, records: &[Exception]) -> Status {
    if records.iter().any(|e| e.covers(finding)) {
        return Status::Excepted;
    }
    match rule(finding.rule).map(|r| r.severity) {
        Some(Severity::Warn) => Status::Warn,
        _ => Status::Fail,
    }
}

#[cfg(test)]
#[path = "../tests/unit/engine.rs"]
mod tests;
