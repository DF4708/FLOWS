// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! Guided link set-up (S1): the colour of a key box.

pub const GREY: i64 = 0;
pub const GREEN: i64 = 1;
pub const RED: i64 = 2;

/// `test`: 0 not tested, 1 passed, 2 failed. A value edited since the test
/// goes back to grey; green only when the last test passed on this value.
#[must_use]
pub fn box_state(test: i64, edited_since_test: bool) -> i64 {
    if edited_since_test {
        return GREY;
    }
    match test {
        1 => GREEN,
        2 => RED,
        _ => GREY,
    }
}
