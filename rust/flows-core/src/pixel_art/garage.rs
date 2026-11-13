// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! The garage: concrete floor, panelled wall, a workbench and shelves, a
//! hanging lamp, and the vehicle the traveller picked. A wall charger and
//! its cable appear only for an electric pick; a fuel can and an oil drum
//! stand there for gas or diesel.

use super::canvas::{fbm, hash01, mix, shade, Canvas, Mask, Ramp, H, W};
use super::props::Light;
use super::vehicles::{self, Kind, Style};
use super::Picks;

const FLOOR: i32 = 152;
/// The row of the tyres.
pub const CAR_ROW: i32 = 200;
const CAR_X: i32 = 236;

pub fn draw(c: &mut Canvas, picks: &Picks) -> i32 {
    let seed = c.seed;
    let light = Light::new(0.0, -1.0);

    wall(c);
    floor(c, light);
    pegboard(c, 20, 26);
    shelves(c, 396, 40);
    bench(c, 18, FLOOR);
    door_window(c);

    // Fuel specifics: a charger for electric only.
    if picks.fuel == 2 {
        charger(c, 96, 74);
    } else {
        cans(c);
    }

    // Hanging lamp, its cone of light on the floor.
    let (lx, ly) = (CAR_X as f32, 18.0);
    c.rect(CAR_X, 0, 1, 14, 0x15131C);
    c.poly(&[(lx - 14.0, ly + 6.0), (lx + 15.0, ly + 6.0), (lx + 6.0, ly - 2.0), (lx - 5.0, ly - 2.0)], |x, _y| {
        Some(if x as f32 > lx { 0x6A6E7C } else { 0x3A3E4C })
    });
    c.rect(CAR_X - 12, 24, 26, 2, 0xFFF4C8);
    c.glow(lx, 26.0, 70.0, 0xFFEBB0, 0.85);

    // Vehicle, lit from above by the lamp.
    let shape = if picks.shape >= 0 { picks.shape } else { 0 };
    let kind = Kind::from_shape(shape);
    let st = Style {
        body: picks.body(),
        light: Light::new(0.15, -1.0),
        glass_top: 0xBFD6E8,
        glass_low: 0x5A6A82,
        lamps: false,
        shadow: 0x10121A,
    };
    // Bigger vehicles sit a little further back so they fit the frame.
    let (cx, ground) = match kind {
        Kind::Semi => (CAR_X + 20, CAR_ROW),
        Kind::Bus | Kind::Box => (CAR_X + 10, CAR_ROW),
        _ => (CAR_X, CAR_ROW),
    };
    // The charging cable goes down first so the body hides it; only the lead
    // and plug outside the body are drawn again afterwards.
    let port = vehicles::port_of(kind, cx, ground);
    if picks.fuel == 2 {
        cable(c, (98, 84), port, false);
    }
    let drawn = vehicles::draw(c, kind, cx, ground, &st, picks.fuel, picks.extras);
    if picks.fuel == 2 {
        cable(c, (98, 84), drawn.port, true);
    }
    // Ceiling-lamp reflection on the roof and a warm bounce on the floor.
    c.glow(lx, (ground - 4) as f32, 90.0, 0xFFE0A0, 0.28);
    let _ = seed;
    CAR_ROW
}

fn wall(c: &mut Canvas) {
    let seed = c.seed;
    let paint = Ramp::new(&[0x1E222C, 0x2C3340, 0x3E4858, 0x566474, 0x768698]);
    c.fill(0, 0, W, FLOOR, |x, y| {
        // Brightest under the lamp, darker at the corners.
        let k = 1.0 - ((x as f32 - 236.0).abs() / 260.0).min(1.0);
        let v = 1.0 - (y as f32 / FLOOR as f32);
        let plank = if x % 24 == 0 { -0.1 } else { 0.0 };
        let n = fbm(x as f32 / 8.0, y as f32 / 30.0, seed ^ 0x81, 3) - 0.5;
        paint.dither(0.2 + k * 0.5 - v * 0.1 + plank + n * 0.14, x, y)
    });
    // Panel seams and a skirting board.
    for y in [60, 120] {
        for x in 0..W {
            c.tint(x, y, 0x0A0C12, 0.4);
            c.tint(x, y + 1, 0xA8B8C8, 0.1);
        }
    }
    c.rect(0, FLOOR - 8, W, 8, 0x202630);
    c.rect(0, FLOOR - 8, W, 1, 0x4E5A6A);
}

fn floor(c: &mut Canvas, light: Light) {
    let seed = c.seed;
    let concrete = Ramp::new(&[0x14161E, 0x222732, 0x343B48, 0x4C5666, 0x6A7686, 0x8E9AAA]);
    c.fill(0, FLOOR, W, H - FLOOR, |x, y| {
        let f = (y - FLOOR) as f32 / (H - FLOOR) as f32;
        let k = 1.0 - ((x as f32 - 236.0).abs() / 280.0).min(1.0);
        let n = fbm(x as f32 / 6.0, y as f32 / 3.0, seed ^ 0x82, 4) - 0.5;
        let grain = hash01(x / 2, y / 2, seed ^ 0x83) - 0.5;
        // Perspective: nearer is darker at the edges, lit pool under lamp.
        concrete.dither(0.22 + k * 0.5 + (1.0 - f) * 0.05 + n * 0.22 + grain * 0.1, x, y)
    });
    // Expansion joints in perspective and an oil stain.
    for x in (-100..W + 200).step_by(80) {
        for y in FLOOR..H {
            let f = (y - FLOOR) as f32 / (H - FLOOR) as f32;
            let px = 236 + ((x - 236) as f32 * (1.0 + f * 0.8)) as i32;
            c.tint(px, y, 0x080A10, 0.5);
        }
    }
    for x in 0..W {
        c.tint(x, FLOOR + 22, 0x080A10, 0.35);
    }
    let mut oil = Mask::new(150, 182, 40, 14);
    oil.add_ellipse(170.0, 189.0, 18.0, 5.0);
    c.shadow(&oil, 0x05060A, 0.4);
    let _ = light;
}

fn pegboard(c: &mut Canvas, x: i32, y: i32) {
    let seed = c.seed;
    let board = Ramp::new(&[0x3A2C1C, 0x5A442A, 0x7C5E3A, 0x9C7A4C]);
    c.fill(x, y, 120, 70, |px, py| {
        let hole = (px % 6 == 3) && (py % 6 == 3);
        if hole {
            0x1A130C
        } else {
            board.dither(0.5 + (hash01(px, py, seed ^ 0x84) - 0.5) * 0.2, px, py)
        }
    });
    c.rect(x, y, 120, 1, board.tone(3));
    // Tools: hammer, wrench, saw, with shadows.
    c.rect(x + 12, y + 12, 3, 22, 0x6A4A28);
    c.rect(x + 8, y + 10, 12, 5, 0x8A94A4);
    c.rect(x + 8, y + 10, 12, 1, 0xD0D8E4);
    c.rect(x + 40, y + 10, 4, 30, 0xA0A8B8);
    c.disc(x as f32 + 42.0, y as f32 + 10.0, 6.0, 0xA0A8B8);
    c.disc(x as f32 + 42.0, y as f32 + 10.0, 3.0, 0x3A2C1C);
    c.poly(&[(x as f32 + 70.0, y as f32 + 10.0), (x as f32 + 100.0, y as f32 + 14.0), (x as f32 + 100.0, y as f32 + 30.0), (x as f32 + 70.0, y as f32 + 20.0)], |px, py| {
        Some(if (px + py) % 4 == 0 { 0x6A7484 } else { 0xB8C0CC })
    });
    c.rect(x + 66, y + 8, 6, 14, 0xB84A2A);
    // Hanging shadows, offset down and right.
    for (sx, sy, w, h) in [(14, 14, 3, 22), (42, 12, 4, 30), (68, 10, 30, 20)] {
        for k in 0..h {
            c.tint(x + sx + 2, y + sy + k + 1, 0x0A0804, 0.35);
            c.tint(x + sx + w + 1, y + sy + k, 0x0A0804, 0.25);
        }
    }
}

fn shelves(c: &mut Canvas, x: i32, y: i32) {
    let wood = Ramp::new(&[0x2A1C10, 0x4A3220, 0x6E4A2C, 0x9A6C40]);
    for k in 0..3 {
        let sy = y + 24 + k * 44;
        c.rect(x, sy, 70, 4, wood.tone(2));
        c.rect(x, sy, 70, 1, wood.tone(3));
        c.rect(x, sy + 4, 70, 2, 0x0A0804);
    }
    c.rect(x + 2, y, 3, FLOOR + 14 - y, wood.tone(1));
    c.rect(x + 65, y, 3, FLOOR + 14 - y, wood.tone(1));
    // Paint tins, a box, a bottle.
    for (i, col) in [0xC03A2A, 0x2A6AC0, 0xE0B02A].iter().enumerate() {
        let tx = x + 8 + i as i32 * 18;
        c.rect(tx, y + 8, 14, 16, *col);
        c.rect(tx, y + 8, 14, 3, shade(*col, 1.4));
        c.rect(tx + 12, y + 8, 2, 16, shade(*col, 0.6));
    }
    c.rect(x + 10, y + 56, 36, 20, 0x8C6A44);
    c.rect(x + 10, y + 56, 36, 2, 0xB48C5A);
    c.rect(x + 50, y + 60, 8, 16, 0x3A8A5A);
    c.rect(x + 12, y + 100, 50, 20, 0x5A6A7C);
    c.rect(x + 12, y + 100, 50, 2, 0x8A9AAC);
}

fn bench(c: &mut Canvas, x: i32, ground: i32) {
    // The bench stands against the wall at the left, under the pegboard.
    let wood = Ramp::new(&[0x2A1C10, 0x4A3220, 0x6E4A2C, 0x9A6C40, 0xC49660]);
    let top = ground - 52;
    c.rect(x, top, 140, 6, wood.tone(3));
    c.rect(x, top, 140, 1, wood.tone(4));
    c.rect(x, top + 6, 140, 2, wood.tone(0));
    for lx in [x + 4, x + 128] {
        c.rect(lx, top + 6, 6, 46, wood.tone(1));
        c.rect(lx + 5, top + 6, 1, 46, wood.tone(2));
    }
    c.rect(x + 10, ground - 22, 120, 4, wood.tone(1));
    // A vice, a lamp, a mug.
    c.rect(x + 100, top - 10, 14, 10, 0x4A5668);
    c.rect(x + 100, top - 10, 14, 1, 0x8A98AC);
    c.rect(x + 20, top - 8, 8, 8, 0xE8E0D0);
    c.rect(x + 20, top - 8, 8, 1, 0xFFFFFF);
    c.rect(x + 28, top - 6, 2, 4, 0xE8E0D0);
    // Task lamp with its glow.
    c.line(x + 60, top, x + 66, top - 22, 0x2A2434, 2);
    c.line(x + 66, top - 22, x + 76, top - 20, 0x2A2434, 2);
    c.disc(x as f32 + 76.0, top as f32 - 18.0, 3.0, 0xFFF0B0);
    c.glow(x as f32 + 76.0, top as f32 - 16.0, 26.0, 0xFFE9A0, 0.7);
    // The shadow under the bench.
    let mut sh = Mask::new(x - 4, ground - 6, 150, 10);
    sh.add_ellipse(x as f32 + 72.0, ground as f32, 74.0, 4.0);
    c.shadow(&sh, 0x05060A, 0.5);
}

fn door_window(c: &mut Canvas) {
    // A garage door window slit high on the wall with a dusk glow.
    let (x, y) = (170, 20);
    c.rect(x - 2, y - 2, 134, 28, 0x15171E);
    c.fill(x, y, 130, 24, |px, py| {
        mix(0x3A4A78, 0xF0A070, (py - y) as f32 / 24.0 * 0.9 + if px % 33 == 0 { 0.1 } else { 0.0 })
    });
    for k in 1..4 {
        c.rect(x + k * 32, y, 2, 24, 0x15171E);
    }
    c.glow((x + 65) as f32, (y + 20) as f32, 60.0, 0xF0A070, 0.25);
}

fn charger(c: &mut Canvas, x: i32, y: i32) {
    // A wall charger: white case, a green status light, a holster.
    let case = Ramp::new(&[0x5A6272, 0x98A2B4, 0xD0D8E4, 0xF6FAFF]);
    c.fill(x, y, 22, 34, |px, py| case.dither(0.8 - (px - x) as f32 * 0.02 - (py - y) as f32 * 0.005, px, py));
    c.rect(x, y, 22, 1, 0xFFFFFF);
    c.rect(x + 4, y + 4, 14, 8, 0x14202A);
    c.rect(x + 6, y + 6, 10, 4, 0x3AE08A);
    c.glow((x + 11) as f32, (y + 8) as f32, 16.0, 0x3AE08A, 0.8);
    c.rect(x + 7, y + 18, 8, 10, 0x2A2E38);
    // A bolt mark.
    for (dx, dy) in [(11, 14), (10, 15), (11, 16), (10, 17)] {
        c.put(x + dx, y + dy, 0x3AB8FF);
    }
}

fn cable(c: &mut Canvas, from: (i32, i32), to: (i32, i32), lead_only: bool) {
    // A drooping cable, drawn as a catenary-ish curve.
    let n = 60;
    let (x0, y0) = (from.0 as f32 + 8.0, from.1 as f32 + 18.0);
    let (x1, y1) = (to.0 as f32, to.1 as f32);
    let mut prev = (x0 as i32, y0 as i32);
    for i in 1..=n {
        let t = i as f32 / n as f32;
        let sag = (t * (1.0 - t)) * 70.0;
        let p = (x0 + (x1 - x0) * t, y0 + (y1 - y0) * t + sag);
        let near = ((p.0 - x1).powi(2) + (p.1 - y1).powi(2)).sqrt() <= 9.0;
        if !lead_only || near {
            c.line(prev.0, prev.1, p.0 as i32, p.1 as i32, 0x14161C, 3);
            c.line(prev.0, prev.1 - 1, p.0 as i32, p.1 as i32 - 1, 0x3A4252, 1);
        }
        prev = (p.0 as i32, p.1 as i32);
    }
    // The plug at the car.
    if lead_only {
        c.rect(to.0 - 2, to.1 - 3, 5, 6, 0x2A2E38);
        c.put(to.0, to.1, 0x66E0FF);
    }
}

fn cans(c: &mut Canvas) {
    // A red jerry can, an oil drum and a tyre stack by the right wall.
    let red = Ramp::new(&[0x400C0C, 0x801818, 0xC02A22, 0xE85A44]);
    c.fill(448, 150, 18, 22, |x, y| red.dither(0.4 + (x - 448) as f32 * 0.02 - (y - 150) as f32 * 0.005, x, y));
    c.rect(448, 150, 18, 2, 0xFF9A80);
    c.rect(452, 146, 6, 4, 0x2A2E38);
    let drum = Ramp::new(&[0x10202A, 0x1C3A48, 0x2C5A70, 0x4A88A0]);
    c.fill(406, 152, 28, 42, |x, y| {
        let k = (x - 406) as f32 / 28.0;
        let band = if (y - 152) % 14 < 2 { -0.2 } else { 0.0 };
        drum.dither(0.3 + (1.0 - (k - 0.35).abs() * 1.6) * 0.5 + band, x, y)
    });
    c.rect(406, 152, 28, 2, 0x8AC0D0);
    for k in 0..3 {
        c.rect(440, 188 - k * 8, 34, 8, 0x14141A);
        c.rect(440, 188 - k * 8, 34, 1, 0x3A3A46);
        c.rect(442, 190 - k * 8, 30, 1, 0x24242C);
    }
    let _ = H;
}
