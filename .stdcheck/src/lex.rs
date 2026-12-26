//! Masks comments and literals so that rules match code text and comment text separately.

/// Lexical dialect of a source file.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Dialect {
    Rust,
    Swift,
    Hash,
    Slash,
}

impl Dialect {
    /// Chooses the dialect from a file name, or None for a file the checker does not lex.
    pub fn for_path(path: &str) -> Option<Dialect> {
        let name = path.rsplit('/').next().unwrap_or(path);
        let (_, ext) = name.rsplit_once('.')?;
        match ext {
            "rs" => Some(Dialect::Rust),
            "swift" => Some(Dialect::Swift),
            "py" | "sh" | "bash" | "zsh" => Some(Dialect::Hash),
            "js" | "mjs" | "cjs" | "ts" | "tsx" | "jsx" => Some(Dialect::Slash),
            _ => None,
        }
    }
}

/// Source split into lines twice: code with comments and literal contents blanked, and comments alone.
#[derive(Debug)]
pub struct Masked {
    pub code: Vec<String>,
    pub comments: Vec<String>,
}

#[derive(Clone, Copy)]
enum Kind {
    Code,
    Comment,
    Literal,
}

struct Out {
    code: String,
    comments: String,
}

impl Out {
    // Appends one character to the code view, the comment view, or neither.
    fn put(&mut self, ch: char, kind: Kind) {
        let blank = if ch == '\n' { '\n' } else { ' ' };
        match kind {
            Kind::Code => {
                self.code.push(ch);
                self.comments.push(blank);
            }
            Kind::Comment => {
                self.code.push(blank);
                self.comments.push(ch);
            }
            Kind::Literal => {
                self.code.push(blank);
                self.comments.push(blank);
            }
        }
    }
}

/// Reports whether a character can be part of an identifier.
pub fn is_ident(c: char) -> bool {
    c.is_alphanumeric() || c == '_'
}

/// Masks a source text in the given dialect.
pub fn mask(src: &str, dialect: Dialect) -> Masked {
    let chars: Vec<char> = src.chars().collect();
    let mut out = Out {
        code: String::with_capacity(src.len()),
        comments: String::with_capacity(src.len()),
    };
    let mut i = 0;
    while i < chars.len() {
        let c = chars[i];
        let next = chars.get(i + 1).copied();
        i = if starts_line_comment(dialect, &chars, i) {
            line_comment(&chars, i, &mut out)
        } else if dialect != Dialect::Hash && c == '/' && next == Some('*') {
            block_comment(&chars, i, dialect != Dialect::Slash, &mut out)
        } else if let Some(end) = literal(&chars, i, dialect, &mut out) {
            end
        } else {
            out.put(c, Kind::Code);
            i + 1
        };
    }
    Masked {
        code: out.code.split('\n').map(str::to_owned).collect(),
        comments: out.comments.split('\n').map(str::to_owned).collect(),
    }
}

// Reports whether a line comment starts at position i.
fn starts_line_comment(dialect: Dialect, chars: &[char], i: usize) -> bool {
    match dialect {
        Dialect::Hash => chars[i] == '#' && (i == 0 || chars[i - 1].is_whitespace()),
        _ => chars[i] == '/' && chars.get(i + 1) == Some(&'/'),
    }
}

// Copies a line comment into the comment view and returns the position of its newline.
fn line_comment(chars: &[char], mut i: usize, out: &mut Out) -> usize {
    while i < chars.len() && chars[i] != '\n' {
        out.put(chars[i], Kind::Comment);
        i += 1;
    }
    i
}

// Copies a block comment, nested when the dialect nests, and returns the position after it.
fn block_comment(chars: &[char], mut i: usize, nested: bool, out: &mut Out) -> usize {
    let mut depth = 0usize;
    while i < chars.len() {
        if chars[i] == '/' && chars.get(i + 1) == Some(&'*') && (nested || depth == 0) {
            out.put('/', Kind::Comment);
            out.put('*', Kind::Comment);
            depth += 1;
            i += 2;
        } else if chars[i] == '*' && chars.get(i + 1) == Some(&'/') {
            out.put('*', Kind::Comment);
            out.put('/', Kind::Comment);
            i += 2;
            depth = depth.saturating_sub(1);
            if depth == 0 {
                return i;
            }
        } else {
            out.put(chars[i], Kind::Comment);
            i += 1;
        }
    }
    i
}

// Masks a literal starting at position i and returns the position after it, or None.
fn literal(chars: &[char], i: usize, dialect: Dialect, out: &mut Out) -> Option<usize> {
    match dialect {
        Dialect::Rust => rust_string(chars, i, out).or_else(|| rust_char(chars, i, out)),
        Dialect::Swift => swift_string(chars, i, out),
        Dialect::Hash => quoted(chars, i, &['"', '\''], true, out),
        Dialect::Slash => quoted(chars, i, &['"', '\'', '`'], false, out),
    }
}

// Masks a Rust string, byte string, C string or raw string.
fn rust_string(chars: &[char], i: usize, out: &mut Out) -> Option<usize> {
    let prev_ident = i > 0 && is_ident(chars[i - 1]);
    let mut j = i;
    if !prev_ident && matches!(chars.get(j), Some('b') | Some('c')) {
        j += 1;
    }
    let raw = !prev_ident && chars.get(j) == Some(&'r');
    if raw {
        j += 1;
    }
    let mut hashes = 0;
    while raw && chars.get(j) == Some(&'#') {
        hashes += 1;
        j += 1;
    }
    if chars.get(j) != Some(&'"') {
        return None;
    }
    for &ch in &chars[i..=j] {
        out.put(ch, Kind::Code);
    }
    let mut k = j + 1;
    while k < chars.len() {
        let ch = chars[k];
        if !raw && ch == '\\' {
            out.put(ch, Kind::Literal);
            if let Some(&n) = chars.get(k + 1) {
                out.put(n, Kind::Literal);
            }
            k += 2;
            continue;
        }
        if ch == '"' && (0..hashes).all(|h| chars.get(k + 1 + h) == Some(&'#')) {
            for &c2 in &chars[k..=k + hashes] {
                out.put(c2, Kind::Code);
            }
            return Some(k + hashes + 1);
        }
        out.put(ch, Kind::Literal);
        k += 1;
    }
    Some(k)
}

// Masks a Rust character literal, leaving lifetimes as code.
fn rust_char(chars: &[char], i: usize, out: &mut Out) -> Option<usize> {
    if chars[i] != '\'' {
        return None;
    }
    let end = if chars.get(i + 1) == Some(&'\\') {
        let mut k = i + 3;
        while k < chars.len() && chars[k] != '\'' && chars[k] != '\n' {
            k += 1;
        }
        k
    } else if chars.get(i + 2) == Some(&'\'') && chars.get(i + 1) != Some(&'\n') {
        i + 2
    } else {
        return None;
    };
    if chars.get(end) != Some(&'\'') {
        return None;
    }
    out.put('\'', Kind::Code);
    for &ch in &chars[i + 1..end] {
        out.put(ch, Kind::Literal);
    }
    out.put('\'', Kind::Code);
    Some(end + 1)
}

// Masks a Swift string, raw string or multi-line string.
fn swift_string(chars: &[char], i: usize, out: &mut Out) -> Option<usize> {
    let mut j = i;
    let mut hashes = 0;
    while chars.get(j) == Some(&'#') {
        hashes += 1;
        j += 1;
    }
    if chars.get(j) != Some(&'"') {
        return None;
    }
    let multi = chars.get(j + 1) == Some(&'"') && chars.get(j + 2) == Some(&'"');
    let open = if multi { 3 } else { 1 };
    for &ch in &chars[i..j + open] {
        out.put(ch, Kind::Code);
    }
    let mut k = j + open;
    while k < chars.len() {
        let ch = chars[k];
        if hashes == 0 && ch == '\\' {
            out.put(ch, Kind::Literal);
            if let Some(&n) = chars.get(k + 1) {
                out.put(n, Kind::Literal);
            }
            k += 2;
            continue;
        }
        let closes = (0..open).all(|q| chars.get(k + q) == Some(&'"'))
            && (0..hashes).all(|h| chars.get(k + open + h) == Some(&'#'));
        if closes {
            for &c2 in &chars[k..k + open + hashes] {
                out.put(c2, Kind::Code);
            }
            return Some(k + open + hashes);
        }
        if !multi && ch == '\n' {
            return Some(k);
        }
        out.put(ch, Kind::Literal);
        k += 1;
    }
    Some(k)
}

// Masks a quoted string in a script dialect, with Python triple quotes when allowed.
fn quoted(
    chars: &[char],
    i: usize,
    quotes: &[char],
    triple_ok: bool,
    out: &mut Out,
) -> Option<usize> {
    let q = chars[i];
    if !quotes.contains(&q) {
        return None;
    }
    let triple = triple_ok && chars.get(i + 1) == Some(&q) && chars.get(i + 2) == Some(&q);
    let open = if triple { 3 } else { 1 };
    let multi = triple || q == '`';
    for &ch in &chars[i..i + open] {
        out.put(ch, Kind::Code);
    }
    let mut k = i + open;
    while k < chars.len() {
        let ch = chars[k];
        if ch == '\\' {
            out.put(ch, Kind::Literal);
            if let Some(&n) = chars.get(k + 1) {
                out.put(n, Kind::Literal);
            }
            k += 2;
            continue;
        }
        if (0..open).all(|o| chars.get(k + o) == Some(&q)) {
            for &c2 in &chars[k..k + open] {
                out.put(c2, Kind::Code);
            }
            return Some(k + open);
        }
        if !multi && ch == '\n' {
            return Some(k);
        }
        out.put(ch, Kind::Literal);
        k += 1;
    }
    Some(k)
}

/// Returns the byte offsets just past each whole-identifier occurrence of `word` in `line`.
pub fn word_ends(line: &str, word: &str) -> Vec<usize> {
    line.match_indices(word)
        .filter(|(at, _)| {
            let before = line[..*at].chars().next_back();
            let after = line[at + word.len()..].chars().next();
            !before.is_some_and(is_ident) && !after.is_some_and(is_ident)
        })
        .map(|(at, _)| at + word.len())
        .collect()
}

/// Reports whether `word` occurs in `line` as a whole identifier.
pub fn has_word(line: &str, word: &str) -> bool {
    !word_ends(line, word).is_empty()
}

/// Reports whether `line` calls the macro `name!`.
pub fn calls_macro(line: &str, name: &str) -> bool {
    word_ends(line, name).into_iter().any(|end| {
        let rest = line[end..].trim_start();
        rest.starts_with('!') && !rest.starts_with("!=")
    })
}

/// Lists the identifiers of a line with the character that precedes each one.
pub fn identifiers(line: &str) -> Vec<(Option<char>, &str)> {
    let mut found = Vec::new();
    let mut start: Option<usize> = None;
    let mut prev: Option<char> = None;
    let mut before_start: Option<char> = None;
    for (at, c) in line.char_indices() {
        if is_ident(c) {
            if start.is_none() {
                start = Some(at);
                before_start = prev;
            }
        } else if let Some(s) = start.take() {
            found.push((before_start, &line[s..at]));
        }
        prev = Some(c);
    }
    if let Some(s) = start {
        found.push((before_start, &line[s..]));
    }
    found
}

/// Collects inner attributes `#![...]` with their 1-based line, whitespace removed.
pub fn inner_attrs(code: &[String]) -> Vec<(usize, String)> {
    let mut attrs = Vec::new();
    let joined = code.join("\n");
    let chars: Vec<char> = joined.chars().collect();
    let mut line = 1;
    let mut i = 0;
    while i < chars.len() {
        if chars[i] == '\n' {
            line += 1;
        }
        if chars[i] == '#' && chars.get(i + 1) == Some(&'!') {
            let mut j = i + 2;
            while chars.get(j).is_some_and(|c| c.is_whitespace()) {
                j += 1;
            }
            if chars.get(j) == Some(&'[') {
                let start_line = line;
                let mut depth = 0usize;
                let mut text = String::from("#!");
                while j < chars.len() {
                    let c = chars[j];
                    if c == '\n' {
                        line += 1;
                    }
                    if !c.is_whitespace() {
                        text.push(c);
                    }
                    if c == '[' {
                        depth += 1;
                    } else if c == ']' {
                        depth = depth.saturating_sub(1);
                        if depth == 0 {
                            break;
                        }
                    }
                    j += 1;
                }
                attrs.push((start_line, text));
                i = j + 1;
                continue;
            }
        }
        i += 1;
    }
    attrs
}

/// Reports whether an attribute list sets `lint` at one of `levels`, as in `#![deny(a, b)]`.
pub fn lint_set(attrs: &[(usize, String)], levels: &[&str], lint: &str) -> bool {
    attrs.iter().any(|(_, text)| {
        let Some(body) = text.strip_prefix("#![").and_then(|t| t.strip_suffix(']')) else {
            return false;
        };
        levels.iter().any(|level| {
            body.strip_prefix(level)
                .and_then(|t| t.strip_prefix('('))
                .and_then(|t| t.strip_suffix(')'))
                .is_some_and(|list| list.split(',').any(|item| item == lint))
        })
    })
}

#[cfg(test)]
#[path = "../tests/unit/lex.rs"]
mod tests;
