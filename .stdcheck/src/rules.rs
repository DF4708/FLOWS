//! The rule catalogue: identifier, severity, standard source and description of each check.

/// How a finding of a rule affects the exit status.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum Severity {
    Fail,
    Warn,
}

/// One tool-enforceable rule drawn from the standards.
#[derive(Debug)]
pub struct Rule {
    pub id: &'static str,
    pub severity: Severity,
    pub exceptable: bool,
    pub source: &'static str,
    pub text: &'static str,
}

/// Newest stable Rust edition the edition rule requires.
pub const NEWEST_EDITION: &str = "2024";

/// Every rule the checker enforces.
pub const RULES: &[Rule] = &[
    Rule {
        id: "SC-R01",
        severity: Severity::Fail,
        exceptable: false,
        source: "RUST-LINT-BASELINE-001, RUST-CG-AE 1.7, 3.15.2",
        text: "Every crate target root carries #![forbid(unsafe_code)] (a declared island package: deny(unsafe_code) and deny(unsafe_op_in_unsafe_fn)).",
    },
    Rule {
        id: "SC-R02",
        severity: Severity::Fail,
        exceptable: true,
        source: "RUST-LINT-BASELINE-001",
        text: "Every crate target root carries #![deny(clippy::unwrap_used, clippy::expect_used, clippy::dbg_macro)].",
    },
    Rule {
        id: "SC-R03",
        severity: Severity::Fail,
        exceptable: true,
        source: "RUST-CG-AE 3.24, RUST-LINT-BASELINE-001",
        text: "No blanket #![deny(warnings)] or #![forbid(warnings)] in source; CI enforces warnings.",
    },
    Rule {
        id: "SC-R04",
        severity: Severity::Fail,
        exceptable: true,
        source: "RUST-TOOLCHAIN-CURRENT-001",
        text: "No nightly-only #![feature(...)] attribute.",
    },
    Rule {
        id: "SC-R05",
        severity: Severity::Fail,
        exceptable: true,
        source: "RUST-TOOLCHAIN-CURRENT-001",
        text: "A rust-toolchain file sets channel = \"stable\" (or the project has no toolchain file).",
    },
    Rule {
        id: "SC-R06",
        severity: Severity::Fail,
        exceptable: true,
        source: "RUST-LINT-BASELINE-001",
        text: "The workspace root manifest sets [profile.release] overflow-checks = true.",
    },
    Rule {
        id: "SC-R07",
        severity: Severity::Fail,
        exceptable: true,
        source: "RUST-TOOLCHAIN-CURRENT-001",
        text: "Every package uses the newest stable edition.",
    },
    Rule {
        id: "SC-R08",
        severity: Severity::Fail,
        exceptable: false,
        source: "RUST-CG-AE 1.7, 3.15, 3.15.2",
        text: "No unsafe Rust outside a file declared as a user-approved island.",
    },
    Rule {
        id: "SC-R09",
        severity: Severity::Fail,
        exceptable: true,
        source: "DONE-001, RUST-CG-AE 5.3",
        text: "No todo!() or unimplemented!() placeholder.",
    },
    Rule {
        id: "SC-R10",
        severity: Severity::Fail,
        exceptable: true,
        source: "RUST-LINT-BASELINE-001, DONE-001",
        text: "No dbg!() temporary debug path.",
    },
    Rule {
        id: "SC-R11",
        severity: Severity::Fail,
        exceptable: true,
        source: "rules/04-context-and-file-size.md",
        text: "Unit tests live in tests/unit/<module>.rs, included with #[cfg(test)] #[path = \"..\"] mod tests;",
    },
    Rule {
        id: "SC-R12",
        severity: Severity::Fail,
        exceptable: true,
        source: "RUST-DEP-CURRENT-001",
        text: "No pre-release dependency version.",
    },
    Rule {
        id: "SC-R13",
        severity: Severity::Warn,
        exceptable: true,
        source: "RUST-CG-AE 3.23",
        text: "A workspace or application root commits its Cargo.lock.",
    },
    Rule {
        id: "SC-R14",
        severity: Severity::Fail,
        exceptable: true,
        source: "RUST-CG-AE 3.24",
        text: "Hand-written Rust is rustfmt-clean under the repository's rustfmt settings.",
    },
    Rule {
        id: "SC-C01",
        severity: Severity::Fail,
        exceptable: true,
        source: "RUST-LINT-BASELINE-001, RUST-CG-AE 3.24",
        text: "CI runs cargo check, cargo clippy --all-targets -- -D warnings, cargo test, cargo fmt --check and stdcheck.",
    },
    Rule {
        id: "SC-G01",
        severity: Severity::Fail,
        exceptable: true,
        source: "DONE-001",
        text: "No TODO, FIXME or XXX marker in a code comment.",
    },
    Rule {
        id: "SC-G02",
        severity: Severity::Warn,
        exceptable: true,
        source: "rules/04-context-and-file-size.md",
        text: "A code file over 3000 lines or 120 KB has a split/next/keep decision in .assurance/FILE_SIZE.tsv.",
    },
    Rule {
        id: "SC-S01",
        severity: Severity::Fail,
        exceptable: true,
        source: "SWIFT_6_RULE",
        text: "Package.swift declares swift-tools-version 6.0 or later.",
    },
    Rule {
        id: "SC-S02",
        severity: Severity::Fail,
        exceptable: true,
        source: "SWIFT_6_RULE",
        text: "No Swift language mode, -swift-version or SWIFT_VERSION below 6.",
    },
    Rule {
        id: "SC-S03",
        severity: Severity::Fail,
        exceptable: true,
        source: "SWIFT_6_RULE",
        text: "No flag that weakens a check (-strict-concurrency=minimal/targeted, -enforce-exclusivity=unchecked, -Ounchecked).",
    },
    Rule {
        id: "SC-S04",
        severity: Severity::Fail,
        exceptable: false,
        source: "SWIFT_6_RULE",
        text: "Swift escape hatches appear only in a declared island file, each site marked // SAFETY: [UI-n.k].",
    },
    Rule {
        id: "SC-X01",
        severity: Severity::Fail,
        exceptable: false,
        source: "RUST-CG-AE 3.15.3 override posture",
        text: "Each exception record names the rule, the path, the reason, who decided and the date, and relaxes an exceptable rule.",
    },
    Rule {
        id: "SC-X02",
        severity: Severity::Fail,
        exceptable: false,
        source: "rules/01-tool-and-evidence.md",
        text: "A check whose tool is unavailable is UNKNOWN and fails closed.",
    },
];

/// Looks up a rule by identifier.
pub fn rule(id: &str) -> Option<&'static Rule> {
    RULES.iter().find(|r| r.id == id)
}

/// One violation of a rule at a path and line (line 0 means the whole file).
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub struct Finding {
    pub path: String,
    pub line: usize,
    pub rule: &'static str,
    pub message: String,
}

impl Finding {
    /// Builds a finding.
    pub fn new(rule: &'static str, path: &str, line: usize, message: impl Into<String>) -> Finding {
        Finding {
            path: path.to_owned(),
            line,
            rule,
            message: message.into(),
        }
    }
}
