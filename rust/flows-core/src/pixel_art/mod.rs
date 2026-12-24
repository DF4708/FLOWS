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

pub mod anim;
pub mod beach;
pub mod canvas;
pub mod cliff;
pub mod coast;
pub mod cottage;
pub mod garage;
pub mod props;
pub mod vehicles;

pub use anim::FRAMES;
use canvas::{Canvas, H, W};
use std::cell::RefCell;

/// The scenes, by the number Swift passes.
pub const CLIFF_ROAD: u32 = 0;
pub const BEACH: u32 = 1;
pub const GARAGE: u32 = 2;
pub const COTTAGE: u32 = 3;
/// Not a scene: the picked vehicle alone on a see-through ground, for the
/// painted garage (see `vehicle_layer`).
pub const VEHICLE_LAYER: u32 = 4;

/// The garage's picks. A pick of -1 (or a colour of -1) means unanswered.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Picks {
    /// `VehicleShape` order: car, suv, pickup, van, box, semi, motorcycle, bus.
    pub shape: i32,
    /// The body colour as 0xRRGGBB, or -1 for the default Bel Air red.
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
            0xC4262E
        }
    }
}

type Still = (u32, u32, Picks, Vec<u32>, i32);

thread_local! {
    /// The last still layer, so each frame only draws what moves.
    static STILL: RefCell<Option<Still>> = const { RefCell::new(None) };
}

fn scene_base(scene: u32, c: &mut Canvas, picks: &Picks) -> i32 {
    match scene {
        BEACH => beach::base(c, picks),
        GARAGE => garage::base(c, picks),
        COTTAGE => cottage::base(c, picks),
        _ => cliff::base(c, picks),
    }
}

fn scene_moving(scene: u32, c: &mut Canvas, picks: &Picks, frame: u32) {
    match scene {
        BEACH => beach::moving(c, picks, frame),
        GARAGE => garage::moving(c, picks, frame),
        COTTAGE => cottage::moving(c, picks, frame),
        _ => cliff::moving(c, picks, frame),
    }
}

/// One frame of a scene's loop, as `W * H` words (0xAARRGGBB, alpha always
/// 255, row by row from the top left) followed by one more word: the row of
/// the lowest tyre pixel of the car (0 when the scene has no car). The loop is
/// `FRAMES` long: frame `f` and frame `f + FRAMES` are the same picture. An
/// unknown scene number draws the cliff road.
#[must_use]
pub fn render_frame(scene: u32, seed: u32, picks: &Picks, frame: u32) -> Vec<u32> {
    if scene == VEHICLE_LAYER {
        return vehicle_layer(seed, picks);
    }
    let frame = frame % FRAMES;
    let scene = if scene > COTTAGE { CLIFF_ROAD } else { scene };
    let (px, car_row) = STILL.with(|cell| {
        let mut cell = cell.borrow_mut();
        if let Some((s, sd, p, px, row)) = cell.as_ref() {
            if *s == scene && *sd == seed && p == picks {
                return (px.clone(), *row);
            }
        }
        let mut c = Canvas::new(seed);
        let row = scene_base(scene, &mut c, picks);
        let px = c.into_pixels();
        *cell = Some((scene, seed, *picks, px.clone(), row));
        (px, row)
    });
    let mut c = Canvas::from_pixels(px, seed);
    scene_moving(scene, &mut c, picks, frame);
    let mut out = c.into_pixels();
    debug_assert_eq!(out.len(), (W * H) as usize);
    out.push(u32::try_from(car_row.max(0)).unwrap_or(0));
    out
}

/// The first frame of a scene (see `render_frame`).
#[must_use]
pub fn render(scene: u32, seed: u32, picks: &Picks) -> Vec<u32> {
    render_frame(scene, seed, picks, 0)
}

/// Where the vehicle layer puts the vehicle: its middle and its tyre row.
const LAYER_X: i32 = 240;
const LAYER_GROUND: i32 = 250;
/// Words after the picture in a vehicle layer.
pub const LAYER_FACTS: usize = 8;

/// The picked vehicle alone, parked and lit as in the garage, facing right:
/// `W * H` words 0xAARRGGBB with the colour already multiplied by the cover
/// (see-through is 0), then `LAYER_FACTS` words: left, right, top, the tyre
/// row, the front wheel's middle column and its radius, the rear wheel's
/// middle column, and 1 (the layer's version). The 18 wheeler is the cab alone:
/// a trailer would not fit the garage.
#[must_use]
pub fn vehicle_layer(seed: u32, picks: &Picks) -> Vec<u32> {
    use props::Light;
    use vehicles::{Kind, Style};
    let kind = Kind::from_shape(picks.shape.max(0));
    let st = Style {
        body: picks.body(),
        light: Light::new(0.15, -1.0),
        glass_top: 0xBFD6E8,
        glass_low: 0x5A6A82,
        lamps: false,
        shadow: 0x10121A,
    };
    // Drawn once on black and once on white: where the two agree the vehicle
    // covers the ground, and where they differ the ground shows through.
    let draw_on = |ground_colour: u32| -> Vec<u32> {
        let mut c = Canvas::new(seed);
        if ground_colour != 0 {
            c.rect(0, 0, W, H, ground_colour);
        }
        vehicles::draw(
            &mut c,
            kind,
            LAYER_X,
            LAYER_GROUND,
            &st,
            picks.fuel,
            picks.extras,
        );
        c.into_pixels()
    };
    let on_black = draw_on(0);
    let on_white = draw_on(0xFF_FFFF);
    let cab_only = kind == Kind::Semi;
    let (mut left, mut right, mut top) = (W, 0, H);
    let mut out = Vec::with_capacity((W * H) as usize + LAYER_FACTS);
    for (i, (&b, &w)) in on_black.iter().zip(&on_white).enumerate() {
        let (x, y) = (i as i32 % W, i as i32 / W);
        // The trailer and everything that hangs from it is left out.
        let trailer = cab_only && (x < LAYER_X - 23 || (x < LAYER_X + 28 && y < LAYER_GROUND - 42));
        let mut through = 0;
        for shift in [0, 8, 16] {
            let d = ((w >> shift) & 0xFF) as i32 - ((b >> shift) & 0xFF) as i32;
            through = through.max(d);
        }
        let cover = if trailer {
            0
        } else {
            (255 - through).clamp(0, 255) as u32
        };
        if cover == 0 {
            out.push(0);
            continue;
        }
        if cover >= 128 && y <= LAYER_GROUND {
            left = left.min(x);
            right = right.max(x);
            top = top.min(y);
        }
        out.push((cover << 24) | (b & 0xFF_FFFF));
    }
    // The cast shadow is left out (the painted garage lays its own): nothing
    // stays under the ground row or beside the vehicle.
    for (i, word) in out.iter_mut().enumerate() {
        let (x, y) = (i as i32 % W, i as i32 / W);
        if y > LAYER_GROUND || x < left - 1 || x > right + 1 {
            *word = 0;
        }
    }
    let wheels = vehicles::wheels_of(kind);
    let kept = |w: &&(f32, f32)| !cab_only || w.0 > -23.0;
    let front =
        wheels
            .iter()
            .filter(kept)
            .fold((0.0_f32, 0.0_f32), |a, w| if w.0 >= a.0 { *w } else { a });
    let rear = wheels.iter().filter(kept).fold(f32::MAX, |a, w| a.min(w.0));
    let word = |v: i32| u32::try_from(v.max(0)).unwrap_or(0);
    out.extend([
        word(left),
        word(right),
        word(top),
        word(LAYER_GROUND),
        word(LAYER_X + front.0 as i32),
        word(front.1 as i32),
        word(LAYER_X + if rear == f32::MAX { 0 } else { rear as i32 }),
        1,
    ]);
    out
}
