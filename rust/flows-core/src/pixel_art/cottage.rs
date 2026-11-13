// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! The cottage bedroom at night: wood floor and rug, a quilted bed, a
//! window onto a moonlit garden, a bedside lamp, a bookshelf and a plant.

use super::canvas::{fbm, hash01, mix, shade, Canvas, Mask, Ramp, W};
use super::props::{foliage, stars, Light};

const FLOOR: i32 = 188;

pub fn draw(c: &mut Canvas) {
    let seed = c.seed;
    let lamp = (372.0_f32, 152.0_f32);
    let light = Light::new(1.0, -0.2);

    // Wall: papered, warm near the lamp, blue and cold near the window.
    let wall = Ramp::new(&[0x1A1A2C, 0x2A2840, 0x403A58, 0x5E4E68, 0x806A72, 0xA88A80]);
    c.fill(0, 0, W, FLOOR, |x, y| {
        let d = ((x as f32 - lamp.0).powi(2) + (y as f32 - lamp.1).powi(2)).sqrt();
        let warm = (1.0 - d / 260.0).clamp(0.0, 1.0);
        let stripe = if x % 16 < 2 { 0.02 } else { 0.0 };
        let n = fbm(x as f32 / 16.0, y as f32 / 16.0, seed ^ 0x91, 3) - 0.5;
        wall.dither(0.15 + warm * 0.6 + stripe + n * 0.06, x, y)
    });
    // Wainscot and a picture rail.
    let wood = Ramp::new(&[0x160E0C, 0x2A1A14, 0x44301E, 0x664A2E, 0x8C6A40]);
    c.fill(0, 132, W, FLOOR - 132, |x, y| {
        let d = ((x as f32 - lamp.0).abs() / 300.0).min(1.0);
        wood.dither(0.5 - d * 0.35 + if (x % 22) < 1 { -0.14 } else { 0.0 } + (hash01(x / 2, y / 2, seed ^ 0x92) - 0.5) * 0.08, x, y)
    });
    c.rect(0, 130, W, 3, wood.tone(4));
    c.rect(0, 133, W, 1, 0x0A0604);

    window(c, 70, 28);

    // Floor: boards in perspective, lit by the lamp.
    let board = Ramp::new(&[0x140C0A, 0x2A1A14, 0x44301E, 0x664A2E, 0x8C6A40, 0xB48C58]);
    c.fill(0, FLOOR, W, 270 - FLOOR, |x, y| {
        let d = ((x as f32 - lamp.0).powi(2) / 2.0 + (y as f32 - 220.0).powi(2)).sqrt();
        let warm = (1.0 - d / 260.0).clamp(0.0, 1.0);
        let row = ((y - FLOOR) / 7) as u32;
        let tone = hash01(row as i32, (x / 60) as i32, seed ^ 0x93) * 0.14;
        let grain = fbm(x as f32 / 22.0, y as f32 / 1.5, seed ^ 0x94, 3) - 0.5;
        let seam = if (y - FLOOR) % 7 == 0 { -0.18 } else { 0.0 };
        board.dither(0.15 + warm * 0.5 + tone + grain * 0.16 + seam, x, y)
    });

    // Rug.
    let rug = Ramp::new(&[0x2A1018, 0x501C28, 0x7C2C3C, 0xA84A52, 0xD07A6A]);
    let mut m = Mask::new(120, 214, 220, 46);
    m.add_ellipse(230.0, 238.0, 108.0, 22.0);
    c.paint(&m, |x, y, _| {
        let nx = (x as f32 - 230.0) / 108.0;
        let ny = (y as f32 - 238.0) / 22.0;
        let r = (nx * nx + ny * ny).sqrt();
        let ring = ((r * 7.0) as i32) % 2 == 0;
        let t = 0.35 + if ring { 0.2 } else { -0.05 } + (hash01(x / 2, y / 2, seed ^ 0x95) - 0.5) * 0.1 + (nx * 0.1);
        Some(rug.dither(if r > 0.92 { 0.7 } else { t }, x, y))
    });

    bookshelf(c, 14, 40);
    bed(c, 160, light, lamp);
    nightstand(c, 346, lamp);

    // A potted plant by the window, sphere-shaded leaves.
    let leaf = Ramp::new(&[0x08140C, 0x10281A, 0x1C4A28, 0x2C6C34, 0x4C9244, 0x80B85C]);
    c.rect(54, 164, 22, 22, 0x6A3A28);
    c.rect(54, 164, 22, 3, 0x9A5A3E);
    foliage(c, 65.0, 140.0, 26.0, 24.0, &leaf, Light::new(0.3, -0.7), 0x210, None);

    // Moonlight from the window: a pale slanted patch on the floor.
    for y in 192..226 {
        for x in 70..200 {
            let f = (y - 192) as f32 / 34.0;
            let left = 70.0 + f * 30.0 - 0.0;
            let right = 140.0 + f * 50.0;
            if (x as f32) > left && (x as f32) < right {
                // The window's cross bars cast dark lines across it.
                let bar = (x - 70) % 35 < 3;
                if !bar {
                    c.tint(x, y, 0x9CB0E8, 0.16 * (1.0 - f * 0.5));
                }
            }
        }
    }
    // Lamp glow over everything near it.
    c.glow(lamp.0, lamp.1, 150.0, 0xFFC878, 0.55);
    c.glow(lamp.0, lamp.1, 50.0, 0xFFE4A0, 0.8);
    // Dark vignette.
    for y in 0..270 {
        for x in 0..W {
            let dx = (x as f32 - 240.0).abs() / 240.0;
            let dy = (y as f32 - 135.0).abs() / 135.0;
            let v = (dx.powi(3) * 0.5 + dy.powi(3) * 0.3).min(0.6);
            c.tint(x, y, 0x080610, v * (0.4 + 0.4 * (v / 0.6)));
        }
    }
    let _ = shade(0, 1.0);
}

fn window(c: &mut Canvas, x: i32, y: i32) {
    let seed = c.seed;
    // Night sky with stars, a moon, and dark garden hills with a tree.
    let (w, h) = (110, 84);
    let sky = Ramp::new(&[0x060A1C, 0x0C1534, 0x162850, 0x24407A]);
    c.fill(x, y, w, h, |px, py| sky.dither(0.1 + (py - y) as f32 / h as f32 * 0.8, px, py));
    // Stars confined to the window.
    for i in 0..30 {
        let sx = x + 3 + (hash01(i, 1, seed ^ 0x97) * (w - 6) as f32) as i32;
        let sy = y + 3 + (hash01(i, 2, seed ^ 0x98) * 40.0) as i32;
        c.put(sx, sy, if i % 4 == 0 { 0xFFFFFF } else { 0x9CB0E0 });
    }
    let _ = stars;
    // Moon with craters and a glow.
    let (mx, my) = (x as f32 + 78.0, y as f32 + 22.0);
    c.glow(mx, my, 40.0, 0xA8C0FF, 0.7);
    c.disc(mx, my, 9.0, 0xF4F0E0);
    c.disc(mx + 2.0, my - 2.0, 7.0, 0xFFFFF4);
    c.disc(mx - 3.0, my + 2.0, 2.0, 0xD0CCBC);
    c.disc(mx + 2.0, my + 4.0, 1.5, 0xD0CCBC);
    // Hills and a tree.
    for px in x..x + w {
        let top = y + 56 + ((fbm(px as f32 / 20.0, 1.0, seed ^ 0x99, 3) - 0.5) * 22.0) as i32;
        for py in top..y + h {
            c.put(px, py, mix(0x0A1424, 0x040810, (py - top) as f32 / 30.0));
        }
        // Moon rim on the hill crest.
        c.tint(px, top, 0x6A80C0, 0.6);
    }
    let leaf = Ramp::new(&[0x040A0C, 0x08161A, 0x102A2A, 0x1C4440, 0x2C5E54]);
    foliage(c, x as f32 + 28.0, y as f32 + 56.0, 22.0, 18.0, &leaf, Light::new(0.7, -0.6), 0x220, None);
    // Frame and cross bars, lit on one side, with a sill.
    let frame = Ramp::new(&[0x180E0A, 0x3A281A, 0x6A4C2E, 0xA07A4A]);
    for (rx, ry, rw, rh) in [(x - 4, y - 4, w + 8, 4), (x - 4, y + h, w + 8, 4), (x - 4, y, 4, h), (x + w, y, 4, h), (x + w / 2 - 1, y, 3, h), (x, y + h / 2 - 1, w, 3)] {
        c.rect(rx, ry, rw, rh, frame.tone(2));
        c.rect(rx, ry, rw, 1, frame.tone(3));
    }
    c.rect(x - 8, y + h + 4, w + 16, 5, frame.tone(3));
    c.rect(x - 8, y + h + 4, w + 16, 1, 0xC8A070);
    // Curtains, folded, drawn from the sides.
    let cur = Ramp::new(&[0x1A1030, 0x2E2050, 0x4A3A7A, 0x6C5AA0]);
    for (cx0, dir) in [(x - 22, 1), (x + w + 4, -1)] {
        c.fill(cx0, y - 8, 26, h + 22, |px, py| {
            let fold = (((px - cx0) as f32 * 0.9).sin() * 0.5 + 0.5) * 0.5;
            cur.dither(0.25 + fold + (dir as f32) * 0.0 + (hash01(px, py, seed ^ 0x9A) - 0.5) * 0.05, px, py)
        });
    }
    c.rect(x - 28, y - 12, w + 56, 4, 0x4A3220);
}

fn bookshelf(c: &mut Canvas, x: i32, y: i32) {
    let seed = c.seed;
    let wood = Ramp::new(&[0x160E0A, 0x2A1A12, 0x44301E, 0x664A2E]);
    c.rect(x, y, 44, 146, wood.tone(1));
    c.rect(x, y, 44, 2, wood.tone(3));
    for k in 0..4 {
        let sy = y + 4 + k * 35;
        c.rect(x + 3, sy, 38, 30, 0x0A0604);
        c.rect(x + 3, sy + 30, 38, 3, wood.tone(2));
        // Books of differing heights and colours.
        let mut bx = x + 4;
        let mut i = 0;
        while bx < x + 38 {
            let w = 3 + (hash01(i, k, seed ^ 0x9B) * 3.0) as i32;
            let h = 20 + (hash01(i, k + 10, seed ^ 0x9C) * 9.0) as i32;
            let col = [0x8A2A2A, 0x2A5A8A, 0x3A7A4A, 0xB88A2A, 0x6A3A7A, 0x5A5A68][((hash01(i, k + 20, seed ^ 0x9D) * 6.0) as usize) % 6];
            c.rect(bx, sy + 30 - h, w, h, col);
            c.rect(bx, sy + 30 - h, 1, h, shade(col, 1.4));
            c.rect(bx + w - 1, sy + 30 - h, 1, h, shade(col, 0.6));
            c.rect(bx, sy + 30 - h + 3, w, 1, 0xE8D8A0);
            bx += w + 1;
            i += 1;
        }
    }
}

fn bed(c: &mut Canvas, x: i32, light: Light, lamp: (f32, f32)) {
    let seed = c.seed;
    let frame = Ramp::new(&[0x140C0A, 0x2A1A12, 0x44301E, 0x664A2E, 0x8C6A40]);
    // Where the feet stand: a little in front of the wall line.
    let feet = FLOOR + 14;
    let (bx, by, bw, bh) = (x + 8, 150, 150, 36);
    // The bed's shadow on the floor, under the frame and out the far side.
    let mut sh = Mask::new(x - 10, feet - 8, 196, 22);
    sh.add_ellipse(x as f32 + 82.0, feet as f32 + 1.0, 92.0, 6.0);
    c.shadow(&sh, 0x05040A, 0.55);
    let mut under = Mask::new(bx, FLOOR + 6, bw, feet - FLOOR - 4);
    under.add_rect(bx, feet - 6, bw, 6);
    c.shadow(&under, 0x05040A, 0.45);
    // Headboard against the wall: a tall panel with a cap and a finial, its
    // legs reaching the floor; a dark seam where it meets the wall.
    c.fill(x, 116, 10, feet - 116, |px, py| frame.pick(0.42 + (px - x) as f32 * 0.025 - (py - 116) as f32 * 0.001 + (hash01(px / 2, py / 3, seed ^ 0xA1) - 0.5) * 0.12));
    c.rect(x - 1, 112, 12, 5, frame.tone(3));
    c.rect(x - 1, 112, 12, 1, frame.tone(4));
    c.disc(x as f32 + 5.0, 109.0, 3.0, frame.tone(3));
    c.rect(x + 1, 128, 8, 1, frame.tone(1));
    c.rect(x + 1, 150, 8, 1, frame.tone(1));
    c.rect(x - 1, 116, 1, feet - 116, 0x05040A);
    // Mattress and quilt: a patchwork of squares with soft shading.
    let quilt = [0xC8504A, 0xE8B04A, 0x4A88B8, 0x8A5AA8, 0x58A870, 0xE8E0D0];
    let mut m = Mask::new(bx, by - 4, bw, bh + 8);
    m.add_rect(bx, by, bw, bh);
    c.paint(&m, |px, py, _| {
        let cell = ((px - bx) / 10 + (py - by) / 9) as usize + ((px - bx) / 10) as usize * 2;
        let base = quilt[cell % quilt.len()];
        let fold = fbm(px as f32 / 8.0, py as f32 / 5.0, seed ^ 0xA2, 3) - 0.5;
        let toward = ((px as f32 - lamp.0).abs() / 260.0).min(1.0);
        let k = 0.78 - toward * 0.35 + fold * 0.35 + if (px - bx) % 10 == 0 || (py - by) % 9 == 0 { -0.18 } else { 0.0 };
        Some(shade(base, k.clamp(0.25, 1.1)))
    });
    c.rect(bx, by, bw, 1, 0xFFE8C0);
    // Side rail under the mattress, with the quilt's fold shadow on it.
    c.fill(bx, by + bh, bw, 7, |px, py| frame.pick(0.5 - (py - by - bh) as f32 * 0.05 + (px - bx) as f32 * 0.0006));
    c.rect(bx, by + bh, bw, 1, frame.tone(4));
    for px in bx..bx + bw {
        c.tint(px, by + bh + 1, 0x080408, 0.55);
        c.tint(px, by + bh + 2, 0x080408, 0.3);
    }
    // Pillow resting on the mattress, with a dent shadow under it.
    let pillow = Ramp::new(&[0x6A6A8C, 0x9A9AB8, 0xC8C8DC, 0xEEEEF8, 0xFFFFFF]);
    let mut dent = Mask::new(bx, by - 2, 48, 14);
    dent.add_ellipse(bx as f32 + 24.0, by as f32 + 3.0, 22.0, 4.0);
    c.shadow(&dent, 0x180810, 0.4);
    let mut pm = Mask::new(bx - 2, 130, 52, 28);
    pm.add_ellipse(bx as f32 + 24.0, 144.0, 20.0, 9.0);
    c.paint(&pm, |px, py, m| {
        let mut t = 0.5 + (px as f32 - (bx + 24) as f32) * 0.012 * light.dx - (py - 144) as f32 * 0.02;
        if m.depth(px, py, 1, -1, 3) <= 1 {
            t += 0.25;
        }
        Some(pillow.pick(t))
    });
    // Footboard in front of the mattress end, legs to the floor.
    c.fill(x + 150, 140, 10, feet - 140, |px, py| frame.pick(0.62 + (px - x - 150) as f32 * 0.02 + (hash01(px / 2, py / 3, seed ^ 0xA3) - 0.5) * 0.1));
    c.rect(x + 149, 137, 12, 4, frame.tone(3));
    c.rect(x + 149, 137, 12, 1, frame.tone(4));
    c.rect(x + 151, 156, 8, 1, frame.tone(1));
    // The two feet of each end sit on the floor with a dark contact line.
    c.rect(x, feet - 1, 10, 2, frame.tone(0));
    c.rect(x + 150, feet - 1, 10, 2, frame.tone(0));
}

fn nightstand(c: &mut Canvas, x: i32, lamp: (f32, f32)) {
    let wood = Ramp::new(&[0x140C0A, 0x2A1A12, 0x44301E, 0x664A2E, 0x8C6A40]);
    c.fill(x, 164, 52, 32, |px, py| wood.dither(0.6 - (py - 164) as f32 * 0.008 - ((px - x) as f32 - 26.0).abs() * 0.004, px, py));
    c.rect(x, 164, 52, 2, wood.tone(4));
    c.rect(x + 6, 172, 40, 12, wood.tone(1));
    c.rect(x + 22, 176, 8, 2, 0xC8A060);
    c.rect(x + 2, 196, 4, 6, wood.tone(1));
    c.rect(x + 46, 196, 4, 6, wood.tone(1));
    // Lamp: base, stem, a pleated shade, glowing.
    c.rect(x + 22, 154, 8, 10, 0x4A5A7A);
    c.rect(x + 25, 138, 2, 16, 0x4A5A7A);
    let shade_pts = [(lamp.0 - 14.0, 146.0), (lamp.0 + 14.0, 146.0), (lamp.0 + 8.0, 126.0), (lamp.0 - 8.0, 126.0)];
    c.poly(&shade_pts, |px, py| {
        let k = ((px as f32 - lamp.0).abs() / 14.0).min(1.0);
        let pleat = if px % 3 == 0 { -0.08 } else { 0.0 };
        Some(mix(0xFFF0B8, 0xE8A850, k * 0.8 + (py - 126) as f32 / 40.0 + pleat))
    });
    // A book and a clock on the stand.
    c.rect(x + 36, 158, 14, 6, 0x2A5A8A);
    c.rect(x + 36, 158, 14, 1, 0x7AAAD8);
    c.rect(x + 2, 156, 12, 8, 0x1A1A24);
    c.rect(x + 4, 158, 8, 4, 0x3AE08A);
}
