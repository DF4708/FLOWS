//! Rust rules: target-root lint baseline, manifests, toolchain, unsafe, placeholders, test layout and rustfmt.

use std::collections::{BTreeMap, BTreeSet};
use std::io::Write;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};

use crate::lex::{
    Dialect, Masked, calls_macro, has_word, identifiers, inner_attrs, lint_set, mask,
};
use crate::manifest::{Manifest, inline_field, unquote};
use crate::repo::{Lines, Repo};
use crate::rules::{Finding, NEWEST_EDITION};

/// The clippy lints every target root denies.
const ROOT_CLIPPY: &[&str] = &[
    "clippy::unwrap_used",
    "clippy::expect_used",
    "clippy::dbg_macro",
];

/// Dependency table names whose entries carry version requirements.
const DEP_TABLES: &[&str] = &["dependencies", "dev-dependencies", "build-dependencies"];

/// A parsed Cargo manifest with its folder ("" for the repository root).
struct Pkg {
    rel: String,
    dir: String,
    manifest: Manifest,
}

/// Run options for the Rust rules.
#[derive(Clone, Copy, Debug)]
pub struct Options {
    pub fmt: bool,
}

/// Joins a folder and a relative path the way repository paths are written.
fn join(dir: &str, name: &str) -> String {
    let name = name.strip_prefix("./").unwrap_or(name);
    if dir.is_empty() {
        name.to_owned()
    } else {
        format!("{dir}/{name}")
    }
}

/// Returns the folder of a repository path ("" at the root).
fn parent(rel: &str) -> &str {
    rel.rsplit_once('/').map_or("", |(d, _)| d)
}

/// Reports whether `rel` lies inside folder `dir` ("" holds everything).
fn inside(rel: &str, dir: &str) -> bool {
    dir.is_empty() || rel.strip_prefix(dir).is_some_and(|r| r.starts_with('/'))
}

/// Runs every Rust rule over the repository.
pub fn check(repo: &Repo, islands: &BTreeSet<String>, opts: Options, out: &mut Vec<Finding>) {
    let pkgs = load_manifests(repo);
    let roots = workspace_roots(&pkgs);
    let owner = |rel: &str| -> Option<&Pkg> {
        pkgs.values()
            .filter(|p| p.manifest.has("package") && inside(rel, &p.dir))
            .max_by_key(|p| p.dir.len())
    };
    let island_pkgs: BTreeSet<&str> = islands
        .iter()
        .filter_map(|f| owner(f).map(|p| p.rel.as_str()))
        .collect();

    for pkg in pkgs.values() {
        let root_rel = roots
            .get(&pkg.rel)
            .cloned()
            .unwrap_or_else(|| pkg.rel.clone());
        let root = pkgs.get(&root_rel).unwrap_or(pkg);
        let manifest_changed = repo.is_changed(&pkg.rel);
        if pkg.manifest.has("package") {
            let island = island_pkgs.contains(pkg.rel.as_str());
            for target in target_roots(repo, pkg, &pkgs) {
                if manifest_changed || repo.is_changed(&target) {
                    check_root(repo, &target, island, out);
                }
            }
            if manifest_changed {
                check_edition(pkg, root, out);
            }
        }
        if let Some(lines) = repo.changed.get(&pkg.rel) {
            check_dependencies(pkg, lines, out);
            if root_rel == pkg.rel {
                check_workspace_root(repo, pkg, out);
            }
        }
    }

    check_toolchains(repo, out);

    let mut fmt_jobs = Vec::new();
    for (rel, lines) in &repo.changed {
        if Dialect::for_path(rel) != Some(Dialect::Rust) {
            continue;
        }
        let Some(text) = repo.read(rel) else {
            continue;
        };
        let masked = mask(&text, Dialect::Rust);
        check_lines(rel, &text, &masked, lines, islands.contains(rel), out);
        if opts.fmt && !generated(&text) {
            let edition = owner(rel).map_or_else(
                || NEWEST_EDITION.to_owned(),
                |p| {
                    let root_rel = roots.get(&p.rel).cloned().unwrap_or_else(|| p.rel.clone());
                    resolved_edition(p, pkgs.get(&root_rel).unwrap_or(p))
                        .unwrap_or_else(|| "2015".to_owned())
                },
            );
            fmt_jobs.push(FmtJob {
                rel: rel.clone(),
                text,
                edition,
                config: rustfmt_config(&repo.root, rel),
            });
        }
    }
    out.extend(run_rustfmt(fmt_jobs));
}

// Parses every Cargo.toml the repository holds.
fn load_manifests(repo: &Repo) -> BTreeMap<String, Pkg> {
    repo.files
        .iter()
        .filter(|f| f.rsplit('/').next() == Some("Cargo.toml"))
        .filter_map(|rel| {
            let text = repo.read(rel)?;
            Some((
                rel.clone(),
                Pkg {
                    rel: rel.clone(),
                    dir: parent(rel).to_owned(),
                    manifest: Manifest::parse(&text),
                },
            ))
        })
        .collect()
}

// Maps each manifest to its workspace root: the nearest manifest at or above it with a [workspace] table.
fn workspace_roots(pkgs: &BTreeMap<String, Pkg>) -> BTreeMap<String, String> {
    let mut map = BTreeMap::new();
    for pkg in pkgs.values() {
        let mut dir = pkg.dir.as_str();
        let found = loop {
            let candidate = join(dir, "Cargo.toml");
            if pkgs
                .get(&candidate)
                .is_some_and(|p| p.manifest.has("workspace"))
            {
                break Some(candidate);
            }
            if dir.is_empty() {
                break None;
            }
            dir = parent(dir);
        };
        map.insert(pkg.rel.clone(), found.unwrap_or_else(|| pkg.rel.clone()));
    }
    map
}

// Lists the crate roots of a package: lib, bins, build script, examples, tests and benches.
fn target_roots(repo: &Repo, pkg: &Pkg, pkgs: &BTreeMap<String, Pkg>) -> BTreeSet<String> {
    let m = &pkg.manifest;
    let auto = |key: &str| {
        m.get(&format!("package.{key}"))
            .is_none_or(|e| e.value != "false")
    };
    let mut roots = BTreeSet::new();
    let mut add = |rel: String| {
        if repo.exists(&rel) {
            roots.insert(rel);
        }
    };
    match m.get("lib.path") {
        Some(e) => add(join(&pkg.dir, unquote(&e.value))),
        None if auto("autolib") => add(join(&pkg.dir, "src/lib.rs")),
        None => {}
    }
    if auto("autobins") {
        add(join(&pkg.dir, "src/main.rs"));
    }
    match m.get("package.build") {
        Some(e) if e.value == "false" => {}
        Some(e) if e.value.starts_with(['"', '\'']) => add(join(&pkg.dir, unquote(&e.value))),
        _ => add(join(&pkg.dir, "build.rs")),
    }
    for e in &m.entries {
        if matches!(e.table.as_str(), "bin" | "test" | "example" | "bench") && e.key == "path" {
            add(join(&pkg.dir, unquote(&e.value)));
        }
    }
    let kinds = [
        ("src/bin", "autobins"),
        ("examples", "autoexamples"),
        ("tests", "autotests"),
        ("benches", "autobenches"),
    ];
    for (folder, key) in kinds {
        if !auto(key) {
            continue;
        }
        let base = join(&pkg.dir, folder);
        for f in repo.files.range(format!("{base}/")..) {
            let Some(rest) = f.strip_prefix(&format!("{base}/")) else {
                break;
            };
            let parts: Vec<&str> = rest.split('/').collect();
            let is_root = match parts.as_slice() {
                [file] => file.ends_with(".rs"),
                [sub, "main.rs"] => !pkgs.contains_key(&join(&base, &format!("{sub}/Cargo.toml"))),
                _ => false,
            };
            if is_root {
                add(f.clone());
            }
        }
    }
    roots
}

// Checks the inner-attribute baseline of one crate root.
fn check_root(repo: &Repo, rel: &str, island: bool, out: &mut Vec<Finding>) {
    let Some(text) = repo.read(rel) else {
        return;
    };
    let attrs = inner_attrs(&mask(&text, Dialect::Rust).code);
    let forbid = lint_set(&attrs, &["forbid"], "unsafe_code");
    let island_deny = lint_set(&attrs, &["deny", "forbid"], "unsafe_code")
        && lint_set(&attrs, &["deny", "forbid"], "unsafe_op_in_unsafe_fn");
    if !(forbid || island && island_deny) {
        let want = if island {
            "#![deny(unsafe_code)] and #![deny(unsafe_op_in_unsafe_fn)] (declared island package)"
        } else {
            "#![forbid(unsafe_code)]"
        };
        out.push(Finding::new(
            "SC-R01",
            rel,
            1,
            format!("crate root lacks {want}"),
        ));
    }
    let missing: Vec<&str> = ROOT_CLIPPY
        .iter()
        .filter(|l| !lint_set(&attrs, &["deny", "forbid"], l))
        .copied()
        .collect();
    if !missing.is_empty() {
        out.push(Finding::new(
            "SC-R02",
            rel,
            1,
            format!("crate root does not deny {}", missing.join(", ")),
        ));
    }
}

// Resolves a package's edition, following `edition.workspace = true` to the workspace root.
fn resolved_edition(pkg: &Pkg, root: &Pkg) -> Option<String> {
    let m = &pkg.manifest;
    let inherited = m
        .get("package.edition.workspace")
        .is_some_and(|e| e.value == "true")
        || m.get("package.edition")
            .is_some_and(|e| e.value.starts_with('{') && e.value.contains("workspace"));
    if inherited {
        return root
            .manifest
            .get("workspace.package.edition")
            .map(|e| unquote(&e.value).to_owned());
    }
    Some(
        m.get("package.edition")
            .map_or_else(|| "2015".to_owned(), |e| unquote(&e.value).to_owned()),
    )
}

// Checks that a package uses the newest edition.
fn check_edition(pkg: &Pkg, root: &Pkg, out: &mut Vec<Finding>) {
    let m = &pkg.manifest;
    let line = m
        .get("package.edition")
        .or_else(|| m.get("package.edition.workspace"))
        .map(|e| e.line)
        .or_else(|| m.table_line("package"))
        .unwrap_or(0);
    match resolved_edition(pkg, root) {
        Some(ed) if ed == NEWEST_EDITION => {}
        Some(ed) => out.push(Finding::new(
            "SC-R07",
            &pkg.rel,
            line,
            format!("edition {ed}; the newest stable edition is {NEWEST_EDITION}"),
        )),
        None => out.push(Finding::new(
            "SC-R07",
            &pkg.rel,
            line,
            "edition inherited from the workspace, which sets no workspace.package.edition",
        )),
    }
}

// Reports whether a version requirement names a pre-release.
pub fn is_prerelease(req: &str) -> bool {
    req.split(',').any(|part| {
        let v = part
            .trim()
            .trim_start_matches(['=', '^', '~', '>', '<', ' ']);
        v.chars().next().is_some_and(|c| c.is_ascii_digit()) && v.contains('-')
    })
}

// Checks the dependency entries on changed lines for pre-release versions.
fn check_dependencies(pkg: &Pkg, lines: &Lines, out: &mut Vec<Finding>) {
    for e in &pkg.manifest.entries {
        if !lines.contains(e.line) {
            continue;
        }
        let full = e.full_key();
        let parts: Vec<&str> = full.split('.').collect();
        let Some(at) = parts.iter().position(|p| DEP_TABLES.contains(p)) else {
            continue;
        };
        let req = match &parts[at + 1..] {
            [name] if !name.is_empty() => {
                if e.value.starts_with('{') {
                    inline_field(&e.value, "version")
                } else {
                    Some(unquote(&e.value).to_owned())
                }
            }
            [_, "version"] => Some(unquote(&e.value).to_owned()),
            _ => None,
        };
        if let Some(req) = req.filter(|r| is_prerelease(r)) {
            out.push(Finding::new(
                "SC-R12",
                &pkg.rel,
                e.line,
                format!("pre-release dependency version `{req}`"),
            ));
        }
    }
}

// Checks a workspace root manifest: release overflow checks, ignored workspace profiles and Cargo.lock.
fn check_workspace_root(repo: &Repo, pkg: &Pkg, out: &mut Vec<Finding>) {
    let m = &pkg.manifest;
    match m.get("profile.release.overflow-checks") {
        Some(e) if e.value == "true" => {}
        Some(e) => out.push(Finding::new(
            "SC-R06",
            &pkg.rel,
            e.line,
            "[profile.release] sets overflow-checks to something other than true",
        )),
        None => out.push(Finding::new(
            "SC-R06",
            &pkg.rel,
            m.table_line("profile.release").unwrap_or(0),
            "[profile.release] does not set overflow-checks = true",
        )),
    }
    if m.has("workspace.profile") {
        let line = m
            .tables
            .iter()
            .find(|t| t.name.starts_with("workspace.profile"))
            .map(|t| t.line)
            .unwrap_or(0);
        out.push(Finding::new(
            "SC-R06",
            &pkg.rel,
            line,
            "[workspace.profile.*] is not a Cargo table and is ignored; move it to [profile.*]",
        ));
    }
    if !repo.exists(&join(&pkg.dir, "Cargo.lock")) {
        out.push(Finding::new(
            "SC-R13",
            &pkg.rel,
            0,
            "no committed Cargo.lock beside this workspace root",
        ));
    }
}

// Checks each changed toolchain file for the stable channel.
fn check_toolchains(repo: &Repo, out: &mut Vec<Finding>) {
    for rel in repo.changed.keys() {
        let name = rel.rsplit('/').next().unwrap_or(rel);
        if name != "rust-toolchain.toml" && name != "rust-toolchain" {
            continue;
        }
        let Some(text) = repo.read(rel) else {
            continue;
        };
        let toml_like = name.ends_with(".toml") || text.contains("[toolchain]");
        let (channel, line) = if toml_like {
            let m = Manifest::parse(&text);
            match m.get("toolchain.channel") {
                Some(e) => (unquote(&e.value).to_owned(), e.line),
                None => continue,
            }
        } else {
            match text.lines().enumerate().find(|(_, l)| !l.trim().is_empty()) {
                Some((at, l)) => (l.trim().to_owned(), at + 1),
                None => continue,
            }
        };
        if channel != "stable" {
            out.push(Finding::new(
                "SC-R05",
                rel,
                line,
                format!("toolchain channel `{channel}`; use channel = \"stable\""),
            ));
        }
    }
}

// Reports whether a comment at or just above line `idx` documents an unsafe site.
fn has_safety_note(masked: &Masked, idx: usize, markers: &[&str]) -> bool {
    let noted = |i: usize| markers.iter().any(|m| masked.comments[i].contains(m));
    if noted(idx) {
        return true;
    }
    let mut i = idx;
    while i > 0 {
        i -= 1;
        let code = masked.code[i].trim();
        let comment = masked.comments[i].trim();
        if code.is_empty() && comment.is_empty() {
            return false;
        }
        if !code.is_empty() && !code.starts_with("#[") {
            return false;
        }
        if noted(i) {
            return true;
        }
    }
    false
}

/// Checks the changed lines of one Rust file.
fn check_lines(
    rel: &str,
    raw: &str,
    masked: &Masked,
    lines: &Lines,
    island: bool,
    out: &mut Vec<Finding>,
) {
    let in_tests = rel.split('/').any(|c| c == "tests");
    for (at, code) in masked.code.iter().enumerate() {
        let n = at + 1;
        if !lines.contains(n) {
            continue;
        }
        let unsafe_here = identifiers(code)
            .iter()
            .any(|(prev, w)| *w == "unsafe" && *prev != Some('#'));
        if unsafe_here {
            if !island {
                out.push(Finding::new(
                    "SC-R08",
                    rel,
                    n,
                    "unsafe Rust outside a declared island file",
                ));
            } else if !has_safety_note(masked, at, &["SAFETY:", "# Safety"]) {
                out.push(Finding::new(
                    "SC-R08",
                    rel,
                    n,
                    "unsafe site in an island file without a SAFETY: comment",
                ));
            }
        }
        for name in ["todo", "unimplemented"] {
            if calls_macro(code, name) {
                out.push(Finding::new(
                    "SC-R09",
                    rel,
                    n,
                    format!("{name}!() placeholder"),
                ));
            }
        }
        if calls_macro(code, "dbg") {
            out.push(Finding::new("SC-R10", rel, n, "dbg!() debug output"));
        }
    }
    for attr in inner_attrs(&masked.code) {
        if !lines.contains(attr.0) {
            continue;
        }
        if attr.1.starts_with("#![feature(") {
            out.push(Finding::new(
                "SC-R04",
                rel,
                attr.0,
                "#![feature] needs a nightly toolchain",
            ));
        }
        if lint_set(std::slice::from_ref(&attr), &["deny", "forbid"], "warnings") {
            out.push(Finding::new(
                "SC-R03",
                rel,
                attr.0,
                "blanket deny(warnings) in source; enforce warnings in CI with -D warnings",
            ));
        }
    }
    if !in_tests {
        check_test_layout(rel, raw, masked, lines, out);
    }
}

// Checks that #[cfg(test)] modules load their tests from tests/unit/ through #[path].
fn check_test_layout(rel: &str, raw: &str, masked: &Masked, lines: &Lines, out: &mut Vec<Finding>) {
    let raw_lines: Vec<&str> = raw.lines().collect();
    let mut cfg_line: Option<usize> = None;
    let mut path_ok = false;
    for (at, code) in masked.code.iter().enumerate() {
        let squeezed: String = code.chars().filter(|c| !c.is_whitespace()).collect();
        if squeezed.is_empty() {
            continue;
        }
        if squeezed.contains("#[cfg(test)]") {
            cfg_line = Some(at);
        }
        if squeezed.contains("#[path")
            && raw_lines.get(at).is_some_and(|r| r.contains("tests/unit/"))
        {
            path_ok = true;
        }
        if let Some(cfg) = cfg_line.filter(|_| has_word(code, "mod")) {
            let in_scope = lines.contains(at + 1) || lines.contains(cfg + 1);
            let inline = code.contains('{');
            if in_scope && (inline || !path_ok) {
                let why = if inline {
                    "inline #[cfg(test)] module; move the tests to tests/unit/<module>.rs and include them with #[path]"
                } else {
                    "#[cfg(test)] module not loaded from tests/unit/ through #[path = \"...\"]"
                };
                out.push(Finding::new("SC-R11", rel, at + 1, why));
            }
        }
        if !squeezed.starts_with("#[") || has_word(code, "mod") {
            cfg_line = None;
            path_ok = false;
        }
    }
}

// Reports whether a file says it is generated.
fn generated(text: &str) -> bool {
    text.lines().take(5).any(|l| l.contains("@generated"))
}

// Finds the nearest rustfmt.toml or .rustfmt.toml at or above the file's folder.
fn rustfmt_config(root: &Path, rel: &str) -> Option<PathBuf> {
    let mut dir = parent(rel);
    loop {
        for name in ["rustfmt.toml", ".rustfmt.toml"] {
            let candidate = root.join(join(dir, name));
            if candidate.is_file() {
                return Some(candidate);
            }
        }
        if dir.is_empty() {
            return None;
        }
        dir = parent(dir);
    }
}

/// One file to compare against its rustfmt output.
struct FmtJob {
    rel: String,
    text: String,
    edition: String,
    config: Option<PathBuf>,
}

// Formats each job with rustfmt in parallel and reports the files whose output differs.
fn run_rustfmt(jobs: Vec<FmtJob>) -> Vec<Finding> {
    if jobs.is_empty() {
        return Vec::new();
    }
    let workers = std::thread::available_parallelism()
        .map_or(4, |n| n.get())
        .min(jobs.len());
    let chunk = jobs.len().div_ceil(workers);
    std::thread::scope(|scope| {
        let handles: Vec<_> = jobs
            .chunks(chunk)
            .map(|part| scope.spawn(move || part.iter().filter_map(format_one).collect::<Vec<_>>()))
            .collect();
        handles
            .into_iter()
            .flat_map(|h| {
                h.join().unwrap_or_else(|_| {
                    vec![Finding::new(
                        "SC-X02",
                        "",
                        0,
                        "a rustfmt worker thread panicked",
                    )]
                })
            })
            .collect()
    })
}

// Formats one job and returns a finding when the file is not rustfmt-clean.
fn format_one(job: &FmtJob) -> Option<Finding> {
    let mut cmd = Command::new("rustfmt");
    cmd.args(["--edition", &job.edition, "--emit", "stdout"]);
    if let Some(cfg) = &job.config {
        cmd.arg("--config-path").arg(cfg);
    }
    let spawned = cmd
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn();
    let mut child = match spawned {
        Ok(c) => c,
        Err(e) => {
            return Some(Finding::new(
                "SC-X02",
                &job.rel,
                0,
                format!("UNKNOWN: rustfmt could not run ({e}); formatting unchecked"),
            ));
        }
    };
    let output = std::thread::scope(|scope| {
        if let Some(mut stdin) = child.stdin.take() {
            let text = job.text.as_bytes();
            scope.spawn(move || stdin.write_all(text));
        }
        child.wait_with_output()
    });
    let output = match output {
        Ok(o) => o,
        Err(e) => {
            return Some(Finding::new(
                "SC-X02",
                &job.rel,
                0,
                format!("UNKNOWN: rustfmt failed ({e})"),
            ));
        }
    };
    if !output.status.success() {
        let err = String::from_utf8_lossy(&output.stderr);
        let first = err.lines().next().unwrap_or("no message").to_owned();
        return Some(Finding::new(
            "SC-R14",
            &job.rel,
            0,
            format!("rustfmt cannot format this file: {first}"),
        ));
    }
    let formatted = String::from_utf8_lossy(&output.stdout);
    if formatted == job.text {
        return None;
    }
    let line = job
        .text
        .lines()
        .zip(formatted.lines())
        .position(|(a, b)| a != b)
        .map_or_else(
            || job.text.lines().count().min(formatted.lines().count()) + 1,
            |i| i + 1,
        );
    Some(Finding::new(
        "SC-R14",
        &job.rel,
        line,
        "not rustfmt-formatted from this line; run cargo fmt",
    ))
}

#[cfg(test)]
#[path = "../tests/unit/rust_rules.rs"]
mod tests;
