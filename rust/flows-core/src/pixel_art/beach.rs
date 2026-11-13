// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! The beach at golden hour: sea with swells, foam, sand with ripples, a
//! palm, rocks, a pier and a lit hut, a sailboat and gulls.

use super::canvas::{bayer, fbm, hash01, mix, Canvas, Mask, Ramp, Rng, H, W};
use super::props::{clouds, ridge, sky, Light};

const HORIZON: i32 = 112;

pub fn draw(c: &mut Canvas) {
    let seed = c.seed;
    let light = Light::new(-0.7, -0.45);

    let sky_ramp = Ramp::new(&[0x2E6FC8, 0x4A8AD8, 0x78AEE6, 0xAECCEE, 0xF4D8B8, 0xFFE2A6]);
    sky(c, 0, HORIZON + 1, &sky_ramp, 0.06);
    let sun = (130.0, 98.0);
    c.glow(sun.0, sun.1, 110.0, 0xFFE0A0, 0.75);
    c.disc(sun.0, sun.1, 12.0, 0xFFF6DA);
    let cloud_ramp = Ramp::new(&[0x7C8FC0, 0xA8B4D8, 0xDCD4E0, 0xFFE8CC, 0xFFFFFF]);
    clouds(c, 12, 80, &cloud_ramp, light, 0.5, 1.5, 0x12);

    // Far island, hazy.
    ridge(c, 106.0, 9.0, 0.02, HORIZON + 1, 0x22, |_, _, d| {
        mix(0x8FA4C8, 0x6C8AB0, (d as f32 / 8.0).min(1.0))
    });

    // Sea: three bands of colour, swell lines, foam at the shore.
    let sea = Ramp::new(&[0x0C3A78, 0x14569A, 0x2278B8, 0x40A0CC, 0x7CCADA, 0xB8E8E0, 0xE8FAF0]);
    let shore = |x: i32| -> f32 { 168.0 + (fbm(x as f32 / 70.0, 2.0, seed ^ 0x3, 3) - 0.5) * 22.0 };
    c.fill(0, HORIZON, W, H - HORIZON, |x, y| {
        let f = (y - HORIZON) as f32 / (shore(x) - HORIZON as f32).max(1.0);
        let swell = fbm(x as f32 / 30.0, y as f32 / 1.6, seed ^ 0x31, 3) - 0.5;
        let glint = (-((x as f32 - 130.0) / 70.0).powi(2)).exp() * 0.25;
        sea.dither(0.25 + f * 0.55 + swell * 0.28 + glint * (1.0 - f), x, y)
    });
    // Sun path on the water.
    let mut rng = Rng(u64::from(seed) * 5 + 1);
    for _ in 0..280 {
        let y = HORIZON + 1 + (rng.unit().powf(1.3) * 56.0) as i32;
        let x = 130.0 + rng.range(-1.0, 1.0) * (10.0 + (y - HORIZON) as f32 * 1.6);
        c.put(x as i32, y, 0xFFF2C8);
        c.put(x as i32 + 1, y, 0xFFE0A0);
    }

    // Sand: ripples, wet band near the water, grain, shells.
    let sand = Ramp::new(&[0x7A5A3E, 0xA07A52, 0xC8A272, 0xE6C890, 0xF6E0AE, 0xFFF2CC]);
    for (x, y) in (0..W).flat_map(|x| (150..H).map(move |y| (x, y))) {
        let edge = shore(x);
        if (y as f32) < edge {
            continue;
        }
        let d = y as f32 - edge;
        let ripple = ((x as f32 * 0.08 + fbm(x as f32 / 40.0, y as f32 / 3.0, seed ^ 0x44, 2) * 6.0 + y as f32 * 0.5).sin() * 0.5 + 0.5) * 0.12;
        let grain = (hash01(x, y, seed ^ 0x45) - 0.5) * 0.2;
        let wet = (1.0 - d / 14.0).clamp(0.0, 1.0);
        let t = 0.72 - (y - 150) as f32 / 160.0 * 0.28 + ripple + grain - wet * 0.35;
        c.put(x, y, sand.dither(t, x, y));
    }
    // Foam: dithered white lines following the shore, a second fainter one.
    for x in 0..W {
        let e = shore(x);
        for k in 0..4 {
            let y = (e - k as f32 * 1.0) as i32;
            if hash01(x, y, seed ^ 0x46) < 0.9 - k as f32 * 0.2 {
                c.put(x, y, if k == 0 { 0xFFFFFF } else { 0xD8F4F4 });
            }
        }
        let e2 = e - 9.0 - (fbm(x as f32 / 20.0, 9.0, seed ^ 0x47, 2) * 5.0);
        if hash01(x, e2 as i32, seed ^ 0x48) < 0.55 {
            c.tint(x, e2 as i32, 0xFFFFFF, 0.7);
        }
    }
    // Shells and a starfish.
    for i in 0..9 {
        let x = (hash01(i, 1, seed ^ 0x49) * W as f32) as i32;
        let y = 196 + (hash01(i, 2, seed ^ 0x4A) * 60.0) as i32;
        c.put(x, y, 0xFFF4F0);
        c.put(x + 1, y, 0xE8B8A8);
        c.put(x, y + 1, 0xA07A62);
    }

    pier(c, light);
    boat(c, 300, HORIZON + 14, light);

    // Palm on the right, its shadow across the sand.
    palm(c, 410.0, 252.0, 120.0, light);

    // Rocks bottom left, with wet shine and a rim.
    rocks(c, light);

    // Gulls.
    for &(x, y) in &[(60, 40), (84, 52), (190, 30), (330, 56)] {
        for dx in 0..6 {
            let dy = (dx as f32 - 3.0).abs() as i32 / 2;
            c.put(x + dx, y + dy, 0xFFFFFF);
            c.put(x - dx, y + dy, 0xFFFFFF);
        }
    }
    // A warm lens wash.
    for y in 0..H {
        for x in 0..W {
            if (x + y) & 1 == 0 {
                c.tint(x, y, 0xFFD890, 0.05 + 0.08 * (1.0 - x as f32 / W as f32));
            }
        }
    }
}

fn pier(c: &mut Canvas, light: Light) {
    let seed = c.seed;
    let wood = Ramp::new(&[0x1C1208, 0x3A2412, 0x5E3C1E, 0x8A5C30, 0xB88448]);
    let y = 148;
    // Deck.
    c.fill(232, y, 120, 5, |x, py| {
        let plank = if x % 6 == 0 { -0.2 } else { 0.0 };
        wood.dither(0.55 + plank + (hash01(x, py, seed ^ 0x51) - 0.5) * 0.2 - (py - y) as f32 * 0.06, x, py)
    });
    c.rect(232, y, 120, 1, wood.tone(4));
    // Legs with reflections.
    for x in (236..350).step_by(14) {
        c.rect(x, y + 5, 3, 16, wood.tone(1));
        c.rect(x + 2, y + 5, 1, 16, wood.tone(3));
        for k in 0..6 {
            if (k + x) % 2 == 0 {
                c.tint(x + 1, y + 21 + k, 0x0C3A78, 0.5);
            }
        }
    }
    // Railing and a hut with a lit window.
    c.rect(232, y - 8, 120, 1, wood.tone(3));
    for x in (232..352).step_by(10) {
        c.rect(x, y - 8, 1, 8, wood.tone(2));
    }
    let hx = 316;
    let hut = Ramp::new(&[0x3A1812, 0x6C2A22, 0xA84434, 0xD86A4A]);
    c.fill(hx, y - 28, 30, 28, |x, py| hut.dither(0.35 + (x - hx) as f32 * 0.012 * light.dx.signum().max(0.0) + (hash01(x, py, seed ^ 0x52) - 0.5) * 0.1, x, py));
    c.poly(&[(hx as f32 - 3.0, y as f32 - 28.0), (hx as f32 + 33.0, y as f32 - 28.0), (hx as f32 + 15.0, y as f32 - 42.0)], |x, py| {
        Some(wood.dither(0.3 + (py as f32 - (y - 42) as f32) * 0.012 + if x > hx + 15 { 0.15 } else { 0.0 }, x, py))
    });
    c.rect(hx + 5, y - 20, 8, 8, 0xFFE9A0);
    c.rect(hx + 5, y - 17, 8, 1, 0x7A4A18);
    c.rect(hx + 8, y - 20, 1, 8, 0x7A4A18);
    c.glow(hx as f32 + 9.0, y as f32 - 16.0, 22.0, 0xFFD27A, 0.8);
    c.rect(hx + 20, y - 16, 6, 16, 0x2A1810);
    // Lamp.
    c.rect(246, y - 22, 2, 14, 0x2A2434);
    c.disc(247.0, y as f32 - 23.0, 2.5, 0xFFF0B0);
    c.glow(247.0, y as f32 - 23.0, 14.0, 0xFFE9A0, 0.8);
}

fn boat(c: &mut Canvas, x: i32, y: i32, light: Light) {
    // Hull, mast, and two sails lit on the sun side.
    c.poly(&[(x as f32 - 14.0, y as f32), (x as f32 + 14.0, y as f32), (x as f32 + 10.0, y as f32 + 4.0), (x as f32 - 10.0, y as f32 + 4.0)], |px, py| {
        Some(if py == y { 0xF4E8D8 } else { 0x2A2A48 + if px > x { 0x101010 } else { 0 } })
    });
    c.rect(x, y - 26, 1, 26, 0x4A3A30);
    let lit = light.dx < 0.0;
    c.poly(&[(x as f32 + 1.0, y as f32 - 25.0), (x as f32 + 1.0, y as f32 - 2.0), (x as f32 + 14.0, y as f32 - 2.0)], |px, py| {
        Some(if lit && (px + py) % 7 != 0 { 0xFFF6E8 } else { 0xE0CDB8 })
    });
    c.poly(&[(x as f32 - 1.0, y as f32 - 19.0), (x as f32 - 1.0, y as f32 - 2.0), (x as f32 - 11.0, y as f32 - 2.0)], |_, _| Some(0xD8C0A8));
    // Reflection.
    for k in 1..6 {
        for dx in -10..=10 {
            if (dx + k) % 3 == 0 {
                c.tint(x + dx, y + 4 + k, 0xFFF0D8, 0.25);
            }
        }
    }
}

fn palm(c: &mut Canvas, x: f32, base: f32, h: f32, light: Light) {
    let seed = c.seed;
    let bark = Ramp::new(&[0x2A1A10, 0x4A3220, 0x6E4A2C, 0x9A6C40, 0xC49660]);
    // Shadow across the sand, away from the sun.
    let mut sh = Mask::new(x as i32 - 10, base as i32 - 12, 220, 24);
    sh.add_ellipse(x + 80.0 * -light.dx.signum() * -1.0 + 40.0, base + 2.0, 90.0, 4.0);
    c.shadow(&sh, 0x3A2008, 0.28);
    // Curved trunk.
    let n = 160;
    let mut top = (x, base);
    for i in 0..=n {
        let t = i as f32 / n as f32;
        let px = x - 16.0 * (t * 1.4).sin() * 1.0 - 10.0 * t * t;
        let py = base - h * t;
        let w = 4.0 - 2.0 * t;
        for xx in (px - w) as i32..=(px + w) as i32 {
            let side = (xx as f32 - px) / w.max(1.0);
            let ring = if i % 14 == 0 { -0.16 } else { 0.0 };
            c.put(xx, py as i32, bark.dither(0.45 - side * light.dx * 0.4 + ring + (hash01(xx, i, seed ^ 0x61) - 0.5) * 0.15, xx, py as i32));
        }
        top = (px, py);
    }
    // Fronds: curved leaves with lit upper edge.
    let leaf = Ramp::new(&[0x0C2410, 0x16401C, 0x24662A, 0x3C8A38, 0x68B048, 0xA0D070]);
    for k in 0..9 {
        let a0 = (k as f32 / 9.0) * std::f32::consts::TAU + 0.2;
        let len = 40.0 + 10.0 * ((k * 7) % 3) as f32;
        let mut prev = top;
        for s in 1..=14 {
            let t = s as f32 / 14.0;
            let dx = a0.cos() * len * t;
            let droop = t * t * 26.0 + a0.sin() * 10.0 * t;
            let p = (top.0 + dx, top.1 + droop - 10.0 * (1.0 - t));
            let lit = if p.1 < prev.1 || a0.sin() < 0.0 { 0.72 } else { 0.4 };
            c.line(prev.0 as i32, prev.1 as i32, p.0 as i32, p.1 as i32, leaf.dither(lit + (1.0 - t) * 0.1, p.0 as i32, p.1 as i32), 2);
            // Leaflets.
            if s % 2 == 0 {
                c.line(p.0 as i32, p.1 as i32, p.0 as i32 - 1, p.1 as i32 + 5, leaf.tone(2), 1);
                c.line(p.0 as i32, p.1 as i32, p.0 as i32 + 1, p.1 as i32 - 4, leaf.tone(4), 1);
            }
            prev = p;
        }
    }
    // Coconuts.
    for dx in [-3, 0, 3] {
        c.disc(top.0 + dx as f32, top.1 + 4.0, 2.2, 0x5A3A20);
        c.put(top.0 as i32 + dx - 1, top.1 as i32 + 3, 0x9A6A40);
    }
}

fn rocks(c: &mut Canvas, light: Light) {
    let seed = c.seed;
    let stone = Ramp::new(&[0x14101C, 0x2A2434, 0x453C4E, 0x6A5E68, 0x948480, 0xC4AE98]);
    let (lsx, lsy) = light.step();
    for (i, &(cx, cy, rx, ry)) in [(40.0, 252.0, 44.0, 22.0), (98.0, 258.0, 30.0, 14.0), (14.0, 232.0, 24.0, 14.0)].iter().enumerate() {
        let mut m = Mask::new(cx as i32 - rx as i32 - 2, cy as i32 - ry as i32 - 2, rx as i32 * 2 + 4, ry as i32 * 2 + 4);
        m.add_ellipse(cx, cy, rx, ry);
        let tag = 0x70 + i as u32;
        c.paint(&m, |x, y, m| {
            let n = fbm(x as f32 / 5.0, y as f32 / 4.0, seed ^ tag, 4);
            let nx = (x as f32 - cx) / rx;
            let ny = (y as f32 - cy) / ry;
            let mut t = 0.3 + n * 0.45 - (nx * light.dx + ny * light.dy) * -0.2 + 0.1;
            let d = m.depth(x, y, lsx, lsy, 4);
            if d <= 1 {
                t += 0.35;
            } else if d <= 2 {
                t += 0.14;
            }
            if m.depth(x, y, -lsx, -lsy, 4) <= 2 {
                t -= 0.2;
            }
            Some(stone.dither(t, x, y))
        });
        // Wet band at the base and a dark crack.
        for x in (cx - rx) as i32..=(cx + rx) as i32 {
            for k in 0..3 {
                if m.inside(x, (cy + ry) as i32 - k - 1) && (x + k) % 2 == 0 {
                    c.tint(x, (cy + ry) as i32 - k - 1, 0x1A5A8A, 0.4);
                }
            }
        }
    }
    let _ = (bayer(0, 0), Rng(1), mix(0, 0, 0.0), H);
}
