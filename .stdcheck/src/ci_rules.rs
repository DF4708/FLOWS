//! Checks that continuous integration runs the mechanical Rust baseline and this checker.

use crate::repo::Repo;
use crate::rules::Finding;

/// One required CI step: a description and a test on one logical command line.
struct Step {
    what: &'static str,
    test: fn(&str) -> bool,
}

const STEPS: &[Step] = &[
    Step {
        what: "cargo check",
        test: |l| l.contains("cargo check"),
    },
    Step {
        what: "cargo clippy --all-targets -- -D warnings",
        test: |l| {
            l.contains("cargo clippy")
                && l.contains("--all-targets")
                && (l.contains("-D warnings")
                    || l.contains("-Dwarnings")
                    || l.contains("--deny warnings"))
        },
    },
    Step {
        what: "cargo test",
        test: |l| l.contains("cargo test"),
    },
    Step {
        what: "cargo fmt --check",
        test: |l| l.contains("cargo fmt") && l.contains("--check"),
    },
    Step {
        what: "stdcheck",
        test: |l| l.contains("stdcheck check"),
    },
];

/// Joins backslash continuations and drops `+toolchain` selectors so each command reads as one line.
pub fn logical_lines(text: &str) -> Vec<String> {
    let mut lines = Vec::new();
    let mut current = String::new();
    for raw in text.lines() {
        let trimmed = raw.trim_end();
        if let Some(head) = trimmed.strip_suffix('\\') {
            current.push_str(head);
            current.push(' ');
            continue;
        }
        current.push_str(trimmed);
        lines.push(normalize(&std::mem::take(&mut current)));
    }
    if !current.is_empty() {
        lines.push(normalize(&current));
    }
    lines
}

// Collapses spacing and removes a `+toolchain` word after `cargo`.
fn normalize(line: &str) -> String {
    let words: Vec<&str> = line.split_whitespace().collect();
    let mut kept = Vec::with_capacity(words.len());
    for (i, w) in words.iter().enumerate() {
        if w.starts_with('+') && i > 0 && words[i - 1].ends_with("cargo") {
            continue;
        }
        kept.push(*w);
    }
    kept.join(" ")
}

/// Runs the CI rule for a repository that holds Rust code.
pub fn check(repo: &Repo, out: &mut Vec<Finding>) {
    if !repo
        .files
        .iter()
        .any(|f| f.rsplit('/').next() == Some("Cargo.toml"))
    {
        return;
    }
    let workflows: Vec<&String> = repo
        .files
        .iter()
        .filter(|f| {
            f.starts_with(".github/workflows/") && (f.ends_with(".yml") || f.ends_with(".yaml"))
        })
        .collect();
    let Some(first) = workflows.first() else {
        out.push(Finding::new(
            "SC-C01",
            ".github/workflows",
            0,
            "no CI workflow runs the Rust baseline (cargo check, clippy -D warnings, test, fmt --check, stdcheck)",
        ));
        return;
    };
    let mut texts: Vec<String> = workflows.iter().filter_map(|w| repo.read(w)).collect();
    let mut scripts = Vec::new();
    for text in &texts {
        for word in
            text.split(|c: char| c.is_whitespace() || matches!(c, '"' | '\'' | ';' | '(' | ')'))
        {
            if let Some(base) = word.rsplit('/').next().filter(|b| b.ends_with(".sh")) {
                scripts.extend(
                    repo.files
                        .iter()
                        .filter(|f| f.rsplit('/').next() == Some(base))
                        .cloned(),
                );
            }
        }
    }
    scripts.sort();
    scripts.dedup();
    texts.extend(scripts.iter().filter_map(|s| repo.read(s)));
    let lines: Vec<String> = texts.iter().flat_map(|t| logical_lines(t)).collect();
    for step in STEPS {
        if !lines.iter().any(|l| (step.test)(l)) {
            out.push(Finding::new(
                "SC-C01",
                first,
                0,
                format!("no CI step runs `{}`", step.what),
            ));
        }
    }
}

#[cfg(test)]
#[path = "../tests/unit/ci_rules.rs"]
mod tests;
