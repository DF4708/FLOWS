// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! Name pronunciation (V7): which words of a spoken line get a pronunciation
//! written for the voice, and what it is. The words come from a packed copy of
//! the CMU Pronouncing Dictionary (`cmudict.pron`, built by the `pron_pack`
//! bin from the pinned `cmudict.dict`) and a small hand table that wins over
//! it. The packed file is read in place as a byte slice; it is never copied
//! and holds no user data. Anything that does not parse is skipped, never
//! guessed: the line is then spoken as plain text.
//!
//! A stress mark sits at the start of its syllable (before the onset cluster), the
//! way Apple writes IPA for its voices, not just before the vowel.
//!
//! Packed layout (little-endian):
//! `"FPRN"`, version u32, count u32, checksum u32 (FNV-1a over every byte
//! after the 16-byte header), then `count` u32 offsets into the entry area
//! (sorted by word), then the entries: word length u8, flags u8, phone count
//! u8, the lowercase word bytes, one phone code byte per phone.
//! Phone code = phone index x 3 + stress (consonants carry stress 0).

/// File magic.
pub const MAGIC: [u8; 4] = *b"FPRN";
/// Format version the reader accepts.
pub const VERSION: u32 = 1;
/// Header size in bytes.
pub const HEADER_LEN: usize = 16;
/// Entry flag: the dictionary tags the word as a name or a place.
pub const FLAG_NAME: u8 = 1;
/// Largest line the scan reads (bytes); a longer line is cut off.
pub const MAX_LINE_BYTES: usize = 4096;
/// Separator between the IPA strings of one line.
pub const IPA_JOIN: char = '\u{1f}';
/// Mark source: the hand table.
pub const SOURCE_HAND: f64 = 0.0;
/// Mark source: the dictionary.
pub const SOURCE_CMU: f64 = 1.0;

/// One row per ARPAbet phone: name, IPA (stressed vowels), IPA when the
/// vowel carries stress 0, whether it is a vowel.
pub const PHONES: [(&str, &str, &str, bool); 39] = [
    ("AA", "ɑ", "ɑ", true),
    ("AE", "æ", "æ", true),
    ("AH", "ʌ", "ə", true),
    ("AO", "ɔ", "ɔ", true),
    ("AW", "aʊ", "aʊ", true),
    ("AY", "aɪ", "aɪ", true),
    ("B", "b", "b", false),
    ("CH", "tʃ", "tʃ", false),
    ("D", "d", "d", false),
    ("DH", "ð", "ð", false),
    ("EH", "ɛ", "ɛ", true),
    ("ER", "ɝ", "ɚ", true),
    ("EY", "eɪ", "eɪ", true),
    ("F", "f", "f", false),
    ("G", "ɡ", "ɡ", false),
    ("HH", "h", "h", false),
    ("IH", "ɪ", "ɪ", true),
    ("IY", "i", "i", true),
    ("JH", "dʒ", "dʒ", false),
    ("K", "k", "k", false),
    ("L", "l", "l", false),
    ("M", "m", "m", false),
    ("N", "n", "n", false),
    ("NG", "ŋ", "ŋ", false),
    ("OW", "oʊ", "oʊ", true),
    ("OY", "ɔɪ", "ɔɪ", true),
    ("P", "p", "p", false),
    ("R", "ɹ", "ɹ", false),
    ("S", "s", "s", false),
    ("SH", "ʃ", "ʃ", false),
    ("T", "t", "t", false),
    ("TH", "θ", "θ", false),
    ("UH", "ʊ", "ʊ", true),
    ("UW", "u", "u", true),
    ("V", "v", "v", false),
    ("W", "w", "w", false),
    ("Y", "j", "j", false),
    ("Z", "z", "z", false),
    ("ZH", "ʒ", "ʒ", false),
];

/// Primary and secondary stress marks.
const STRESS_MARKS: [&str; 3] = ["", "ˈ", "ˌ"];

/// Capitalised words that are everyday English, never marked as names.
const COMMON: &[&str] = &[
    "a", "about", "above", "after", "again", "ahead", "all", "also", "am", "an", "and", "any",
    "are", "around", "as", "at", "back", "bear", "because", "been", "before", "begin", "behind",
    "below", "best", "better", "between", "big", "bike", "both", "bridge", "bus", "but", "by",
    "call", "can", "car", "careful", "change", "check", "clear", "close", "closed", "cold", "come",
    "continue", "cross", "danger", "day", "do", "down", "drive", "east", "end", "enter", "exit",
    "far", "fast", "find", "first", "for", "forward", "from", "fuel", "gas", "get", "go", "good",
    "great", "ground", "had", "has", "have", "he", "heavy", "hello", "help", "her", "here", "high",
    "his", "home", "hot", "how", "i", "if", "in", "into", "is", "it", "its", "keep", "last",
    "lane", "least", "leave", "left", "less", "let", "light", "like", "little", "long", "look",
    "low", "make", "many", "may", "me", "mile", "miles", "more", "most", "move", "much", "my",
    "near", "need", "never", "new", "next", "no", "north", "not", "now", "of", "off", "ok", "okay",
    "old", "on", "one", "only", "onto", "open", "or", "other", "our", "out", "over", "park",
    "pass", "please", "police", "rain", "ramp", "rest", "right", "road", "roads", "route", "safe",
    "same", "say", "see", "set", "she", "slow", "snow", "so", "some", "south", "speed", "stay",
    "stop", "street", "take", "than", "thank", "that", "the", "their", "them", "then", "there",
    "these", "they", "this", "through", "time", "to", "today", "tomorrow", "tonight", "toward",
    "traffic", "turn", "two", "under", "until", "up", "us", "use", "very", "wait", "was", "watch",
    "way", "we", "weather", "well", "west", "what", "when", "where", "which", "while", "who",
    "will", "wind", "with", "yes", "you", "your",
];

/// IPA of one phone code (phone index x 3 + stress), with the stress mark
/// before a vowel. `None` for a code the table does not hold.
#[must_use]
pub fn phone_ipa(code: i64) -> Option<String> {
    let code = usize::try_from(code).ok()?;
    let (idx, stress) = (code / 3, code % 3);
    let (_, ipa, plain, vowel) = PHONES.get(idx)?;
    if !vowel {
        return (stress == 0).then(|| (*ipa).to_string());
    }
    let body = if stress == 0 { plain } else { ipa };
    Some(format!("{}{}", STRESS_MARKS[stress], body))
}

fn phone_code(token: &str) -> Result<u8, String> {
    let (name, stress) = match token.chars().last() {
        Some(d @ '0'..='2') => (&token[..token.len() - 1], Some(d as usize - '0' as usize)),
        _ => (token, None),
    };
    let Some(idx) = PHONES.iter().position(|(n, ..)| *n == name) else {
        return Err(format!("unknown phone {token}"));
    };
    let vowel = PHONES[idx].3;
    let stress = match (vowel, stress) {
        (true, Some(s)) => s,
        (false, None) => 0,
        _ => return Err(format!("bad stress on {token}")),
    };
    u8::try_from(idx * 3 + stress).map_err(|_| "code overflow".to_string())
}

fn fnv1a(bytes: &[u8]) -> u32 {
    let mut h: u32 = 0x811c_9dc5;
    for b in bytes {
        h ^= u32::from(*b);
        h = h.wrapping_mul(0x0100_0193);
    }
    h
}

/// Packs the text of `cmudict.dict` into the `.pron` layout. Alternates
/// (`word(2)`) are dropped, the first pronunciation of a word is kept, a
/// `# name` or `# place` tag sets the name flag. Fails on any line it cannot
/// read, so a bad source never produces a table.
///
/// # Errors
/// A line with an unknown phone or a bad stress digit, or a word too long.
pub fn pack(source: &str) -> Result<Vec<u8>, String> {
    let mut rows: Vec<(String, u8, Vec<u8>)> = Vec::new();
    for (n, raw) in source.lines().enumerate() {
        let line = raw.trim();
        if line.is_empty() || line.starts_with(';') || line.starts_with('#') {
            continue;
        }
        let (body, tag) = match line.split_once('#') {
            Some((b, t)) => (b.trim(), t),
            None => (line, ""),
        };
        let mut parts = body.split_whitespace();
        let Some(word) = parts.next() else { continue };
        if word.ends_with(')') {
            continue;
        }
        let word = word.to_lowercase();
        if word.len() > 255 {
            return Err(format!("line {}: word too long", n + 1));
        }
        let mut phones = Vec::new();
        for p in parts {
            phones.push(phone_code(p).map_err(|e| format!("line {}: {e}", n + 1))?);
        }
        if phones.is_empty() || phones.len() > 255 {
            return Err(format!("line {}: no phones", n + 1));
        }
        let flags = if tag
            .split(|c: char| !c.is_alphabetic())
            .any(|t| t == "name" || t == "place")
        {
            FLAG_NAME
        } else {
            0
        };
        rows.push((word, flags, phones));
    }
    rows.sort_by(|a, b| a.0.as_bytes().cmp(b.0.as_bytes()));
    rows.dedup_by(|later, first| later.0 == first.0);
    let count = u32::try_from(rows.len()).map_err(|_| "too many words".to_string())?;
    let mut entries: Vec<u8> = Vec::new();
    let mut offsets: Vec<u32> = Vec::with_capacity(rows.len());
    for (word, flags, phones) in &rows {
        offsets.push(u32::try_from(entries.len()).map_err(|_| "entry area too large".to_string())?);
        entries.push(u8::try_from(word.len()).map_err(|_| "word too long".to_string())?);
        entries.push(*flags);
        entries.push(u8::try_from(phones.len()).map_err(|_| "too many phones".to_string())?);
        entries.extend_from_slice(word.as_bytes());
        entries.extend_from_slice(phones);
    }
    let mut body: Vec<u8> = Vec::with_capacity(offsets.len() * 4 + entries.len());
    for o in &offsets {
        body.extend_from_slice(&o.to_le_bytes());
    }
    body.extend_from_slice(&entries);
    let mut out = Vec::with_capacity(HEADER_LEN + body.len());
    out.extend_from_slice(&MAGIC);
    out.extend_from_slice(&VERSION.to_le_bytes());
    out.extend_from_slice(&count.to_le_bytes());
    out.extend_from_slice(&fnv1a(&body).to_le_bytes());
    out.extend_from_slice(&body);
    Ok(out)
}

fn read_u32(b: &[u8], at: usize) -> Option<u32> {
    let s = b.get(at..at.checked_add(4)?)?;
    Some(u32::from_le_bytes([s[0], s[1], s[2], s[3]]))
}

/// A packed table, read in place.
pub struct Table<'a> {
    bytes: &'a [u8],
    count: usize,
}

/// One dictionary hit.
pub struct Hit<'a> {
    /// Name or place tag.
    pub name_tag: bool,
    phones: &'a [u8],
}

impl<'a> Table<'a> {
    /// Opens the header only (cheap, run on every call). `None` when the magic,
    /// version or sizes do not fit.
    #[must_use]
    pub fn open(bytes: &'a [u8]) -> Option<Self> {
        if bytes.get(..4)? != MAGIC || read_u32(bytes, 4)? != VERSION {
            return None;
        }
        let count = usize::try_from(read_u32(bytes, 8)?).ok()?;
        if bytes.len() < HEADER_LEN.checked_add(count.checked_mul(4)?)? {
            return None;
        }
        Some(Self { bytes, count })
    }

    /// Opens and also checks the checksum over the whole body (run once when
    /// the table is loaded).
    #[must_use]
    pub fn open_checked(bytes: &'a [u8]) -> Option<Self> {
        let t = Self::open(bytes)?;
        (read_u32(bytes, 12)? == fnv1a(&bytes[HEADER_LEN..])).then_some(t)
    }

    fn entry(&self, i: usize) -> Option<(&'a [u8], u8, &'a [u8])> {
        let off = usize::try_from(read_u32(self.bytes, HEADER_LEN + i * 4)?).ok()?;
        let area = HEADER_LEN + self.count * 4;
        let at = area.checked_add(off)?;
        let head = self.bytes.get(at..at.checked_add(3)?)?;
        let (wl, flags, pl) = (usize::from(head[0]), head[1], usize::from(head[2]));
        let word = self.bytes.get(at + 3..at + 3 + wl)?;
        let phones = self.bytes.get(at + 3 + wl..at + 3 + wl + pl)?;
        Some((word, flags, phones))
    }

    /// Looks a lowercase word up.
    #[must_use]
    pub fn find(&self, word: &str) -> Option<Hit<'a>> {
        let (mut lo, mut hi) = (0usize, self.count);
        while lo < hi {
            let mid = lo + (hi - lo) / 2;
            let (w, flags, phones) = self.entry(mid)?;
            match w.cmp(word.as_bytes()) {
                std::cmp::Ordering::Equal => {
                    return Some(Hit {
                        name_tag: flags & FLAG_NAME != 0,
                        phones,
                    })
                }
                std::cmp::Ordering::Less => lo = mid + 1,
                std::cmp::Ordering::Greater => hi = mid,
            }
        }
        None
    }
}

impl Hit<'_> {
    /// The IPA of the whole word; `None` when a phone code is unknown.
    #[must_use]
    pub fn ipa(&self) -> Option<String> {
        word_ipa(self.phones)
    }
}

fn phone_name(code: u8) -> Option<&'static str> {
    PHONES.get(usize::from(code) / 3).map(|p| p.0)
}

fn legal_onset(names: &[&str]) -> bool {
    let stop_or_fricative = |n: &str| {
        matches!(
            n,
            "P" | "B" | "T" | "D" | "K" | "G" | "F" | "V" | "TH" | "SH" | "S"
        )
    };
    let glide = |n: &str| matches!(n, "L" | "R" | "W" | "Y");
    match names {
        [] | [_] => true,
        [a, b] => {
            (stop_or_fricative(a) && glide(b))
                || (*a == "S" && matches!(*b, "P" | "T" | "K" | "M" | "N" | "F"))
        }
        [a, b, c] => *a == "S" && matches!(*b, "P" | "T" | "K") && glide(c),
        _ => false,
    }
}

/// The IPA of a phone string. A stress mark goes at the start of its syllable:
/// before the longest run of consonants that can begin a word and sits right
/// before the vowel (all of them, at the start of the word).
fn word_ipa(phones: &[u8]) -> Option<String> {
    let mut stress_at: Vec<Option<usize>> = vec![None; phones.len() + 1];
    let mut prev_vowel_end = 0usize;
    for (i, code) in phones.iter().enumerate() {
        let idx = usize::from(*code) / 3;
        let (vowel, stress) = (PHONES.get(idx)?.3, usize::from(*code) % 3);
        if !vowel {
            continue;
        }
        if stress > 0 {
            let run = &phones[prev_vowel_end..i];
            let names: Vec<&str> = run.iter().filter_map(|c| phone_name(*c)).collect();
            let take = if prev_vowel_end == 0 {
                names.len()
            } else {
                (0..=names.len().min(3))
                    .rev()
                    .find(|k| legal_onset(&names[names.len() - k..]))
                    .unwrap_or(0)
            };
            stress_at[i - take] = Some(stress);
        }
        prev_vowel_end = i + 1;
    }
    let mut out = String::new();
    for (i, code) in phones.iter().enumerate() {
        if let Some(s) = stress_at[i] {
            out.push_str(STRESS_MARKS[s]);
        }
        let idx = usize::from(*code) / 3;
        let (_, stressed, plain, vowel) = PHONES.get(idx)?;
        if usize::from(*code) % 3 != 0 && !vowel {
            return None;
        }
        out.push_str(if usize::from(*code) % 3 == 0 {
            plain
        } else {
            stressed
        });
    }
    (!out.is_empty()).then_some(out)
}

/// True when every character of `ipa` is one the phone table (or a stress
/// mark) can write. Used to check hand-table lines.
#[must_use]
pub fn ipa_alphabet_ok(ipa: &str) -> bool {
    !ipa.is_empty()
        && ipa.chars().all(|c| {
            STRESS_MARKS.iter().any(|m| m.contains(c))
                || PHONES
                    .iter()
                    .any(|(_, a, b, _)| a.contains(c) || b.contains(c))
        })
}

/// Hand table lines (`word<TAB>ipa[<TAB>note]`, word lowercase) to a lookup list. A
/// malformed line, or an IPA outside the alphabet, is skipped.
fn hand_entries(lines: &[&str]) -> Vec<(String, String)> {
    lines
        .iter()
        .filter_map(|l| {
            let mut fields = l.split('\t');
            let (w, ipa) = (fields.next()?.trim().to_lowercase(), fields.next()?.trim());
            (!w.is_empty() && ipa_alphabet_ok(ipa)).then(|| (w, ipa.to_string()))
        })
        .collect()
}

/// One word to mark: UTF-16 start and length, its IPA, where it came from.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Mark {
    /// UTF-16 offset of the word.
    pub start: usize,
    /// UTF-16 length of the word.
    pub len: usize,
    /// The IPA to speak.
    pub ipa: String,
    /// `SOURCE_HAND` or `SOURCE_CMU`.
    pub from_hand: bool,
}

fn is_name_part(part: &[char]) -> bool {
    if !part.first().is_some_and(|c| c.is_uppercase()) {
        return false;
    }
    for (i, c) in part.iter().enumerate() {
        if *c == '\'' {
            continue;
        }
        let word_start = i == 0 || part[i - 1] == '\'';
        if !c.is_alphabetic() || (c.is_uppercase() && !word_start) {
            return false;
        }
    }
    true
}

struct Scan<'a> {
    table: Option<Table<'a>>,
    hand: Vec<(String, String)>,
}

impl Scan<'_> {
    /// IPA of one capitalised word part, or `None` to leave it plain.
    fn lookup(&self, lower: &str, sentence_start: bool) -> Option<(String, bool)> {
        if let Some((_, ipa)) = self.hand.iter().find(|(w, _)| w == lower) {
            return Some((ipa.clone(), true));
        }
        if COMMON.contains(&lower) {
            return None;
        }
        let hit = self.table.as_ref()?.find(lower)?;
        if sentence_start && !hit.name_tag {
            return None;
        }
        hit.ipa().map(|i| (i, false))
    }
}

/// The marks for `line`, in order. Words are whole tokens (split on spaces and
/// hyphens); a token with a digit, an all-capital token, a word that is not
/// capitalised, an everyday word, a word at the start of a sentence that the
/// tables do not know as a name, and a word with no entry all stay plain.
/// A trailing `'s` stays outside the range.
#[must_use]
pub fn marks(line: &str, table: &[u8], hand_lines: &[&str]) -> Vec<Mark> {
    let scan = Scan {
        table: Table::open(table),
        hand: hand_entries(hand_lines),
    };
    let line = if line.len() > MAX_LINE_BYTES {
        &line[..line.floor_char_boundary(MAX_LINE_BYTES)]
    } else {
        line
    };
    let mut out = Vec::new();
    let mut offset = 0usize; // UTF-16 offset of the token start
    let mut sentence_start = true;
    for token in line.split(' ') {
        let chars: Vec<char> = token.chars().collect();
        let units: usize = chars.iter().map(|c| c.len_utf16()).sum();
        let first = chars.iter().position(|c| c.is_alphabetic());
        let last = chars.iter().rposition(|c| c.is_alphabetic());
        if let (Some(first), Some(last)) = (first, last) {
            mark_token(
                &scan,
                &chars[first..=last],
                offset + chars[..first].iter().map(|c| c.len_utf16()).sum::<usize>(),
                sentence_start,
                &mut out,
            );
        }
        sentence_start = chars.last().is_some_and(|c| matches!(c, '.' | '!' | '?'));
        offset += units + 1;
    }
    out
}

fn mark_token(scan: &Scan, core: &[char], base: usize, sentence_start: bool, out: &mut Vec<Mark>) {
    if core.iter().any(char::is_ascii_digit) || core.len() < 2 {
        return;
    }
    let letters: Vec<&char> = core.iter().filter(|c| c.is_alphabetic()).collect();
    if letters.len() > 1 && letters.iter().all(|c| c.is_uppercase()) {
        return;
    }
    // Hyphen parts, each with its UTF-16 start inside the token.
    let mut parts: Vec<(&[char], usize)> = Vec::new();
    let mut from = 0usize;
    for i in 0..=core.len() {
        if i == core.len() || core[i] == '-' {
            let start: usize = core[..from].iter().map(|c| c.len_utf16()).sum();
            parts.push((&core[from..i], start));
            from = i + 1;
        }
    }
    let mut found = Vec::new();
    for (n, (part, start)) in parts.iter().enumerate() {
        let mut part: Vec<char> = part
            .iter()
            .map(|c| if *c == '\u{2019}' { '\'' } else { *c })
            .collect();
        // Possessive: the 's stays plain, outside the range.
        if part.len() > 2
            && part[part.len() - 2] == '\''
            && matches!(part[part.len() - 1], 's' | 'S')
        {
            part.truncate(part.len() - 2);
        }
        if part.is_empty() || !is_name_part(&part) {
            return;
        }
        let lower: String = part.iter().flat_map(|c| c.to_lowercase()).collect();
        let Some((ipa, from_hand)) = scan.lookup(&lower, sentence_start && n == 0) else {
            // One part with no pronunciation leaves the whole token plain, so a
            // hyphenated name is never half marked.
            return;
        };
        let len: usize = part.iter().map(|c| c.len_utf16()).sum();
        found.push(Mark {
            start: base + start,
            len,
            ipa,
            from_hand,
        });
    }
    out.extend(found);
}

/// `[count, (utf16_start, utf16_len, source) x count]`; `[0.0]` when none.
#[must_use]
pub fn line_ranges(line: &str, table: &[u8], hand_lines: &[&str]) -> Vec<f64> {
    let m = marks(line, table, hand_lines);
    if m.is_empty() {
        return vec![0.0];
    }
    let mut out = Vec::with_capacity(1 + m.len() * 3);
    out.push(m.len() as f64);
    for k in &m {
        out.push(k.start as f64);
        out.push(k.len as f64);
        out.push(if k.from_hand { SOURCE_HAND } else { SOURCE_CMU });
    }
    out
}

/// The IPA strings of `line`'s marks, joined by U+001F; `-` when none.
#[must_use]
pub fn line_ipa(line: &str, table: &[u8], hand_lines: &[&str]) -> String {
    let m = marks(line, table, hand_lines);
    if m.is_empty() {
        return "-".to_string();
    }
    m.iter()
        .map(|k| k.ipa.as_str())
        .collect::<Vec<_>>()
        .join(&IPA_JOIN.to_string())
}

/// 1 when the table's header and checksum hold, else 0.
#[must_use]
pub fn check(table: &[u8]) -> i64 {
    i64::from(Table::open_checked(table).is_some())
}
