use super::*;

fn config(line: &str, package: bool) -> Vec<&'static str> {
    let mut out = Vec::new();
    check_config_line("f", 1, line, package, &mut out);
    out.into_iter().map(|f| f.rule).collect()
}

#[test]
fn language_modes_and_flags() {
    assert_eq!(config("SWIFT_VERSION = 5.0;", false), vec!["SC-S02"]);
    assert_eq!(config("SWIFT_VERSION: \"5.10\"", false), vec!["SC-S02"]);
    assert!(config("SWIFT_VERSION = 6.0;", false).is_empty());
    assert_eq!(
        config(".unsafeFlags([\"-swift-version\", \"5\"])", true),
        vec!["SC-S02"]
    );
    assert_eq!(config("swiftLanguageModes: [.v5]", true), vec!["SC-S02"]);
    assert!(config("swiftLanguageModes: [.v6]", true).is_empty());
    assert_eq!(
        config("OTHER_SWIFT_FLAGS = -Ounchecked", false),
        vec!["SC-S03"]
    );
    assert_eq!(
        config("SWIFT_STRICT_CONCURRENCY = minimal;", false),
        vec!["SC-S03"]
    );
    assert!(config("SWIFT_STRICT_CONCURRENCY = complete;", false).is_empty());
}

#[test]
fn tools_version() {
    let run = |src: &str| {
        let mut out = Vec::new();
        check_tools_version("Package.swift", src, &mut out);
        out.len()
    };
    assert_eq!(run("// swift-tools-version:6.0\n"), 0);
    assert_eq!(run("// swift-tools-version: 6.2\n"), 0);
    assert_eq!(run("// swift-tools-version:5.9\n"), 1);
    assert_eq!(run("import PackageDescription\n"), 1);
}

#[test]
fn hatch_names() {
    assert_eq!(hatch(Some('@'), "unchecked").as_deref(), Some("@unchecked"));
    assert_eq!(hatch(Some(' '), "unchecked"), None);
    assert_eq!(
        hatch(None, "UnsafeMutablePointer").as_deref(),
        Some("UnsafeMutablePointer")
    );
    assert_eq!(
        hatch(None, "withUnsafeBytes").as_deref(),
        Some("withUnsafeBytes")
    );
    assert_eq!(hatch(Some('.'), "unsafeFlags"), None);
    assert_eq!(hatch(None, "unsafe").as_deref(), Some("unsafe"));
}
