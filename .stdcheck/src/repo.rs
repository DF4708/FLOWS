//! Resolves the repository, the files in scope and the lines each change adds.

use std::collections::{BTreeMap, BTreeSet};
use std::path::{Path, PathBuf};
use std::process::Command;

/// Which changes a run checks.
#[derive(Clone, Debug)]
pub enum Mode {
    Staged,
    Since(String),
    Files(Vec<PathBuf>),
    All,
}

/// The lines of a file a run checks.
#[derive(Clone, Debug)]
pub enum Lines {
    All,
    Added(BTreeSet<usize>),
}

impl Lines {
    /// Reports whether line `n` (1-based) is in scope.
    pub fn contains(&self, n: usize) -> bool {
        match self {
            Lines::All => true,
            Lines::Added(set) => set.contains(&n),
        }
    }
}

/// A repository or plain directory opened for one run.
#[derive(Debug)]
pub struct Repo {
    pub root: PathBuf,
    pub git: bool,
    pub full: bool,
    staged: bool,
    pub files: BTreeSet<String>,
    pub changed: BTreeMap<String, Lines>,
}

/// Directory names whose contents are never project-controlled source.
const SKIPPED_DIRS: &[&str] = &[
    "target",
    ".build",
    "node_modules",
    ".git",
    "DerivedData",
    "Pods",
    "vendor",
    "third_party",
    ".venv",
    "venv",
    "__pycache__",
    ".backup",
];

/// Reports whether a relative path lies in a directory that is never checked.
pub fn skipped_by_default(rel: &str) -> bool {
    rel.starts_with(".claude/") || rel.split('/').any(|c| SKIPPED_DIRS.contains(&c))
}

impl Repo {
    /// Opens `dir` for a run in `mode`.
    pub fn open(dir: &Path, mode: Mode) -> Result<Repo, String> {
        let dir = dir
            .canonicalize()
            .map_err(|e| format!("cannot open {}: {e}", dir.display()))?;
        let top = git(&dir, &["rev-parse", "--show-toplevel"]);
        let (root, is_git) = match top {
            Ok(out) => (
                PathBuf::from(out.trim())
                    .canonicalize()
                    .unwrap_or(dir.clone()),
                true,
            ),
            Err(_) => (dir.clone(), false),
        };
        let mut repo = Repo {
            root,
            git: is_git,
            full: matches!(mode, Mode::All),
            staged: matches!(mode, Mode::Staged),
            files: BTreeSet::new(),
            changed: BTreeMap::new(),
        };
        if is_git {
            let listed = git(&repo.root, &["ls-files", "-z", "--cached"])?;
            repo.files = listed
                .split('\0')
                .filter(|p| !p.is_empty() && !skipped_by_default(p))
                .map(str::to_owned)
                .collect();
        } else {
            let mut found = BTreeSet::new();
            walk(&repo.root, &repo.root, &mut found);
            repo.files = found;
        }
        match mode {
            Mode::All => {
                repo.changed = repo.files.iter().map(|p| (p.clone(), Lines::All)).collect();
            }
            Mode::Staged => {
                require_git(is_git, "--staged")?;
                let diff = git(&repo.root, &diff_args(&["--cached"]))?;
                repo.changed = added_lines(&diff);
            }
            Mode::Since(base) => {
                require_git(is_git, "--since")?;
                let range = format!("{base}...HEAD");
                let diff = git(&repo.root, &diff_args(&[range.as_str()]))?;
                repo.changed = added_lines(&diff);
            }
            Mode::Files(paths) => repo.scope_files(&paths)?,
        }
        repo.changed.retain(|p, _| !skipped_by_default(p));
        Ok(repo)
    }

    // Scopes a run to the given files: their added lines against HEAD, or every line when untracked.
    fn scope_files(&mut self, paths: &[PathBuf]) -> Result<(), String> {
        for path in paths {
            let abs = if path.is_absolute() {
                path.clone()
            } else {
                std::env::current_dir()
                    .map_err(|e| e.to_string())?
                    .join(path)
            };
            let Ok(abs) = abs.canonicalize() else {
                continue;
            };
            let Ok(rel) = abs.strip_prefix(&self.root) else {
                continue;
            };
            let rel = rel.to_string_lossy().replace('\\', "/");
            if skipped_by_default(&rel) {
                continue;
            }
            let tracked = self.files.contains(&rel);
            self.files.insert(rel.clone());
            let lines = if self.git && tracked {
                match git(&self.root, &diff_args(&["HEAD", "--", rel.as_str()])) {
                    Ok(diff) => added_lines(&diff)
                        .remove(&rel)
                        .unwrap_or(Lines::Added(BTreeSet::new())),
                    Err(_) => Lines::All,
                }
            } else {
                Lines::All
            };
            self.changed.insert(rel, lines);
        }
        Ok(())
    }

    /// Reads a file as the run sees it: the index for a staged run, the disk otherwise.
    pub fn read(&self, rel: &str) -> Option<String> {
        if self.staged {
            let spec = format!(":{rel}");
            if let Ok(text) = git(&self.root, &["show", spec.as_str()]) {
                return Some(text);
            }
        }
        let bytes = std::fs::read(self.root.join(rel)).ok()?;
        String::from_utf8(bytes).ok()
    }

    /// Reports whether a file exists for this run.
    pub fn exists(&self, rel: &str) -> bool {
        self.files.contains(rel) || (!self.staged && self.root.join(rel).is_file())
    }

    /// Reports whether a file is in the run's scope.
    pub fn is_changed(&self, rel: &str) -> bool {
        self.changed.contains_key(rel)
    }
}

// Refuses a git-only mode outside a git repository.
fn require_git(is_git: bool, flag: &str) -> Result<(), String> {
    if is_git {
        Ok(())
    } else {
        Err(format!("{flag} needs a git repository"))
    }
}

// Builds the arguments of a zero-context diff with fixed prefixes.
fn diff_args<'a>(extra: &[&'a str]) -> Vec<&'a str> {
    let mut args = vec![
        "diff",
        "-U0",
        "--no-color",
        "--no-ext-diff",
        "--diff-filter=ACMR",
        "--src-prefix=a/",
        "--dst-prefix=b/",
    ];
    args.extend_from_slice(extra);
    args
}

/// Runs git in `root` and returns its standard output.
pub fn git(root: &Path, args: &[&str]) -> Result<String, String> {
    let out = Command::new("git")
        .arg("-C")
        .arg(root)
        .args(["-c", "core.quotepath=off"])
        .args(args)
        .output()
        .map_err(|e| format!("cannot run git: {e}"))?;
    if !out.status.success() {
        return Err(format!(
            "git {} failed: {}",
            args.join(" "),
            String::from_utf8_lossy(&out.stderr).trim()
        ));
    }
    Ok(String::from_utf8_lossy(&out.stdout).into_owned())
}

/// Parses a zero-context diff into the added line numbers of each new-side path.
pub fn added_lines(diff: &str) -> BTreeMap<String, Lines> {
    let mut map: BTreeMap<String, BTreeSet<usize>> = BTreeMap::new();
    let mut current: Option<String> = None;
    let mut in_header = false;
    for line in diff.lines() {
        if line.starts_with("diff --git ") {
            in_header = true;
            current = None;
        } else if in_header && line.starts_with("+++ ") {
            let path = &line[4..];
            current = if path == "/dev/null" {
                None
            } else {
                let path = path.trim_matches('"');
                Some(path.strip_prefix("b/").unwrap_or(path).to_owned())
            };
            if let Some(c) = &current {
                map.entry(c.clone()).or_default();
            }
        } else if line.starts_with("@@") {
            in_header = false;
            if let (Some(c), Some((start, count))) = (&current, hunk_new_range(line)) {
                let set = map.entry(c.clone()).or_default();
                set.extend(start..start + count);
            }
        }
    }
    map.into_iter().map(|(k, v)| (k, Lines::Added(v))).collect()
}

// Reads the new-side start and length of a hunk header `@@ -a,b +c,d @@`.
fn hunk_new_range(header: &str) -> Option<(usize, usize)> {
    let plus = header.split_whitespace().find(|t| t.starts_with('+'))?;
    let spec = &plus[1..];
    let (start, count) = match spec.split_once(',') {
        Some((s, c)) => (s.parse().ok()?, c.parse().ok()?),
        None => (spec.parse().ok()?, 1),
    };
    Some((start, count))
}

// Lists the files below `dir`, skipping hidden folders other than .github, nested repositories and skipped folders.
fn walk(root: &Path, dir: &Path, found: &mut BTreeSet<String>) {
    let Ok(entries) = std::fs::read_dir(dir) else {
        return;
    };
    for entry in entries.flatten() {
        let path = entry.path();
        let Ok(kind) = entry.file_type() else {
            continue;
        };
        let name = entry.file_name().to_string_lossy().into_owned();
        if kind.is_dir() {
            let hidden = name.starts_with('.') && name != ".github";
            if hidden || SKIPPED_DIRS.contains(&name.as_str()) || path.join(".git").exists() {
                continue;
            }
            walk(root, &path, found);
        } else if kind.is_file() {
            if let Ok(rel) = path.strip_prefix(root) {
                found.insert(rel.to_string_lossy().replace('\\', "/"));
            }
        }
    }
}

#[cfg(test)]
#[path = "../tests/unit/repo.rs"]
mod tests;
