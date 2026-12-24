// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! Wikipedia summary text (E2): two to four whole sentences, never cut at an
//! abbreviation.

const ABBREVIATIONS: [&str; 22] = [
    "st", "dr", "mr", "mrs", "ms", "jr", "sr", "mt", "ft", "u.s", "u.k", "no", "vs", "etc", "inc",
    "co", "lt", "gen", "col", "sgt", "ave", "blvd",
];
const MAX_SENTENCES: usize = 4;

fn ends_at_abbreviation(before: &str) -> bool {
    let word = before
        .rsplit(|c: char| c.is_whitespace() || c == '(')
        .next()
        .unwrap_or("")
        .to_lowercase();
    let word = word.trim_start_matches(['"', '\'']);
    ABBREVIATIONS.contains(&word)
        || (word.chars().count() == 1 && word.chars().all(char::is_alphabetic))
}

/// Sentence end offsets (after the terminator), in bytes.
fn sentence_ends(text: &str) -> Vec<usize> {
    let mut ends = Vec::new();
    let chars: Vec<(usize, char)> = text.char_indices().collect();
    for (k, (i, c)) in chars.iter().enumerate() {
        if !matches!(c, '.' | '!' | '?') {
            continue;
        }
        let next = chars.get(k + 1).map(|(_, ch)| *ch);
        if !(next.is_none() || next.is_some_and(char::is_whitespace)) {
            continue;
        }
        if *c == '.' && next.is_some() && ends_at_abbreviation(&text[..*i]) {
            continue;
        }
        ends.push(i + c.len_utf8());
    }
    ends
}

/// The first two to four whole sentences that fit in `max` characters. When
/// even the first sentence is too long it is still kept whole (the cut always
/// ends on a sentence); text with no sentence end is cut at a word and closed
/// with an ellipsis. Empty text gives `-` (never an empty string across the bridge).
#[must_use]
pub fn trim(text: &str, max: usize) -> String {
    let text = text.trim();
    if text.is_empty() || max == 0 {
        return "-".to_string();
    }
    let ends = sentence_ends(text);
    let mut take = 0usize;
    for (k, e) in ends.iter().enumerate().take(MAX_SENTENCES) {
        if take >= 1 && text[..*e].chars().count() > max {
            break;
        }
        take = k + 1;
    }
    let end = if take == 0 {
        text.len()
    } else {
        ends[take - 1]
    };
    let piece = text[..end].trim();
    // Owner rule: the cut ends on a whole sentence, so a long first sentence
    // is kept whole. Only text with no sentence end at all is cut at a word.
    if piece.chars().count() <= max || take >= 1 {
        return piece.to_string();
    }
    let cut: String = piece.chars().take(max.saturating_sub(1)).collect();
    let cut = cut
        .rsplit_once(' ')
        .map_or(cut.as_str(), |(head, _)| head)
        .trim_end_matches([',', ';', ':'])
        .to_string();
    if cut.is_empty() {
        "-".to_string()
    } else {
        format!("{cut}\u{2026}")
    }
}
