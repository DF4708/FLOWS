// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! Night inside a beach cottage. The dark beach and a bright moon show in the
//! window, and faint moonlight lies across the room. On the left a man sleeps
//! in bed (slow breathing) with a dog at his feet; a low yellow-red lamp
//! burns on the nightstand. On the right a woman types at an old green-screen
//! computer that lights the top half of her green, its text growing as she
//! types. A cat on the sill looks out, its tail swishing.

use super::anim::{tick, unit, wave};
use super::canvas::{fbm, hash01, mix, shade, Canvas, Mask, Ramp, W};
use super::Picks;

const FLOOR: i32 = 196;
const LAMP: (f32, f32) = (199.0, 142.0);
/// The window's top left and size.
const WIN: (i32, i32, i32, i32) = (226, 44, 80, 92);
const MOON: (f32, f32) = (262.0, 76.0);
/// The desk top and the monitor's screen.
const DESK_TOP: i32 = 178;
const SCREEN: (i32, i32, i32, i32) = (397, 141, 46, 28);
const GREEN: u32 = 0x3AFF7A;
/// The bed's mattress.
const BED: (i32, i32, i32) = (22, 156, 148);

pub fn base(c: &mut Canvas, _picks: &Picks) -> i32 {
    let seed = c.seed;

    // Wall: dark blue night paper, warm near the lamp, cold near the window.
    let wall = Ramp::new(&[0x0E1020, 0x181A30, 0x262842, 0x3A3A58, 0x544A64, 0x76606C]);
    c.fill(0, 0, W, FLOOR, |x, y| {
        let d = ((x as f32 - LAMP.0).powi(2) + (y as f32 - LAMP.1).powi(2)).sqrt();
        let warm = (1.0 - d / 36.0).clamp(0.0, 1.0);
        let wd = ((x as f32 - 266.0).powi(2) + (y as f32 - 90.0).powi(2)).sqrt();
        let cold = (1.0 - wd / 200.0).clamp(0.0, 1.0);
        wall.pick(0.12 + warm * 0.1 + cold * 0.12)
    });
    // Wainscot and a picture rail.
    let wood = Ramp::new(&[0x0C0808, 0x1A100C, 0x2C1E14, 0x443020, 0x5E4630]);
    c.fill(0, 150, W, FLOOR - 150, |x, y| {
        let d = ((x as f32 - LAMP.0).abs() / 260.0).min(1.0);
        wood.dither(
            0.5 - d * 0.35
                + if (x % 22) < 1 { -0.14 } else { 0.0 }
                + (hash01(x / 2, y / 2, seed ^ 0x92) - 0.5) * 0.08,
            x,
            y,
        )
    });
    c.rect(0, 148, W, 3, wood.tone(4));
    c.rect(0, 151, W, 1, 0x060404);

    // Floor boards, lit by the lamp and the green screen.
    let board = Ramp::new(&[0x0C0808, 0x1A100C, 0x2C1E14, 0x443020, 0x5E4630, 0x80603C]);
    c.fill(0, FLOOR, W, 270 - FLOOR, |x, y| {
        let d = ((x as f32 - LAMP.0).powi(2) / 2.0 + (y as f32 - 222.0).powi(2)).sqrt();
        let warm = (1.0 - d / 230.0).clamp(0.0, 1.0);
        let row = ((y - FLOOR) / 7) as u32;
        let tone = hash01(row as i32, x / 60, seed ^ 0x93) * 0.12;
        let grain = fbm(x as f32 / 22.0, y as f32 / 1.5, seed ^ 0x94, 3) - 0.5;
        let seam = if (y - FLOOR) % 7 == 0 { -0.18 } else { 0.0 };
        board.dither(0.1 + warm * 0.5 + tone + grain * 0.16 + seam, x, y)
    });
    // A braided rug by the bed.
    let rug = Ramp::new(&[0x1A1018, 0x3A1C28, 0x5C2C3C, 0x844A52, 0xA8706A]);
    let mut m = Mask::new(40, 226, 200, 40);
    m.add_ellipse(138.0, 246.0, 96.0, 17.0);
    c.paint(&m, |x, y, _| {
        let nx = (x as f32 - 138.0) / 96.0;
        let ny = (y as f32 - 246.0) / 17.0;
        let r = (nx * nx + ny * ny).sqrt();
        let ring = ((r * 6.0) as i32) % 2 == 0;
        let t =
            0.3 + if ring { 0.18 } else { -0.05 } + (hash01(x / 2, y / 2, seed ^ 0x95) - 0.5) * 0.1;
        Some(rug.dither(if r > 0.92 { 0.65 } else { t }, x, y))
    });

    lifebuoy(c, 92, 90);
    window(c, WIN.0, WIN.1);
    bed(c);
    nightstand(c, 182);
    sleeper_head(c);
    desk(c);
    chair(c);

    // Moonlight: a faint blue slanted patch from the window across the floor
    // and the wall below it, the muntins casting dark bars across it.
    for y in FLOOR..250 {
        let f = (y - FLOOR) as f32 / 54.0;
        let left = 226.0 + f * 22.0;
        let right = 306.0 + f * 48.0;
        for x in (left as i32)..(right as i32) {
            let bar =
                ((x as f32 - left) / (right - left) * 2.0).fract() < 0.05 || (y - FLOOR) % 27 < 2;
            if !bar {
                c.tint(x, y, 0x9CB0E8, 0.13 * (1.0 - f * 0.55));
            }
        }
    }
    c.glow_solid(266.0, 90.0, 110.0, 0x6A80D0, 0.22);
    // The lamp: low, yellow-red, over everything near it.
    c.glow_solid(LAMP.0, LAMP.1, 40.0, 0xFF9A3A, 0.4);
    c.glow_solid(LAMP.0, LAMP.1, 16.0, 0xFFC060, 0.7);
    // Dark vignette.
    for y in 0..270 {
        for x in 0..W {
            let dx = (x as f32 - 240.0).abs() / 240.0;
            let dy = (y as f32 - 135.0).abs() / 135.0;
            let v = (dx.powi(3) * 0.5 + dy.powi(3) * 0.3).min(0.6);
            c.tint(x, y, 0x060510, v * (0.35 + 0.4 * (v / 0.6)));
        }
    }
    0
}

pub fn moving(c: &mut Canvas, _picks: &Picks, frame: u32) {
    let u = unit(frame);
    // Moon glitter on the dark sea, twinkling.
    for k in 0..14 {
        let y = WIN.1 + 58 + (k * 5) / 2 + (k % 2);
        let spread = 2 + k;
        let phase = (tick(frame) as i32 + k * 2) % 6;
        let on = phase < 3;
        let x = MOON.0 as i32
            + ((hash01(k, (tick(frame) % 6) as i32, 7) - 0.5) * spread as f32 * 1.6) as i32;
        if on && y < WIN.1 + 76 {
            c.rect(x, y, 2 + (k % 3), 1, 0xE8F0FF);
        }
    }
    // The sleeper breathing under the quilt, the dog at his feet.
    let breath = wave(frame, 1.0, 0.0);
    sleeper(c, 1.5 * breath);
    dog(c, wave(frame, 2.0, 0.0));
    // The cat on the sill, its tail swishing.
    cat(c);
    let tail = wave(frame, 2.0, 0.0);
    let (tx0, ty0) = (262, 134);
    let tx1 = tx0 + 3 + (2.0 * tail) as i32;
    let ty1 = ty0 - 8;
    c.line(
        tx0,
        ty0,
        tx0 + 3 + (1.0 * tail) as i32,
        ty0 - 4,
        0x07080E,
        2,
    );
    c.line(
        tx0 + 3 + (1.0 * tail) as i32,
        ty0 - 4,
        tx1,
        ty1,
        0x07080E,
        2,
    );

    // The green glow of the screen over the desk and the room.
    let flick = 0.38 + 0.1 * wave(frame, 5.0, 0.0) + 0.03 * wave(frame, 7.0, 0.3);
    c.glow_solid(420.0, 156.0, 90.0, GREEN, flick * 0.7);
    // A soft green spill on the wall around the monitor and on the desk top.
    c.glow_solid(420.0, 150.0, 62.0, GREEN, flick * 0.55);
    for x in 362..460 {
        c.tint(x, 177, GREEN, 0.22 * flick / 0.38);
        c.tint(x, 178, GREEN, 0.14 * flick / 0.38);
    }
    // She is drawn after the room glow so her colours come only from her own
    // lighting (green on the side facing the screen), never a green wash.
    woman(c, frame);
    screen(c, frame);
    let _ = u;
}

fn lifebuoy(c: &mut Canvas, x: i32, y: i32) {
    c.disc(x as f32, y as f32, 15.0, 0xD8D0C0);
    for k in 0..4 {
        let a = (k as f32) * std::f32::consts::FRAC_PI_2 + 0.78;
        c.disc(
            x as f32 + a.cos() * 11.0,
            y as f32 + a.sin() * 11.0,
            4.5,
            0xC02A22,
        );
    }
    c.disc(x as f32, y as f32, 7.0, 0x1A1C30);
    c.tint(x - 6, y - 12, 0xFFFFFF, 0.0);
}

fn window(c: &mut Canvas, x: i32, y: i32) {
    let seed = c.seed;
    let (w, h) = (WIN.2, WIN.3);
    // Dark sky with stars, a bright moon, a dark sea and the beach.
    let sky = Ramp::new(&[0x050818, 0x0A1030, 0x142048, 0x1E3060]);
    c.fill(x, y, w, h, |px, py| {
        sky.dither(0.1 + (py - y) as f32 / 60.0 * 0.8, px, py)
    });
    for i in 0..26 {
        let sx = x + 3 + (hash01(i, 1, seed ^ 0x97) * (w - 6) as f32) as i32;
        let sy = y + 3 + (hash01(i, 2, seed ^ 0x98) * 44.0) as i32;
        c.put(sx, sy, if i % 4 == 0 { 0xFFFFFF } else { 0x9CB0E0 });
    }
    c.glow_solid(MOON.0, MOON.1, 48.0, 0xA8C0FF, 0.8);
    c.disc(MOON.0, MOON.1, 14.0, 0xF4F0E0);
    c.disc(MOON.0 + 3.0, MOON.1 - 3.0, 11.0, 0xFFFFF4);
    c.disc(MOON.0 - 5.0, MOON.1 + 3.0, 3.0, 0xD0CCBC);
    c.disc(MOON.0 + 4.0, MOON.1 + 6.0, 2.0, 0xD0CCBC);
    c.disc(MOON.0 - 4.0, MOON.1 - 6.0, 1.5, 0xD8D4C4);
    // The sea: a dark band with the moon's path faintly lit, then the beach.
    let sea = Ramp::new(&[0x06102A, 0x0C1C44, 0x143060]);
    let horizon = y + 58;
    c.fill(x, horizon, w, 20, |px, py| {
        let pathk = (-((px as f32 - MOON.0) / 18.0).powi(2)).exp();
        sea.dither(0.3 + pathk * 0.5 - (py - horizon) as f32 / 40.0, px, py)
    });
    c.fill(x, horizon + 20, w, h - 78, |px, py| {
        let n = fbm(px as f32 / 6.0, py as f32 / 3.0, seed ^ 0x99, 3);
        Ramp::new(&[0x0A1220, 0x16223A, 0x26385A]).dither(
            0.3 + n * 0.5 - (py - horizon - 20) as f32 * 0.01,
            px,
            py,
        )
    });
    for px in x..x + w {
        c.tint(px, horizon + 20, 0x9CB0E0, 0.5);
    }
    // A palm silhouette on the beach.
    for k in 0..26 {
        c.put(x + 66 + k / 8, horizon + 20 - k, 0x04080C);
    }
    for (dx, dy) in [
        (-10, 4),
        (-6, -2),
        (-3, 3),
        (4, -1),
        (8, 4),
        (11, 9),
        (-9, 9),
    ] {
        c.line(
            x + 68,
            horizon - 6,
            x + 68 + dx,
            horizon - 6 + dy,
            0x04080C,
            2,
        );
    }
    // Frame and cross bars with a sill.
    let frame = Ramp::new(&[0x180E0A, 0x3A281A, 0x6A4C2E, 0xA07A4A]);
    for (rx, ry, rw, rh) in [
        (x - 4, y - 4, w + 8, 4),
        (x - 4, y + h, w + 8, 4),
        (x - 4, y, 4, h),
        (x + w, y, 4, h),
        (x + w / 2 - 1, y, 3, h),
        (x, y + 42, w, 3),
    ] {
        c.rect(rx, ry, rw, rh, frame.tone(2));
        c.rect(rx, ry, rw, 1, frame.tone(3));
    }
    c.rect(x - 8, y + h + 4, w + 16, 5, frame.tone(3));
    c.rect(x - 8, y + h + 4, w + 16, 1, 0xC8A070);
    // Curtains drawn to the sides.
    let cur = Ramp::new(&[0x14102A, 0x261C48, 0x3C3066, 0x54468A]);
    for cx0 in [x - 22, x + w + 6] {
        c.fill(cx0, y - 8, 18, h + 22, |px, py| {
            let fold = (((px - cx0) as f32 * 1.0).sin() * 0.5 + 0.5) * 0.5;
            cur.dither(
                0.2 + fold + (hash01(px, py, seed ^ 0x9A) - 0.5) * 0.05,
                px,
                py,
            )
        });
    }
    c.rect(x - 28, y - 12, w + 56, 4, 0x3A2818);
}

fn bed(c: &mut Canvas) {
    let seed = c.seed;
    let frame = Ramp::new(&[0x0C0808, 0x1C120C, 0x32241A, 0x4E3824, 0x6E5030]);
    let feet = FLOOR + 14;
    let (bx, by, bw) = BED;
    let bh = 30;
    let mut sh = Mask::new(4, feet - 8, 190, 22);
    sh.add_ellipse(94.0, feet as f32 + 1.0, 90.0, 6.0);
    c.shadow(&sh, 0x05040A, 0.55);
    // Headboard.
    c.fill(12, 124, 10, feet - 124, |px, py| {
        frame.pick(
            0.42 + (px - 12) as f32 * 0.025 + (hash01(px / 2, py / 3, seed ^ 0xA1) - 0.5) * 0.12,
        )
    });
    c.rect(11, 120, 12, 5, frame.tone(3));
    c.rect(11, 120, 12, 1, frame.tone(4));
    c.rect(11, 124, 1, feet - 124, 0x05040A);
    // Mattress and quilt.
    let mut m = Mask::new(bx, by - 4, bw, bh + 8);
    m.add_rect(bx, by, bw, bh);
    c.paint(&m, |px, py, _| Some(quilt(px, py, seed)));
    c.rect(bx, by, bw, 1, 0xD8B890);
    c.fill(bx, by + bh, bw, 7, |px, py| {
        frame.pick(0.5 - (py - by - bh) as f32 * 0.05 + (px - bx) as f32 * 0.0006)
    });
    c.rect(bx, by + bh, bw, 1, frame.tone(4));
    for px in bx..bx + bw {
        c.tint(px, by + bh + 1, 0x080408, 0.55);
    }
    // Pillow.
    let pillow = Ramp::new(&[0x4A4A6C, 0x7A7A98, 0xA8A8BC, 0xCCCCDC, 0xE8E8F0]);
    let mut pm = Mask::new(bx, by - 18, 44, 26);
    pm.add_ellipse(bx as f32 + 20.0, by as f32 - 5.0, 20.0, 8.0);
    c.paint(&pm, |px, py, m| {
        let mut t = 0.45 - (py - by + 5) as f32 * 0.03;
        if m.depth(px, py, 1, -1, 3) <= 1 {
            t += 0.25;
        }
        Some(pillow.pick(t))
    });
    // Footboard.
    c.fill(166, 146, 10, feet - 146, |px, py| {
        frame.pick(
            0.58 + (px - 166) as f32 * 0.02 + (hash01(px / 2, py / 3, seed ^ 0xA3) - 0.5) * 0.1,
        )
    });
    c.rect(165, 143, 12, 4, frame.tone(3));
    c.rect(165, 143, 12, 1, frame.tone(4));
    c.rect(12, feet - 1, 10, 2, frame.tone(0));
    c.rect(166, feet - 1, 10, 2, frame.tone(0));
}

fn quilt(px: i32, py: i32, seed: u32) -> u32 {
    let cols = [0xB8504A, 0xD8A84A, 0x4A80B0, 0x7E5AA0, 0x58A070, 0xD8D0C0];
    let (bx, by, _) = BED;
    let cell = ((px - bx) / 10 + (py - by) / 9) as usize + ((px - bx) / 10) as usize * 2;
    let base = cols[cell % cols.len()];
    let fold = fbm(px as f32 / 8.0, py as f32 / 5.0, seed ^ 0xA2, 3) - 0.5;
    let toward = ((px as f32 - LAMP.0).abs() / 240.0).min(1.0);
    let k = 0.62 - toward * 0.3
        + fold * 0.3
        + if (px - bx) % 10 == 0 || (py - by) % 9 == 0 {
            -0.16
        } else {
            0.0
        };
    shade(base, k.clamp(0.2, 1.0))
}

/// The sleeping man's head on the pillow: turned up, eyes shut, mouth soft.
fn sleeper_head(c: &mut Canvas) {
    let skin = Ramp::new(&[0x4A2A1E, 0x7A4A36, 0xA87050, 0xC89070]);
    let (hx, hy) = (BED.0 as f32 + 20.0, BED.1 as f32 - 10.0);
    c.ellipse(hx, hy, 9.0, 8.0, |x, y| {
        Some(skin.pick(0.55 + (x as f32 - hx) * 0.02 - (y as f32 - hy) * 0.01))
    });
    c.ellipse(hx - 2.0, hy - 5.0, 10.0, 5.0, |_, _| Some(0x20140E));
    c.rect(hx as i32 + 2, hy as i32 - 1, 4, 1, 0x14100E);
    c.rect(hx as i32 + 1, hy as i32 + 3, 4, 1, 0x7A3A32);
}

/// The quilt humped over his body, rising and falling by `lift` pixels.
fn sleeper(c: &mut Canvas, lift: f32) {
    let seed = c.seed;
    let (bx, by, _) = BED;
    let x0 = bx + 32;
    let x1 = bx + 124;
    for x in x0..x1 {
        let t = (x - x0) as f32 / (x1 - x0) as f32;
        // Shoulders high, a dip at the waist, hips, then the feet.
        let prof = 17.0 * (-((t - 0.12) / 0.16).powi(2)).exp()
            + 12.0 * (-((t - 0.55) / 0.22).powi(2)).exp()
            + 8.0 * (-((t - 0.92) / 0.1).powi(2)).exp();
        let rise = (prof + lift * (prof / 17.0)).round() as i32;
        for k in 0..rise {
            let y = by - k;
            let shade_k = 1.0 - (k as f32 / rise.max(1) as f32) * 0.3 + (1.0 - t) * 0.08;
            c.put(x, y, shade(quilt(x, y + 4, seed), shade_k.clamp(0.4, 1.2)));
        }
    }
    // His arm lies flat on the quilt: shoulder at the top edge beside the head,
    // upper arm then forearm along the surface, the hand resting on it. Every
    // pixel sits at or below the quilt's top line at its column.
    for x in bx + 32..bx + 64 {
        let t = (x - x0) as f32 / (x1 - x0) as f32;
        let prof = 17.0 * (-((t - 0.12) / 0.16).powi(2)).exp()
            + 12.0 * (-((t - 0.55) / 0.22).powi(2)).exp()
            + 8.0 * (-((t - 0.92) / 0.1).powi(2)).exp();
        let rise = (prof + lift * (prof / 17.0)).round() as i32;
        let top = by - rise + 1;
        let hand = x >= bx + 60;
        let sleeve = x < bx + 44;
        let (body, edge) = if hand {
            (0xC89070, 0xE0A880)
        } else if sleeve {
            (0x8A8AA8, 0xB4B4D0)
        } else {
            (0x9A6244, 0xC68A62)
        };
        c.rect(x, top, 1, 4, body);
        c.put(x, top, edge);
        c.tint(x, top + 4, 0x08060C, 0.4);
    }
}

/// A dog curled at the foot of the bed, breathing twice a loop.
fn dog(c: &mut Canvas, breath: f32) {
    let fur = Ramp::new(&[0x4A2E1A, 0x7A5030, 0xA87848, 0xD0A06A]);
    let (cx, cy) = (150.0, 150.0 - 0.8 * breath);
    c.ellipse(cx, cy, 15.0, 6.0 + 0.5 * breath, |x, y| {
        Some(fur.pick(0.65 - (y as f32 - cy) * 0.07 + (x as f32 - cx) * 0.005))
    });
    c.ellipse(cx + 14.0, cy + 1.0, 5.5, 5.0, |x, y| {
        Some(fur.pick(0.7 - (y as f32 - cy) * 0.05 - (x as f32 - cx - 14.0) * 0.01))
    });
    // A long muzzle with a dark nose, and a floppy ear hanging beside the cheek.
    c.ellipse(cx + 20.0, cy + 3.0, 5.0, 2.8, |_, _| Some(fur.tone(3)));
    c.rect(cx as i32 + 23, cy as i32 + 2, 3, 2, 0x14100E);
    c.ellipse(cx + 12.0, cy + 3.0, 2.5, 4.5, |_, _| Some(fur.tone(0)));
    c.put(cx as i32 + 17, cy as i32, 0x14100E);
    // A tail lifted off the quilt behind him.
    c.line(
        cx as i32 - 14,
        cy as i32 + 1,
        cx as i32 - 20,
        cy as i32 - 3,
        fur.tone(2),
        2,
    );
    c.rect(cx as i32 - 21, cy as i32 - 4, 2, 2, fur.tone(3));
}

fn nightstand(c: &mut Canvas, x: i32) {
    let wood = Ramp::new(&[0x0C0808, 0x1C120C, 0x32241A, 0x4E3824, 0x6E5030]);
    c.fill(x, 166, 34, 32, |px, py| {
        wood.dither(0.6 - (py - 166) as f32 * 0.008, px, py)
    });
    c.rect(x, 166, 34, 2, wood.tone(4));
    c.rect(x + 4, 174, 26, 12, wood.tone(1));
    c.rect(x + 13, 178, 8, 2, 0xC8A060);
    c.rect(x + 2, 198, 4, 6, wood.tone(1));
    c.rect(x + 28, 198, 4, 6, wood.tone(1));
    // The lamp: a low base and a pleated yellow-red shade, lit.
    c.rect(x + 14, 156, 6, 10, 0x6A4A38);
    c.rect(x + 16, 146, 2, 12, 0x6A4A38);
    let (lx, _) = LAMP;
    let pts = [
        (lx - 11.0, 150.0),
        (lx + 11.0, 150.0),
        (lx + 7.0, 134.0),
        (lx - 7.0, 134.0),
    ];
    c.poly(&pts, |px, py| {
        let k = ((px as f32 - lx).abs() / 11.0).min(1.0);
        let pleat = if px % 3 == 0 { -0.08 } else { 0.0 };
        Some(mix(
            0xFFC860,
            0xE8602A,
            k * 0.8 + (py - 134) as f32 / 40.0 + pleat,
        ))
    });
    // A paperback and a glass of water.
    c.rect(x + 2, 160, 10, 6, 0x2A5A7A);
    c.rect(x + 2, 160, 10, 1, 0x7AAAD8);
    c.rect(x + 24, 158, 6, 8, 0x6A8AA0);
}

fn desk(c: &mut Canvas) {
    let wood = Ramp::new(&[0x0C0808, 0x1C120C, 0x32241A, 0x4E3824, 0x6E5030]);
    // Legs and a drawer unit, then the top.
    c.rect(384, DESK_TOP, 8, 54, wood.tone(1));
    c.rect(458, DESK_TOP, 8, 54, wood.tone(1));
    c.rect(430, DESK_TOP + 5, 28, 40, wood.tone(2));
    c.rect(432, DESK_TOP + 9, 24, 14, wood.tone(1));
    c.rect(440, DESK_TOP + 14, 8, 2, 0xC8A060);
    c.rect(362, DESK_TOP, 108, 5, wood.tone(3));
    c.rect(362, DESK_TOP, 108, 1, wood.tone(4));
    // The CRT: a beige case, a dark bezel, a neck and a keyboard.
    let case = Ramp::new(&[0x6A5E44, 0x948762, 0xB8AA84, 0xD8CCA4]);
    c.fill(392, 136, 56, 42, |px, py| {
        case.dither(
            0.7 - (py - 136) as f32 * 0.01 - (px - 392) as f32 * 0.004,
            px,
            py,
        )
    });
    c.rect(392, 136, 56, 1, case.tone(3));
    c.rect(
        SCREEN.0 - 2,
        SCREEN.1 - 2,
        SCREEN.2 + 4,
        SCREEN.3 + 4,
        0x14120E,
    );
    c.rect(408, 176, 24, 2, case.tone(1));
    c.rect(436, 174, 3, 2, 0x3AFF7A);
    let key = Ramp::new(&[0x4A4234, 0x7A6E54, 0xA89A78]);
    c.rect(382, 174, 46, 4, key.tone(1));
    for k in 0..11 {
        c.rect(383 + k * 4, 174, 3, 1, key.tone(2));
    }
    // A mug and a stack of papers.
    c.rect(368, DESK_TOP - 8, 7, 8, 0xE8E0D0);
    c.rect(375, DESK_TOP - 6, 2, 4, 0xE8E0D0);
    c.rect(452, DESK_TOP - 4, 14, 4, 0xE8E0C8);
}

fn chair(c: &mut Canvas) {
    let seat = Ramp::new(&[0x0C0C14, 0x1C1C2C, 0x2C2C44, 0x44445E]);
    c.rect(326, 160, 5, 40, seat.tone(2));
    c.rect(326, 160, 5, 1, seat.tone(3));
    c.rect(326, 198, 38, 5, seat.tone(2));
    c.rect(326, 198, 38, 1, seat.tone(3));
    c.rect(342, 203, 3, 22, 0x1A1A22);
    c.rect(332, 225, 24, 2, 0x1A1A22);
}

fn cat(c: &mut Canvas) {
    // A clear dark silhouette on the sill, back to us, ears up, against the
    // moon; a thin moon-lit rim on the side that faces it.
    let ink = 0x07080E;
    let mut m = Mask::new(240, 78, 40, 62);
    m.add_ellipse(257.0, 129.0, 6.0, 7.0);
    m.add_ellipse(257.0, 120.0, 4.5, 4.5);
    m.add_poly(&[(253.0, 118.0), (253.0, 111.0), (257.0, 116.0)]);
    m.add_poly(&[(257.0, 116.0), (261.0, 111.0), (261.0, 118.0)]);
    c.paint(&m, |x, y, m| {
        let rim = (!m.inside(x + 1, y) || !m.inside(x, y - 1)) && x >= 255;
        Some(if rim { 0x8CA4E0 } else { ink })
    });
}

/// The woman at the desk, side on, her upper half lit green by the screen;
/// her arms take turns on the keys.
fn woman(c: &mut Canvas, frame: u32) {
    let flick = 0.34 + 0.04 * wave(frame, 5.0, 0.0);
    // Green light as a tint, on the side facing the screen and only on the top
    // half; the colour underneath stays her own.
    let lit = move |col: u32, x: i32, y: i32| -> u32 {
        if y >= 182 {
            return col;
        }
        // Far side darker, a green rim only on the front facing the screen.
        let toward = ((x - 336) as f32 / 28.0).clamp(0.0, 1.0).powi(2);
        let dim = mix(col, 0x0A0818, 0.3 * (1.0 - toward));
        mix(
            dim,
            GREEN,
            ((0.03 + 0.2 * toward) * (flick / 0.34)).clamp(0.0, 0.26),
        )
    };
    let skin = Ramp::new(&[0x6A3E2A, 0x9A6244, 0xC68A62, 0xE0A880]);
    // Skin keeps its own colour: only a faint, soft light that is strongest
    // toward the screen, plus a one-pixel green rim on the front edge.
    let skin_lit = move |col: u32, x: i32| -> u32 {
        let toward = ((x - 346) as f32 / 18.0).clamp(0.0, 1.0);
        mix(
            mix(col, 0x0A0818, 0.18 * (1.0 - toward)),
            GREEN,
            0.07 * toward * (flick / 0.34),
        )
    };
    let rim = (0.5 * (flick / 0.34)).clamp(0.0, 0.6);
    // Legs: thigh forward, shin down.
    c.line(346, 196, 372, 194, lit(0x2A2A4A, 366, 194), 7);
    c.line(372, 196, 373, 226, lit(0x2A2A4A, 366, 210), 5);
    c.rect(369, 226, 10, 4, 0x1A1218);
    // Torso, leaning a little to the keys.
    let torso = [
        (334.0, 196.0),
        (352.0, 196.0),
        (358.0, 156.0),
        (344.0, 150.0),
    ];
    c.poly(&torso, |x, y| {
        let col = Ramp::new(&[0x4A3A7A, 0x6A54A0, 0x8A72C0, 0xA890DA])
            .pick(0.55 + (x - 334) as f32 * 0.01);
        Some(lit(col, x, y))
    });
    // Neck, head in profile looking right at the screen, hair in a bun.
    let (hx, hy) = (357.0, 140.0);
    c.rect(354, 146, 5, 8, skin_lit(skin.tone(2), 356));
    for y in 146..154 {
        c.put(358, y, mix(skin.tone(2), GREEN, rim));
    }
    c.ellipse(hx, hy, 7.0, 8.0, |x, _y| {
        Some(skin_lit(skin.pick(0.55 + (x as f32 - hx) * 0.03), x))
    });
    c.ellipse(hx - 3.0, hy - 3.0, 7.0, 6.0, |x, _y| {
        Some(mix(
            0x3A2418,
            0x1A1008,
            0.25 * (1.0 - ((x - 340) as f32 / 24.0).clamp(0.0, 1.0)),
        ))
    });
    c.disc(hx - 8.0, hy - 5.0, 3.5, 0x2A1A10);
    // One eye and a brow so the profile reads as a face.
    c.rect(hx as i32 + 3, hy as i32 - 3, 3, 1, 0x2A1A10);
    c.put(hx as i32 + 3, hy as i32 - 1, 0xEDE4DC);
    c.put(hx as i32 + 4, hy as i32 - 1, 0x14141A);
    c.put(hx as i32 + 7, hy as i32 + 2, skin.tone(1));
    c.rect(hx as i32 + 2, hy as i32 + 4, 3, 1, 0xB05060);
    // A brighter green rim on the edges that face the screen: the face's front
    // and the chest.
    for y in (hy as i32 - 6)..=(hy as i32 + 6) {
        let dy = (y as f32 - hy) / 8.0;
        let x = (hx + 7.0 * (1.0 - dy * dy).max(0.0).sqrt()).floor() as i32;
        c.put(x, y, mix(skin.tone(2), GREEN, rim));
    }
    for y in 156..190 {
        let x = 358 - (y - 156) * 6 / 40;
        c.put(x, y, mix(0x8A72C0, GREEN, rim * 0.8));
    }
    // Arms: each reaches from the shoulder to the keys and taps on its turn.
    let (sx, sy) = (350, 160);
    for (i, kx) in [388, 398].into_iter().enumerate() {
        let down = ((tick(frame) as usize + i) % 2) as i32;
        let hy2 = 172 + down;
        let ex = 366;
        let ey = 174 + i as i32;
        let arm = lit(0x6A54A0, 360, 170);
        c.line(sx, sy, ex, ey, arm, 4);
        c.line(ex, ey, kx, hy2, arm, 3);
        c.rect(kx - 1, hy2 - 1, 5, 3, lit(skin.tone(3), kx, hy2));
    }
}

/// The screen: green text on black, six fixed lines and a prompt line that
/// grows with her typing and starts over each loop.
fn screen(c: &mut Canvas, frame: u32) {
    let (sx, sy, sw, sh) = SCREEN;
    c.rect(sx, sy, sw, sh, 0x04120A);
    let mut y = sy + 3;
    for k in 0..5 {
        let len = 14 + (hash01(k, 3, 0x5C) * 26.0) as i32;
        let mut x = sx + 3;
        let end = sx + 3 + len;
        while x < end {
            let w = 2 + (hash01(x, k, 0x5D) * 3.0) as i32;
            c.rect(x, y, w.min(end - x), 2, 0x2ACC66);
            x += w + 2;
        }
        y += 4;
    }
    // The prompt "C:\>" then the characters typed so far.
    let py = sy + sh - 6;
    for (i, ch) in [(0, 'C'), (3, ':'), (5, '\\'), (8, '>')] {
        let x = sx + 3 + i;
        match ch {
            'C' => {
                c.rect(x, py, 1, 4, GREEN);
                c.rect(x + 1, py, 1, 1, GREEN);
                c.rect(x + 1, py + 3, 1, 1, GREEN);
            }
            ':' => {
                c.put(x, py + 1, GREEN);
                c.put(x, py + 3, GREEN);
            }
            '\\' => {
                c.put(x, py, GREEN);
                c.put(x + 1, py + 1, GREEN);
                c.put(x + 1, py + 2, GREEN);
                c.put(x + 2, py + 3, GREEN);
            }
            _ => {
                c.put(x, py, GREEN);
                c.put(x + 1, py + 1, GREEN);
                c.put(x + 2, py + 2, GREEN);
                c.put(x + 1, py + 3, GREEN);
                c.put(x, py + 4, GREEN);
            }
        }
    }
    let typed = tick(frame) as i32 * 2 / 3;
    let tx = sx + 14;
    for i in 0..typed {
        let h = 2 + (hash01(i, 9, 0x5E) * 3.0) as i32;
        c.rect(tx + i * 2, py + 4 - h + 1, 1, h, 0x7AFFAA);
    }
    if tick(frame).is_multiple_of(2) {
        c.rect(tx + typed * 2, py, 2, 5, 0xCFFFE0);
    }
    // The tube's glow on the glass and a faint scan line texture.
    for yy in (sy..sy + sh).step_by(2) {
        for xx in sx..sx + sw {
            c.tint(xx, yy, 0x000000, 0.12);
        }
    }
}
