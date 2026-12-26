use super::*;

const SAMPLE: &str = r#"
[package]
name = "demo" # trailing comment
edition.workspace = true

[dependencies]
serde = { version = "1.0", features = [
    "derive",
] }
beta = "0.3.0-beta.2"

[target.'cfg(unix)'.dependencies]
libc = "0.2"

[[bin]]
name = "one"
path = "src/one.rs"

[[bin]]
name = "two"

[profile.release]
overflow-checks = true
"#;

#[test]
fn parses_tables_keys_and_multiline_values() {
    let m = Manifest::parse(SAMPLE);
    assert_eq!(
        m.get("package.name").map(|e| unquote(&e.value)),
        Some("demo")
    );
    assert_eq!(
        m.get("package.edition.workspace").map(|e| e.value.as_str()),
        Some("true")
    );
    let serde = m
        .get("dependencies.serde")
        .map(|e| e.value.clone())
        .unwrap_or_default();
    assert!(serde.contains("derive") && serde.ends_with('}'));
    assert_eq!(inline_field(&serde, "version").as_deref(), Some("1.0"));
    assert!(m.get("target.cfg(unix).dependencies.libc").is_some());
    assert_eq!(
        m.get("profile.release.overflow-checks").map(|e| e.line),
        Some(23)
    );
    assert!(m.has("profile"));
    assert!(!m.has("workspace"));
    let bins: Vec<_> = m
        .entries
        .iter()
        .filter(|e| e.table == "bin" && e.key == "name")
        .collect();
    assert_eq!(
        bins.iter().map(|e| e.occurrence).collect::<Vec<_>>(),
        vec![0, 1]
    );
    assert_eq!(m.table_line("dependencies"), Some(6));
}

#[test]
fn unquote_and_inline_field_edges() {
    assert_eq!(unquote("'x'"), "x");
    assert_eq!(unquote("\"\"\"y\"\"\""), "y");
    assert_eq!(unquote("true"), "true");
    assert_eq!(inline_field("{ path = \"a\" }", "version"), None);
    assert_eq!(
        inline_field("{ myversion = \"9\", version = '2' }", "version").as_deref(),
        Some("2")
    );
}

#[test]
fn hash_inside_a_string_is_not_a_comment() {
    let m = Manifest::parse("[package]\ndescription = \"a # b\"\n");
    assert_eq!(
        m.get("package.description").map(|e| unquote(&e.value)),
        Some("a # b")
    );
}
