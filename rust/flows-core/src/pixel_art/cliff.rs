// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! The cliff road, seen from the side down the length of the road at sunset:
//! a red open convertible with a man driving and a woman beside him, music
//! notes rising above them, a metal guard rail, grass and flowers, and past
//! the rail a beach with palms, the ocean with waves crashing on the sand,
//! the sun half set and a few small clouds drifting by. The road, rail posts
//! and grass slide past once a loop at their own speeds (nearer is faster).

use super::anim::{beat, notes, passing_clouds, unit, wave};
use super::canvas::{fbm, hash01, mix, shade, Canvas, Mask, Ramp, Rgb, H, W};
use super::coast::{bloom, palm_scaled, sand, sea, sunset_sky, waves_fine};
use super::props::Light;
use super::Picks;
use super::vehicles::{self, Kind, Style};

const HORIZON: i32 = 126;
const SHORE: i32 = 140;
/// Where the far beach ends and the rock of the cliff begins.
const CLIFF_TOP: i32 = 154;
/// The cliff lip, right behind the rail.
const LIP: i32 = 181;
const SUN: (f32, f32) = (300.0, 126.0);
const ROAD_TOP: i32 = 200;
const ROAD_BOTTOM: i32 = 244;
/// The row of the car's tyres.
pub const CAR_ROW: i32 = 221;
const CAR_X: i32 = 240;

/// Pixels the dashes, the rail posts and the near grass slide in one loop;
/// each is a whole number of its own pattern's length, so the loop closes.
const DASH_PERIOD: i32 = 44;
const DASH_SLIDE: f32 = 176.0;
const POST_PERIOD: i32 = 24;
const POST_SLIDE: f32 = 96.0;
const NEAR_PERIOD: i32 = 120;
const NEAR_SLIDE: f32 = 240.0;
const STRIP_PERIOD: i32 = 96;

fn grass() -> Ramp {
    Ramp::new(&[0x10281C, 0x1E4A2A, 0x2E6C34, 0x4A9040, 0x78B850, 0xB0D870])
}

/// Everything that never moves: sky, sun, sea, sand, the ground under the
/// grass, the rail's beam and the asphalt.
pub fn base(c: &mut Canvas, _picks: &Picks) -> i32 {
    let seed = c.seed;
    sunset_sky(c, HORIZON, SUN);
    sea(c, HORIZON, SHORE, SUN.0);
    sand(c, SHORE + 2, CLIFF_TOP + 6);
    cliff_face(c, seed);

    // The grass strip under the rail, between the beach and the road.
    let g = grass();
    c.fill(0, 188, W, ROAD_TOP - 188, |x, y| {
        let n = fbm(x as f32 / 5.0, y as f32 / 2.5, seed ^ 0xB1, 3);
        g.dither(0.34 + (n - 0.5) * 0.5 + (x as f32 / W as f32) * 0.12, x, y)
    });
    // The rail's beam: a corrugated steel strip lit warm on its top edge.
    let steel = Ramp::new(&[0x2C2A3E, 0x4C4A62, 0x7C7A92, 0xB8B4C4, 0xEEE4DA]);
    for x in 0..W {
        c.put(x, 186, steel.tone(4));
        c.put(x, 187, steel.tone(4));
        c.put(x, 188, steel.tone(3));
        c.put(x, 189, steel.tone(2));
        c.put(x, 190, steel.tone(3));
        c.put(x, 191, steel.tone(2));
        c.put(x, 192, steel.tone(1));
        c.put(x, 193, steel.tone(0));
        c.tint(x, 194, 0x05060A, 0.55);
        c.tint(x, 195, 0x05060A, 0.3);
    }
    // The road: black asphalt with a fine grain, white edge lines.
    let asphalt = Ramp::new(&[0x08080C, 0x101014, 0x18181E, 0x22222A, 0x2E2E38, 0x3C3C48]);
    c.fill(0, ROAD_TOP, W, ROAD_BOTTOM - ROAD_TOP, |x, y| {
        let f = (y - ROAD_TOP) as f32 / (ROAD_BOTTOM - ROAD_TOP) as f32;
        let grain = hash01(x, y, seed ^ 0xA1) - 0.5;
        let patch = fbm(x as f32 / 24.0, y as f32 / 7.0, seed ^ 0xA2, 3) - 0.5;
        let sun = (x as f32 / W as f32) * 0.14;
        asphalt.dither(0.5 - f * 0.18 + sun + grain * 0.16 + patch * 0.22, x, y)
    });
    for x in 0..W {
        for (y, a) in [(ROAD_TOP + 3, 0.95), (ROAD_TOP + 4, 0.7), (ROAD_BOTTOM - 5, 0.95), (ROAD_BOTTOM - 4, 0.7)] {
            c.tint(x, y, 0xF4F0EA, a);
        }
    }
    // The ground in front of the road, under the near grass.
    c.fill(0, ROAD_BOTTOM, W, H - ROAD_BOTTOM, |x, y| {
        let f = (y - ROAD_BOTTOM) as f32 / (H - ROAD_BOTTOM) as f32;
        let n = fbm(x as f32 / 4.0, y as f32 / 3.0, seed ^ 0xB2, 3);
        g.dither(0.28 + f * 0.2 + (n - 0.5) * 0.45, x, y)
    });
    CAR_ROW
}

/// The cliff top: a jagged lip right behind the rail, and below it, on the
/// far side, the rock dropping away to the small beach. Strata, cracks, haze
/// toward the far foot, scrub along the lip and a dark shadow under the rail.
fn cliff_face(c: &mut Canvas, seed: u32) {
    let rock = Ramp::new(&[0x241A2A, 0x3E2C3A, 0x62444C, 0x8C6060, 0xB88070, 0xDCA088]);
    for x in 0..W {
        let top = CLIFF_TOP + ((fbm(x as f32 / 11.0, 3.5, seed ^ 0xE1, 3) - 0.5) * 6.0) as i32;
        let lip = lip_at(x, seed);
        for y in top..lip {
            let f = (y - top) as f32 / (lip - top).max(1) as f32;
            let strata = ((y as f32 * 0.7 + fbm(x as f32 / 30.0, y as f32 / 4.0, seed ^ 0xE2, 2) * 5.0).sin()) * 0.1;
            let crack = fbm(x as f32 / 2.2, y as f32 / 14.0, seed ^ 0xE3, 3) - 0.5;
            let sun = (x as f32 / W as f32) * 0.14;
            // Far foot hazy and violet, the near lip crisp and warm.
            let t = 0.12 + f * f * 0.62 + strata + crack * 0.55 + sun * 0.6;
            let mut col = rock.dither(t, x, y);
            if f < 0.0 {
                col = mix(col, 0x9A7C98, (0.45 - f) * 0.9);
            }
            c.put(x, y, col);
        }
        // The sunlit rim of the lip and scrub growing on it.
        c.put(x, lip, rock.tone(5));
        c.put(x, lip - 1, rock.tone(4));
        if hash01(x, 9, seed ^ 0xE4) > 0.78 {
            let h = 2 + (hash01(x, 10, seed ^ 0xE5) * 3.0) as i32;
            for k in 1..=h {
                c.put(x, lip - 1 - k, grass().pick(0.35 + k as f32 / h as f32 * 0.4));
            }
        }
        // Under the lip, between it and the grass: deep shadow.
        for y in (lip + 1)..188 {
            let k = (y - lip) as f32 / (188 - lip).max(1) as f32;
            c.put(x, y, rock.dither(0.05 + k * 0.1, x, y));
        }
        for d in 1..=3 {
            c.tint(x, lip - 1 - d, 0x1C1030, 0.3 - d as f32 * 0.07);
        }
    }
}

/// The row of the cliff lip at column `x`: ragged, a few pixels either way.
fn lip_at(x: i32, seed: u32) -> i32 {
    LIP + ((fbm(x as f32 / 7.0, 8.5, seed ^ 0xE6, 3) - 0.5) * 9.0).round() as i32
}

/// A rock headland that juts out into the sea and drops to the surf: dark
/// against the sunset with a warm rim on its sunward side and foam at its foot.
fn headland(c: &mut Canvas, x0: i32, w: i32, peak: i32, seed: u32, tag: i32) {
    let rock = Ramp::new(&[0x1A1226, 0x2E2038, 0x4C3444, 0x7A5058, 0xB87C70, 0xF0A878]);
    let base = SHORE + 8;
    let mut m = Mask::new(x0 - 4, peak - 4, w + 8, base - peak + 12);
    let mut pts: Vec<(f32, f32)> = (0..=12)
        .map(|i| {
            let t = i as f32 / 12.0;
            let hump = (std::f32::consts::PI * t).sin().powf(0.7);
            let jag = (hash01(i, tag, seed ^ 0x77A) - 0.5) * 3.0;
            ((x0 as f32) + t * w as f32, base as f32 - hump * (base - peak) as f32 + jag * hump)
        })
        .collect();
    pts.push(((x0 + w) as f32, (base + 4) as f32));
    pts.push((x0 as f32, (base + 4) as f32));
    m.add_poly(&pts);
    c.paint(&m, |x, y, m| {
        let f = (y - peak) as f32 / (base - peak).max(1) as f32;
        let n = fbm(x as f32 / 4.0, y as f32 / 2.5, seed ^ 0x77B, 3) - 0.5;
        let mut t = 0.28 + f * 0.1 + n * 0.3;
        let d = m.depth(x, y, -1, -1, 4);
        if d <= 1 {
            t += 0.55;
        } else if d <= 2 {
            t += 0.25;
        }
        Some(rock.dither(t, x, y))
    });
    // Foam where it meets the water.
    for x in (x0 - 2)..(x0 + w + 3) {
        for d in 0..3 {
            if hash01(x / 2, d + tag * 5, seed ^ 0x77C) < 0.8 - d as f32 * 0.25 {
                c.tint(x, base + 1 - d, 0xFFFFFF, 0.8 - d as f32 * 0.2);
            }
        }
    }
}

/// The moving layer, drawn over `base` for one frame of the loop.
pub fn moving(c: &mut Canvas, _picks: &Picks, frame: u32) {
    let seed = c.seed;
    let u = unit(frame);
    passing_clouds(c, frame, (44.0, 100.0), 38.0);
    waves_fine(c, frame, HORIZON, SHORE, SUN.0, 0.5);
    // Headlands jutting into the sea, dropping to the surf.
    headland(c, 318, 92, 122, seed, 1);
    headland(c, 24, 58, 130, seed, 2);

    // Distant palms on the far beach, swaying.
    palm_scaled(c, 112.0, 158.0, 40.0, 8.0, frame, 1, 0.34);
    palm_scaled(c, 132.0, 159.0, 30.0, -6.0, frame, 2, 0.32);
    palm_scaled(c, 220.0, 158.0, 36.0, -8.0, frame, 3, 0.34);

    // Grass and wildflowers under the rail, sliding at the rail's speed.
    strip(c, (u * POST_SLIDE) as i32, seed);

    // Rail posts, each with its shadow on the grass.
    let steel = Ramp::new(&[0x2C2A3E, 0x4C4A62, 0x7C7A92, 0xB8B4C4, 0xEEE4DA]);
    let slide = (u * POST_SLIDE) as i32;
    for k in -1..=(W / POST_PERIOD + 1) {
        let x = 6 + k * POST_PERIOD - slide % POST_PERIOD;
        c.rect(x + 2, 194, 5, 3, 0x0A0A10);
        c.rect(x, 188, 4, 12, steel.tone(1));
        c.rect(x + 3, 188, 1, 12, steel.tone(3));
        c.rect(x, 188, 4, 1, steel.tone(4));
        // A red reflector on every other post.
        if (x + slide - 6).rem_euclid(POST_PERIOD * 2) < POST_PERIOD {
            c.rect(x + 1, 190, 2, 2, 0xFF5A40);
        }
    }

    // White dashes down the middle of the road.
    let slide = (u * DASH_SLIDE) as i32;
    let mid = (ROAD_TOP + ROAD_BOTTOM) / 2 + 3;
    for k in -1..=(W / DASH_PERIOD + 1) {
        let x = k * DASH_PERIOD - slide % DASH_PERIOD;
        for dx in 0..24 {
            let edge = dx == 0 || dx == 23;
            c.tint(x + dx, mid, 0xF8F4EE, if edge { 0.7 } else { 0.95 });
            c.tint(x + dx, mid + 1, 0xF8F4EE, if edge { 0.55 } else { 0.8 });
        }
    }

    near_grass(c, (u * NEAR_SLIDE) as i32, seed);

    // The car, then its people and the music.
    let light = Light::new(0.85, -0.3);
    let st = Style {
        body: Picks::from_slots(&[]).body(),
        light,
        glass_top: 0xFFB080,
        glass_low: 0x6A4A90,
        lamps: true,
        shadow: 0x1A1030,
    };
    vehicles::draw(c, Kind::Car, CAR_X, CAR_ROW, &st, 0, 0);
    occupants(c, CAR_X, CAR_ROW - 34, frame);
    notes(c, CAR_X + 50, CAR_ROW - 38, frame, &[0xFFD000, 0xFF4FA0, 0x20E0FF, 0x7CFF30]);
}

/// The grass strip's flowers and tufts, as a tile `STRIP_PERIOD` wide.
fn strip(c: &mut Canvas, slide: i32, seed: u32) {
    let g = grass();
    for x in 0..W {
        let s = (x + slide).rem_euclid(STRIP_PERIOD);
        let h = 2 + (hash01(s, 7, seed ^ 0xC1) * 5.0) as i32;
        for k in 0..h {
            c.put(x, 197 - k, g.pick(0.4 + k as f32 / h as f32 * 0.55));
        }
    }
    for j in 0..9 {
        let sx = (hash01(j, 3, seed ^ 0xC2) * STRIP_PERIOD as f32) as i32;
        let col = bloom(j as u32);
        for rep in -1..=(W / STRIP_PERIOD + 1) {
            let x = sx + rep * STRIP_PERIOD - slide.rem_euclid(STRIP_PERIOD);
            let y = 193 + (j % 3);
            c.put(x, y - 3, 0x2E6C34);
            c.rect(x - 1, y - 5, 3, 2, col);
            c.put(x, y - 4, shade(col, 1.15));
        }
    }
}

/// The grass beside the road at the front, sliding fast: a ragged fringe on
/// the road's edge, tall blades and big flowers on stems.
fn near_grass(c: &mut Canvas, slide: i32, seed: u32) {
    let g = grass();
    let slide = slide.rem_euclid(NEAR_PERIOD);
    for x in 0..W {
        let s = (x + slide).rem_euclid(NEAR_PERIOD);
        let h = 2 + (hash01(s / 2, 1, seed ^ 0xD1) * 5.0) as i32;
        for k in 0..h {
            c.put(x, ROAD_BOTTOM + 1 - k, g.pick(0.3 + k as f32 / h as f32 * 0.6));
        }
        if hash01(s, 2, seed ^ 0xD2) > 0.55 {
            let tall = 6 + (hash01(s, 3, seed ^ 0xD3) * 12.0) as i32;
            for k in 0..tall {
                c.put(x, H - 1 - k, g.pick(0.2 + k as f32 / tall as f32 * 0.7));
            }
        }
    }
    for j in 0..12 {
        let sx = (hash01(j, 4, seed ^ 0xD4) * NEAR_PERIOD as f32) as i32;
        let stem = 7 + (hash01(j, 5, seed ^ 0xD5) * 8.0) as i32;
        let by = 258 + (j % 4) * 3;
        let col: Rgb = bloom(j as u32 + 2);
        for rep in -1..=(W / NEAR_PERIOD + 1) {
            let x = sx + rep * NEAR_PERIOD - slide;
            for k in 0..stem {
                c.put(x, by - k, 0x2E6C34);
            }
            c.put(x + 1, by - stem / 2, 0x2E6C34);
            let fy = by - stem;
            c.rect(x - 2, fy - 2, 5, 5, col);
            c.rect(x - 1, fy - 3, 3, 1, shade(col, 1.2));
            c.rect(x - 1, fy + 3, 3, 1, shade(col, 0.7));
            c.put(x, fy, 0xFFD040);
        }
    }
}

fn ramp_skin() -> Ramp {
    Ramp::new(&[0x6A3E2A, 0x9A6244, 0xC68A62, 0xE0A880, 0xF4C8A0])
}

/// The man at the wheel and the woman beside him, from the beltline up. His
/// near hand lies along the door and taps with the music; her hair streams
/// back in the wind. `belt` is the row of the door's top edge.
fn occupants(c: &mut Canvas, cx: i32, belt: i32, frame: u32) {
    let skin = ramp_skin();
    let pulse = beat(frame);
    let bob = wave(frame, 5.0, 0.0).round() as i32;

    // The woman on the same front bench, just behind the driver's shoulder
    // and partly hidden by him, at the same body size.
    let wx = cx - 17;
    c.poly(
        &[
            ((wx - 8) as f32, belt as f32),
            ((wx - 7) as f32, (belt - 20) as f32),
            ((wx + 2) as f32, (belt - 22) as f32),
            ((wx + 4) as f32, belt as f32),
        ],
        |x, y| Some(Ramp::new(&[0xA84A5A, 0xD8667A, 0xF08A9C, 0xFFB0BC]).dither(0.4 + (x - wx) as f32 * 0.04 - (y - belt) as f32 * 0.003, x, y)),
    );
    c.rect(wx - 3, belt - 26, 4, 5, skin.tone(3));
    let (hx, hy) = (wx - 1, belt - 32 + bob);
    for s in 0..5 {
        let mut prev = (hx - 3, hy - 3 + s * 2);
        for j in 1..=7 {
            let swing = ((std::f32::consts::TAU * (unit(frame) * 2.0 + j as f32 * 0.12 + s as f32 * 0.1)).sin() * (1.0 + j as f32 * 0.35)).round() as i32;
            let p = (hx - 3 - j * 2, hy - 2 + s * 2 + swing + j / 2);
            c.line(prev.0, prev.1, p.0, p.1, [0xC88A3C, 0xE0A850, 0xF0C068, 0xB87430, 0xD89C48][s as usize], 1);
            prev = p;
        }
    }
    c.ellipse(hx as f32, hy as f32, 5.0, 6.0, |x, y| {
        let nx = (x as f32 - hx as f32) / 5.0;
        Some(skin.pick(0.72 + nx * 0.2 - (y - hy) as f32 * 0.01))
    });
    c.ellipse(hx as f32 - 1.0, hy as f32 - 3.0, 5.4, 4.0, |_, _| Some(0xD8A048));
    c.rect(hx + 1, hy - 1, 5, 2, 0x1A1418);
    c.put(hx + 5, hy + 2, skin.tone(1));
    c.put(hx + 2, hy + 3, 0xD04058);
    c.put(hx + 3, hy + 3, 0xD04058);
    c.rect(wx - 2, belt - 3, 9, 3, skin.tone(3));

    // The man at the wheel.
    let mx = cx - 4;
    c.poly(
        &[
            ((mx - 9) as f32, belt as f32),
            ((mx - 7) as f32, (belt - 20) as f32),
            ((mx + 3) as f32, (belt - 22) as f32),
            ((mx + 5) as f32, belt as f32),
        ],
        |x, y| Some(Ramp::new(&[0x14506A, 0x2A8CA8, 0x4AB4CC, 0x8AD8E8]).dither(0.5 + (x - mx) as f32 * 0.03 - (y - belt) as f32 * 0.004, x, y)),
    );
    c.rect(mx - 2, belt - 26, 5, 5, skin.tone(2));
    let (hx, hy) = (mx - 1, belt - 32);
    c.ellipse(hx as f32, hy as f32, 5.0, 6.5, |x, y| {
        let nx = (x as f32 - hx as f32) / 5.0;
        Some(skin.pick(0.62 + nx * 0.24 - (y - hy) as f32 * 0.01))
    });
    c.ellipse(hx as f32 - 1.0, hy as f32 - 4.0, 5.2, 3.6, |_, _| Some(0x2A1A12));
    c.rect(hx + 1, hy - 1, 5, 2, 0x101014);
    c.put(hx + 5, hy + 2, skin.tone(1));
    // Far arm out to the wheel.
    c.line(mx, belt - 15, mx + 13, belt - 11, skin.tone(2), 3);
    c.rect(mx + 13, belt - 20, 2, 12, 0x14141A);
    // Near arm: upper arm down to an elbow on the door top, forearm resting
    // along it, the hand lifting and dropping on every beat (10 a loop).
    let lift = if pulse > 0.9 { 2 } else if pulse > 0.4 { 1 } else { 0 };
    c.line(mx + 1, belt - 17, mx - 5, belt - 7, skin.tone(3), 4);
    c.line(mx + 1, belt - 17, mx - 2, belt - 12, 0x4AB4CC, 5);
    c.rect(mx - 6, belt - 6, 14, 3, skin.tone(3));
    c.rect(mx - 5, belt - 7, 12, 1, skin.tone(3));
    c.rect(mx - 5, belt - 3, 13, 1, skin.tone(1));
    c.rect(mx + 8, belt - 7 - lift, 5, 4, skin.tone(3));
    c.rect(mx + 9, belt - 3 - lift, 4, 1, skin.tone(1));
    let _ = (mix(0, 0, 0.0), fbm(0.0, 0.0, 0, 1));
}
