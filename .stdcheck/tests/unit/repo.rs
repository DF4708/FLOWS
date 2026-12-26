use super::*;

#[test]
fn parses_zero_context_diff() {
    let diff = "diff --git a/src/a.rs b/src/a.rs\nindex 1..2 100644\n--- a/src/a.rs\n+++ b/src/a.rs\n@@ -1,0 +2,3 @@\n+x\n+y\n+z\n@@ -10 +12 @@\n-old\n+new\ndiff --git a/del.rs b/del.rs\n--- a/del.rs\n+++ b/del.rs\n@@ -3,2 +2,0 @@\n-a\n-b\n";
    let map = added_lines(diff);
    let a = map
        .get("src/a.rs")
        .map(|l| (2..=4).all(|n| l.contains(n)) && l.contains(12) && !l.contains(1));
    assert_eq!(a, Some(true));
    let d = map.get("del.rs").map(|l| (1..10).any(|n| l.contains(n)));
    assert_eq!(d, Some(false));
}

#[test]
fn plus_lines_inside_a_hunk_are_not_headers() {
    let diff =
        "diff --git a/x.rs b/x.rs\n--- a/x.rs\n+++ b/x.rs\n@@ -0,0 +1,2 @@\n+++ b/fake.rs\n+y\n";
    let map = added_lines(diff);
    assert!(map.contains_key("x.rs"));
    assert!(!map.contains_key("fake.rs"));
}

#[test]
fn default_skips() {
    assert!(skipped_by_default("target/debug/x.rs"));
    assert!(skipped_by_default("a/node_modules/b.js"));
    assert!(skipped_by_default(".claude/settings.json"));
    assert!(!skipped_by_default("src/targets.rs"));
}
