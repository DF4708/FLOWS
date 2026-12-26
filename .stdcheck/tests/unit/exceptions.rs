use super::*;

#[test]
fn record_validation() {
    assert!(
        parse_record("SC-R02\tcrates/a\tLegacy port pinned to origin\tD. Foster\t2026-12-25")
            .is_ok()
    );
    assert!(parse_record("*\t.\tWhole repo deferred to cycle 4\towner\t2024-02-29").is_ok());
    assert!(parse_record("SC-R01\tsrc\tFFI layer needs unsafe\towner\t2026-12-25").is_err());
    assert!(parse_record("SC-R08\tsrc\tFFI layer needs unsafe\towner\t2026-12-25").is_err());
    assert!(parse_record("SC-R02\tsrc\tshort\towner\t2026-12-25").is_err());
    assert!(parse_record("SC-R02\t/abs\tA long enough reason\towner\t2026-12-25").is_err());
    assert!(parse_record("SC-R02\t../up\tA long enough reason\towner\t2026-12-25").is_err());
    assert!(parse_record("SC-R02\tsrc\tA long enough reason\t\t2026-12-25").is_err());
    assert!(parse_record("SC-R02\tsrc\tA long enough reason\towner\t2025-02-29").is_err());
    assert!(parse_record("SC-NOPE\tsrc\tA long enough reason\towner\t2026-12-25").is_err());
    assert!(parse_record("SC-R02 src reason owner 2026-12-25").is_err());
}

#[test]
fn coverage_respects_paths_and_exceptability() {
    let e = Exception {
        rule: "*".into(),
        path: "crates/a".into(),
        line: 1,
    };
    assert!(e.covers(&Finding::new("SC-R02", "crates/a/src/lib.rs", 1, "")));
    assert!(!e.covers(&Finding::new("SC-R02", "crates/ab/src/lib.rs", 1, "")));
    assert!(!e.covers(&Finding::new("SC-R08", "crates/a/src/lib.rs", 1, "")));
    assert!(path_under("x/y", "."));
}

#[test]
fn dates() {
    assert!(valid_date("2026-12-25"));
    assert!(valid_date("2000-02-29"));
    assert!(!valid_date("1900-02-29"));
    assert!(!valid_date("2026-13-01"));
    assert!(!valid_date("2026-1-01"));
}
