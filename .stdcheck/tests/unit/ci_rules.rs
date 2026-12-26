use super::*;

#[test]
fn continuations_and_toolchain_selectors() {
    let lines =
        logical_lines("run: cargo +1.99.1 clippy \\\n  --all-targets \\\n  -- -D warnings\nnext\n");
    assert_eq!(lines[0], "run: cargo clippy --all-targets -- -D warnings");
    assert_eq!(lines[1], "next");
    assert!(
        STEPS
            .iter()
            .any(|s| s.what.starts_with("cargo clippy") && (s.test)(&lines[0]))
    );
}
