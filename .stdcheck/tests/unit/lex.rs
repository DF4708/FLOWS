use super::*;

#[test]
fn rust_masks_strings_comments_and_keeps_lifetimes() {
    let src = "let s = \"unsafe // no\"; // TODO here\nfn f<'a>(x: &'a str) -> char { 'u' }\n/* outer /* inner */ unsafe */ let r = r#\"dbg!()\"#;\n";
    let m = mask(src, Dialect::Rust);
    assert!(!m.code[0].contains("unsafe"));
    assert!(m.comments[0].contains("TODO"));
    assert!(m.code[1].contains("'a"));
    assert!(!m.code[1].contains('u'));
    assert!(!m.code[2].contains("unsafe"));
    assert!(!m.code[2].contains("dbg"));
    assert!(m.comments[2].contains("unsafe"));
}

#[test]
fn swift_raw_and_multiline_strings_are_masked() {
    let src = "let a = #\"unsafeBitCast\"#\nlet b = \"\"\"\nUnsafePointer\n\"\"\"\nlet c = 1 // @unchecked\n";
    let m = mask(src, Dialect::Swift);
    assert!(
        m.code
            .iter()
            .all(|l| !l.contains("unsafe") && !l.contains("Unsafe"))
    );
    assert!(m.comments[4].contains("@unchecked"));
}

#[test]
fn hash_and_slash_comments() {
    let h = mask("x = '# not' # FIXME\n", Dialect::Hash);
    assert!(h.comments[0].contains("FIXME"));
    assert!(!h.comments[0].contains("not"));
    let s = mask("const u = `// no`; // XXX\n", Dialect::Slash);
    assert!(s.comments[0].contains("XXX"));
    assert!(!s.comments[0].contains("no`"));
}

#[test]
fn word_and_macro_helpers() {
    assert!(has_word("a unsafe b", "unsafe"));
    assert!(!has_word("unsafe_code", "unsafe"));
    assert!(calls_macro("todo!()", "todo"));
    assert!(calls_macro("dbg !(x)", "dbg"));
    assert!(!calls_macro("todo != 1", "todo"));
    assert!(!calls_macro("my_todo!()", "todo"));
    let ids = identifiers("@unchecked x.v5");
    assert_eq!(ids[0], (Some('@'), "unchecked"));
    assert_eq!(ids[2], (Some('.'), "v5"));
}

#[test]
fn inner_attributes_and_lint_sets() {
    let code: Vec<String> = "//! doc\n#![forbid(unsafe_code)]\n#![deny(\n    clippy::unwrap_used,\n    clippy::expect_used\n)]\nfn main() {}\n"
        .lines()
        .map(str::to_owned)
        .collect();
    let attrs = inner_attrs(&code);
    assert_eq!(attrs.len(), 2);
    assert_eq!(attrs[1].0, 3);
    assert!(lint_set(&attrs, &["forbid"], "unsafe_code"));
    assert!(!lint_set(&attrs, &["deny"], "unsafe_code"));
    assert!(lint_set(&attrs, &["deny"], "clippy::expect_used"));
    assert!(!lint_set(&attrs, &["deny"], "clippy::dbg_macro"));
}

#[test]
fn dialect_from_path() {
    assert_eq!(Dialect::for_path("a/b.rs"), Some(Dialect::Rust));
    assert_eq!(Dialect::for_path("x.swift"), Some(Dialect::Swift));
    assert_eq!(Dialect::for_path("run.sh"), Some(Dialect::Hash));
    assert_eq!(Dialect::for_path("app.tsx"), Some(Dialect::Slash));
    assert_eq!(Dialect::for_path("README.md"), None);
    assert_eq!(Dialect::for_path("Makefile"), None);
}
