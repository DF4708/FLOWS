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

use super::anim::{notes, radio, unit, wave};
use super::canvas::{fbm, hash01, mix, shade, Canvas, Mask, Ramp, H, W};
use super::props::Light;
use super::vehicles::{self, Kind, Style};
use super::Picks;

const FLOOR: i32 = 152;
/// The row of the tyres.
pub const CAR_ROW: i32 = 200;
const CAR_X: i32 = 236;

/// Where the two windows are (left edge), each 56 wide and 60 tall.
const WINDOWS: [i32; 2] = [150, 266];
const WIN_TOP: i32 = 22;
const WIN_H: i32 = 60;
/// The bench top, and the work table's radio and fuel/charger spots on it.
const TABLE_TOP: i32 = FLOOR - 52;

/// Everything that stays put: the 1950s garage, the vehicle on the floor, the
/// man lying under it, the fuel can or charger and the one ceiling light.
pub fn base(c: &mut Canvas, picks: &Picks) -> i32 {
    let light = Light::new(0.0, -1.0);

    wall(c);
    floor(c, light);
    pegboard(c, 20, 12);
    shelves(c, 396, 40);
    bench(c, 18, FLOOR);
    for x in WINDOWS {
        sunset_window(c, x, WIN_TOP);
    }
    wall_clock(c, 352, 46);
    decor(c);

    // Fuel specifics on the table: a charger for electric, a can for gas or
    // diesel.
    if picks.fuel == 2 {
        charger(c, 112, TABLE_TOP - 34);
    } else if picks.fuel == 0 || picks.fuel == 1 {
        fuel_can(c, 118, TABLE_TOP);
    }

    // The one work light on the ceiling, its cone of light on the floor.
    let (lx, ly) = (CAR_X as f32, 18.0);
    c.rect(CAR_X, 0, 1, 14, 0x15131C);
    c.poly(
        &[
            (lx - 14.0, ly + 6.0),
            (lx + 15.0, ly + 6.0),
            (lx + 6.0, ly - 2.0),
            (lx - 5.0, ly - 2.0),
        ],
        |x, _y| Some(if x as f32 > lx { 0x6A6E7C } else { 0x3A3E4C }),
    );
    c.rect(CAR_X - 12, 24, 26, 2, 0xFFF4C8);
    c.glow(lx, 26.0, 70.0, 0xFFEBB0, 0.85);

    // The man on his creeper, behind the vehicle's wheels.
    mechanic(c);

    // Vehicle, lit from above by the lamp. The default is the red convertible.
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
        cable(c, (104, TABLE_TOP - 34), port, false);
    }
    let drawn = vehicles::draw(c, kind, cx, ground, &st, picks.fuel, picks.extras);
    if picks.fuel == 2 {
        cable(c, (104, TABLE_TOP - 34), drawn.port, true);
    }
    // Ceiling-lamp reflection on the roof and a warm bounce on the floor.
    c.glow(lx, (ground + 12) as f32, 64.0, 0xFFE0A0, 0.14);
    c.glow(lx, (ground - 66) as f32, 40.0, 0xFFE0A0, 0.12);
    CAR_ROW
}

/// The moving layer: sunbeams with drifting dust, the radio and its notes, and
/// the mechanic's working arm.
pub fn moving(c: &mut Canvas, _picks: &Picks, frame: u32) {
    let u = unit(frame);
    // Sunbeams through both windows, falling down and to the left.
    let shimmer = 0.5 + 0.5 * wave(frame, 2.0, 0.0);
    for (i, x) in WINDOWS.into_iter().enumerate() {
        let (y0, y1) = (WIN_TOP + WIN_H, 196);
        let alpha = 0.10 + 0.05 * (0.5 + 0.5 * wave(frame, 3.0, i as f32 * 0.37)) + 0.02 * shimmer;
        for y in y0..y1 {
            let k = (y - y0) as f32 / (y1 - y0) as f32;
            let shift = (k * 56.0) as i32;
            let (a, b) = (x - shift + 2, x + 54 - shift - (k * 10.0) as i32);
            for px in a..b {
                c.tint(px, y, 0xFFC080, alpha * 0.6 * (1.0 - k * 0.7));
            }
        }
        // Dust motes drifting down inside the beam, one pass per loop.
        for m in 0..6 {
            let t = (u + m as f32 / 6.0).fract();
            let y = y0 as f32 + t * (y1 - y0) as f32;
            let k = t;
            let bx = x as f32 + 6.0 + (m * 37 % 40) as f32 - k * 56.0
                + wave(frame, 1.0, m as f32 * 0.2) * 3.0;
            let fade = (std::f32::consts::PI * t).sin();
            c.tint(bx as i32, y as i32, 0xFFF0D0, 0.8 * fade);
        }
    }

    radio(c, 62, TABLE_TOP, frame);
    notes(
        c,
        83,
        TABLE_TOP - 34,
        frame,
        &[0xFFD000, 0xFF4FA0, 0x20E0FF, 0x7CFF30],
    );

    // The mechanic's arm: shoulder at the edge of his chest, forearm turning a
    // wrench up under the car's floor.
    let (sx, sy) = (212, 195);
    let hx = 222.0 + 5.0 * wave(frame, 3.0, 0.0);
    let hy = 191.0 + 1.5 * wave(frame, 3.0, 0.25);
    let (hx, hy) = (hx as i32, hy as i32);
    c.line(sx, sy, hx, hy, 0x2A4A8A, 4);
    c.line(sx + 1, sy - 1, hx, hy - 1, 0x3A62B0, 1);
    c.rect(hx - 1, hy - 1, 4, 3, 0xC68A62);
    let tilt = wave(frame, 3.0, 0.0).round() as i32;
    c.line(hx + 2, hy - 1, hx + 8, hy - 3 - tilt, 0xB8C0CC, 2);
    c.disc((hx + 9) as f32, (hy - 3 - tilt) as f32, 2.0, 0x8A94A4);
}

/// A man in blue overalls lying on a creeper, head and chest under the car,
/// legs and boots out past its tail.
fn mechanic(c: &mut Canvas) {
    let y = 197;
    let skin = Ramp::new(&[0x6A3E2A, 0x9A6244, 0xC68A62, 0xE0A880]);
    // Creeper board and its little wheels.
    c.rect(132, y + 2, 98, 3, 0x6A4A28);
    c.rect(132, y + 2, 98, 1, 0x9A7242);
    for x in [138, 160, 206, 224] {
        c.disc(x as f32 + 0.5, (y + 5) as f32, 2.0, 0x14141A);
    }
    // Legs out to the left, one knee bent, boots.
    c.rect(150, y - 5, 40, 7, 0x2A4A8A);
    c.rect(150, y - 5, 40, 1, 0x4A6AB0);
    c.rect(146, y - 9, 8, 6, 0x2A4A8A);
    c.rect(136, y - 6, 12, 8, 0x3A2A1A);
    c.rect(136, y - 6, 12, 1, 0x6A5030);
    // Torso, head with a cap, face turned up at the car.
    c.rect(190, y - 8, 26, 9, 0x2A4A8A);
    c.rect(190, y - 8, 26, 1, 0x4A6AB0);
    c.rect(200, y - 8, 2, 9, 0x1A2E5A);
    c.disc(223.0, (y - 4) as f32, 5.0, skin.tone(2));
    c.rect(219, y - 9, 9, 3, 0x7A1A1A);
    c.put(225, y - 5, 0x14141A);
    // His resting hand on his chest.
    c.rect(204, y - 9, 6, 3, skin.tone(2));
}

fn sunset_window(c: &mut Canvas, x: i32, y: i32) {
    c.rect(x - 4, y - 4, 64, 68, 0x3A2A1C);
    c.rect(x - 4, y - 4, 64, 1, 0x6A4A2C);
    c.fill(x, y, 56, 60, |px, py| {
        let k = (py - y) as f32 / 60.0;
        let base = mix(0x6A3A8A, 0xFFB050, k.powf(0.8));
        // The sun, half set behind the far roofs.
        let (dx, dy) = ((px - (x + 28)) as f32, (py - (y + 44)) as f32);
        if dx * dx + dy * dy < 90.0 {
            0xFFF0B8
        } else if py > y + 50 {
            mix(0x2A1A30, 0x4A2A3A, (px - x) as f32 / 56.0)
        } else {
            base
        }
    });
    // Muntins and the sill.
    c.rect(x + 27, y, 2, 60, 0x3A2A1C);
    c.rect(x, y + 29, 56, 2, 0x3A2A1C);
    c.rect(x - 6, y + 60, 68, 4, 0x6A4A2C);
    c.rect(x - 6, y + 60, 68, 1, 0x9A7242);
    c.glow((x + 28) as f32, (y + 30) as f32, 56.0, 0xFFA060, 0.3);
}

fn wall_clock(c: &mut Canvas, x: i32, y: i32) {
    c.disc(x as f32, y as f32, 13.0, 0x2A2A32);
    c.disc(x as f32, y as f32, 11.0, 0xF4EEDC);
    for k in 0..12 {
        let a = k as f32 * std::f32::consts::TAU / 12.0;
        c.put(
            x + (a.sin() * 9.0).round() as i32,
            y - (a.cos() * 9.0).round() as i32,
            0x2A2A32,
        );
    }
    c.line(x, y, x + 3, y - 5, 0x1A1A22, 1);
    c.line(x, y, x - 6, y + 1, 0x1A1A22, 1);
    c.put(x, y, 0xC02818);
}

fn fuel_can(c: &mut Canvas, x: i32, table: i32) {
    let red = Ramp::new(&[0x400C0C, 0x801818, 0xC02A22, 0xE85A44]);
    c.fill(x, table - 24, 18, 24, |px, py| {
        red.dither(
            0.4 + (px - x) as f32 * 0.02 - (py - (table - 24)) as f32 * 0.005,
            px,
            py,
        )
    });
    c.rect(x, table - 24, 18, 2, 0xFF9A80);
    c.rect(x + 4, table - 28, 6, 4, 0x2A2E38);
    c.rect(x + 12, table - 28, 4, 4, 0x2A2E38);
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
        concrete.dither(
            0.22 + k * 0.5 + (1.0 - f) * 0.05 + n * 0.22 + grain * 0.1,
            x,
            y,
        )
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
    c.poly(
        &[
            (x as f32 + 70.0, y as f32 + 10.0),
            (x as f32 + 100.0, y as f32 + 14.0),
            (x as f32 + 100.0, y as f32 + 30.0),
            (x as f32 + 70.0, y as f32 + 20.0),
        ],
        |px, py| {
            Some(if (px + py) % 4 == 0 {
                0x6A7484
            } else {
                0xB8C0CC
            })
        },
    );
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
    // A mug.
    c.rect(x + 20, top - 8, 8, 8, 0xE8E0D0);
    c.rect(x + 20, top - 8, 8, 1, 0xFFFFFF);
    c.rect(x + 28, top - 6, 2, 4, 0xE8E0D0);
    // The shadow under the bench.
    let mut sh = Mask::new(x - 4, ground - 6, 150, 10);
    sh.add_ellipse(x as f32 + 72.0, ground as f32, 74.0, 4.0);
    c.shadow(&sh, 0x05060A, 0.5);
}

fn charger(c: &mut Canvas, x: i32, y: i32) {
    // A wall charger: white case, a green status light, a holster.
    let case = Ramp::new(&[0x5A6272, 0x98A2B4, 0xD0D8E4, 0xF6FAFF]);
    c.fill(x, y, 22, 34, |px, py| {
        case.dither(
            0.8 - (px - x) as f32 * 0.02 - (py - y) as f32 * 0.005,
            px,
            py,
        )
    });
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

fn decor(c: &mut Canvas) {
    // An oil drum and a tyre stack by the right wall.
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
