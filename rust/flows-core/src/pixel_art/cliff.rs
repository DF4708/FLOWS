// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! The cliff road at sunset, seen from the side: a red open convertible with
//! a man driving and a woman beside him, music notes rising above them, a
//! metal guard rail, and past it the drop. Far below lies a long beach with
//! palms, umbrellas and surf; the coast ahead is a row of tall bluffs falling
//! into the sea, the road cut into the nearest with a small arch bridge, and
//! the sun is half set between them. Tall palms on the cliff edge, the edge
//! itself, the rail posts, the road and the near grass slide past once a
//! loop at their own speeds (nearer is faster).

use super::anim::{beat, notes, passing_clouds, tick, unit, wave};
use super::canvas::{fbm, hash01, mix, shade, Canvas, Ramp, Rgb, Rng, H, W};
use super::coast::{bloom, palm_scaled, sand, sea, sunset_sky, waves_fine};
use super::props::Light;
use super::vehicles::{self, Kind, Style};
use super::Picks;

const HORIZON: i32 = 116;
/// The waterline of the beach far below.
const SHORE: i32 = 146;
/// The cliff edge, right behind the rail.
const LIP: i32 = 181;
const SUN: (f32, f32) = (190.0, 116.0);
const ROAD_TOP: i32 = 200;
const ROAD_BOTTOM: i32 = 244;
/// The row of the car's tyres.
pub const CAR_ROW: i32 = 221;
const CAR_X: i32 = 240;

/// Pixels the dashes, the rail posts and the near grass slide in one loop;
/// each is a whole number of its own pattern's length, so the loop closes.
const DASH_PERIOD: i32 = 44;
const DASH_SLIDE: f32 = 352.0;
const POST_PERIOD: i32 = 24;
const POST_SLIDE: f32 = 192.0;
const NEAR_PERIOD: i32 = 240;
const NEAR_SLIDE: f32 = 480.0;
const STRIP_PERIOD: i32 = 96;
/// The cliff edge and its palms repeat this often; they slide with the posts.
const EDGE_PERIOD: i32 = 192;

fn grass() -> Ramp {
    Ramp::new(&[0x10281C, 0x1E4A2A, 0x2E6C34, 0x4A9040, 0x78B850, 0xB0D870])
}

/// Everything that never moves: sky, sun, sea, sand, the ground under the
/// grass, the rail's beam and the asphalt.
pub fn base(c: &mut Canvas, _picks: &Picks) -> i32 {
    let seed = c.seed;
    sunset_sky(c, HORIZON, SUN);
    sea(c, HORIZON, SHORE, SUN.0);
    sand(c, SHORE + 2, 190);
    beach_life(c, seed);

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
        for (y, a) in [
            (ROAD_TOP + 3, 0.95),
            (ROAD_TOP + 4, 0.7),
            (ROAD_BOTTOM - 5, 0.95),
            (ROAD_BOTTOM - 4, 0.7),
        ] {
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

/// What lies on the beach far below, small because it is far: rocks at the
/// waterline, umbrellas with towels, a lifeguard hut, driftwood and people.
fn beach_life(c: &mut Canvas, seed: u32) {
    let mut rng = Rng(u64::from(seed) * 31 + 9);
    // Dark rocks in the wet sand, each with a warm edge toward the sun.
    for _ in 0..16 {
        let x = rng.range(90.0, 330.0) as i32;
        let y = SHORE + 8 + (rng.unit() * 7.0) as i32;
        let w = 2 + (rng.unit() * 4.0) as i32;
        c.rect(x, y, w, 2, 0x3A2A3C);
        c.rect(x, y - 1, w - 1, 1, 0x5A4050);
        let lit = if x < SUN.0 as i32 { x + w - 1 } else { x };
        c.put(lit, y - 1, 0xF0A878);
        c.tint(x + 1, y + 2, 0x2A1838, 0.35);
    }
    // Umbrellas: a dome, a pole, a towel beside it and a long shadow toward us.
    let domes: [(Rgb, Rgb); 5] = [
        (0xE8483C, 0xFFF0E0),
        (0x28B8C8, 0xFFF0E0),
        (0xFFC83C, 0xE8483C),
        (0xF070A8, 0xFFF0E0),
        (0x4A78E0, 0xFFE070),
    ];
    for (i, &(a, b)) in domes.iter().enumerate() {
        let x = 112 + i as i32 * 41 + (rng.unit() * 14.0) as i32;
        let y = 162 + (rng.unit() * 9.0) as i32;
        for d in 1..6 {
            c.tint(x + d / 3, y + 2 + d, 0x3A2440, 0.34 - d as f32 * 0.04);
        }
        c.rect(x, y - 2, 1, 5, 0xE8E0D0);
        for dx in -3..=3i32 {
            let col = if dx.rem_euclid(2) == 0 { a } else { b };
            c.put(x + dx, y - 3, col);
            if dx.abs() <= 2 {
                c.put(x + dx, y - 4, shade(col, 1.08));
            }
        }
        c.put(x, y - 5, a);
        c.rect(x + 3, y + 2, 4, 2, b);
        c.rect(x + 3, y + 2, 4, 1, a);
    }
    // The lifeguard hut on stilts, with its ramp and a flag.
    let (hx, hy) = (286, 170);
    c.rect(hx, hy - 6, 8, 5, 0x9CD0E0);
    c.rect(hx, hy - 6, 8, 1, 0xE8F4F8);
    c.rect(hx - 1, hy - 8, 10, 2, 0xD84838);
    c.rect(hx + 2, hy - 5, 3, 2, 0x3A4A68);
    c.rect(hx, hy - 1, 1, 4, 0x6A5048);
    c.rect(hx + 7, hy - 1, 1, 4, 0x6A5048);
    c.line(hx + 8, hy - 1, hx + 13, hy + 3, 0xB8A088, 1);
    c.rect(hx + 9, hy - 13, 1, 5, 0xE8E0D0);
    c.rect(hx + 10, hy - 13, 3, 2, 0xFFD040);
    for d in 1..7 {
        c.tint(hx + 2 + d / 2, hy + 3 + d, 0x3A2440, 0.3 - d as f32 * 0.035);
    }
    // Driftwood and seaweed lines left by the tide.
    for _ in 0..9 {
        let x = rng.range(70.0, 440.0) as i32;
        let y = 158 + (rng.unit() * 18.0) as i32;
        let w = 3 + (rng.unit() * 6.0) as i32;
        c.rect(x, y, w, 1, 0x7A5A48);
        c.put(x + w, y - 1, 0x9A7A5C);
        c.tint(x + 1, y + 1, 0x3A2440, 0.3);
    }
    // People, three pixels tall, walking the wet sand in pairs.
    for (i, x) in [150, 153, 236, 262, 265, 318].into_iter().enumerate() {
        let y = 156 + (i as i32 * 5) % 4;
        let shirt: Rgb = [0xF05A4A, 0xFFF0E0, 0x40B8D8, 0xFFD040, 0xF070A8, 0xFFF0E0][i];
        c.put(x, y - 2, 0xE0A880);
        c.put(x, y - 1, shirt);
        c.put(x, y, 0x3A3050);
        for d in 1..5 {
            c.tint(x, y + d, 0x3A2440, 0.36 - d as f32 * 0.07);
        }
    }
    // Footprints trailing behind the walkers.
    for k in 0..40 {
        let x = 100 + k * 6 + (hash01(k, 1, seed ^ 0xF7) * 3.0) as i32;
        c.tint(x, 157 + (k % 2), 0x6A4850, 0.3);
    }
}

/// The height of a ridge line at `x`: straight between the points given.
fn ridge(pts: &[(f32, f32)], x: f32) -> Option<f32> {
    for w in pts.windows(2) {
        if x >= w[0].0 && x <= w[1].0 {
            let t = (x - w[0].0) / (w[1].0 - w[0].0).max(0.001);
            return Some(w[0].1 + (w[1].1 - w[0].1) * t);
        }
    }
    None
}

/// One bluff of the coast: a ridge line down to its foot in the surf.
struct Bluff<'a> {
    pts: &'a [(f32, f32)],
    foot: i32,
    /// How far it is: 0 near and crisp, toward 1 pale and lost in the air.
    haze: f32,
    /// Which way the sun is from it: -1 left, 1 right.
    sun: i32,
    tag: u32,
}

const AIR: Rgb = 0xE8787C;

/// Draws a bluff: rock in layers with cracks, dark scrub over the top, a warm
/// edge wherever the rock faces the sun, and foam breaking at its foot.
fn bluff(c: &mut Canvas, seed: u32, frame: u32, b: &Bluff) {
    let rock = Ramp::new(&[
        0x1A1226, 0x2E2038, 0x4C3444, 0x7A5058, 0xB87C70, 0xF0A878, 0xFFD0A0,
    ]);
    let scrub = Ramp::new(&[0x101A22, 0x1A2C28, 0x284430, 0x44643A, 0x869848]);
    let x0 = b.pts.first().map_or(0.0, |p| p.0).floor() as i32;
    let x1 = b.pts.last().map_or(0.0, |p| p.0).ceil() as i32;
    let foot = b.foot as f32;
    let tag = b.tag as f32 * 3.7;
    let top_at = |x: i32| -> f32 {
        match ridge(b.pts, x as f32) {
            Some(y) => {
                let room = ((foot - y) / 24.0).clamp(0.0, 1.0);
                y + (fbm(x as f32 / 9.0, tag, seed ^ 0x77A, 3) - 0.5)
                    * 9.0
                    * room
                    * (1.0 - b.haze * 0.5)
            }
            None => 1.0e9,
        }
    };
    let tops: Vec<f32> = ((x0 - 8)..=(x1 + 8)).map(top_at).collect();
    let at = |x: i32| tops[(x - x0 + 8).clamp(0, x1 - x0 + 16) as usize];
    for x in x0.max(0)..=x1.min(W - 1) {
        let top = at(x);
        if top > foot {
            continue;
        }
        let cap = 2.0 + fbm(x as f32 / 6.0, tag + 9.0, seed ^ 0x77D, 2) * 7.0;
        for y in (top.round() as i32)..=b.foot {
            let yf = y as f32;
            let depth = yf - top;
            let f = depth / (foot - top).max(1.0);
            let lit = at(x + b.sun * 2) > yf;
            let near_lit = at(x + b.sun * 6) > yf;
            let strata =
                ((yf * 0.9 + fbm(x as f32 / 26.0, yf / 5.0, seed ^ 0x77E, 2) * 7.0).sin()) * 0.07;
            let crack = fbm(x as f32 / 2.4 + tag, yf / 13.0, seed ^ 0x77B, 3) - 0.5;
            let mut t = 0.24 + crack * 0.42 + strata + f * 0.1;
            if lit {
                t += 0.52;
            } else if near_lit {
                t += 0.2;
            }
            if depth < 1.5 {
                t += 0.16;
            }
            let green = depth < cap && !lit;
            let col = if green {
                scrub.dither(t + 0.12, x, y)
            } else {
                rock.dither(t, x, y)
            };
            c.put(x, y, mix(col, AIR, b.haze));
        }
    }
    // Foam where the rock meets the water, jumping with the swell.
    let step = tick(frame) as i32 % 6;
    for x in x0.max(0)..=x1.min(W - 1) {
        if at(x) > foot {
            continue;
        }
        for d in 0..3 {
            if hash01(x / 2, d + step * 7 + b.tag as i32 * 5, seed ^ 0x77C) < 0.75 - d as f32 * 0.24
            {
                c.tint(
                    x,
                    b.foot + 1 - d,
                    0xFFFFFF,
                    (0.85 - d as f32 * 0.22) * (1.0 - b.haze * 0.5),
                );
            }
        }
    }
}

/// The coast ahead, far to near: three bluffs on the right falling into the
/// sea, each paler than the one in front, and the point behind us on the left
/// with its lighthouse.
fn coast(c: &mut Canvas, seed: u32, frame: u32) {
    let foot = SHORE + 5;
    let far: [(f32, f32); 6] = [
        (232.0, 152.0),
        (246.0, 140.0),
        (264.0, 133.0),
        (292.0, 127.0),
        (332.0, 121.0),
        (480.0, 114.0),
    ];
    bluff(
        c,
        seed,
        frame,
        &Bluff {
            pts: &far,
            foot,
            haze: 0.62,
            sun: -1,
            tag: 1,
        },
    );
    let mid: [(f32, f32); 6] = [
        (268.0, 152.0),
        (280.0, 134.0),
        (298.0, 123.0),
        (322.0, 113.0),
        (352.0, 103.0),
        (480.0, 90.0),
    ];
    bluff(
        c,
        seed,
        frame,
        &Bluff {
            pts: &mid,
            foot,
            haze: 0.36,
            sun: -1,
            tag: 2,
        },
    );
    let near: [(f32, f32); 8] = [
        (322.0, 153.0),
        (332.0, 130.0),
        (350.0, 113.0),
        (378.0, 100.0),
        (408.0, 84.0),
        (438.0, 72.0),
        (462.0, 66.0),
        (480.0, 62.0),
    ];
    bluff(
        c,
        seed,
        frame,
        &Bluff {
            pts: &near,
            foot: foot + 1,
            haze: 0.06,
            sun: -1,
            tag: 3,
        },
    );
    far_road(c);
    // The point behind us, with the lighthouse on its brow.
    let left: [(f32, f32); 6] = [
        (0.0, 94.0),
        (22.0, 99.0),
        (44.0, 110.0),
        (62.0, 126.0),
        (76.0, 141.0),
        (86.0, 153.0),
    ];
    bluff(
        c,
        seed,
        frame,
        &Bluff {
            pts: &left,
            foot,
            haze: 0.3,
            sun: 1,
            tag: 4,
        },
    );
    let (lx, ly) = (30, 100);
    c.rect(lx, ly - 13, 3, 13, 0xF0D8D0);
    c.rect(lx, ly - 9, 3, 2, 0xD05048);
    c.rect(lx, ly - 4, 3, 2, 0xD05048);
    c.rect(lx - 1, ly - 15, 5, 2, 0x3A2A40);
    c.rect(lx - 5, ly - 4, 5, 4, 0xE8D0C8);
    c.rect(lx - 6, ly - 5, 7, 1, 0xB04840);
    // Its lamp comes round twice a loop.
    let lamp = ((wave(frame, 2.0, 0.0) - 0.55) / 0.45).max(0.0);
    c.put(lx + 1, ly - 14, mix(0x8A6A60, 0xFFFFE8, 0.4 + 0.6 * lamp));
    if lamp > 0.0 {
        c.glow(
            lx as f32 + 1.5,
            ly as f32 - 13.5,
            14.0,
            0xFFF0C0,
            0.9 * lamp,
        );
    }
}

/// The row of the road ahead at column `x`.
fn deck(x: i32) -> i32 {
    119 + (((x - 340) as f32 * 0.035).sin() * 2.0).round() as i32 - (x - 340) / 60
}

/// The road ahead, cut into the nearest bluff at our own height, with an
/// arch bridge over a gully and a rail along the drop.
fn far_road(c: &mut Canvas) {
    let (g0, g1) = (372, 398);
    let mid = (g0 + g1) as f32 / 2.0;
    let half = (g1 - g0) as f32 / 2.0;
    // The gully the bridge crosses: a dark cleft down to the sea.
    for x in g0..=g1 {
        let k = 1.0 - ((x as f32 - mid) / half).abs();
        for y in (deck(x) + 1)..(SHORE + 6) {
            let fall = (y - deck(x)) as f32 / 34.0;
            if k > fall * 0.55 {
                c.tint(x, y, 0x120C1E, (0.5 + k * 0.3).min(0.8));
            }
        }
    }
    for x in 343..W {
        let y = deck(x);
        // The cut bank above the road, the pale road, the shadow under it.
        c.tint(x, y - 2, 0xFFD0A0, 0.22);
        c.tint(x, y - 1, 0xFFD0A0, 0.4);
        c.put(x, y, 0xF2D2AC);
        c.tint(x, y + 1, 0x120C1E, 0.6);
        if x % 5 == 0 {
            c.put(x, y - 1, 0xFFF4E0);
        }
    }
    // The bridge: an arch under the deck with thin columns standing on it.
    for x in g0..=g1 {
        let k = (x as f32 - mid) / half;
        let arch = deck(x) + 2 + (k * k * 11.0).round() as i32;
        c.put(x, arch, 0xE8C4A0);
        c.put(x, arch + 1, 0x9A7468);
        if (x - g0) % 4 == 2 {
            for y in (deck(x) + 1)..arch {
                c.put(x, y, 0xC8A088);
            }
        }
        c.put(x, deck(x) + 1, 0xB89078);
    }
}

/// Noise that repeats every `period` pixels, smooth over `cell` pixels.
fn tiled(s: i32, period: i32, cell: i32, seed: u32) -> f32 {
    let n = (period / cell).max(1);
    let i = s.rem_euclid(period);
    let a = i / cell;
    let f = (i % cell) as f32 / cell as f32;
    let f = f * f * (3.0 - 2.0 * f);
    let h0 = hash01(a % n, 0, seed);
    let h1 = hash01((a + 1) % n, 0, seed);
    h0 + (h1 - h0) * f
}

/// The cliff edge right behind the rail, sliding by: broken rock with a warm
/// rim, boulders, dry golden grass and mats of pink ice plant.
fn edge(c: &mut Canvas, slide: i32, seed: u32) {
    let rock = Ramp::new(&[0x160E1E, 0x241828, 0x3A2832, 0x5A3C40, 0x8C5C50, 0xD89870]);
    for x in 0..W {
        let s = (x + slide).rem_euclid(EDGE_PERIOD);
        let boulder = (tiled(s, EDGE_PERIOD, 16, seed ^ 0xE7) - 0.62).max(0.0) * 22.0;
        let top =
            LIP + ((tiled(s, EDGE_PERIOD, 8, seed ^ 0xE6) - 0.5) * 7.0 - boulder).round() as i32;
        for y in top..188 {
            let k = (y - top) as f32 / (188 - top).max(1) as f32;
            let n = hash01(s, y, seed ^ 0xE8) - 0.5;
            c.put(x, y, rock.dither(0.5 - k * 0.42 + n * 0.22, x, y));
        }
        c.put(x, top, rock.tone(5));
        c.tint(x, top - 1, 0x1C1030, 0.3);
        // Dry grass standing on the edge, tipped with light.
        let g = hash01(s, 11, seed ^ 0xE9);
        if g > 0.58 && boulder < 0.5 {
            let h = 2 + ((g - 0.58) * 14.0) as i32;
            for k in 1..=h {
                let col = if k == h {
                    0xFFE090
                } else {
                    mix(0x6A5028, 0xD8A848, k as f32 / h as f32)
                };
                c.put(x, top - k, col);
            }
        }
        // Ice plant: a low mat with pink flowers, in patches.
        if tiled(s, EDGE_PERIOD, 24, seed ^ 0xEA) > 0.6 && boulder < 0.5 {
            c.put(x, top, 0x3A7A4A);
            c.put(x, top + 1, 0x2A5A3C);
            if hash01(s, 12, seed ^ 0xEB) > 0.55 {
                c.put(x, top - 1, if s % 3 == 0 { 0xFFB0D8 } else { 0xFF4FA0 });
            }
        }
    }
}

/// Gulls wheeling over the bluffs: each goes once round its circle a loop.
fn gulls(c: &mut Canvas, frame: u32) {
    let tau = std::f32::consts::TAU;
    let rings: [(f32, f32, f32, f32, f32); 4] = [
        (404.0, 46.0, 34.0, 7.0, 0.0),
        (396.0, 52.0, 22.0, 5.0, 0.4),
        (112.0, 62.0, 30.0, 6.0, 0.7),
        (418.0, 40.0, 16.0, 4.0, 0.2),
    ];
    for (i, &(cx, cy, rx, ry, off)) in rings.iter().enumerate() {
        let a = tau * (unit(frame) + off);
        let (x, y) = (
            (cx + rx * a.cos()).round() as i32,
            (cy + ry * a.sin()).round() as i32,
        );
        let wing = if (tick(frame) as usize + i) % 4 < 2 {
            -1
        } else {
            0
        };
        for (dx, dy) in [(-2, wing), (-1, 0), (0, 0), (1, 0), (2, wing)] {
            c.put(x + dx, y + dy, 0x2A1838);
        }
        c.tint(x, y - 1, 0xFFE0C0, 0.5);
    }
}

/// The moving layer, drawn over `base` for one frame of the loop.
pub fn moving(c: &mut Canvas, _picks: &Picks, frame: u32) {
    let seed = c.seed;
    let u = unit(frame);
    passing_clouds(c, frame, (40.0, 92.0), 38.0);
    waves_fine(c, frame, HORIZON, SHORE, SUN.0, 0.5);
    coast(c, seed, frame);
    gulls(c, frame);

    // Palms on the beach far below, small, swaying.
    let small: [(f32, f32, f32, f32); 6] = [
        (96.0, 160.0, 15.0, 3.0),
        (104.0, 163.0, 12.0, -2.0),
        (88.0, 164.0, 11.0, 2.0),
        (338.0, 162.0, 14.0, -3.0),
        (348.0, 165.0, 11.0, 2.0),
        (212.0, 172.0, 13.0, 2.0),
    ];
    for (i, &(x, y, h, lean)) in small.iter().enumerate() {
        for d in 1..6 {
            c.tint(
                x as i32 + d / 2,
                y as i32 + d,
                0x3A2440,
                0.3 - d as f32 * 0.04,
            );
        }
        palm_scaled(c, x, y, h, lean, frame, 20 + i as u32, 0.3);
    }

    // The cliff edge and the tall palms that grow on it, sliding with the rail.
    let slide = (u * POST_SLIDE) as i32;
    let tall: [(f32, f32, f32, f32); 2] = [(38.0, 82.0, 12.0, 0.9), (136.0, 60.0, -9.0, 0.8)];
    for (i, &(sx, h, lean, scale)) in tall.iter().enumerate() {
        for rep in -1..=(W / EDGE_PERIOD + 1) {
            let x = sx + (rep * EDGE_PERIOD - slide.rem_euclid(EDGE_PERIOD)) as f32;
            palm_scaled(c, x, 186.0, h, lean, frame, 7 + i as u32, scale);
        }
    }
    edge(c, slide, seed);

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
    notes(
        c,
        CAR_X + 50,
        CAR_ROW - 38,
        frame,
        &[0xFFD000, 0xFF4FA0, 0x20E0FF, 0x7CFF30],
    );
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
            c.put(
                x,
                ROAD_BOTTOM + 1 - k,
                g.pick(0.3 + k as f32 / h as f32 * 0.6),
            );
        }
        if hash01(s, 2, seed ^ 0xD2) > 0.55 {
            let tall = 6 + (hash01(s, 3, seed ^ 0xD3) * 12.0) as i32;
            for k in 0..tall {
                c.put(x, H - 1 - k, g.pick(0.2 + k as f32 / tall as f32 * 0.7));
            }
        }
    }
    for j in 0..22 {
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

    // The woman on the same front bench, beside the driver and clear of
    // him, so both are seen whole, at the same body size.
    let wx = cx - 21;
    c.poly(
        &[
            ((wx - 8) as f32, belt as f32),
            ((wx - 7) as f32, (belt - 20) as f32),
            ((wx + 2) as f32, (belt - 22) as f32),
            ((wx + 4) as f32, belt as f32),
        ],
        |x, y| {
            Some(Ramp::new(&[0xA84A5A, 0xD8667A, 0xF08A9C, 0xFFB0BC]).dither(
                0.4 + (x - wx) as f32 * 0.04 - (y - belt) as f32 * 0.003,
                x,
                y,
            ))
        },
    );
    c.rect(wx - 3, belt - 26, 4, 5, skin.tone(3));
    let (hx, hy) = (wx - 1, belt - 32 + bob);
    for s in 0..5 {
        let mut prev = (hx - 3, hy - 3 + s * 2);
        for j in 1..=7 {
            let swing = ((std::f32::consts::TAU
                * (unit(frame) * 2.0 + j as f32 * 0.12 + s as f32 * 0.1))
                .sin()
                * (1.0 + j as f32 * 0.35))
                .round() as i32;
            let p = (hx - 3 - j * 2, hy - 2 + s * 2 + swing + j / 2);
            c.line(
                prev.0,
                prev.1,
                p.0,
                p.1,
                [0xC88A3C, 0xE0A850, 0xF0C068, 0xB87430, 0xD89C48][s as usize],
                1,
            );
            prev = p;
        }
    }
    c.ellipse(hx as f32, hy as f32, 5.0, 6.0, |x, y| {
        let nx = (x as f32 - hx as f32) / 5.0;
        Some(skin.pick(0.72 + nx * 0.2 - (y - hy) as f32 * 0.01))
    });
    c.ellipse(hx as f32 - 1.0, hy as f32 - 3.0, 5.4, 4.0, |_, _| {
        Some(0xD8A048)
    });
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
        |x, y| {
            Some(Ramp::new(&[0x14506A, 0x2A8CA8, 0x4AB4CC, 0x8AD8E8]).dither(
                0.5 + (x - mx) as f32 * 0.03 - (y - belt) as f32 * 0.004,
                x,
                y,
            ))
        },
    );
    c.rect(mx - 2, belt - 26, 5, 5, skin.tone(2));
    let (hx, hy) = (mx - 1, belt - 32);
    c.ellipse(hx as f32, hy as f32, 5.0, 6.5, |x, y| {
        let nx = (x as f32 - hx as f32) / 5.0;
        Some(skin.pick(0.62 + nx * 0.24 - (y - hy) as f32 * 0.01))
    });
    c.ellipse(hx as f32 - 1.0, hy as f32 - 4.0, 5.2, 3.6, |_, _| {
        Some(0x2A1A12)
    });
    c.rect(hx + 1, hy - 1, 5, 2, 0x101014);
    c.put(hx + 5, hy + 2, skin.tone(1));
    // Far arm out to the wheel.
    c.line(mx, belt - 15, mx + 13, belt - 11, skin.tone(2), 3);
    c.rect(mx + 13, belt - 20, 2, 12, 0x14141A);
    // Near arm: upper arm down to an elbow on the door top, forearm resting
    // along it, the hand lifting and dropping on every beat (10 a loop).
    let lift = if pulse > 0.9 {
        2
    } else if pulse > 0.4 {
        1
    } else {
        0
    };
    c.line(mx + 1, belt - 17, mx - 5, belt - 7, skin.tone(3), 4);
    c.line(mx + 1, belt - 17, mx - 2, belt - 12, 0x4AB4CC, 5);
    c.rect(mx - 6, belt - 6, 14, 3, skin.tone(3));
    c.rect(mx - 5, belt - 7, 12, 1, skin.tone(3));
    c.rect(mx - 5, belt - 3, 13, 1, skin.tone(1));
    c.rect(mx + 8, belt - 7 - lift, 5, 4, skin.tone(3));
    c.rect(mx + 9, belt - 3 - lift, 4, 1, skin.tone(1));
}
