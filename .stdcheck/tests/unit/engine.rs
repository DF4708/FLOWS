use super::*;

#[test]
fn statuses() {
    let ex = vec![Exception {
        rule: "SC-R02".into(),
        path: "src".into(),
        line: 1,
    }];
    assert_eq!(
        status_of(&Finding::new("SC-R02", "src/lib.rs", 1, ""), &ex),
        Status::Excepted
    );
    assert_eq!(
        status_of(&Finding::new("SC-R02", "lib.rs", 1, ""), &ex),
        Status::Fail
    );
    assert_eq!(
        status_of(&Finding::new("SC-R13", "Cargo.toml", 0, ""), &[]),
        Status::Warn
    );
}
