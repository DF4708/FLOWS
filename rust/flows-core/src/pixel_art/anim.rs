// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! What every scene shares for motion: the loop clock, music notes that pop
//! up and fade, the classic radio with its beating speaker, and small passing
//! clouds. A loop is `FRAMES` frames (5 seconds at 24 frames a second); every
//! motion here finishes a whole number of cycles in one loop, so the last
//! frame runs straight into the first.

use super::canvas::{mix, shade, Canvas, Ramp, Rgb};

/// Frames in one loop: 5 seconds at 24 frames a second.
pub const FRAMES: u32 = 120;

/// Frames between two steps of a stepped motion (a blink, a typed letter):
/// those keep six steps a second, thirty in a loop.
const STEP: u32 = FRAMES / 30;

/// Which of the loop's thirty steps `frame` is in, for motion that jumps
/// rather than glides.
#[must_use]
pub fn tick(frame: u32) -> u32 {
    (frame % FRAMES) / STEP
}

/// Where the loop is, 0 up to 1 (not reaching it).
#[must_use]
pub fn unit(frame: u32) -> f32 {
    (frame % FRAMES) as f32 / FRAMES as f32
}

/// A sine that finishes `cycles` whole cycles in one loop.
#[must_use]
pub fn wave(frame: u32, cycles: f32, offset: f32) -> f32 {
    (std::f32::consts::TAU * (unit(frame) * cycles + offset)).sin()
}

/// The beat of the music: ten beats in a loop, each a hit that fades away
/// before the next.
#[must_use]
pub fn beat(frame: u32) -> f32 {
    let span = FRAMES / 10;
    let p = (frame % span) as f32 / span as f32;
    (1.0 - p).powi(2)
}

fn dot(c: &mut Canvas, x: i32, y: i32, col: Rgb, a: f32) {
    c.tint(x, y, col, a.clamp(0.0, 1.0));
}

const HEAD: [(i32, i32); 18] = [
    (-1, -1),
    (0, -1),
    (1, -1),
    (-2, 0),
    (-1, 0),
    (0, 0),
    (1, 0),
    (2, 0),
    (-2, 1),
    (-1, 1),
    (0, 1),
    (1, 1),
    (2, 1),
    (-1, 2),
    (0, 2),
    (1, 2),
    (-2, 2),
    (2, 2),
];
const FLAG: [(i32, i32); 9] = [
    (4, -12),
    (5, -12),
    (5, -11),
    (6, -11),
    (6, -10),
    (7, -10),
    (7, -9),
    (7, -8),
    (6, -7),
];

/// One note (an eighth note, or two joined by a beam), drawn with a dark edge
/// so it reads on any picture, faded by `a`.
pub fn note(c: &mut Canvas, x: i32, y: i32, col: Rgb, double: bool, a: f32) {
    let mut cells: Vec<(i32, i32)> = HEAD.to_vec();
    for s in 0..=12 {
        cells.push((2, -s));
        cells.push((3, -s));
    }
    if double {
        for &(dx, dy) in &HEAD {
            cells.push((dx + 8, dy));
        }
        for s in 0..=12 {
            cells.push((10, -s));
            cells.push((11, -s));
        }
        for dx in 2..=11 {
            cells.push((dx, -12));
            cells.push((dx, -11));
            cells.push((dx, -10));
        }
    } else {
        cells.extend(FLAG);
    }
    for &(dx, dy) in &cells {
        for (ex, ey) in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
            dot(c, x + dx + ex, y + dy + ey, 0x14101C, a);
        }
    }
    for &(dx, dy) in &cells {
        dot(c, x + dx, y + dy, col, a);
    }
}

/// Three notes at a time, each popping in, rising about 24 pixels while it
/// sways, and fading out over half a loop; `(x, y)` is where they start.
pub fn notes(c: &mut Canvas, x: i32, y: i32, frame: u32, cols: &[Rgb]) {
    let xs = [-14, -2, 10, 22];
    for s in 0..4u32 {
        let age = (frame % FRAMES + FRAMES - s * 8 * STEP) % FRAMES;
        let life = FRAMES / 2;
        if age >= life || cols.is_empty() {
            continue;
        }
        let u = age as f32 / life as f32;
        let pop = ((age + 1) as f32 / (3 * STEP) as f32).min(1.0);
        let fade = (1.0 - ((u - 0.8) / 0.2).max(0.0)).clamp(0.0, 1.0) * pop;
        let rise = u * 34.0;
        let sway = (std::f32::consts::TAU * u + s as f32 * 2.0).sin() * 3.0;
        note(
            c,
            x + xs[s as usize] + sway.round() as i32,
            y - rise.round() as i32,
            cols[s as usize % cols.len()],
            s % 2 == 1,
            fade,
        );
    }
}

/// A classic bakelite radio standing on `(x, y)` (its bottom left): a round
/// speaker grille that swells with the beat, a lit dial and two knobs.
pub fn radio(c: &mut Canvas, x: i32, y: i32, frame: u32) {
    let body = Ramp::new(&[0x2A1408, 0x4A2410, 0x6E3A1C, 0x94562C, 0xB87440]);
    let top = y - 26;
    c.fill(x, top, 42, 26, |px, py| {
        let v = (py - top) as f32 / 26.0;
        let side = (px - x) as f32 / 42.0;
        body.dither(0.78 - v * 0.55 - (side - 0.3).abs() * 0.1, px, py)
    });
    // Rounded top corners and a light edge along the top.
    for (dx, dy) in [(0, 0), (41, 0), (0, 1), (41, 1), (1, 0), (40, 0)] {
        c.put(x + dx, top + dy, 0x000000);
    }
    c.rect(x + 2, top, 38, 1, body.tone(4));
    c.rect(x + 3, top + 2, 36, 1, body.tone(3));
    c.rect(x + 3, y, 5, 2, 0x140A04);
    c.rect(x + 34, y, 5, 2, 0x140A04);
    // The speaker: a cloth panel with brass rings; the middle ring swells.
    let beat = beat(frame);
    let (sx, sy) = (x + 13, top + 14);
    c.rect(sx - 10, sy - 10, 21, 21, 0x2A1A0E);
    c.rect(sx - 9, sy - 9, 19, 19, 0x1A0F08);
    let grow = if beat > 0.5 { 1.0 } else { 0.0 };
    for (r, lit) in [
        (8.0, 0.35),
        (5.5 + grow, 0.6 + beat * 0.3),
        (2.6 + grow * 0.6, 0.9),
    ] {
        let ring = mix(0x5A4020, 0xFFD27A, lit * (0.55 + 0.45 * beat));
        c.ellipse(sx as f32 + 0.5, sy as f32 + 0.5, r, r, |_, _| Some(ring));
        c.ellipse(
            sx as f32 + 0.5,
            sy as f32 + 0.5,
            r - 1.2,
            r - 1.2,
            |_, _| Some(0x1E120A),
        );
    }
    c.disc(sx as f32 + 0.5, sy as f32 + 0.5, 1.6 + grow * 0.5, 0xFFE8B0);
    if beat > 0.3 {
        c.glow(sx as f32 + 0.5, sy as f32 + 0.5, 20.0, 0xFFB860, 0.5 * beat);
    }
    // The dial window, lit, with a needle that creeps across the loop.
    let dx0 = x + 26;
    c.rect(dx0 - 1, top + 4, 15, 9, 0x140A04);
    c.rect(dx0, top + 5, 13, 7, 0xFFE2A0);
    c.rect(dx0, top + 5, 13, 2, 0xFFF4D0);
    let needle = dx0 + 2 + (unit(frame) * 8.0) as i32;
    c.rect(needle, top + 5, 1, 7, 0xC02818);
    // Two knobs.
    for kx in [x + 28, x + 36] {
        c.disc(kx as f32 + 0.5, (top + 19) as f32, 2.6, 0xE8D8B0);
        c.put(kx, top + 18, 0xFFFFFF);
        c.put(kx + 1, top + 20, shade(0xE8D8B0, 0.6));
    }
}

/// A small cloud puff lit from below by the setting sun, `a` opaque. It is
/// flat underneath, bright orange there and violet on top.
pub fn puff(c: &mut Canvas, cx: f32, cy: f32, s: f32, a: f32, top: Rgb, bottom: Rgb) {
    if a <= 0.02 {
        return;
    }
    let lobes = [
        (-1.1, 0.12, 0.9, 0.5),
        (-0.35, -0.22, 1.0, 0.72),
        (0.5, -0.05, 0.95, 0.58),
        (1.25, 0.14, 0.6, 0.36),
    ];
    let base = cy + 0.34 * s;
    let (y_top, y_bot) = (cy - 0.9 * s, base);
    let mut hits: Vec<(i32, i32)> = Vec::new();
    for &(ox, oy, rx, ry) in &lobes {
        let (lx, ly) = (cx + ox * s, cy + oy * s);
        let (rxs, rys) = (rx * s * 0.8, ry * s * 0.8);
        let y0 = (ly - rys).floor() as i32;
        let y1 = (ly + rys).ceil() as i32;
        for y in y0..=y1 {
            let dy = (y as f32 + 0.5 - ly) / rys;
            let d2 = 1.0 - dy * dy;
            if d2 < 0.0 || y as f32 > base {
                continue;
            }
            let half = d2.sqrt() * rxs;
            for x in (lx - half).ceil() as i32..=(lx + half).floor() as i32 {
                hits.push((x, y));
            }
        }
    }
    for (x, y) in hits {
        let k = ((y as f32 - y_top) / (y_bot - y_top).max(1.0)).clamp(0.0, 1.0);
        c.tint(x, y, mix(top, bottom, k), a.clamp(0.0, 1.0));
    }
}

/// Small clouds drifting right `drift` pixels over one loop and fading in and
/// out so a cloud is invisible at the moment its position starts over.
pub fn passing_clouds(c: &mut Canvas, frame: u32, rows: (f32, f32), drift: f32) {
    let spots = [
        (40.0, 0.0, 15.0),
        (170.0, 0.33, 11.0),
        (300.0, 0.66, 17.0),
        (420.0, 0.15, 12.0),
    ];
    for (i, &(x0, off, size)) in spots.iter().enumerate() {
        let u = (unit(frame) + off).fract();
        let env = (std::f32::consts::PI * u).sin().powi(2);
        let y = rows.0 + (rows.1 - rows.0) * ((i * 37 % 100) as f32 / 100.0);
        puff(c, x0 + drift * u, y, size, env * 0.85, 0x9A5C98, 0xFFB880);
    }
}
