// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! The beach at sunset: a couple in bathing suits sit on a towel under an
//! umbrella and look at the ocean and the half-set sun. A classic radio beside
//! them beats and sends up notes; a crab on the right snaps its claws; the
//! waves roll in and crash on the sand.

use super::anim::{notes, passing_clouds, radio, unit, wave, FRAMES};
use super::canvas::{fbm, shade, Canvas, Ramp, H, W};
use super::coast::{palm, sand, sea, sunset_sky, waves};
use super::Picks;

const HORIZON: i32 = 112;
const SHORE: i32 = 150;
const SUN: (f32, f32) = (330.0, 112.0);

fn skin() -> Ramp {
    Ramp::new(&[0x6A3E2A, 0x9A6244, 0xC68A62, 0xE0A880, 0xF4C8A0])
}

pub fn base(c: &mut Canvas, _picks: &Picks) -> i32 {
    let seed = c.seed;
    sunset_sky(c, HORIZON, SUN);
    sea(c, HORIZON, SHORE, SUN.0);
    sand(c, SHORE + 2, H);
    // Footprints and shell specks, so the sand is not bare.
    let dry = Ramp::new(&[0xA87A68, 0xD0A27C, 0xEEC594]);
    for i in 0..40 {
        let x = (fbm(i as f32 * 3.1, 1.0, seed ^ 0x91, 1) * W as f32) as i32;
        let y = SHORE + 30 + ((fbm(i as f32 * 1.7, 5.0, seed ^ 0x92, 1) * (H - SHORE - 34) as f32) as i32);
        c.put(x, y, dry.tone(0));
        c.put(x + 1, y, dry.tone(2));
    }
    0
}

pub fn moving(c: &mut Canvas, _picks: &Picks, frame: u32) {
    passing_clouds(c, frame, (30.0, 90.0), 34.0);
    waves(c, frame, HORIZON, SHORE, SUN.0);
    palm(c, 36.0, 176.0, 62.0, 10.0, frame, 4);
    palm(c, 452.0, 178.0, 52.0, -9.0, frame, 5);

    // The towel, then the couple, then the umbrella over them.
    towel(c);
    couple(c, frame);
    umbrella(c);

    // The radio on the sand to the left of the towel, with its notes.
    radio(c, 128, 224, frame);
    notes(c, 150, 190, frame, &[0xFFE066, 0xFF8AB8, 0x7AE0FF]);

    crab(c, frame);
}

fn towel(c: &mut Canvas) {
    let (x0, y0) = (196, 206);
    c.poly(
        &[(x0 as f32, y0 as f32), ((x0 + 120) as f32, y0 as f32), ((x0 + 134) as f32, (y0 + 22) as f32), ((x0 - 14) as f32, (y0 + 22) as f32)],
        |x, y| {
            let stripe = ((x + y / 2) / 9) % 2 == 0;
            Some(if stripe { 0xE8506A } else { 0xFFF0DC })
        },
    );
    c.rect(x0 - 14, y0 + 22, 148, 1, 0x7A2A3A);
    c.rect(x0, y0 + 24, 120, 2, 0x5A3A30);
}

fn couple(c: &mut Canvas, frame: u32) {
    let sk = skin();
    let breath = wave(frame, 2.0, 0.0).round() as i32;
    // Seated figures in profile, backs to us a little, facing right (the sun).
    // Man: teal trunks.
    let mx = 232;
    let by = 214;
    c.poly(
        &[(mx as f32, by as f32), ((mx + 12) as f32, by as f32), ((mx + 10) as f32, (by - 24 + breath) as f32), ((mx + 1) as f32, (by - 22) as f32)],
        |x, y| Some(sk.dither(0.55 + (x - mx) as f32 * 0.02 - (y - by) as f32 * 0.003, x, y)),
    );
    c.rect(mx, by - 2, 34, 6, 0x1F9FA8);
    c.rect(mx + 20, by - 8, 28, 5, sk.tone(3));
    c.rect(mx + 46, by - 3, 3, 6, sk.tone(2));
    c.disc((mx + 7) as f32, (by - 30 + breath) as f32, 6.0, sk.tone(3));
    c.ellipse((mx + 6) as f32, (by - 34 + breath) as f32, 6.5, 4.0, |_, _| Some(0x3A2418));
    c.put(mx + 12, by - 30 + breath, 0x14141A);
    c.line(mx + 6, by - 14, mx + 24, by - 8, sk.tone(3), 3);
    // Woman: coral bikini, long hair.
    let wx = 276;
    c.poly(
        &[(wx as f32, by as f32), ((wx + 12) as f32, by as f32), ((wx + 10) as f32, (by - 22 + breath) as f32), ((wx + 1) as f32, (by - 20) as f32)],
        |x, y| Some(sk.dither(0.62 + (x - wx) as f32 * 0.02 - (y - by) as f32 * 0.003, x, y)),
    );
    c.rect(wx + 1, by - 17 + breath, 10, 5, 0xFF6A5A);
    c.rect(wx, by - 2, 28, 6, 0xFF6A5A);
    c.rect(wx + 18, by - 8, 26, 5, sk.tone(3));
    c.rect(wx + 42, by - 3, 3, 6, sk.tone(2));
    c.disc((wx + 7) as f32, (by - 28 + breath) as f32, 5.5, sk.tone(3));
    c.ellipse((wx + 3) as f32, (by - 28 + breath) as f32, 6.0, 6.0, |x, _| if x > wx + 5 { None } else { Some(0xC88A3C) });
    for k in 0..9 {
        let sway = (wave(frame, 2.0, k as f32 * 0.05) * 1.0).round() as i32;
        c.put(wx - 2 + sway, by - 24 + breath + k * 2, 0xC88A3C);
        c.put(wx - 3 + sway, by - 23 + breath + k * 2, 0xE0A850);
    }
    c.put(wx + 12, by - 28 + breath, 0x14141A);
    // Hands held between them.
    c.rect(mx + 28, by - 4, 6, 2, sk.tone(3));
}

fn umbrella(c: &mut Canvas) {
    let (cx, top) = (252, 138);
    c.rect(cx, top + 8, 2, 70, 0xD8D0C0);
    c.rect(cx + 1, top + 8, 1, 70, 0x9A9288);
    c.poly(
        &[((cx - 58) as f32, (top + 24) as f32), (cx as f32, top as f32), ((cx + 60) as f32, (top + 24) as f32)],
        |x, y| {
            let seg = ((x - (cx - 58)) / 12) % 2 == 0;
            let k = (y - top) as f32 / 24.0;
            let base = if seg { 0xFF6A5A } else { 0xFFF0DC };
            Some(shade(base, 1.1 - k * 0.35 - (x - cx) as f32 * 0.002))
        },
    );
    for i in 0..=10 {
        let x = cx - 58 + i * 12;
        c.disc(x as f32 + 0.5, (top + 25) as f32, 2.4, if i % 2 == 0 { 0xFFF0DC } else { 0xFF6A5A });
    }
    c.disc(cx as f32 + 1.0, (top - 1) as f32, 2.0, 0xFFD27A);
}

/// A crab at the right edge of the sand, side-on, claws snapping.
fn crab(c: &mut Canvas, frame: u32) {
    let (x, y) = (400, 246);
    let shell = Ramp::new(&[0x7A1A12, 0xB02A1A, 0xD84A2A, 0xFF7A4A]);
    let open = if (frame % 6) < 3 { 1 } else { 0 };
    let leg = (unit(frame) * 10.0) as i32 % 2;
    // Legs.
    for s in [-1, 1] {
        for k in 0..3 {
            let lx = x + s * (7 + k * 3);
            c.line(x + s * 4, y + 1, lx, y + 5 + ((k + leg) % 2), shell.tone(1), 1);
        }
    }
    c.ellipse(x as f32, y as f32, 9.0, 5.5, |px, py| {
        Some(shell.pick(0.7 - (py - y) as f32 * 0.08 + (px - x) as f32 * 0.01))
    });
    // Eyes on stalks.
    for s in [-3, 3] {
        c.line(x + s, y - 4, x + s, y - 8, shell.tone(2), 1);
        c.disc((x + s) as f32 + 0.5, (y - 9) as f32, 1.6, 0xFFFFFF);
        c.put(x + s, y - 9, 0x101014);
    }
    // Claws: each pincer opens and shuts.
    for s in [-1, 1] {
        let (ex, ey) = (x + s * 13, y - 8);
        c.line(x + s * 8, y - 1, ex, ey, shell.tone(2), 2);
        let gap = 1 + open * 3;
        c.line(ex, ey, ex + s * 4, ey - 4 - gap, shell.tone(3), 2);
        c.line(ex, ey, ex + s * 5, ey - 2 + gap, shell.tone(2), 2);
        c.put(ex + s * 5, ey - 5 - gap, shell.tone(3));
    }
    let _ = FRAMES;
}
