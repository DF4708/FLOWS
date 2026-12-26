use super::*;

#[test]
fn prerelease_versions() {
    assert!(is_prerelease("1.0.0-alpha"));
    assert!(is_prerelease("=0.5.0-rc.1"));
    assert!(is_prerelease(">=1.0, <2.0.0-beta"));
    assert!(!is_prerelease("1.0"));
    assert!(!is_prerelease("^1.2.3"));
    assert!(!is_prerelease("*"));
}

#[test]
fn path_helpers() {
    assert_eq!(join("", "src/lib.rs"), "src/lib.rs");
    assert_eq!(join("a", "./build.rs"), "a/build.rs");
    assert_eq!(parent("a/b/Cargo.toml"), "a/b");
    assert_eq!(parent("Cargo.toml"), "");
    assert!(inside("a/b.rs", "a"));
    assert!(!inside("ab/c.rs", "a"));
    assert!(inside("x.rs", ""));
}

#[test]
fn safety_notes_reach_over_attributes_and_comment_blocks() {
    let src = "// SAFETY: the pointer is valid\n// for the call\n#[allow(unsafe_code)]\nunsafe { f() }\nlet x = 1;\nunsafe { g() }\n";
    let m = mask(src, Dialect::Rust);
    assert!(has_safety_note(&m, 3, &["SAFETY:"]));
    assert!(!has_safety_note(&m, 5, &["SAFETY:"]));
}

#[test]
fn test_layout() {
    let check = |src: &str| {
        let mut out = Vec::new();
        check_test_layout(
            "src/a.rs",
            src,
            &mask(src, Dialect::Rust),
            &Lines::All,
            &mut out,
        );
        out.len()
    };
    assert_eq!(
        check("#[cfg(test)]\n#[path = \"../tests/unit/a.rs\"]\nmod tests;\n"),
        0
    );
    assert_eq!(
        check("#[cfg(test)] #[path = \"../tests/unit/a.rs\"] mod tests;\n"),
        0
    );
    assert_eq!(check("#[cfg(test)]\nmod tests {\n}\n"), 1);
    assert_eq!(check("#[cfg(test)]\nmod tests;\n"), 1);
    assert_eq!(check("#[cfg(test)]\nuse x::y;\nmod other;\n"), 0);
}
