// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! "Hey Flows" (R1): the phrase match and the listener's state machine.

/// A listening segment ends here, under the recogniser's 60 s limit.
pub const SEGMENT_SECONDS: f64 = 55.0;

pub const OFF: i64 = 0;
pub const IDLE: i64 = 1;
pub const LISTENING: i64 = 2;
pub const MATCHED: i64 = 3;
pub const COOLDOWN: i64 = 4;
pub const SUSPENDED: i64 = 5;

pub const EV_FOREGROUND: i64 = 0;
pub const EV_BACKGROUND: i64 = 1;
pub const EV_DENIED: i64 = 2;
pub const EV_SEGMENT_END: i64 = 3;
pub const EV_TRANSCRIPT: i64 = 4;
pub const EV_MATCHED: i64 = 5;
pub const EV_MIC_TAKEN: i64 = 6;
pub const EV_RESTART: i64 = 7;
pub const EV_COOLDOWN_END: i64 = 8;
pub const EV_MIC_FREE: i64 = 9;
pub const EV_UNSUPPORTED: i64 = 10;
pub const EV_HANDLED: i64 = 11;

/// Tokens as (start, end) in Unicode scalars of the original text, lowered
/// and with apostrophes dropped ("flow's" = "flows").
fn tokens(text: &str) -> Vec<(usize, usize, String)> {
    let mut out = Vec::new();
    let mut cur = String::new();
    let mut start = 0usize;
    let mut count = 0usize;
    for (i, ch) in text.chars().enumerate() {
        count = i + 1;
        if ch.is_alphanumeric() {
            if cur.is_empty() {
                start = i;
            }
            cur.extend(ch.to_lowercase());
        } else if ch == '\'' || ch == '\u{2019}' {
            // joins the word
        } else if !cur.is_empty() {
            out.push((start, i, std::mem::take(&mut cur)));
        }
    }
    if !cur.is_empty() {
        out.push((start, count, cur));
    }
    out
}

/// Whether a spoken name is this app's name.
#[must_use]
pub fn name_is_flows(token: &str) -> bool {
    let t = tokens(token);
    t.len() == 1 && (t[0].2 == "flows" || t[0].2 == "flow")
}

/// Unicode scalars to skip: the end of the first "hey flows" or "hey flow"
/// (whole tokens); -1 for none.
#[must_use]
pub fn wake_match(text: &str) -> i64 {
    let toks = tokens(text);
    for w in toks.windows(2) {
        if w[0].2 == "hey" && (w[1].2 == "flows" || w[1].2 == "flow") {
            return i64::try_from(w[1].1).unwrap_or(-1);
        }
    }
    -1
}

/// The listener's next state. A taken mic suspends from any state but Off;
/// background closes the listener; Suspended leaves only on mic free (to
/// Idle) or background.
#[must_use]
pub fn next(state: i64, event: i64) -> i64 {
    match event {
        EV_BACKGROUND => return OFF,
        EV_DENIED | EV_UNSUPPORTED => return if state == OFF { OFF } else { SUSPENDED },
        EV_MIC_TAKEN => return if state == OFF { OFF } else { SUSPENDED },
        _ => {}
    }
    match (state, event) {
        (OFF, EV_FOREGROUND) => LISTENING,
        (IDLE, EV_RESTART) => LISTENING,
        (LISTENING, EV_SEGMENT_END) => IDLE,
        (LISTENING, EV_MATCHED) => MATCHED,
        (MATCHED, EV_HANDLED) => COOLDOWN,
        (COOLDOWN, EV_COOLDOWN_END) => IDLE,
        (SUSPENDED, EV_MIC_FREE) => IDLE,
        _ => state,
    }
}
