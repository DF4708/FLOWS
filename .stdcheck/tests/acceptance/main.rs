//! Acceptance tests: each rule on code that should pass and code that should fail, in every scope mode.
#![forbid(unsafe_code)]
#![deny(clippy::unwrap_used, clippy::expect_used, clippy::dbg_macro)]

#[cfg(test)]
mod fx {
    use std::path::{Path, PathBuf};
    use std::process::Command;
    use std::sync::atomic::{AtomicUsize, Ordering};

    static NEXT: AtomicUsize = AtomicUsize::new(0);

    pub const MANIFEST: &str = "[package]\nname = \"good\"\nversion = \"0.1.0\"\nedition = \"2024\"\n\n[profile.release]\noverflow-checks = true\n";
    pub const LIB: &str = "//! Good crate.\n#![forbid(unsafe_code)]\n#![deny(clippy::unwrap_used, clippy::expect_used, clippy::dbg_macro)]\n\npub fn add(a: u32, b: u32) -> u32 {\n    a + b\n}\n";
    pub const CI: &str = "on: push\njobs:\n  rust:\n    runs-on: ubuntu-latest\n    steps:\n      - run: cargo check --all-targets\n      - run: cargo clippy --all-targets -- -D warnings\n      - run: cargo test\n      - run: cargo fmt --all --check\n      - run: ./scripts/std.sh\n";
    pub const STD_SH: &str = "#!/bin/sh\nstdcheck check --since origin/main\n";

    /// A temporary git repository holding a fixture project.
    pub struct Fx {
        pub dir: PathBuf,
    }

    impl Drop for Fx {
        fn drop(&mut self) {
            let _ = std::fs::remove_dir_all(&self.dir);
        }
    }

    /// The result of one checker run.
    pub struct Run {
        pub code: i32,
        pub out: String,
    }

    impl Run {
        pub fn has(&self, status: &str, rule: &str) -> bool {
            self.out
                .lines()
                .any(|l| l.starts_with(status) && l.split_whitespace().nth(1) == Some(rule))
        }
        pub fn count(&self, rule: &str) -> usize {
            self.out
                .lines()
                .filter(|l| l.split_whitespace().nth(1) == Some(rule))
                .count()
        }
    }

    fn git(dir: &Path, args: &[&str]) {
        let st = Command::new("git")
            .arg("-C")
            .arg(dir)
            .args(args)
            .output()
            .unwrap();
        assert!(
            st.status.success(),
            "git {args:?}: {}",
            String::from_utf8_lossy(&st.stderr)
        );
    }

    /// Builds a repository from files and commits them as the base.
    pub fn repo(files: &[(&str, &str)]) -> Fx {
        let fx = plain(files);
        git(&fx.dir, &["init", "-q", "-b", "main"]);
        git(&fx.dir, &["config", "user.email", "t@example.invalid"]);
        git(&fx.dir, &["config", "user.name", "t"]);
        git(&fx.dir, &["config", "commit.gpgsign", "false"]);
        git(&fx.dir, &["add", "-A"]);
        git(&fx.dir, &["commit", "-q", "--allow-empty", "-m", "base"]);
        fx
    }

    /// Builds a plain folder (no git) from files.
    pub fn plain(files: &[(&str, &str)]) -> Fx {
        let n = NEXT.fetch_add(1, Ordering::SeqCst);
        let dir = std::env::temp_dir().join(format!("stdcheck-acc-{}-{n}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        let fx = Fx {
            dir: dir.canonicalize().unwrap(),
        };
        for (p, c) in files {
            fx.write(p, c);
        }
        fx
    }

    /// The good base crate plus extra files.
    pub fn good(extra: &[(&str, &str)]) -> Fx {
        let mut files = vec![
            ("Cargo.toml", MANIFEST),
            ("Cargo.lock", "version = 4\n"),
            ("src/lib.rs", LIB),
        ];
        files.extend_from_slice(extra);
        repo(&files)
    }

    impl Fx {
        pub fn write(&self, rel: &str, content: &str) {
            let path = self.dir.join(rel);
            if let Some(parent) = path.parent() {
                std::fs::create_dir_all(parent).unwrap();
            }
            std::fs::write(path, content).unwrap();
        }

        pub fn remove(&self, rel: &str) {
            std::fs::remove_file(self.dir.join(rel)).unwrap();
        }

        /// Writes and stages files.
        pub fn stage(&self, files: &[(&str, &str)]) {
            for (p, c) in files {
                self.write(p, c);
            }
            git(&self.dir, &["add", "-A"]);
        }

        pub fn commit(&self) {
            git(&self.dir, &["commit", "-q", "-m", "next"]);
        }

        pub fn check(&self, args: &[&str]) -> Run {
            self.check_env(args, None)
        }

        pub fn check_env(&self, args: &[&str], path_env: Option<&Path>) -> Run {
            let mut cmd = Command::new(env!("CARGO_BIN_EXE_stdcheck"));
            cmd.arg("check").arg("--root").arg(&self.dir).args(args);
            if let Some(p) = path_env {
                cmd.env("PATH", p);
            }
            let out = cmd.output().unwrap();
            Run {
                code: out.status.code().unwrap_or(-1),
                out: format!(
                    "{}{}",
                    String::from_utf8_lossy(&out.stdout),
                    String::from_utf8_lossy(&out.stderr)
                ),
            }
        }
    }
}

use fx::*;

const BIN_GOOD: &str = "#![forbid(unsafe_code)]\n#![deny(clippy::unwrap_used, clippy::expect_used, clippy::dbg_macro)]\n\nfn main() {}\n";
const BIN_BARE: &str = "fn main() {}\n";

#[test]
fn good_project_passes_every_mode() {
    let fx = good(&[(".github/workflows/ci.yml", CI), ("scripts/std.sh", STD_SH)]);
    let all = fx.check(&["--all"]);
    assert_eq!(all.code, 0, "{}", all.out);
    assert_eq!(fx.check(&["--staged"]).code, 0);
    assert_eq!(fx.check(&[]).code, 0);
    assert_eq!(fx.check(&["--since", "HEAD"]).code, 0);
    assert_eq!(fx.check(&["--files", "src/lib.rs"]).code, 0);
}

#[test]
fn r01_r02_target_roots() {
    let fx = good(&[]);
    fx.stage(&[
        ("src/bin/tool.rs", BIN_BARE),
        ("examples/demo/main.rs", BIN_BARE),
        ("build.rs", BIN_BARE),
    ]);
    let r = fx.check(&["--staged"]);
    assert_eq!(r.code, 1);
    assert_eq!(r.count("SC-R01"), 3, "{}", r.out);
    assert_eq!(r.count("SC-R02"), 3, "{}", r.out);
    fx.stage(&[
        ("src/bin/tool.rs", BIN_GOOD),
        ("examples/demo/main.rs", BIN_GOOD),
        ("build.rs", BIN_GOOD),
    ]);
    let r = fx.check(&["--staged"]);
    assert_eq!(r.code, 0, "{}", r.out);
    let partial = "#![forbid(unsafe_code)]\n#![deny(clippy::unwrap_used)]\n\nfn main() {}\n";
    fx.stage(&[("src/bin/tool.rs", partial)]);
    let r = fx.check(&["--staged"]);
    assert!(
        r.out.contains("clippy::expect_used, clippy::dbg_macro"),
        "{}",
        r.out
    );
    assert!(!r.has("FAIL", "SC-R01"));
}

#[test]
fn r01_r08_islands() {
    let island_lib = "#![deny(unsafe_code)]\n#![deny(unsafe_op_in_unsafe_fn)]\n#![deny(clippy::unwrap_used, clippy::expect_used, clippy::dbg_macro)]\n\npub mod ffi;\n";
    let noted = "#[allow(unsafe_code)]\npub fn f() {\n    // SAFETY: [UI-1.1] the length is checked above\n    unsafe { core::hint::unreachable_unchecked() }\n}\n";
    let fx = good(&[(
        ".assurance/sqa/islands/UI-1.md",
        "island_file: `src/ffi.rs`\n",
    )]);
    fx.stage(&[("src/lib.rs", island_lib), ("src/ffi.rs", noted)]);
    let r = fx.check(&["--staged", "--no-fmt"]);
    assert_eq!(r.code, 0, "{}", r.out);
    let bare = "#[allow(unsafe_code)]\npub fn f() {\n    unsafe { core::hint::unreachable_unchecked() }\n}\n";
    fx.stage(&[("src/ffi.rs", bare)]);
    let r = fx.check(&["--staged", "--no-fmt"]);
    assert!(
        r.has("FAIL", "SC-R08") && r.out.contains("without a SAFETY"),
        "{}",
        r.out
    );

    let plain_pkg = good(&[]);
    plain_pkg.stage(&[("src/lib.rs", island_lib), ("src/ffi.rs", noted)]);
    let r = plain_pkg.check(&["--staged", "--no-fmt"]);
    assert!(r.has("FAIL", "SC-R01"), "{}", r.out);
    assert!(r.has("FAIL", "SC-R08"), "{}", r.out);
}

#[test]
fn r02_exception_and_x01() {
    let fx = good(&[(
        ".stdcheck-exceptions.tsv",
        "# RULE\tPATH\tREASON\tDECIDED_BY\tDATE\nSC-R02\tsrc/bin\tLegacy tool kept until cycle 3\tD. Foster\t2026-12-25\n",
    )]);
    fx.stage(&[(
        "src/bin/tool.rs",
        "#![forbid(unsafe_code)]\n\nfn main() {}\n",
    )]);
    let r = fx.check(&["--staged"]);
    assert_eq!(r.code, 0, "{}", r.out);
    assert!(r.has("EXCEPTED", "SC-R02"));
    fx.stage(&[(
        ".stdcheck-exceptions.tsv",
        "SC-R08\tsrc\tFFI needs it badly\towner\t2026-12-25\n",
    )]);
    let r = fx.check(&["--staged"]);
    assert!(
        r.has("FAIL", "SC-X01") && r.has("FAIL", "SC-R02"),
        "{}",
        r.out
    );
    fx.stage(&[(
        ".stdcheck-exceptions.tsv",
        "SC-R02\tsrc\tno date given here\towner\n",
    )]);
    assert!(fx.check(&["--staged"]).has("FAIL", "SC-X01"));
}

#[test]
fn r03_r04_attributes() {
    let fx = good(&[]);
    let bad = LIB.replace(
        "//! Good crate.\n",
        "//! Good crate.\n#![feature(never_type)]\n#![deny(warnings)]\n",
    );
    fx.stage(&[("src/lib.rs", &bad)]);
    let r = fx.check(&["--staged"]);
    assert!(
        r.has("FAIL", "SC-R03") && r.has("FAIL", "SC-R04"),
        "{}",
        r.out
    );
    let fine = LIB.replace(
        "//! Good crate.\n",
        "//! Good crate, deny(warnings) is set in CI.\n",
    );
    fx.stage(&[("src/lib.rs", &fine)]);
    assert_eq!(fx.check(&["--staged"]).code, 0);
}

#[test]
fn r05_toolchain() {
    let fx = good(&[]);
    fx.stage(&[("rust-toolchain.toml", "[toolchain]\nchannel = \"1.99.1\"\n")]);
    assert!(fx.check(&["--staged"]).has("FAIL", "SC-R05"));
    fx.stage(&[(
        "rust-toolchain.toml",
        "[toolchain]\nchannel = \"stable\"\ncomponents = [\"clippy\"]\n",
    )]);
    assert_eq!(fx.check(&["--staged"]).code, 0);
    fx.remove("rust-toolchain.toml");
    fx.stage(&[("rust-toolchain", "nightly-2026-05-24\n")]);
    assert!(fx.check(&["--staged"]).has("FAIL", "SC-R05"));
}

#[test]
fn r06_overflow_checks() {
    let fx = good(&[]);
    fx.stage(&[(
        "Cargo.toml",
        "[package]\nname = \"good\"\nversion = \"0.1.0\"\nedition = \"2024\"\n",
    )]);
    assert!(fx.check(&["--staged"]).has("FAIL", "SC-R06"));
    let ws =
        "[workspace]\nmembers = [\"a\"]\n\n[workspace.profile.release]\noverflow-checks = true\n";
    let fx = repo(&[
        ("Cargo.toml", ws),
        ("Cargo.lock", "version = 4\n"),
        (
            "a/Cargo.toml",
            "[package]\nname = \"a\"\nversion = \"0.1.0\"\nedition = \"2024\"\n",
        ),
        ("a/src/lib.rs", LIB),
    ]);
    let r = fx.check(&["--all"]);
    assert!(r.out.contains("ignored"), "{}", r.out);
    assert_eq!(r.count("SC-R06"), 2, "{}", r.out);
}

#[test]
fn r07_edition() {
    let fx = good(&[]);
    fx.stage(&[("Cargo.toml", &MANIFEST.replace("2024", "2021"))]);
    assert!(fx.check(&["--staged"]).has("FAIL", "SC-R07"));
    fx.stage(&[("Cargo.toml", &MANIFEST.replace("edition = \"2024\"\n", ""))]);
    assert!(fx.check(&["--staged"]).out.contains("edition 2015"));
    let ws = "[workspace]\nmembers = [\"a\"]\n\n[workspace.package]\nedition = \"2024\"\n\n[profile.release]\noverflow-checks = true\n";
    let fx = repo(&[
        ("Cargo.toml", ws),
        ("Cargo.lock", "version = 4\n"),
        (
            "a/Cargo.toml",
            "[package]\nname = \"a\"\nversion = \"0.1.0\"\nedition.workspace = true\n",
        ),
        ("a/src/lib.rs", LIB),
    ]);
    let r = fx.check(&["--all", "--no-fmt"]);
    assert!(!r.has("FAIL", "SC-R07"), "{}", r.out);
}

#[test]
fn r09_r10_placeholders() {
    let fx = good(&[]);
    let bad = format!(
        "{LIB}\npub fn later() -> u32 {{\n    dbg!(1);\n    todo!()\n}}\n\npub fn never() {{\n    unimplemented!()\n}}\n"
    );
    fx.stage(&[("src/lib.rs", &bad)]);
    let r = fx.check(&["--staged"]);
    assert_eq!(r.count("SC-R09"), 2, "{}", r.out);
    assert!(r.has("FAIL", "SC-R10"));
    let fine = format!(
        "{LIB}\npub fn text() -> &'static str {{\n    \"todo!() and dbg!() in a string\"\n}}\n"
    );
    fx.stage(&[("src/lib.rs", &fine)]);
    assert_eq!(fx.check(&["--staged"]).code, 0);
}

#[test]
fn r11_unit_test_layout() {
    let fx = good(&[]);
    let inline = format!("{LIB}\n#[cfg(test)]\nmod tests {{\n    #[test]\n    fn t() {{}}\n}}\n");
    fx.stage(&[("src/lib.rs", &inline)]);
    assert!(fx.check(&["--staged"]).has("FAIL", "SC-R11"));
    let hub = format!("{LIB}\n#[cfg(test)]\n#[path = \"../tests/unit/lib.rs\"]\nmod tests;\n");
    fx.stage(&[
        ("src/lib.rs", &hub),
        ("tests/unit/lib.rs", "#[test]\nfn t() {}\n"),
    ]);
    let r = fx.check(&["--staged"]);
    assert_eq!(r.code, 0, "{}", r.out);
}

#[test]
fn r12_prerelease_dependency() {
    let fx = good(&[]);
    let m = format!(
        "{MANIFEST}\n[dependencies]\nfoo = \"1.0.0-beta.1\"\nbar = {{ version = \"0.2\" }}\n\n[dev-dependencies.baz]\nversion = \"2.0.0-rc.1\"\n"
    );
    fx.stage(&[("Cargo.toml", &m)]);
    let r = fx.check(&["--staged"]);
    assert_eq!(r.count("SC-R12"), 2, "{}", r.out);
    let ok = format!("{MANIFEST}\n[dependencies]\nfoo = \"1.0.0\"\n");
    fx.stage(&[("Cargo.toml", &ok)]);
    assert_eq!(fx.check(&["--staged"]).code, 0);
}

#[test]
fn r13_lockfile_warns_only() {
    let fx = good(&[]);
    fx.remove("Cargo.lock");
    fx.stage(&[("Cargo.toml", &format!("{MANIFEST}\n"))]);
    let r = fx.check(&["--staged"]);
    assert_eq!(r.code, 0, "{}", r.out);
    assert!(r.has("WARN", "SC-R13"));
}

#[test]
fn r14_rustfmt() {
    let fx = good(&[]);
    fx.stage(&[("src/lib.rs", &LIB.replace("    a + b\n", "        a+b\n"))]);
    let r = fx.check(&["--staged"]);
    assert!(
        r.has("FAIL", "SC-R14") && r.out.contains("src/lib.rs:6"),
        "{}",
        r.out
    );
    fx.write("rustfmt.toml", "hard_tabs = true\n");
    fx.stage(&[("src/lib.rs", &LIB.replace("    a + b\n", "\ta + b\n"))]);
    let r = fx.check(&["--staged"]);
    assert_eq!(r.code, 0, "{}", r.out);
}

#[test]
fn x02_missing_rustfmt_fails_closed() {
    let fx = good(&[]);
    fx.stage(&[("src/lib.rs", &format!("{LIB}\n"))]);
    let bin = fx.dir.join(".nopath");
    std::fs::create_dir_all(&bin).unwrap();
    std::os::unix::fs::symlink("/usr/bin/git", bin.join("git")).unwrap();
    let r = fx.check_env(&["--staged"], Some(&bin));
    assert_eq!(r.code, 1, "{}", r.out);
    assert!(r.has("FAIL", "SC-X02"), "{}", r.out);
}

#[test]
fn c01_ci_steps() {
    let fx = good(&[]);
    let r = fx.check(&["--all"]);
    assert!(
        r.has("FAIL", "SC-C01") && r.out.contains("no CI workflow"),
        "{}",
        r.out
    );
    let partial = "jobs:\n  a:\n    steps:\n      - run: cargo test\n      - run: cargo clippy --workspace -- -D warnings\n";
    let fx = good(&[(".github/workflows/ci.yml", partial)]);
    let r = fx.check(&["--all"]);
    assert_eq!(r.count("SC-C01"), 4, "{}", r.out);
    assert_eq!(fx.check(&["--staged"]).code, 0);
}

#[test]
fn g01_markers_in_comments_any_language() {
    let fx = good(&[]);
    let bad = format!("{LIB}\n// TODO: finish\npub fn x() {{}}\n");
    fx.stage(&[
        ("src/lib.rs", &bad),
        ("tool.py", "x = 1  # FIXME later\n"),
        ("app.ts", "const a = 1; /* XXX */\n"),
    ]);
    let r = fx.check(&["--staged"]);
    assert_eq!(r.count("SC-G01"), 3, "{}", r.out);
    let fine = format!("{LIB}\npub fn x() -> &'static str {{\n    \"TODO in a string\"\n}}\n");
    fx.stage(&[
        ("src/lib.rs", &fine),
        ("tool.py", "x = 'FIXME'  # fine\n"),
        ("app.ts", "const todo = 1;\n"),
    ]);
    let r = fx.check(&["--staged"]);
    assert_eq!(r.code, 0, "{}", r.out);
}

#[test]
fn g02_file_size_decision() {
    let fx = good(&[]);
    let big: String = (0..3100).map(|i| format!("x{i} = {i}\n")).collect();
    fx.stage(&[("big.py", &big)]);
    let r = fx.check(&["--staged"]);
    assert!(r.has("WARN", "SC-G02") && r.code == 0, "{}", r.out);
    fx.stage(&[(".assurance/FILE_SIZE.tsv", "big.py\tkeep\tdata table\n")]);
    assert!(!fx.check(&["--staged"]).has("WARN", "SC-G02"));
}

#[test]
fn swift_rules() {
    let fx = repo(&[(
        "Package.swift",
        "// swift-tools-version:6.0\nimport PackageDescription\n",
    )]);
    fx.stage(&[
        ("Package.swift", "// swift-tools-version:5.9\nimport PackageDescription\nlet p = Package(name: \"x\", swiftLanguageVersions: [.v5])\n"),
        ("App.xcodeproj/project.pbxproj", "SWIFT_VERSION = 5.0;\nOTHER_SWIFT_FLAGS = \"-strict-concurrency=minimal\";\n"),
        ("Sources/x/A.swift", "final class A: @unchecked Sendable {}\nlet p: UnsafePointer<Int>? = nil\n"),
    ]);
    let r = fx.check(&["--staged"]);
    assert!(r.has("FAIL", "SC-S01"), "{}", r.out);
    assert_eq!(r.count("SC-S02"), 2, "{}", r.out);
    assert!(r.has("FAIL", "SC-S03"), "{}", r.out);
    assert_eq!(r.count("SC-S04"), 2, "{}", r.out);
    fx.stage(&[
        ("Package.swift", "// swift-tools-version:6.0\nimport PackageDescription\nlet p = Package(name: \"x\", swiftLanguageModes: [.v6])\n"),
        ("App.xcodeproj/project.pbxproj", "SWIFT_VERSION = 6.0;\n"),
        ("Sources/x/A.swift", "final class A: Sendable {}\nlet s = \"UnsafePointer in a string\"\n"),
        ("Sources/x/Raw.swift", "// SAFETY: [UI-2.1] bytes outlive the call\nlet n = data.withUnsafeBytes { $0.count }\n"),
        (".assurance/sqa/islands/UI-2.md", "- island_file: Sources/x/Raw.swift\n"),
    ]);
    let r = fx.check(&["--staged"]);
    assert_eq!(r.code, 0, "{}", r.out);
    fx.stage(&[(
        "Sources/x/Raw.swift",
        "let n = data.withUnsafeBytes { $0.count }\n",
    )]);
    assert!(fx.check(&["--staged"]).out.contains("SAFETY: [UI-n.k]"));
}

#[test]
fn scope_only_new_lines_and_touched_roots() {
    let old_bad = format!("{LIB}\npub fn old() {{\n    dbg!(1);\n}}\n");
    let fx = good(&[("src/old.rs", &old_bad.replace("//! Good crate.\n#![forbid(unsafe_code)]\n#![deny(clippy::unwrap_used, clippy::expect_used, clippy::dbg_macro)]\n\n", ""))]);
    fx.stage(&[("src/old.rs", &format!("{}\npub fn new() {{}}\n", old_bad.replace("//! Good crate.\n#![forbid(unsafe_code)]\n#![deny(clippy::unwrap_used, clippy::expect_used, clippy::dbg_macro)]\n\n", "")))]);
    let r = fx.check(&["--staged"]);
    assert!(!r.has("FAIL", "SC-R10"), "{}", r.out);
    assert!(fx.check(&["--all"]).has("FAIL", "SC-R10"));
    fx.commit();
    fx.stage(&[("src/new.rs", "pub fn n() {\n    todo!()\n}\n")]);
    fx.commit();
    let r = fx.check(&["--since", "HEAD~1"]);
    assert!(
        r.has("FAIL", "SC-R09") && !r.has("FAIL", "SC-R10"),
        "{}",
        r.out
    );
}

#[test]
fn files_mode_untracked_and_plain_folder() {
    let fx = good(&[]);
    fx.write("src/extra.rs", "pub fn e() {\n    todo!()\n}\n");
    let r = fx.check(&["--files", &fx.dir.join("src/extra.rs").to_string_lossy()]);
    assert!(r.has("FAIL", "SC-R09"), "{}", r.out);
    let pl = plain(&[("Cargo.toml", MANIFEST), ("src/main.rs", BIN_BARE)]);
    let r = pl.check(&[]);
    assert!(
        r.has("FAIL", "SC-R01") && r.has("FAIL", "SC-C01"),
        "{}",
        r.out
    );
    let r = pl.check(&["--staged"]);
    assert_eq!(r.code, 2, "{}", r.out);
}
