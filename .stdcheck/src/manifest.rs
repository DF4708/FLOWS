//! Reads the subset of TOML that Cargo manifests and toolchain files use.

/// One `key = value` pair with its table, its 1-based line and the occurrence of an array table.
#[derive(Debug)]
pub struct Entry {
    pub table: String,
    pub key: String,
    pub value: String,
    pub line: usize,
    pub occurrence: usize,
}

impl Entry {
    /// Returns the dotted path of the key, its table included.
    pub fn full_key(&self) -> String {
        if self.table.is_empty() {
            self.key.clone()
        } else {
            format!("{}.{}", self.table, self.key)
        }
    }
}

/// A table header with its 1-based line.
#[derive(Debug)]
pub struct Table {
    pub name: String,
    pub line: usize,
}

/// A parsed manifest.
#[derive(Debug, Default)]
pub struct Manifest {
    pub entries: Vec<Entry>,
    pub tables: Vec<Table>,
}

impl Manifest {
    /// Parses a manifest text.
    pub fn parse(src: &str) -> Manifest {
        let lines: Vec<&str> = src.lines().collect();
        let mut manifest = Manifest::default();
        let mut table = String::new();
        let mut occurrence = 0;
        let mut i = 0;
        while i < lines.len() {
            let line_no = i + 1;
            let text = strip_comment(lines[i]).trim().to_owned();
            i += 1;
            if text.is_empty() {
                continue;
            }
            if let Some(inner) = text.strip_prefix("[[").and_then(|t| t.strip_suffix("]]")) {
                table = normalize_key(inner);
                occurrence = manifest.tables.iter().filter(|t| t.name == table).count();
                manifest.tables.push(Table {
                    name: table.clone(),
                    line: line_no,
                });
            } else if let Some(inner) = text.strip_prefix('[').and_then(|t| t.strip_suffix(']')) {
                table = normalize_key(inner);
                occurrence = 0;
                manifest.tables.push(Table {
                    name: table.clone(),
                    line: line_no,
                });
            } else if let Some((key, value)) = split_key_value(&text) {
                let mut value = value.trim().to_owned();
                while !balanced(&value) && i < lines.len() {
                    value.push(' ');
                    value.push_str(strip_comment(lines[i]).trim());
                    i += 1;
                }
                manifest.entries.push(Entry {
                    table: table.clone(),
                    key: normalize_key(key),
                    value,
                    line: line_no,
                    occurrence,
                });
            }
        }
        manifest
    }

    /// Finds the first entry whose dotted path equals `path`.
    pub fn get(&self, path: &str) -> Option<&Entry> {
        self.entries.iter().find(|e| e.full_key() == path)
    }

    /// Finds the line of a table header.
    pub fn table_line(&self, name: &str) -> Option<usize> {
        self.tables.iter().find(|t| t.name == name).map(|t| t.line)
    }

    /// Reports whether the manifest has a table `name` or any key below it.
    pub fn has(&self, name: &str) -> bool {
        let below = format!("{name}.");
        self.tables
            .iter()
            .any(|t| t.name == name || t.name.starts_with(&below))
            || self
                .entries
                .iter()
                .any(|e| e.full_key().starts_with(&below))
    }
}

/// Removes surrounding quotes from a TOML string value.
pub fn unquote(value: &str) -> &str {
    let v = value.trim();
    for q in ["\"\"\"", "'''", "\"", "'"] {
        if let Some(inner) = v.strip_prefix(q).and_then(|t| t.strip_suffix(q)) {
            return inner;
        }
    }
    v
}

/// Reads a string field such as `version` out of an inline table value.
pub fn inline_field(value: &str, field: &str) -> Option<String> {
    for end in crate::lex::word_ends(value, field) {
        let rest = value[end..].trim_start();
        let Some(rest) = rest.strip_prefix('=') else {
            continue;
        };
        let rest = rest.trim_start();
        let quote = rest.chars().next()?;
        if quote != '"' && quote != '\'' {
            continue;
        }
        let body = &rest[1..];
        let close = body.find(quote)?;
        return Some(body[..close].to_owned());
    }
    None
}

// Removes a trailing comment that is outside quotes.
fn strip_comment(line: &str) -> &str {
    let mut quote: Option<char> = None;
    let mut escaped = false;
    for (at, c) in line.char_indices() {
        match quote {
            Some(q) => {
                if escaped {
                    escaped = false;
                } else if c == '\\' && q == '"' {
                    escaped = true;
                } else if c == q {
                    quote = None;
                }
            }
            None => {
                if c == '#' {
                    return &line[..at];
                }
                if c == '"' || c == '\'' {
                    quote = Some(c);
                }
            }
        }
    }
    line
}

// Splits `key = value` at the first equals sign outside quotes.
fn split_key_value(text: &str) -> Option<(&str, &str)> {
    let mut quote: Option<char> = None;
    for (at, c) in text.char_indices() {
        match quote {
            Some(q) if c == q => quote = None,
            Some(_) => {}
            None if c == '"' || c == '\'' => quote = Some(c),
            None if c == '=' => return Some((&text[..at], &text[at + 1..])),
            None => {}
        }
    }
    None
}

// Joins the dotted parts of a key with their quotes and spaces removed.
fn normalize_key(key: &str) -> String {
    let mut parts = Vec::new();
    let mut current = String::new();
    let mut quote: Option<char> = None;
    for c in key.chars() {
        match quote {
            Some(q) if c == q => quote = None,
            Some(_) => current.push(c),
            None if c == '"' || c == '\'' => quote = Some(c),
            None if c == '.' => parts.push(std::mem::take(&mut current).trim().to_owned()),
            None => current.push(c),
        }
    }
    parts.push(current.trim().to_owned());
    parts.join(".")
}

// Reports whether brackets, braces and triple quotes in a value are closed.
fn balanced(value: &str) -> bool {
    for q in ["\"\"\"", "'''"] {
        if value.starts_with(q) {
            return value.len() >= 6 && value[3..].contains(q);
        }
    }
    let mut depth = 0i64;
    let mut quote: Option<char> = None;
    let mut escaped = false;
    for c in value.chars() {
        match quote {
            Some(q) => {
                if escaped {
                    escaped = false;
                } else if c == '\\' && q == '"' {
                    escaped = true;
                } else if c == q {
                    quote = None;
                }
            }
            None => match c {
                '"' | '\'' => quote = Some(c),
                '[' | '{' => depth += 1,
                ']' | '}' => depth -= 1,
                _ => {}
            },
        }
    }
    depth <= 0
}

#[cfg(test)]
#[path = "../tests/unit/manifest.rs"]
mod tests;
