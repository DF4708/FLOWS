// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! Shared pieces: skies, stars, clouds, foliage, pines, ridges, rim light.

use super::canvas::{fbm, hash01, mix, Canvas, Mask, Ramp, Rgb, Rng, H, W};

/// The one light of a scene: a unit vector pointing toward it (screen
/// coordinates, y down).
#[derive(Clone, Copy)]
pub struct Light {
    pub dx: f32,
    pub dy: f32,
}

impl Light {
    #[must_use]
    pub fn new(dx: f32, dy: f32) -> Self {
        let n = (dx * dx + dy * dy).sqrt().max(1e-6);
        Self {
            dx: dx / n,
            dy: dy / n,
        }
    }

    /// The whole-pixel step toward the light, for lit-edge depth.
    #[must_use]
    pub fn step(&self) -> (i32, i32) {
        (self.dx.round() as i32, self.dy.round() as i32)
    }
}

/// A vertical gradient over rows `y0..y1`, dithered, with the bands wobbled
/// a little by noise so they are not ruler-straight.
pub fn sky(c: &mut Canvas, y0: i32, y1: i32, ramp: &Ramp, wobble: f32) {
    let seed = c.seed;
    let span = (y1 - y0).max(1) as f32;
    c.fill(0, y0, W, y1 - y0, |x, y| {
        let n = fbm(x as f32 / 90.0, y as f32 / 9.0, seed ^ 0x51, 3) - 0.5;
        ramp.dither((y - y0) as f32 / span + n * wobble, x, y)
    });
}

/// Stars in rows `y0..y1`: small dim ones and a few bright ones with a cross.
pub fn stars(c: &mut Canvas, y0: i32, y1: i32, count: u32, dim: Rgb, bright: Rgb) {
    let mut rng = Rng(u64::from(c.seed) * 2_654_435_761 + 77);
    for i in 0..count {
        let x = rng.range(0.0, W as f32) as i32;
        let y = rng.range(y0 as f32, y1 as f32) as i32;
        let fade = (1.0 - (y - y0) as f32 / (y1 - y0).max(1) as f32).clamp(0.0, 1.0);
        if rng.unit() > 0.25 + fade * 0.75 {
            continue;
        }
        if i % 9 == 0 {
            c.put(x, y, bright);
            for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                c.tint(x + dx, y + dy, bright, 0.45);
            }
        } else {
            c.put(x, y, if i % 3 == 0 { bright } else { dim });
        }
    }
}

/// Soft stretched clouds in rows `y0..y1`, lit from the `light` side: a
/// cloud is thicker where noise is high, and its tone follows how much
/// thicker it is than the point a little toward the light.
#[allow(clippy::too_many_arguments)]
pub fn clouds(
    c: &mut Canvas,
    y0: i32,
    y1: i32,
    ramp: &Ramp,
    light: Light,
    cover: f32,
    stretch: f32,
    tag: u32,
) {
    let seed = c.seed ^ tag;
    let mid = (y0 + y1) as f32 / 2.0;
    let half = (y1 - y0) as f32 / 2.0;
    let dens = move |x: f32, y: f32| -> f32 {
        let band = (1.0 - ((y - mid) / half).abs()).clamp(0.0, 1.0);
        fbm(x / (60.0 * stretch), y / 16.0, seed, 5) * (0.4 + 0.6 * band)
    };
    for y in y0..y1 {
        for x in 0..W {
            let d = dens(x as f32, y as f32);
            if d > cover {
                let toward = dens(x as f32 + light.dx * 5.0, y as f32 + light.dy * 5.0);
                let t = 0.5 + (toward - d) * 9.0 + (d - cover) * 1.2;
                let col = ramp.dither(t, x, y);
                // A thin cloud edge takes some of the sky behind it.
                let edge = ((d - cover) * 14.0).clamp(0.0, 1.0);
                let was = c.get(x, y);
                c.put(x, y, mix(was, col, edge));
            }
        }
    }
}

/// One clump of foliage: overlapping round blobs, each shaded as a sphere
/// lit from `light` (highlight on the lit side, shadow on the other), a
/// speckled edge, and an optional haze toward the sky.
#[allow(clippy::too_many_arguments)]
pub fn foliage(
    c: &mut Canvas,
    cx: f32,
    cy: f32,
    rx: f32,
    ry: f32,
    ramp: &Ramp,
    light: Light,
    tag: u32,
    haze: Option<(Rgb, f32)>,
) {
    let mut rng = Rng(u64::from(c.seed ^ tag) * 40503 + 9);
    let seed = c.seed ^ tag;
    let blobs = 7 + (rx / 6.0) as usize;
    let mut list: Vec<(f32, f32, f32)> = Vec::new();
    for _ in 0..blobs {
        let a = rng.range(0.0, std::f32::consts::TAU);
        let d = rng.range(0.0, 0.7).sqrt();
        let r = rng.range(0.32, 0.58) * rx.min(ry * 1.4);
        list.push((cx + a.cos() * d * rx * 0.75, cy + a.sin() * d * ry * 0.7, r));
    }
    // Lowest blobs first so upper ones sit in front.
    list.sort_by(|a, b| b.1.total_cmp(&a.1));
    for (bx, by, br) in list {
        c.ellipse(bx, by, br, br * 0.9, |x, y| {
            let nx = (x as f32 + 0.5 - bx) / br;
            let ny = (y as f32 + 0.5 - by) / (br * 0.9);
            let r2 = nx * nx + ny * ny;
            let nz = (1.0 - r2).max(0.0).sqrt();
            let lit = nx * light.dx * 0.75 + ny * light.dy * 0.75 + nz * 0.45;
            let leaf = hash01(x / 2, y / 2, seed) - 0.5;
            // Ragged edge: leaves fall away at the rim.
            if r2 > 0.55 && hash01(x, y, seed ^ 0x77) > 1.0 - (r2 - 0.55) * 1.6 {
                return None;
            }
            let t = 0.42 + lit * 0.42 + leaf * 0.32;
            let col = ramp.dither(t, x, y);
            Some(match haze {
                Some((h, k)) => mix(col, h, k),
                None => col,
            })
        });
    }
}

/// A pine: a trunk and drooping tiers, the lit side bright, the far side
/// dark, ragged tier edges.
#[allow(clippy::too_many_arguments)]
pub fn pine(
    c: &mut Canvas,
    x: f32,
    base_y: f32,
    h: f32,
    ramp: &Ramp,
    trunk: &Ramp,
    light: Light,
    tag: u32,
    haze: Option<(Rgb, f32)>,
) {
    let seed = c.seed ^ tag;
    let w = h * 0.34;
    let tiers = 5 + (h / 40.0) as i32;
    // Trunk.
    let tw = (h * 0.035).max(2.0);
    for yy in (base_y - h * 0.22) as i32..=base_y as i32 {
        for xx in (x - tw) as i32..=(x + tw) as i32 {
            let lit_side = (xx as f32 - x) * light.dx > 0.0;
            let t = if lit_side { 0.7 } else { 0.25 };
            c.put(xx, yy, trunk.dither(t, xx, yy));
        }
    }
    for i in 0..tiers {
        let f = i as f32 / tiers as f32;
        let top = base_y - h + h * 0.84 * f * 0.9;
        let bottom = top + h * 0.34;
        let half = w * (0.3 + 0.75 * (f + 0.18));
        let pts = [(x, top), (x + half, bottom), (x - half, bottom)];
        c.poly(&pts, |px, py| {
            let across = (px as f32 - x) / half;
            let down = (py as f32 - top) / (bottom - top);
            if down > 0.82 && hash01(px, py, seed) > 0.55 {
                return None;
            }
            let side = across * light.dx;
            let t =
                0.45 + side * 0.38 - down * 0.18 + (hash01(px / 2, py / 2, seed ^ 5) - 0.5) * 0.3;
            let col = ramp.dither(t, px, py);
            Some(match haze {
                Some((hz, k)) => mix(col, hz, k),
                None => col,
            })
        });
    }
}

/// A ridge silhouette: the top edge is noise over `base_y`, drawn down to
/// `bottom`. Each pixel's colour comes from `tone(x, y, depth)` where depth
/// is pixels below the ridge line.
pub fn ridge(
    c: &mut Canvas,
    base_y: f32,
    amp: f32,
    freq: f32,
    bottom: i32,
    tag: u32,
    tone: impl Fn(i32, i32, i32) -> Rgb,
) {
    let seed = c.seed ^ tag;
    for x in 0..W {
        let top = base_y - amp * fbm(x as f32 * freq, 3.0, seed, 4);
        for y in (top.max(0.0) as i32)..bottom.min(H) {
            c.put(x, y, tone(x, y, y - top as i32));
        }
    }
}

/// Rim light along the lit edge of a mask: the pixels within `depth` of the
/// edge facing the light take `col`.
pub fn rim(c: &mut Canvas, m: &Mask, light: Light, depth: i32, col: Rgb, a: f32) {
    let (sx, sy) = light.step();
    for y in m.y0.max(0)..(m.y0 + m.h).min(H) {
        for x in m.x0.max(0)..(m.x0 + m.w).min(W) {
            if m.inside(x, y) && m.depth(x, y, sx, sy, depth + 1) <= depth {
                c.tint(x, y, col, a);
            }
        }
    }
}
