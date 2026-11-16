// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! The seaside pieces the cliff road and the beach share: a colourful sunset
//! sky with the sun half set, the ocean, sand, waves that roll in and crash
//! on the beach, and palm trees. The still parts are drawn once; `waves` and
//! `palm` take the loop frame.

use super::anim::unit;
use super::canvas::{fbm, hash01, mix, vnoise, Canvas, Ramp, Rgb, Rng, W};
use super::props::{clouds, stars, Light};

/// The sky of a sunset, deep violet overhead to gold at the horizon, with
/// stars, long coloured streaks and the sun half below the horizon row. The
/// sea must be drawn after, over the lower half of the sun.
pub fn sunset_sky(c: &mut Canvas, horizon: i32, sun: (f32, f32)) {
    let sky = Ramp::new(&[
        0x241448, 0x4A2468, 0x84307E, 0xC04478, 0xEE6468, 0xFF8E52, 0xFFB850, 0xFFE08A,
    ]);
    super::props::sky(c, 0, horizon + 1, &sky, 0.05);
    stars(c, 0, 46, 46, 0x9A8CC8, 0xFFF0DC);
    let streaks = Ramp::new(&[0x4A2A6A, 0x7A3A80, 0xB84A7A, 0xF0705E, 0xFFA060, 0xFFD090]);
    clouds(
        c,
        40,
        horizon - 30,
        &streaks,
        Light::new(0.6, 0.8),
        0.56,
        1.5,
        0x21,
    );
    c.glow(sun.0, sun.1, 130.0, 0xFF9A5A, 0.8);
    c.glow(sun.0, sun.1, 50.0, 0xFFD890, 0.9);
    let r = 27.0;
    c.ellipse(sun.0, sun.1, r, r, |_, y| {
        let k = ((y as f32 - (sun.1 - r)) / (2.0 * r)).clamp(0.0, 1.0);
        Some(mix(0xFFF4C0, 0xFF9A48, k))
    });
}

/// The ocean from the horizon down to just past the shore: warm near the
/// horizon, deep violet-teal near us, with the sun's glitter column.
pub fn sea(c: &mut Canvas, horizon: i32, shore: i32, sun_x: f32) {
    let seed = c.seed;
    let ramp = Ramp::new(&[
        0x20205C, 0x303A84, 0x3E5C98, 0x6A7CA8, 0xB87C9C, 0xF08C7A, 0xFFB872,
    ]);
    let span = (shore + 8 - horizon) as f32;
    c.fill(0, horizon, W, shore + 8 - horizon, |x, y| {
        let f = (y - horizon) as f32 / span;
        let swell = fbm(x as f32 / 40.0, y as f32 / 2.4, seed ^ 0x31, 3) - 0.5;
        let sunk = (-((x as f32 - sun_x) / 120.0).powi(2)).exp();
        let t = (1.0 - f) * 0.62 + sunk * (1.0 - f) * 0.35 + swell * 0.2;
        ramp.dither(t, x, y)
    });
    // Glitter: short bright dashes in the sun's column, thinning toward us.
    let mut rng = Rng(u64::from(seed) * 7 + 3);
    for _ in 0..240 {
        let f = rng.unit().powf(1.3);
        let y = horizon + 1 + (f * (shore - horizon) as f32 * 0.9) as i32;
        let spread = 12.0 + (y - horizon) as f32 * 1.6;
        let x = sun_x + rng.range(-1.0, 1.0) * spread;
        let len = 1 + (rng.unit() * 3.0) as i32;
        for k in 0..len {
            c.put(x as i32 + k, y, if k == 0 { 0xFFF2D0 } else { 0xFFD39A });
        }
    }
    for x in 0..W {
        c.tint(x, horizon, 0xFFE0B0, 0.4);
    }
}

/// Sand from row `y0` down to row `y1`: pale gold with ripples, a darker wet
/// edge at the top, lit warm from the right.
pub fn sand(c: &mut Canvas, y0: i32, y1: i32) {
    let seed = c.seed;
    let ramp = Ramp::new(&[0x5A4048, 0x7E5A58, 0xA87A68, 0xD0A27C, 0xEEC594, 0xFFE0AE]);
    c.fill(0, y0, W, y1 - y0, |x, y| {
        let f = (y - y0) as f32 / (y1 - y0).max(1) as f32;
        let n = fbm(x as f32 / 7.0, y as f32 / 3.0, seed ^ 0x45, 4);
        let ripple = (vnoise(x as f32 / 22.0, y as f32 / 1.6, seed ^ 0x46) - 0.5) * 0.18;
        let wet = (1.0 - f * 6.0).clamp(0.0, 1.0) * 0.32;
        let sun = (x as f32 / W as f32) * 0.12;
        ramp.dither(
            0.62 - wet + (n - 0.5) * 0.34 + ripple + sun + f * 0.08,
            x,
            y,
        )
    });
}

/// Rolling waves: crests that move from the horizon toward the shore, one
/// spacing per loop, and the surf that runs up the sand and slips back twice
/// a loop with a white crashing edge.
pub fn waves(c: &mut Canvas, frame: u32, horizon: i32, shore: i32, sun_x: f32) {
    waves_fine(c, frame, horizon, shore, sun_x, 1.0);
}

/// The same waves at a smaller, finer scale (`fine` 1.0 is full size): more,
/// thinner crests and a narrow surf, for a shore seen from far above.
pub fn waves_fine(c: &mut Canvas, frame: u32, horizon: i32, shore: i32, sun_x: f32, fine: f32) {
    let seed = c.seed;
    let u = unit(frame);
    let crests = (7.0 / fine).round() as i32;
    for k in 0..crests {
        let t = (k as f32 + u) / crests as f32;
        let y = horizon as f32 + (shore - horizon) as f32 * t.powf(1.5);
        let env = (std::f32::consts::PI * t).sin();
        let thick = if t > 0.55 && fine >= 1.0 { 2 } else { 1 };
        let yi = y.round() as i32;
        for x in 0..W {
            let n = vnoise(
                x as f32 / ((8.0 + t * 26.0) * fine) + t * 9.0,
                y * 0.7,
                seed ^ 0x77,
            );
            if n < 0.46 {
                continue;
            }
            let sunk = (-((x as f32 - sun_x) / 110.0).powi(2)).exp();
            let hi = mix(0x9CB0E8, 0xFFE2B0, sunk);
            for d in 0..thick {
                c.tint(x, yi + d, hi, env * 0.85);
            }
            c.tint(x, yi + thick + 1, 0x1C1650, env * 0.4);
        }
    }
    surf(c, frame, shore, seed, fine);
}

fn surf(c: &mut Canvas, frame: u32, shore: i32, seed: u32, fine: f32) {
    let u = unit(frame);
    let tau = std::f32::consts::TAU;
    for x in 0..W {
        let xf = x as f32;
        let edge = shore as f32
            + 7.0 * fine
            + 5.0 * fine * (tau * (2.0 * u + xf / 170.0)).sin()
            + 2.0 * fine * (tau * (4.0 * u + xf / 57.0)).sin();
        let e = edge.round() as i32;
        // Shallow water over the sand, clearer toward the edge.
        let top = shore - (3.0 * fine).round() as i32;
        for y in top..=e {
            let k = ((y - top) as f32 / (e - top).max(1) as f32).clamp(0.0, 1.0);
            c.tint(x, y, 0x7ACCC8, 0.28 + 0.3 * k);
        }
        // Foam: a bright line at the edge, speckles trailing behind it.
        c.put(x, e, 0xFFFFFF);
        c.tint(x, e - 1, 0xFFFFFF, 0.85);
        c.tint(x, e + 1, 0xE8F4F0, 0.5);
        for d in 2..(2 + (5.0 * fine).round() as i32) {
            if hash01(
                x / 2,
                e - d + (super::anim::tick(frame) as i32 % 6),
                seed ^ 0x5F,
            ) < 0.4 - d as f32 * 0.045 / fine
            {
                c.tint(x, e - d, 0xFFFFFF, 0.75);
            }
        }
    }
}

/// A palm tree: a curved ringed trunk and a crown of drooping fronds that
/// sway once a loop. `lean` pushes the top sideways.
pub fn palm(c: &mut Canvas, x: f32, base: f32, h: f32, lean: f32, frame: u32, tag: u32) {
    palm_scaled(c, x, base, h, lean, frame, tag, 1.0);
}

/// A palm drawn at `scale` of full size (fronds, trunk and crown shrink with it),
/// for trees seen far away.
#[allow(clippy::too_many_arguments)]
pub fn palm_scaled(
    c: &mut Canvas,
    x: f32,
    base: f32,
    h: f32,
    lean: f32,
    frame: u32,
    tag: u32,
    scale: f32,
) {
    let trunk = Ramp::new(&[0x2A1A14, 0x4A2E20, 0x6E4A32, 0x947050]);
    let top = (x + lean, base - h);
    let ctrl = (x + lean * 0.15, base - h * 0.55);
    let steps = (h * 1.3) as i32;
    for i in 0..=steps {
        let t = i as f32 / steps as f32;
        let (px, py) = (
            (1.0 - t).powi(2) * x + 2.0 * (1.0 - t) * t * ctrl.0 + t * t * top.0,
            (1.0 - t).powi(2) * base + 2.0 * (1.0 - t) * t * ctrl.1 + t * t * top.1,
        );
        let w = ((2.6 - t * 1.0) * scale).max(0.9);
        let ring = (i % 5 == 0) as i32 as f32 * 0.18;
        c.ellipse(px, py, w, (1.8 * scale).max(0.9), |ex, _| {
            let side = (ex as f32 - px) / w;
            Some(trunk.pick(0.55 + side * 0.4 - ring))
        });
    }
    // Fronds.
    let seed = c.seed ^ tag;
    let n = 9;
    for i in 0..n {
        let f = i as f32 / (n - 1) as f32;
        let a = std::f32::consts::PI * (1.1 - 1.2 * f) + (hash01(i, 3, seed) - 0.5) * 0.25;
        let sway = 0.07 * (std::f32::consts::TAU * (unit(frame) + i as f32 * 0.11)).sin();
        let a = a + sway;
        let len = (24.0 + hash01(i, 5, seed) * 10.0) * scale;
        let (dx, dy) = (a.cos(), -a.sin());
        let mut prev = top;
        for j in 1..=10 {
            let s = j as f32 / 10.0 * len;
            let droop = (s / len).powi(2) * 16.0 * scale;
            let p = (top.0 + dx * s, top.1 + dy * s + droop);
            let lit = (dx * 0.5 + 0.5).clamp(0.0, 1.0);
            let col = mix(
                mix(0x123A28, 0x2E7A44, lit),
                0xC8E080,
                (lit - 0.7).max(0.0) * 1.2,
            );
            c.line(
                prev.0.round() as i32,
                prev.1.round() as i32,
                p.0.round() as i32,
                p.1.round() as i32,
                col,
                if scale < 0.6 { 1 } else { 2 },
            );
            if j >= 2 && scale >= 0.6 {
                for side in [-1.0f32, 1.0] {
                    let (lx, ly) = (p.0 + side * 3.5 * scale, p.1 + 3.5 * scale);
                    c.line(
                        p.0.round() as i32,
                        p.1.round() as i32,
                        lx.round() as i32,
                        ly.round() as i32,
                        mix(col, 0x0E2A1C, 0.25),
                        1,
                    );
                }
            }
            prev = p;
        }
    }
    c.disc(
        top.0 - 1.5 * scale,
        top.1 + 3.0 * scale,
        (2.2 * scale).max(1.0),
        0x3A2616,
    );
    c.disc(
        top.0 + 2.0 * scale,
        top.1 + 3.5 * scale,
        (2.2 * scale).max(1.0),
        0x4A3220,
    );
}

/// A colour for flowers in the grass.
#[must_use]
pub fn bloom(i: u32) -> Rgb {
    [0xFF6A8A, 0xFFE066, 0xFFFFFF, 0xB59CFF, 0xFF9A3A, 0x6AD0FF][i as usize % 6]
}
