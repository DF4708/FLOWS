//! Command line for the shared standards checker.
#![forbid(unsafe_code)]
#![deny(clippy::unwrap_used, clippy::expect_used, clippy::dbg_macro)]

use std::collections::BTreeMap;
use std::path::PathBuf;
use std::process::ExitCode;

use stdcheck::engine::{self, Options, Status};
use stdcheck::repo::{Mode, Repo};
use stdcheck::rules::RULES;

const USAGE: &str = "\
usage:
  stdcheck check  [--root DIR] [--staged | --since REF | --all | --files FILE...] [--no-fmt]
  stdcheck report [--no-fmt] [--details FILE] DIR...
  stdcheck rules
  stdcheck version

check exits 1 when any FAIL remains, 2 when the run itself cannot complete.
The default scope is --staged inside a git repository and --all elsewhere.";

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let result = match args.first().map(String::as_str) {
        Some("check") => check(&args[1..]),
        Some("report") => report(&args[1..]),
        Some("rules") => {
            for r in RULES {
                let sev = if r.severity == stdcheck::rules::Severity::Fail {
                    "FAIL"
                } else {
                    "WARN"
                };
                let ex = if r.exceptable {
                    "exceptable"
                } else {
                    "no-exception"
                };
                println!("{}  {sev}  {ex}  {}  [{}]", r.id, r.text, r.source);
            }
            Ok(ExitCode::SUCCESS)
        }
        Some("version") => {
            println!("stdcheck {}", env!("CARGO_PKG_VERSION"));
            Ok(ExitCode::SUCCESS)
        }
        _ => Err(USAGE.to_owned()),
    };
    match result {
        Ok(code) => code,
        Err(msg) => {
            eprintln!("stdcheck: {msg}");
            ExitCode::from(2)
        }
    }
}

// Runs `stdcheck check`.
fn check(args: &[String]) -> Result<ExitCode, String> {
    let mut root = PathBuf::from(".");
    let mut mode: Option<Mode> = None;
    let mut fmt = true;
    let mut i = 0;
    let set = |mode: &mut Option<Mode>, m: Mode| -> Result<(), String> {
        if mode.is_some() {
            return Err("choose one of --staged, --since, --all, --files".to_owned());
        }
        *mode = Some(m);
        Ok(())
    };
    while i < args.len() {
        match args[i].as_str() {
            "--root" => {
                i += 1;
                root = PathBuf::from(args.get(i).ok_or("--root needs a folder")?);
            }
            "--staged" => set(&mut mode, Mode::Staged)?,
            "--all" => set(&mut mode, Mode::All)?,
            "--since" => {
                i += 1;
                let base = args.get(i).ok_or("--since needs a git revision")?;
                if base.starts_with('-') {
                    return Err("--since needs a git revision".to_owned());
                }
                set(&mut mode, Mode::Since(base.clone()))?;
            }
            "--files" => {
                let files: Vec<PathBuf> = args[i + 1..].iter().map(PathBuf::from).collect();
                if files.is_empty() {
                    return Err("--files needs at least one file".to_owned());
                }
                set(&mut mode, Mode::Files(files))?;
                i = args.len();
                continue;
            }
            "--no-fmt" => fmt = false,
            other => return Err(format!("unknown argument {other}\n{USAGE}")),
        }
        i += 1;
    }
    let mode = match mode {
        Some(m) => m,
        None => {
            let in_git = stdcheck::repo::git(&root, &["rev-parse", "--git-dir"]).is_ok();
            if in_git { Mode::Staged } else { Mode::All }
        }
    };
    let repo = Repo::open(&root, mode)?;
    let outcomes = engine::run(&repo, Options { fmt });
    let mut fails = 0;
    for o in &outcomes {
        println!("{}", o.line());
        if o.status == Status::Fail {
            fails += 1;
        }
    }
    if !fmt {
        println!("NOTE      SC-R14 not checked (--no-fmt)");
    }
    if fails > 0 {
        println!(
            "stdcheck: {fails} failing finding(s) in {}",
            repo.root.display()
        );
        Ok(ExitCode::from(1))
    } else {
        Ok(ExitCode::SUCCESS)
    }
}

// Runs `stdcheck report` over several project folders.
fn report(args: &[String]) -> Result<ExitCode, String> {
    let mut fmt = true;
    let mut details: Option<PathBuf> = None;
    let mut dirs = Vec::new();
    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--no-fmt" => fmt = false,
            "--details" => {
                i += 1;
                details = Some(PathBuf::from(args.get(i).ok_or("--details needs a file")?));
            }
            d => dirs.push(PathBuf::from(d)),
        }
        i += 1;
    }
    if dirs.is_empty() {
        return Err(USAGE.to_owned());
    }
    let mut detail_text = String::new();
    for dir in &dirs {
        let repo = match Repo::open(dir, Mode::All) {
            Ok(r) => r,
            Err(e) => {
                println!("## {}\nUNKNOWN: {e}\n", dir.display());
                continue;
            }
        };
        let outcomes = engine::run(&repo, Options { fmt });
        let mut counts: BTreeMap<&str, [usize; 3]> = BTreeMap::new();
        for o in &outcomes {
            let slot = counts.entry(o.finding.rule).or_default();
            slot[o.status as usize] += 1;
        }
        println!("## {}", dir.display());
        if counts.is_empty() {
            println!("no findings");
        }
        for (rule, [fail, warn, exc]) in &counts {
            println!("{rule}  FAIL {fail}  WARN {warn}  EXCEPTED {exc}");
        }
        println!();
        detail_text.push_str(&format!("## {}\n", dir.display()));
        for o in &outcomes {
            detail_text.push_str(&o.line());
            detail_text.push('\n');
        }
        detail_text.push('\n');
    }
    if let Some(path) = details {
        std::fs::write(&path, detail_text)
            .map_err(|e| format!("cannot write {}: {e}", path.display()))?;
    }
    Ok(ExitCode::SUCCESS)
}
