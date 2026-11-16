// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! The six chosen voices (V4, V6) and the radio-follow rule (V5).

/// Slot -> (name, language). A stored pick is a slot, never an identifier.
pub const ROSTER: [(&str, &str); 6] = [
    ("Tessa", "en-ZA"),
    ("Moira", "en-IE"),
    ("Karen", "en-AU"),
    ("Samantha", "en-US"),
    ("Daniel", "en-GB"),
    ("Rishi", "en-IN"),
];
pub const DEFAULT_FEMALE_SLOT: i64 = 0;
pub const DEFAULT_MALE_SLOT: i64 = 4;
pub const QUALITY_PREMIUM: f64 = 3.0;
pub const QUALITY_ENHANCED: f64 = 2.0;
pub const QUALITY_DEFAULT: f64 = 1.0;

fn norm_lang(s: &str) -> String {
    s.replace('_', "-").to_lowercase()
}

/// The index of the installed voice for the first roster slot present
/// (starting at `want`, then on down the roster and around), best quality
/// first, ties to the earlier index; -1 when none (the system default).
#[must_use]
pub fn pick(names: &[&str], langs: &[&str], quality: &[f64], want: i64) -> i64 {
    let n = names.len().min(langs.len()).min(quality.len());
    let start = usize::try_from(want)
        .ok()
        .filter(|w| *w < ROSTER.len())
        .unwrap_or(0);
    for step in 0..ROSTER.len() {
        let (name, lang) = ROSTER[(start + step) % ROSTER.len()];
        let lang = norm_lang(lang);
        let mut best: Option<usize> = None;
        for i in 0..n {
            if names[i].eq_ignore_ascii_case(name)
                && norm_lang(langs[i]) == lang
                && best.is_none_or(|b| quality[i] > quality[b])
            {
                best = Some(i);
            }
        }
        if let Some(b) = best {
            return b as i64;
        }
    }
    -1
}

/// The slot a roster pick falls to: the first present slot from `want`;
/// -1 when none is installed.
#[must_use]
pub fn slot_in_use(names: &[&str], langs: &[&str], want: i64) -> i64 {
    let start = usize::try_from(want)
        .ok()
        .filter(|w| *w < ROSTER.len())
        .unwrap_or(0);
    for step in 0..ROSTER.len() {
        let slot = (start + step) % ROSTER.len();
        let (name, lang) = ROSTER[slot];
        let lang = norm_lang(lang);
        if names
            .iter()
            .zip(langs.iter())
            .any(|(n, l)| n.eq_ignore_ascii_case(name) && norm_lang(l) == lang)
        {
            return slot as i64;
        }
    }
    -1
}

/// V5: may the radio follow the drive? `playing` 0 none, 1 weather relay,
/// 2 other. Never with nothing playing (never starts audio), never for
/// music or talk, never paused, never hand-picked.
#[must_use]
pub fn radio_follow_may(playing: i64, paused: bool, pinned: bool, monitoring: bool) -> bool {
    playing != 0 && !paused && !pinned && (playing == 1 || monitoring)
}
