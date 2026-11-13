// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! The walkthrough's pixel art, drawn here instead of in Swift: each scene is
//! a 480 by 270 picture, one real pixel per pixel, deterministic for a seed.
//!
//! The look: tone ramps of five to eight steps per material, ordered Bayer
//! dithering on skies and light falloff, value noise on rock, sand, grass and
//! wood, three or more depth layers with haze (far layers paler and bluer),
//! one light per scene giving highlights, cast shadows and a rim light, lit
//! windows with glow, water with reflections, stars and clouds, foliage
//! clusters lit on one side, and small detail objects.

pub mod beach;
pub mod canvas;
pub mod cliff;
pub mod cottage;
pub mod garage;
pub mod props;
pub mod vehicles;

use canvas::{Canvas, H, W};

/// The scenes, by the number Swift passes.
pub const CLIFF_ROAD: u32 = 0;
pub const BEACH: u32 = 1;
pub const GARAGE: u32 = 2;
pub const COTTAGE: u32 = 3;

/// The garage's picks. A pick of -1 (or a colour of -1) means unanswered.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Picks {
    /// `VehicleShape` order: car, suv, pickup, van, box, semi, motorcycle, bus.
    pub shape: i32,
    /// The body colour as 0xRRGGBB, or -1 for the default blue.
    pub colour: i32,
    /// 0 gas, 1 diesel, 2 electric, -1 unanswered.
    pub fuel: i32,
    /// Bit 0 roof rack, bit 1 tow hitch, bit 2 tyre sensor.
    pub extras: u32,
}

impl Picks {
    /// Reads the four numbers Swift sends; anything missing or odd is the
    /// unanswered value.
    #[must_use]
    pub fn from_slots(slots: &[f64]) -> Self {
        let at = |i: usize, none: f64| -> f64 {
            slots
                .get(i)
                .copied()
                .filter(|v| v.is_finite())
                .unwrap_or(none)
        };
        let whole = |v: f64| -> i32 { v.clamp(-1.0, 16_777_215.0) as i32 };
        Self {
            shape: whole(at(0, -1.0)),
            colour: whole(at(1, -1.0)),
            fuel: whole(at(2, -1.0)),
            extras: at(3, 0.0).clamp(0.0, 255.0) as u32,
        }
    }

    #[must_use]
    pub fn body(&self) -> u32 {
        if self.colour >= 0 {
            self.colour as u32 & 0xFF_FFFF
        } else {
            0x3B6FD0
        }
    }
}

/// One scene, as `W * H` words (0xAARRGGBB, alpha always 255, row by row from
/// the top left) followed by one more word: the row of the lowest tyre pixel
/// of the car (0 when the scene has no car). An unknown scene number draws the
/// cliff road.
#[must_use]
pub fn render(scene: u32, seed: u32, picks: &Picks) -> Vec<u32> {
    let mut c = Canvas::new(seed);
    let car_row = match scene {
        BEACH => {
            beach::draw(&mut c);
            0
        }
        GARAGE => garage::draw(&mut c, picks),
        COTTAGE => {
            cottage::draw(&mut c);
            0
        }
        _ => cliff::draw(&mut c),
    };
    let mut out = c.into_pixels();
    debug_assert_eq!(out.len(), (W * H) as usize);
    out.push(u32::try_from(car_row.max(0)).unwrap_or(0));
    out
}
