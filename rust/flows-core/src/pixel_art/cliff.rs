// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! The cliff road at dusk: a low sun over the sea, a lighthouse on a far
//! headland, a coast road with a guardrail, and a car on it.

use super::canvas::{fbm, hash01, mix, shade, Canvas, Mask, Ramp, Rng, H, W};
use super::props::{clouds, foliage, pine, ridge, sky, stars, Light};
use super::vehicles::{self, Kind, Style};

const HORIZON: i32 = 140;
const SUN: (f32, f32) = (352.0, 124.0);
/// The row of the car's tyres.
pub const CAR_ROW: i32 = 206;

pub fn draw(c: &mut Canvas) -> i32 {
    let seed = c.seed;
    let light = Light::new(0.82, -0.35);
    let (lsx, lsy) = light.step();

    // Sky: deep dusk blue to a peach glow at the horizon.
    let sky_ramp = Ramp::new(&[
        0x14173A, 0x232A5C, 0x3D3F82, 0x6C5A98, 0xB06E98, 0xE88C86, 0xFFB57A, 0xFFDDA0,
    ]);
    sky(c, 0, HORIZON + 1, &sky_ramp, 0.05);
    stars(c, 0, 52, 70, 0x8F95C8, 0xFFF4DC);

    // The sun and its glow.
    c.glow(SUN.0, SUN.1, 120.0, 0xFFB870, 0.85);
    c.glow(SUN.0, SUN.1, 44.0, 0xFFE6A8, 0.9);
    c.disc(SUN.0, SUN.1, 14.0, 0xFFF1C8);
    c.disc(SUN.0, SUN.1, 11.0, 0xFFFBE8);

    // Clouds, lit from underneath by the low sun.
    let cloud_ramp = Ramp::new(&[0x3A3566, 0x5B4A82, 0x9A6486, 0xDC8A80, 0xFFB67A, 0xFFE0A8]);
    clouds(c, 18, 96, &cloud_ramp, Light::new(0.7, 0.7), 0.50, 1.3, 0x11);

    // Far ridge, pale and blue with haze; a headland with the lighthouse.
    let haze = 0xE8A488;
    ridge(c, 133.0, 18.0, 0.012, HORIZON + 2, 0x21, |x, _y, d| {
        let t = (d as f32 / 14.0).clamp(0.0, 1.0);
        mix(mix(0x7C6A9C, haze, 0.35), 0x5A5088, t * 0.6 + (x as f32 / W as f32) * 0.05)
    });
    lighthouse(c, 96, 128, light);

    // The sea: a gradient that takes the sky, glitter under the sun, and
    // long dark swells in the foreground.
    let sea = Ramp::new(&[0x1A2250, 0x2B3A78, 0x4A5A98, 0x7C7AAE, 0xC08AA2, 0xF2A885, 0xFFD39A]);
    c.fill(0, HORIZON, W, 44, |x, y| {
        let f = (y - HORIZON) as f32 / 44.0;
        let swell = fbm(x as f32 / 38.0, y as f32 / 2.2, seed ^ 0x31, 3) - 0.5;
        // Warmer toward the horizon and toward the sun's column.
        let sunk = (-((x as f32 - SUN.0) / 140.0).powi(2)).exp();
        let t = (1.0 - f) * 0.55 + sunk * (1.0 - f) * 0.4 + swell * 0.22;
        sea.dither(t, x, y)
    });
    // Sun glitter: short bright dashes in a column, thinning toward us.
    let mut rng = Rng(u64::from(seed) * 7 + 3);
    for _ in 0..260 {
        let y = HORIZON + 1 + (rng.unit().powf(1.4) * 40.0) as i32;
        let spread = 14.0 + (y - HORIZON) as f32 * 2.0;
        let x = SUN.0 + rng.range(-1.0, 1.0) * spread;
        let len = 1 + (rng.unit() * (2.0 + (y - HORIZON) as f32 * 0.12)) as i32;
        for k in 0..len {
            c.put(x as i32 + k, y, if k == 0 { 0xFFF6D6 } else { 0xFFD79C });
        }
    }
    // The reflected sun, a wobbling column.
    for y in HORIZON + 1..HORIZON + 44 {
        let f = (y - HORIZON) as f32 / 44.0;
        let wob = (fbm(y as f32 / 3.0, 5.0, seed ^ 0x77, 2) - 0.5) * 30.0 * f;
        let half = 3.0 + f * 18.0;
        for x in (SUN.0 + wob - half) as i32..=(SUN.0 + wob + half) as i32 {
            let k = 1.0 - ((x as f32 - SUN.0 - wob).abs() / half);
            if hash01(x, y, seed ^ 0x9) < k * (1.0 - f * 0.55) * 0.65 {
                c.tint(x, y, 0xFFE2A8, 0.7);
            }
        }
    }
    // The sea glints at the horizon line.
    for x in 0..W {
        c.tint(x, HORIZON, 0xFFE0B0, 0.35);
    }

    // Near headland: dark rock and pines that fall away to the sea on the
    // left, catching the sun on their right sides.
    let rock = Ramp::new(&[0x15122A, 0x241C3C, 0x3A2A4C, 0x58405A, 0x7E5864, 0xB07A72]);
    ridge(c, 164.0, 26.0, 0.009, 190, 0x41, |x, y, d| {
        let n = fbm(x as f32 / 6.0, y as f32 / 3.0, seed ^ 0x43, 3);
        let t = 0.28 + n * 0.3 + (1.0 - (d as f32 / 8.0).min(1.0)) * 0.28;
        rock.dither(t, x, y)
    });
    let pine_ramp = Ramp::new(&[0x0B1418, 0x12242A, 0x1C3A38, 0x2C5846, 0x4A7A52, 0x78A064]);
    let trunk = Ramp::new(&[0x120C10, 0x261A1C, 0x44302A, 0x6A4A38]);
    for (i, &(x, y, h)) in [(18.0, 176.0, 50.0), (44.0, 170.0, 38.0), (400.0, 172.0, 34.0)].iter().enumerate() {
        pine(c, x, y, h, &pine_ramp, &trunk, light, 0x500 + i as u32, Some((0xB08A98, 0.18)));
    }

    // The road, its shoulder, the guardrail and the verge.
    road(c, light);
    guardrail(c, light);
    verge(c, light, &pine_ramp, &trunk);

    // The car with its cast shadow, on the right lane.
    let st = Style {
        body: 0x3B6FD0,
        light,
        glass_top: 0xF0A080,
        glass_low: 0x5A5090,
        lamps: true,
        shadow: 0x1A1030,
    };
    vehicles::draw(c, Kind::Car, 220, CAR_ROW, &st, 0, 0);

    // A warm wash over everything from the low sun, strongest on the right.
    for y in 0..H {
        for x in 0..W {
            let k = 0.05 + 0.1 * (x as f32 / W as f32);
            if (x + y) & 1 == 0 {
                c.tint(x, y, 0xFFB070, k);
            }
        }
    }
    let _ = (lsx, lsy);
    CAR_ROW
}

fn lighthouse(c: &mut Canvas, x: i32, base: i32, light: Light) {
    let seed = c.seed;
    // Headland.
    let mut hill = Mask::new(x - 40, base - 4, 80, 20);
    hill.add_ellipse(x as f32, base as f32 + 8.0, 38.0, 12.0);
    let rock = Ramp::new(&[0x2C2548, 0x45385E, 0x6A5070, 0x9A6A78]);
    c.paint(&hill, |px, py, m| {
        let t = 0.3 + fbm(px as f32 / 5.0, py as f32 / 3.0, seed ^ 0x61, 3) * 0.4
            + if m.depth(px, py, 1, -1, 3) <= 1 { 0.25 } else { 0.0 };
        Some(rock.dither(t, px, py))
    });
    // Tower: white with a red band, lit on its right side.
    let (tw, th) = (7, 34);
    let tx = x - tw / 2;
    let ty = base - th;
    let white = Ramp::new(&[0x5A4E7A, 0x8E7A98, 0xCFA8A4, 0xFFE2C0, 0xFFF5E0]);
    let red = Ramp::new(&[0x3A0C1C, 0x701830, 0xB02A3C, 0xE05046]);
    c.fill(tx, ty, tw, th, |px, py| {
        let across = (px - tx) as f32 / tw as f32;
        let band = ((py - ty) / 8) % 2 == 1;
        let t = 0.15 + across * 0.8 * light.dx.signum().max(0.0);
        if band { red.dither(t, px, py) } else { white.dither(t, px, py) }
    });
    // Gallery, lantern room and its beam.
    c.rect(tx - 2, ty - 2, tw + 4, 2, 0x2A2038);
    c.rect(tx + 1, ty - 7, tw - 2, 5, 0xFFE9A0);
    c.rect(tx, ty - 9, tw, 2, 0x2A2038);
    c.poly(&[(x as f32 - 3.0, ty as f32 - 9.0), (x as f32 + 3.0, ty as f32 - 9.0), (x as f32, ty as f32 - 14.0)], |_, _| Some(0x3A2A48));
    c.glow(x as f32, ty as f32 - 5.0, 26.0, 0xFFE08A, 0.9);
    for dx in 4..90 {
        let spread = 1.0 + dx as f32 * 0.06;
        for dy in -(spread as i32)..=(spread as i32) {
            let k = (1.0 - dx as f32 / 90.0) * 0.3 * (1.0 - (dy as f32 / spread).abs());
            let q = (k * 4.0 + super::canvas::bayer(x + dx, ty - 5 + dy) - 0.5).floor().max(0.0) / 4.0;
            if q > 0.0 {
                c.tint(x + dx, ty - 5 + dy, 0xFFE6A0, q);
            }
        }
    }
}

fn road(c: &mut Canvas, light: Light) {
    let seed = c.seed;
    let asphalt = Ramp::new(&[0x14121E, 0x211E2E, 0x322E40, 0x484358, 0x625A6C, 0x86747C]);
    let (top, bottom) = (178, 216);
    c.fill(0, top, W, bottom - top, |x, y| {
        let f = (y - top) as f32 / (bottom - top) as f32;
        let grain = hash01(x, y, seed ^ 0xA1) - 0.5;
        let patch = fbm(x as f32 / 20.0, y as f32 / 6.0, seed ^ 0xA2, 3) - 0.5;
        // The far lane is paler (hazier); the sun side of the road is warmer.
        let sun = (x as f32 / W as f32) * 0.22 * light.dx;
        let t = 0.62 - f * 0.28 + sun + grain * 0.2 + patch * 0.28;
        asphalt.dither(t, x, y)
    });
    // Edge lines, a broken centre line, and cracks.
    for x in 0..W {
        c.tint(x, top + 3, 0xF4E6D0, 0.55);
        c.tint(x, bottom - 4, 0xF4E6D0, 0.35);
    }
    for x in 0..W {
        if (x / 22) % 2 == 0 {
            c.tint(x, 196, 0xFFD870, 0.8);
            c.tint(x, 197, 0xFFC050, 0.55);
        }
    }
    let mut rng = Rng(u64::from(seed) + 55);
    for _ in 0..22 {
        let mut x = rng.range(0.0, W as f32);
        let mut y = rng.range(top as f32 + 5.0, bottom as f32 - 5.0);
        for _ in 0..(6 + (rng.unit() * 12.0) as i32) {
            x += rng.range(-0.5, 2.0);
            y += rng.range(-1.0, 1.0);
            c.tint(x as i32, y as i32, 0x0A0810, 0.6);
        }
    }
}

fn guardrail(c: &mut Canvas, light: Light) {
    let steel = Ramp::new(&[0x2C2A3E, 0x4C4A62, 0x7C7A92, 0xB8B4C4, 0xEEE4DA]);
    let y = 172;
    // Posts, each with a shadow on the road toward the left.
    for x in (6..W).step_by(24) {
        c.rect(x + 1, y + 2, 5, 3, 0x000000);
        c.tint(x - 4, 181, 0x0A0810, 0.5);
        c.rect(x, y - 6, 3, 14, steel.tone(1));
        c.rect(x + 2, y - 6, 1, 14, steel.tone(3));
    }
    // The rail: two ridges, bright on top.
    for x in 0..W {
        let wob = (hash01(x / 6, 0, c.seed ^ 0x77) * 0.0) as i32;
        c.put(x, y - 4 + wob, steel.tone(4));
        c.put(x, y - 3, steel.tone(3));
        c.put(x, y - 2, steel.tone(2));
        c.put(x, y - 1, steel.tone(1));
        c.put(x, y, steel.tone(0));
        c.put(x, y + 1, 0x15121E);
        // A sun glint now and then.
        if hash01(x / 3, 1, c.seed ^ 0x33) > 0.93 {
            c.put(x, y - 4, 0xFFFFFF);
        }
    }
    let _ = light;
    // Reflector studs.
    for x in (18..W).step_by(48) {
        c.rect(x, y - 3, 2, 2, 0xFF5A40);
        c.glow(x as f32, y as f32 - 2.0, 6.0, 0xFF6A40, 0.5);
    }
}

fn verge(c: &mut Canvas, light: Light, pine_ramp: &Ramp, trunk: &Ramp) {
    let seed = c.seed;
    // Cut bank: dark earth and rock with grass on the lip, lit on the right.
    let earth = Ramp::new(&[0x0E0C14, 0x1A1620, 0x2C2230, 0x45343C, 0x6A4C48, 0x8E6A5A]);
    c.fill(0, 216, W, H - 216, |x, y| {
        let f = (y - 216) as f32 / (H - 216) as f32;
        let n = fbm(x as f32 / 7.0, y as f32 / 4.0, seed ^ 0x91, 4);
        let sun = (x as f32 / W as f32) * 0.2;
        let t = 0.5 - f * 0.3 + (n - 0.5) * 0.7 + sun;
        earth.dither(t, x, y)
    });
    // Strata cracks.
    for i in 0..6 {
        let y0 = 226 + i * 7;
        for x in 0..W {
            let y = y0 + ((fbm(x as f32 / 30.0, i as f32, seed ^ 0x92, 2) - 0.5) * 8.0) as i32;
            c.tint(x, y, 0x080610, 0.45);
            c.tint(x, y - 1, 0xC89A80, 0.12);
        }
    }
    // Grass tufts along the lip, with a lit fringe.
    let grass = Ramp::new(&[0x10201A, 0x1E3A2A, 0x33603A, 0x58884A, 0x8CB05C, 0xC0D080]);
    for x in 0..W {
        let h = 3 + (hash01(x / 2, 3, seed ^ 0x94) * 6.0) as i32;
        for k in 0..h {
            let t = 0.3 + k as f32 / h as f32 * 0.6 + (x as f32 / W as f32) * 0.2 * light.dx;
            c.put(x, 216 + 1 - k, grass.dither(t, x, 216 - k));
        }
    }
    // Wildflowers in the grass.
    for i in 0..26 {
        let x = (hash01(i, 5, seed ^ 0x95) * W as f32) as i32;
        let col = [0xFFE066, 0xFF8AA8, 0xFFFFFF, 0xB59CFF][(i % 4) as usize];
        c.put(x, 213 - (i % 3), col);
    }
    // Bushes and one big pine in front.
    foliage(c, 60.0, 246.0, 48.0, 24.0, pine_ramp, light, 0x601, None);
    foliage(c, 420.0, 250.0, 56.0, 22.0, pine_ramp, light, 0x602, None);
    pine(c, 456.0, 266.0, 72.0, pine_ramp, trunk, light, 0x603, None);
    // A road sign on a post, lit from the right.
    sign(c, 330, 216, light);
    // A lamp post on the far side.
    let (lx, ly) = (140, 216);
    c.rect(lx, ly - 52, 3, 52, 0x2A2434);
    c.rect(lx + 2, ly - 52, 1, 52, 0x5A4C5C);
    c.rect(lx - 12, ly - 56, 14, 3, 0x2A2434);
    c.rect(lx - 12, ly - 53, 6, 2, 0xFFE9A0);
    c.glow(lx as f32 - 9.0, ly as f32 - 50.0, 30.0, 0xFFD27A, 0.8);
    let _ = shade(0, 1.0);
}

fn sign(c: &mut Canvas, x: i32, ground: i32, light: Light) {
    let steel = Ramp::new(&[0x2A2434, 0x4C4658, 0x7C7488, 0xB0A8B8]);
    c.rect(x, ground - 34, 2, 34, steel.tone(1));
    c.rect(x + 1, ground - 34, 1, 34, steel.tone(3));
    // Diamond warning sign.
    let (cx, cy) = (x as f32 + 1.0, ground as f32 - 44.0);
    c.poly(&[(cx, cy - 13.0), (cx + 13.0, cy), (cx, cy + 13.0), (cx - 13.0, cy)], |px, py| {
        let lit = (px as f32 - cx) * light.dx * 0.02 + 0.6;
        Some(if (px as f32 - cx).abs() + (py as f32 - cy).abs() > 11.0 {
            0x1A1620
        } else if lit > 0.62 {
            0xFFD04A
        } else {
            0xE8B038
        })
    });
    // A curving arrow on it.
    for (dx, dy) in [(-4, 5), (-3, 2), (-2, -1), (0, -3), (3, -4), (5, -3)] {
        c.put(cx as i32 + dx, cy as i32 + dy, 0x1A1620);
        c.put(cx as i32 + dx, cy as i32 + dy + 1, 0x1A1620);
    }
}
