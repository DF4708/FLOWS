// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! The tutorial (H1, owner 2026-11-14): each step shows a picture of a
//! screen, a white box round one icon or area, a bold white arrow pointing
//! at the box, and the words at the arrow's other end. This is where the
//! words and the arrow go.

/// Room kept between the words and the picture's edge.
pub const MARGIN: f64 = 12.0;
/// The shortest arrow worth drawing.
pub const ARROW: f64 = 34.0;
/// Air between the arrow's point and the white box.
pub const AIR: f64 = 4.0;

/// Which side of the box the words sit on.
pub const BELOW: f64 = 0.0;
pub const ABOVE: f64 = 1.0;
pub const RIGHT: f64 = 2.0;
pub const LEFT: f64 = 3.0;

fn clamp(v: f64, low: f64, high: f64) -> f64 {
    if high < low {
        (low + high) / 2.0
    } else {
        v.clamp(low, high)
    }
}

/// Where the words and the arrow go for one step, all in the picture's own
/// points: `[words x, words y, tail x, tail y, head x, head y, side]`.
///
/// The words take the side of the box with the most room that holds them
/// and a whole arrow: below or above first (the larger), then right or left.
/// When no side holds them they go below or above, whichever is larger, and
/// stay inside the picture even if that covers part of the box. The arrow
/// runs straight from the words' near edge to the box's near edge.
/// Sizes that are not finite or not positive answer an empty list.
#[must_use]
pub fn place(stage: [f64; 2], target: [f64; 4], words: [f64; 2]) -> Vec<f64> {
    let all = [
        stage[0], stage[1], target[0], target[1], target[2], target[3], words[0], words[1],
    ];
    if all.iter().any(|v| !v.is_finite())
        || stage[0] <= 0.0
        || stage[1] <= 0.0
        || target[2] <= 0.0
        || target[3] <= 0.0
        || words[0] <= 0.0
        || words[1] <= 0.0
    {
        return Vec::new();
    }
    let (sw, sh) = (stage[0], stage[1]);
    // The box, kept inside the picture.
    let left = target[0].clamp(0.0, sw);
    let top = target[1].clamp(0.0, sh);
    let right = (target[0] + target[2]).clamp(left, sw);
    let bottom = (target[1] + target[3]).clamp(top, sh);
    let (mid_x, mid_y) = ((left + right) / 2.0, (top + bottom) / 2.0);
    let (ww, wh) = (words[0], words[1]);

    let room_below = sh - bottom;
    let room_above = top;
    let room_right = sw - right;
    let room_left = left;
    let tall = wh + ARROW + AIR + MARGIN;
    let wide = ww + ARROW + AIR + MARGIN;

    let vertical = if room_below >= room_above {
        BELOW
    } else {
        ABOVE
    };
    let vertical_room = room_below.max(room_above);
    let sideways = if room_right >= room_left { RIGHT } else { LEFT };
    let sideways_room = room_right.max(room_left);
    let side = if vertical_room >= tall || sideways_room < wide {
        vertical
    } else {
        sideways
    };

    let x_low = MARGIN;
    let x_high = sw - MARGIN - ww;
    let y_low = MARGIN;
    let y_high = sh - MARGIN - wh;
    if side == BELOW || side == ABOVE {
        let x = clamp(mid_x - ww / 2.0, x_low, x_high);
        let (y, tail_y, head_y) = if side == BELOW {
            let y = clamp(bottom + AIR + ARROW, y_low, y_high);
            (y, y, bottom + AIR)
        } else {
            let y = clamp(top - AIR - ARROW - wh, y_low, y_high);
            (y, y + wh, top - AIR)
        };
        // The arrow leaves the words above or below the box's middle when
        // the words reach that far; else from their nearest end.
        let tail_x = clamp(mid_x, x + 8.0, x + ww - 8.0);
        vec![x, y, tail_x, tail_y, mid_x, head_y, side]
    } else {
        let y = clamp(mid_y - wh / 2.0, y_low, y_high);
        let (x, tail_x, head_x) = if side == RIGHT {
            let x = clamp(right + AIR + ARROW, x_low, x_high);
            (x, x, right + AIR)
        } else {
            let x = clamp(left - AIR - ARROW - ww, x_low, x_high);
            (x, x + ww, left - AIR)
        };
        let tail_y = clamp(mid_y, y + 8.0, y + wh - 8.0);
        vec![x, y, tail_x, tail_y, head_x, mid_y, side]
    }
}

/// One row of the tutorial's table: which set it belongs to, its picture,
/// the box as parts of the picture (0 to 1), a title and the words.
#[derive(Clone, Debug, PartialEq)]
pub struct Step {
    /// The row's line in the table, counting the heading as line 0.
    pub line: usize,
    pub set: String,
    pub picture: String,
    pub boxed: [f64; 4],
    pub title: String,
    pub words: String,
}

/// Reads the table (tab-separated: set, picture, x, y, w, h, title, words).
/// The first line is the heading. A row with a bad number, an empty picture
/// or a box outside the picture is left out, never guessed.
#[must_use]
pub fn parse(table: &str) -> Vec<Step> {
    table
        .lines()
        .enumerate()
        .skip(1)
        .filter_map(|(number, line)| {
            let cells: Vec<&str> = line.split('\t').map(str::trim).collect();
            if cells.len() < 8 || cells[0].is_empty() || cells[1].is_empty() {
                return None;
            }
            let mut boxed = [0.0_f64; 4];
            for (slot, cell) in boxed.iter_mut().zip(&cells[2..6]) {
                let v: f64 = cell.parse().ok()?;
                if !v.is_finite() || !(0.0..=1.0).contains(&v) {
                    return None;
                }
                *slot = v;
            }
            if boxed[2] <= 0.0
                || boxed[3] <= 0.0
                || boxed[0] + boxed[2] > 1.0001
                || boxed[1] + boxed[3] > 1.0001
            {
                return None;
            }
            if cells[6].is_empty() || cells[7].is_empty() {
                return None;
            }
            Some(Step {
                line: number,
                set: cells[0].to_string(),
                picture: cells[1].to_string(),
                boxed,
                title: cells[6].to_string(),
                words: cells[7].to_string(),
            })
        })
        .collect()
}

/// The rows of one set, in the table's order, as their row numbers in `steps`.
#[must_use]
pub fn rows_of(steps: &[Step], set: &str) -> Vec<usize> {
    steps
        .iter()
        .enumerate()
        .filter(|(_, s)| s.set == set)
        .map(|(i, _)| i)
        .collect()
}
