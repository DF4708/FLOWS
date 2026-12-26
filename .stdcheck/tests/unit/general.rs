use super::*;

#[test]
fn size_decisions() {
    let table = "path\tdecision\treason\nsrc/big.rs\tkeep\tgenerated tables\n./src/next.rs\tnext\tsplit next cycle\nsrc/none.rs\tmaybe\t?\n";
    assert!(has_decision(table, "src/big.rs"));
    assert!(has_decision(table, "src/next.rs"));
    assert!(!has_decision(table, "src/none.rs"));
    assert!(!has_decision(table, "src/other.rs"));
}

#[test]
fn markers_only_when_used_as_markers() {
    assert_eq!(marker_in("// TODO finish"), Some("TODO"));
    assert_eq!(marker_in("/// FIXME: broken"), Some("FIXME"));
    assert_eq!(marker_in("# see XXX(dave)"), Some("XXX"));
    assert_eq!(marker_in("  * TODO"), Some("TODO"));
    assert_eq!(marker_in("// its single TODO file"), None);
    assert_eq!(marker_in("// reads TODO.md first"), None);
    assert_eq!(marker_in("// TODOS are fine"), None);
    assert_eq!(marker_in("// A `TODO(...)` is a claim"), None);
}
