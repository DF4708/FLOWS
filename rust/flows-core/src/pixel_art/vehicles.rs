// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! Vehicles seen from the side, facing right: car, SUV, pickup, van, box
//! truck, 18 wheeler, motorcycle and bus. The body takes the picked colour as
//! a seven-tone ramp lit from the scene's light; glass reflects the sky;
//! wheels have tyre, rim, spokes and hub; lamps glow.

use super::canvas::{hash01, mix, shade, Canvas, Mask, Ramp, Rgb};
use super::props::Light;

type P = (f32, f32);

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Kind {
    Car,
    Suv,
    Pickup,
    Van,
    Box,
    Semi,
    Motorcycle,
    Bus,
}

impl Kind {
    /// `VehicleShape` order; anything else is a car.
    #[must_use]
    pub fn from_shape(i: i32) -> Self {
        match i {
            1 => Self::Suv,
            2 => Self::Pickup,
            3 => Self::Van,
            4 => Self::Box,
            5 => Self::Semi,
            6 => Self::Motorcycle,
            7 => Self::Bus,
            _ => Self::Car,
        }
    }
}

/// How the scene lights the vehicle.
#[derive(Clone, Copy)]
pub struct Style {
    pub body: Rgb,
    pub light: Light,
    /// What the glass reflects, top and bottom.
    pub glass_top: Rgb,
    pub glass_low: Rgb,
    /// Headlamps and tail lamps lit.
    pub lamps: bool,
    /// The colour cast shadows darken toward.
    pub shadow: Rgb,
}

/// Where the vehicle ended up on the picture.
#[derive(Clone, Copy, Debug, Default)]
pub struct Drawn {
    pub left: i32,
    pub right: i32,
    pub top: i32,
    /// The row of the lowest tyre pixel.
    pub bottom: i32,
    /// The charge port (electric vehicles), on the rear quarter.
    pub port: (i32, i32),
}

struct Layout {
    body: Vec<Vec<P>>,
    glass: Vec<Vec<P>>,
    /// Wheel centre x and radius (the centre is `-r` above the ground).
    wheels: Vec<(f32, f32)>,
    nose: f32,
    tail: f32,
    belt: f32,
    seams: Vec<(f32, f32, f32)>,
    handles: Vec<P>,
    head: P,
    taillamp: P,
    mirror: P,
    /// Roof height at the middle, for racks.
    roof: (f32, f32, f32),
    /// Where a charge port sits.
    port: P,
    /// A vertical exhaust stack's base.
    stack: Option<P>,
}

fn layout(kind: Kind) -> Layout {
    match kind {
        Kind::Car => Layout {
            body: vec![
                vec![
                    (-80.0, -12.0), (-82.0, -24.0), (-78.0, -33.0), (-52.0, -36.0), (38.0, -36.0),
                    (66.0, -34.0), (78.0, -28.0), (81.0, -20.0), (79.0, -12.0),
                ],
                vec![(-52.0, -35.0), (-35.0, -57.0), (-10.0, -62.0), (14.0, -61.0), (36.0, -36.0)],
            ],
            glass: vec![
                vec![(-47.0, -37.0), (-34.0, -55.0), (-12.0, -59.0), (-12.0, -37.0)],
                vec![(-6.0, -37.0), (-6.0, -59.0), (13.0, -58.0), (31.0, -37.0)],
            ],
            wheels: vec![(-50.0, 16.0), (52.0, 16.0)],
            nose: 81.0,
            tail: -82.0,
            belt: -36.0,
            seams: vec![(-8.0, -36.0, -14.0), (-56.0, -35.0, -14.0), (36.0, -35.0, -14.0)],
            handles: vec![(-20.0, -31.0), (22.0, -31.0)],
            head: (74.0, -29.0),
            taillamp: (-79.0, -29.0),
            mirror: (33.0, -40.0),
            roof: (-30.0, 16.0, -61.0),
            port: (-64.0, -32.0),
            stack: None,
        },
        Kind::Suv => Layout {
            body: vec![
                vec![
                    (-84.0, -14.0), (-87.0, -28.0), (-86.0, -43.0), (40.0, -45.0), (70.0, -41.0),
                    (84.0, -33.0), (86.0, -22.0), (84.0, -14.0),
                ],
                vec![(-86.0, -42.0), (-80.0, -70.0), (22.0, -72.0), (46.0, -44.0)],
            ],
            glass: vec![
                vec![(-80.0, -46.0), (-75.0, -67.0), (-32.0, -68.0), (-32.0, -46.0)],
                vec![(-26.0, -46.0), (-26.0, -68.0), (4.0, -69.0), (4.0, -46.0)],
                vec![(10.0, -46.0), (10.0, -69.0), (22.0, -69.0), (40.0, -46.0)],
            ],
            wheels: vec![(-52.0, 18.0), (54.0, 18.0)],
            nose: 86.0,
            tail: -87.0,
            belt: -45.0,
            seams: vec![(4.0, -45.0, -15.0), (-30.0, -45.0, -15.0), (-84.0, -42.0, -20.0)],
            handles: vec![(-14.0, -40.0), (26.0, -40.0)],
            head: (79.0, -33.0),
            taillamp: (-83.0, -38.0),
            mirror: (42.0, -49.0),
            roof: (-70.0, 12.0, -71.0),
            port: (-66.0, -36.0),
            stack: None,
        },
        Kind::Pickup => Layout {
            body: vec![
                vec![(-100.0, -16.0), (-102.0, -44.0), (-30.0, -46.0), (-30.0, -16.0)],
                vec![
                    (-30.0, -16.0), (-30.0, -48.0), (-24.0, -74.0), (14.0, -76.0), (28.0, -50.0),
                    (70.0, -47.0), (96.0, -43.0), (101.0, -30.0), (99.0, -16.0),
                ],
            ],
            glass: vec![
                vec![(-23.0, -51.0), (-19.0, -72.0), (6.0, -73.0), (6.0, -51.0)],
                vec![(11.0, -51.0), (11.0, -73.0), (14.0, -73.0), (25.0, -51.0)],
            ],
            wheels: vec![(-64.0, 19.0), (62.0, 19.0)],
            nose: 101.0,
            tail: -102.0,
            belt: -48.0,
            seams: vec![(8.0, -50.0, -16.0), (-30.0, -48.0, -16.0)],
            handles: vec![(-8.0, -42.0)],
            head: (94.0, -35.0),
            taillamp: (-100.0, -38.0),
            mirror: (26.0, -53.0),
            roof: (-22.0, 12.0, -75.0),
            port: (-86.0, -40.0),
            stack: None,
        },
        Kind::Van => Layout {
            body: vec![vec![
                (-95.0, -14.0), (-97.0, -40.0), (-93.0, -82.0), (18.0, -86.0), (46.0, -72.0),
                (80.0, -46.0), (92.0, -38.0), (95.0, -20.0), (93.0, -14.0),
            ]],
            glass: vec![
                vec![(24.0, -81.0), (45.0, -69.0), (64.0, -53.0), (24.0, -53.0)],
                vec![(-70.0, -78.0), (-70.0, -56.0), (-24.0, -56.0), (-24.0, -78.0)],
                vec![(-18.0, -79.0), (-18.0, -56.0), (16.0, -56.0), (16.0, -80.0)],
            ],
            wheels: vec![(-60.0, 17.0), (58.0, 17.0)],
            nose: 95.0,
            tail: -97.0,
            belt: -50.0,
            seams: vec![(-76.0, -80.0, -16.0), (-22.0, -80.0, -16.0), (20.0, -82.0, -16.0)],
            handles: vec![(-40.0, -44.0), (6.0, -44.0)],
            head: (89.0, -36.0),
            taillamp: (-94.0, -34.0),
            mirror: (22.0, -60.0),
            roof: (-85.0, 8.0, -85.0),
            port: (-80.0, -34.0),
            stack: None,
        },
        Kind::Box => Layout {
            body: vec![
                vec![(-118.0, -28.0), (-118.0, -104.0), (24.0, -104.0), (24.0, -28.0)],
                vec![(-118.0, -28.0), (-118.0, -20.0), (98.0, -20.0), (98.0, -28.0)],
                vec![
                    (30.0, -22.0), (30.0, -84.0), (40.0, -94.0), (70.0, -94.0), (94.0, -62.0),
                    (99.0, -40.0), (98.0, -22.0),
                ],
            ],
            glass: vec![vec![(42.0, -89.0), (66.0, -89.0), (88.0, -62.0), (42.0, -62.0)]],
            wheels: vec![(-84.0, 20.0), (-58.0, 20.0), (66.0, 20.0)],
            nose: 99.0,
            tail: -118.0,
            belt: -62.0,
            seams: vec![(28.0, -100.0, -26.0), (-100.0, -100.0, -30.0), (-40.0, -100.0, -30.0)],
            handles: vec![(48.0, -52.0)],
            head: (93.0, -34.0),
            taillamp: (-116.0, -26.0),
            mirror: (84.0, -60.0),
            roof: (-100.0, 10.0, -104.0),
            port: (-100.0, -24.0),
            stack: Some((22.0, -90.0)),
        },
        Kind::Semi => Layout {
            body: vec![
                vec![(-170.0, -34.0), (-170.0, -124.0), (58.0, -124.0), (58.0, -34.0)],
                vec![
                    (62.0, -30.0), (62.0, -96.0), (74.0, -118.0), (104.0, -118.0), (134.0, -76.0),
                    (140.0, -52.0), (138.0, -30.0),
                ],
                vec![(-170.0, -34.0), (-170.0, -24.0), (140.0, -24.0), (140.0, -34.0)],
            ],
            glass: vec![vec![(76.0, -113.0), (101.0, -113.0), (124.0, -80.0), (76.0, -80.0)]],
            wheels: vec![(-128.0, 20.0), (-100.0, 20.0), (22.0, 20.0), (50.0, 20.0), (112.0, 20.0)],
            nose: 140.0,
            tail: -170.0,
            belt: -80.0,
            seams: vec![(60.0, -124.0, -30.0), (-70.0, -124.0, -34.0)],
            handles: vec![(84.0, -68.0)],
            head: (134.0, -44.0),
            taillamp: (-168.0, -30.0),
            mirror: (122.0, -84.0),
            roof: (-150.0, 40.0, -124.0),
            port: (-150.0, -30.0),
            stack: Some((68.0, -108.0)),
        },
        Kind::Motorcycle => Layout {
            body: vec![
                // Tank and seat cowl.
                vec![(-8.0, -54.0), (14.0, -60.0), (26.0, -52.0), (12.0, -40.0), (-12.0, -42.0)],
                vec![(-46.0, -50.0), (-30.0, -44.0), (-12.0, -44.0), (-12.0, -52.0), (-36.0, -52.0)],
            ],
            glass: vec![vec![(26.0, -66.0), (34.0, -58.0), (32.0, -56.0), (24.0, -62.0)]],
            wheels: vec![(-44.0, 20.0), (44.0, 20.0)],
            nose: 52.0,
            tail: -64.0,
            belt: -44.0,
            seams: vec![],
            handles: vec![],
            head: (38.0, -52.0),
            taillamp: (-60.0, -50.0),
            mirror: (22.0, -68.0),
            roof: (-30.0, 0.0, -52.0),
            port: (-10.0, -48.0),
            stack: None,
        },
        Kind::Bus => Layout {
            body: vec![vec![
                (-142.0, -16.0), (-144.0, -100.0), (-138.0, -108.0), (116.0, -108.0), (136.0, -96.0),
                (142.0, -40.0), (140.0, -16.0),
            ]],
            glass: vec![
                vec![(-130.0, -94.0), (-130.0, -62.0), (-100.0, -62.0), (-100.0, -94.0)],
                vec![(-94.0, -94.0), (-94.0, -62.0), (-64.0, -62.0), (-64.0, -94.0)],
                vec![(-58.0, -94.0), (-58.0, -62.0), (-28.0, -62.0), (-28.0, -94.0)],
                vec![(-22.0, -94.0), (-22.0, -62.0), (8.0, -62.0), (8.0, -94.0)],
                vec![(14.0, -94.0), (14.0, -62.0), (44.0, -62.0), (44.0, -94.0)],
                vec![(50.0, -94.0), (50.0, -62.0), (80.0, -62.0), (80.0, -94.0)],
                vec![(100.0, -94.0), (112.0, -94.0), (130.0, -90.0), (132.0, -50.0), (100.0, -50.0)],
            ],
            wheels: vec![(-92.0, 20.0), (84.0, 20.0)],
            nose: 142.0,
            tail: -144.0,
            belt: -60.0,
            seams: vec![(88.0, -100.0, -20.0), (98.0, -100.0, -20.0), (-146.0, -100.0, -20.0)],
            handles: vec![],
            head: (136.0, -34.0),
            taillamp: (-141.0, -34.0),
            mirror: (132.0, -92.0),
            roof: (-120.0, 80.0, -108.0),
            port: (-120.0, -30.0),
            stack: None,
        },
    }
}

fn shift(pts: &[P], cx: f32, gy: f32) -> Vec<P> {
    pts.iter().map(|p| (p.0 + cx, p.1 + gy)).collect()
}

fn bounds(polys: &[Vec<P>]) -> (f32, f32, f32, f32) {
    let (mut x0, mut y0, mut x1, mut y1) = (f32::MAX, f32::MAX, f32::MIN, f32::MIN);
    for p in polys.iter().flatten() {
        x0 = x0.min(p.0);
        y0 = y0.min(p.1);
        x1 = x1.max(p.0);
        y1 = y1.max(p.1);
    }
    (x0, y0, x1, y1)
}

fn mask_of(polys: &[Vec<P>]) -> Mask {
    let (x0, y0, x1, y1) = bounds(polys);
    let mut m = Mask::new(x0.floor() as i32 - 2, y0.floor() as i32 - 2, (x1 - x0) as i32 + 6, (y1 - y0) as i32 + 6);
    for p in polys {
        m.add_poly(p);
    }
    m
}

const TYRE: [Rgb; 6] = [0x07070A, 0x101015, 0x1A1A21, 0x26262F, 0x35353F, 0x4A4A56];
const CHROME: [Rgb; 7] = [0x2E3038, 0x50545E, 0x7C828E, 0xA9B0BC, 0xD2D8E0, 0xEEF2F6, 0xFFFFFF];
const LAMP: [Rgb; 5] = [0x7A4A18, 0xC88A30, 0xFFC860, 0xFFE9A0, 0xFFFFE8];

/// Draws one vehicle centred on `cx` with its tyres on row `ground`.
pub fn draw(
    c: &mut Canvas,
    kind: Kind,
    cx: i32,
    ground: i32,
    st: &Style,
    fuel: i32,
    extras: u32,
) -> Drawn {
    let lay = layout(kind);
    let (cxf, gy) = (cx as f32, ground as f32);
    let body_ramp = Ramp::from_base(st.body);
    let chrome = Ramp::new(&CHROME);
    let tyre = Ramp::new(&TYRE);
    let (lsx, lsy) = st.light.step();
    let seed = c.seed;

    // Cast shadow, away from the light, and the dark under the body.
    let long = (lay.nose - lay.tail) * 0.5;
    let shadow_dir = -st.light.dx.signum();
    let mut sh = Mask::new(cx - 400, ground - 2, 800, 14);
    sh.add_ellipse(cxf + shadow_dir * long * 0.7, gy + 3.0, long * 1.5, 5.5);
    c.shadow(&sh, st.shadow, 0.42);
    let mut under = Mask::new(cx - 300, ground - 6, 600, 12);
    under.add_ellipse(cxf, gy + 1.0, long * 0.96, 4.0);
    c.shadow(&under, 0x000000, 0.55);

    // Motorcycles are drawn from a frame, not a shell.
    if kind == Kind::Motorcycle {
        return motorcycle(c, &lay, cx, ground, st, extras);
    }

    // Wheel arches first: dark wells that the body is drawn over.
    let body_polys: Vec<Vec<P>> = lay.body.iter().map(|p| shift(p, cxf, gy)).collect();
    let mut m = mask_of(&body_polys);
    for &(wx, r) in &lay.wheels {
        m.cut_ellipse(cxf + wx, gy - r, r + 4.5, r + 4.5);
    }
    let (bx0, by0, bx1, by1) = bounds(&body_polys);
    let span = (by1 - by0).max(1.0);
    let belt_y = gy + lay.belt;
    c.paint(&m, |x, y, m| {
        let f = (y as f32 - by0) / span;
        let mut t = 0.80 - f * 0.62;
        // The sill and the lower panel are in shadow.
        if y as f32 > gy - 14.0 {
            t -= 0.18;
        }
        // The shoulder line catches the light.
        let dy = y as f32 - (belt_y + 5.0);
        if dy.abs() < 1.0 {
            t += 0.2;
        } else if (0.0..2.0).contains(&(dy - 1.0)) {
            t -= 0.08;
        }
        // Soft reflection of the glow on the lit end.
        let toward = ((x as f32 - bx0) / (bx1 - bx0).max(1.0) - 0.5) * st.light.dx;
        t += toward * 0.28;
        let d = m.depth(x, y, lsx, lsy, 4);
        if d <= 1 {
            t += 0.42;
        } else if d <= 2 {
            t += 0.16;
        }
        let away = m.depth(x, y, -lsx, -lsy, 4);
        if away <= 2 {
            t -= 0.12;
        }
        t += (hash01(x, y, seed ^ 0x31) - 0.5) * 0.05;
        Some(body_ramp.dither(t, x, y))
    });
    // The arch rims: a dark ring then the inner well.
    for &(wx, r) in &lay.wheels {
        c.ellipse(cxf + wx, gy - r, r + 4.0, r + 4.0, |x, y| {
            if (y as f32) < gy - r + 1.0 && m.inside(x, y) {
                None
            } else if (y as f32) < gy - r - 2.0 {
                None
            } else {
                None
            }
        });
    }

    // Glass: the sky it reflects, a glare streak, a frame.
    let glass_polys: Vec<Vec<P>> = lay.glass.iter().map(|p| shift(p, cxf, gy)).collect();
    let (_, gy0, _, gy1) = bounds(&glass_polys);
    let glass_ramp = Ramp::new(&[
        shade(st.glass_top, 0.35),
        shade(st.glass_top, 0.6),
        st.glass_top,
        mix(st.glass_top, st.glass_low, 0.5),
        st.glass_low,
        mix(st.glass_low, 0xFFFFFF, 0.35),
    ]);
    for gp in &glass_polys {
        let gm = mask_of(std::slice::from_ref(gp));
        c.paint(&gm, |x, y, gm| {
            let f = (y as f32 - gy0) / (gy1 - gy0).max(1.0);
            let mut t = 0.15 + f * 0.7;
            let diag = ((x as f32 * 0.9 + y as f32) % 34.0).abs();
            if diag < 4.0 {
                t += 0.25;
            } else if diag < 6.0 {
                t += 0.1;
            }
            if gm.depth(x, y, lsx, lsy, 3) <= 1 {
                t += 0.3;
            }
            Some(glass_ramp.dither(t, x, y))
        });
    }

    // Door seams and handles.
    let seam = shade(st.body, 0.28);
    for (sx, y0, y1) in &lay.seams {
        let x = (cxf + sx) as i32;
        for y in (gy + y0.min(*y1)) as i32..=(gy + y0.max(*y1)) as i32 {
            c.put(x, y, seam);
            c.tint(x + lsx.signum(), y, 0xFFFFFF, 0.14);
        }
    }
    for (hx, hy) in &lay.handles {
        let (x, y) = ((cxf + hx) as i32, (gy + hy) as i32);
        c.rect(x, y, 9, 2, chrome.tone(2));
        c.rect(x, y, 9, 1, chrome.tone(5));
    }
    // Side mirror.
    let (mx, my) = ((cxf + lay.mirror.0) as i32, (gy + lay.mirror.1) as i32);
    c.rect(mx, my, 6, 4, shade(st.body, 0.55));
    c.rect(mx + 1, my, 4, 1, chrome.tone(4));

    // Bumpers, grille and trim.
    for (x0, w) in [(lay.nose - 9.0, 11.0), (lay.tail - 2.0, 11.0)] {
        let (x, y) = ((cxf + x0) as i32, (gy - 22.0) as i32);
        c.fill(x, y, w as i32, 9, |px, py| {
            let t = 0.3 + (py - y) as f32 * -0.04 + (px as f32 > cxf) as i32 as f32 * 0.1;
            chrome.dither(if py - y < 2 { 0.9 } else { t }, px, py)
        });
    }
    let nx = (cxf + lay.nose - 8.0) as i32;
    for k in 0..4 {
        c.rect(nx, (gy - 38.0) as i32 + k * 4, 6, 1, 0x0B0B10);
    }

    // Wheels.
    for &(wx, r) in &lay.wheels {
        wheel(c, cxf + wx, gy - r, r, &tyre, &chrome, st, extras & 4 != 0);
    }

    // Lamps.
    lamp(c, cxf + lay.head.0, gy + lay.head.1, 5.0, 3.0, st.lamps, true);
    lamp(c, cxf + lay.taillamp.0, gy + lay.taillamp.1, 3.0, 4.0, st.lamps, false);

    // Exhaust, stack, charge port.
    match fuel {
        2 => {
            let (px, py) = ((cxf + lay.port.0) as i32, (gy + lay.port.1) as i32);
            c.disc(px as f32, py as f32, 4.0, shade(st.body, 0.4));
            c.disc(px as f32, py as f32, 2.6, 0x0E1218);
            c.put(px, py, 0x66E0FF);
            c.glow(px as f32, py as f32, 9.0, 0x66E0FF, 0.7);
        }
        _ => {
            if kind != Kind::Bus {
                let ex = (cxf + lay.tail - 3.0) as i32;
                c.rect(ex, (gy - 8.0) as i32, 5, 3, chrome.tone(1));
                c.rect(ex, (gy - 8.0) as i32, 5, 1, chrome.tone(4));
            }
        }
    }
    if let (Some(s), true) = (lay.stack, fuel != 2) {
        let (sx, sy) = ((cxf + s.0) as i32, (gy + s.1) as i32);
        let top = sy - 26;
        c.fill(sx - 2, top, 5, 26, |px, py| {
            chrome.dither(0.35 + (px - sx + 2) as f32 * 0.13, px, py)
        });
        c.rect(sx - 3, top, 7, 2, chrome.tone(5));
    }

    // Extras: roof rack (1), tow hitch (2).
    if extras & 1 != 0 {
        rack(c, &lay, cxf, gy, &chrome);
    }
    if extras & 2 != 0 {
        let hx = (cxf + lay.tail - 10.0) as i32;
        let hy = (gy - 12.0) as i32;
        c.rect(hx, hy, 12, 3, chrome.tone(2));
        c.rect(hx, hy, 12, 1, chrome.tone(5));
        c.disc(hx as f32 + 2.0, hy as f32 - 1.0, 3.0, chrome.tone(4));
    }

    Drawn {
        left: bx0 as i32,
        right: bx1 as i32,
        top: by0 as i32,
        bottom: ground,
        port: ((cxf + lay.port.0) as i32, (gy + lay.port.1) as i32),
    }
}

fn rack(c: &mut Canvas, lay: &Layout, cx: f32, gy: f32, chrome: &Ramp) {
    let (a, b, y) = lay.roof;
    let (xa, xb, yy) = ((cx + a + 6.0) as i32, (cx + b - 6.0) as i32, (gy + y) as i32);
    c.rect(xa, yy - 7, xb - xa, 2, chrome.tone(3));
    c.rect(xa, yy - 7, xb - xa, 1, chrome.tone(6));
    for x in [xa + 4, (xa + xb) / 2, xb - 6] {
        c.rect(x, yy - 6, 2, 6, chrome.tone(2));
    }
    for x in [xa + 10, xb - 14] {
        c.rect(x, yy - 10, 3, 4, chrome.tone(3));
        c.rect(x - 4, yy - 10, 11, 2, chrome.tone(4));
    }
}

#[allow(clippy::too_many_arguments)]
fn wheel(c: &mut Canvas, cx: f32, cy: f32, r: f32, tyre: &Ramp, chrome: &Ramp, st: &Style, sensor: bool) {
    // The dark well behind the tyre.
    c.disc(cx, cy, r + 1.5, 0x050507);
    // Tyre: lit on the side facing the light.
    c.ellipse(cx, cy, r, r, |x, y| {
        let nx = (x as f32 + 0.5 - cx) / r;
        let ny = (y as f32 + 0.5 - cy) / r;
        let t = 0.35 + (nx * st.light.dx + ny * st.light.dy) * 0.28;
        Some(tyre.dither(t, x, y))
    });
    // Sidewall highlight ring and tread notches on the edge.
    for a in 0..48 {
        let ang = a as f32 / 48.0 * std::f32::consts::TAU;
        if a % 2 == 0 {
            c.put((cx + ang.cos() * (r - 0.5)) as i32, (cy + ang.sin() * (r - 0.5)) as i32, 0x2E2E38);
        }
    }
    // The rim.
    let rr = r * 0.64;
    c.ellipse(cx, cy, rr, rr, |x, y| {
        let nx = (x as f32 + 0.5 - cx) / rr;
        let ny = (y as f32 + 0.5 - cy) / rr;
        let t = 0.5 + (nx * st.light.dx + ny * st.light.dy) * 0.42;
        Some(chrome.dither(t, x, y))
    });
    c.ellipse(cx, cy, rr * 0.8, rr * 0.8, |x, y| {
        let nx = (x as f32 + 0.5 - cx) / rr;
        let ny = (y as f32 + 0.5 - cy) / rr;
        let t = 0.25 - (nx * st.light.dx + ny * st.light.dy) * 0.12;
        Some(chrome.dither(t, x, y))
    });
    // Five spokes.
    for k in 0..5 {
        let ang = k as f32 / 5.0 * std::f32::consts::TAU + 0.3;
        let (ex, ey) = (cx + ang.cos() * rr * 0.92, cy + ang.sin() * rr * 0.92);
        let lit = ang.cos() * st.light.dx + ang.sin() * st.light.dy;
        c.line(cx as i32, cy as i32, ex as i32, ey as i32, chrome.pick(0.55 + lit * 0.3), 2);
    }
    c.disc(cx, cy, r * 0.17, chrome.tone(2));
    c.disc(cx - st.light.dx * 0.5, cy - st.light.dy * 0.5, r * 0.09, chrome.tone(5));
    if sensor {
        // The tyre sensor: a small blue light on the valve.
        let vx = cx + r * 0.5;
        let vy = cy - r * 0.55;
        c.disc(vx, vy, 1.6, 0x4FA8FF);
        c.glow(vx, vy, 7.0, 0x4FA8FF, 0.9);
    }
}

fn lamp(c: &mut Canvas, x: f32, y: f32, rx: f32, ry: f32, on: bool, front: bool) {
    let (ramp, glow) = if front {
        (Ramp::new(&LAMP), 0xFFD27A)
    } else {
        (Ramp::new(&[0x2A0508, 0x6A0A10, 0xC01820, 0xFF4A44, 0xFF9A88]), 0xFF3A30)
    };
    c.ellipse(x, y, rx, ry, |px, py| {
        let t = if on { 0.55 + (1.0 - ((py as f32 - y) / ry).abs()) * 0.45 } else { 0.35 };
        Some(ramp.dither(t - (px as f32 - x) * 0.02, px, py))
    });
    if on {
        c.glow(x, y, if front { 26.0 } else { 14.0 }, glow, if front { 0.9 } else { 0.7 });
        if front {
            // A short beam, dithered, thinning out.
            for dx in 4..40 {
                let spread = 2.0 + dx as f32 * 0.22;
                let fade = 1.0 - dx as f32 / 40.0;
                for dy in -(spread as i32)..=(spread as i32) {
                    let k = fade * 0.38 * (1.0 - (dy as f32 / spread).abs());
                    let q = (k * 4.0 + super::canvas::bayer(x as i32 + dx, y as i32 + dy) - 0.5).floor().max(0.0) / 4.0;
                    if q > 0.0 {
                        c.tint(x as i32 + dx, y as i32 + dy, 0xFFE2A0, q.min(0.6));
                    }
                }
            }
        }
    }
}

fn motorcycle(c: &mut Canvas, lay: &Layout, cx: i32, ground: i32, st: &Style, extras: u32) -> Drawn {
    let (cxf, gy) = (cx as f32, ground as f32);
    let chrome = Ramp::new(&CHROME);
    let tyre = Ramp::new(&TYRE);
    let body_ramp = Ramp::from_base(st.body);
    let dark = Ramp::new(&[0x07070A, 0x14141A, 0x22222A, 0x33333D, 0x4A4A56]);
    let (lsx, lsy) = st.light.step();
    let seed = c.seed;
    let p = |x: f32, y: f32| ((cxf + x) as i32, (gy + y) as i32);

    // Swingarm, frame and fork.
    let (rx, ry) = p(-44.0, -20.0);
    let (fx, fy) = p(44.0, -20.0);
    let (a, b) = p(-4.0, -24.0);
    c.line(rx, ry, a, b, dark.tone(3), 4);
    let (ex, ey) = p(-12.0, -42.0);
    c.line(a, b, ex, ey, dark.tone(2), 4);
    let (hx, hy) = p(28.0, -62.0);
    c.line(fx, fy, hx, hy, chrome.tone(3), 3);
    c.line(fx + 2, fy, hx + 2, hy, chrome.tone(5), 1);
    c.line(hx, hy, hx - 12, hy - 7, dark.tone(3), 3);
    let (gx, gyy) = p(8.0, -40.0);
    c.line(gx, gyy, hx, hy + 6, dark.tone(2), 4);

    // Engine block with cooling fins.
    let mut engine = Mask::new(cx - 16, ground - 44, 36, 30);
    engine.add_poly(&shift(&[(-12.0, -40.0), (16.0, -40.0), (16.0, -16.0), (-10.0, -18.0)], cxf, gy));
    c.paint(&engine, |x, y, m| {
        let mut t = 0.3 + (x as f32 - cxf) * 0.012 + (hash01(x, y, seed) - 0.5) * 0.06;
        if (y % 4) == 0 {
            t += 0.25;
        }
        if m.depth(x, y, lsx, lsy, 3) <= 1 {
            t += 0.3;
        }
        Some(dark.dither(t, x, y))
    });
    c.rect(cx - 4, ground - 30, 14, 3, chrome.tone(3));
    c.disc(cxf + 3.0, gy - 22.0, 4.0, chrome.tone(3));

    // Exhaust.
    let (e0x, e0y) = p(-8.0, -22.0);
    let (e1x, e1y) = p(-56.0, -27.0);
    c.line(e0x, e0y, e1x, e1y, chrome.tone(2), 5);
    c.line(e0x, e0y - 2, e1x, e1y - 2, chrome.tone(5), 1);

    // Tank, seat, fender painted/dark.
    let polys: Vec<Vec<P>> = lay.body.iter().map(|q| shift(q, cxf, gy)).collect();
    let m = mask_of(&polys);
    let (_, by0, _, by1) = bounds(&polys);
    c.paint(&m, |x, y, m| {
        let f = (y as f32 - by0) / (by1 - by0).max(1.0);
        let is_seat = (x as f32) < cxf - 12.0;
        let ramp = if is_seat { &dark } else { &body_ramp };
        let mut t = 0.85 - f * 0.6;
        let d = m.depth(x, y, lsx, lsy, 4);
        if d <= 1 {
            t += 0.4;
        } else if d <= 2 {
            t += 0.15;
        }
        Some(ramp.dither(t, x, y))
    });
    // Rear fender and tail.
    let (fa, fb) = p(-60.0, -46.0);
    c.line(fa, fb, fa + 18, fb + 8, shade(st.body, 0.6), 4);

    // Headlight, windscreen, mirror.
    let glass_ramp = Ramp::new(&[shade(st.glass_top, 0.4), st.glass_top, mix(st.glass_top, st.glass_low, 0.6), st.glass_low]);
    let gm = mask_of(&[shift(&lay.glass[0], cxf, gy)]);
    c.paint(&gm, |x, y, _| Some(glass_ramp.dither(((y as f32 - gy + 66.0) / 10.0).clamp(0.0, 1.0), x, y)));
    lamp(c, cxf + lay.head.0, gy + lay.head.1, 6.0, 5.5, st.lamps, true);
    lamp(c, cxf + lay.taillamp.0, gy + lay.taillamp.1, 3.0, 3.0, st.lamps, false);
    let (mx, my) = p(20.0, -68.0);
    c.line(hx - 4, hy - 6, mx, my, dark.tone(3), 2);
    c.disc(mx as f32, my as f32, 3.0, chrome.tone(4));

    // Wheels: spoked.
    for &(wx, r) in &lay.wheels {
        wheel(c, cxf + wx, gy - r, r, &tyre, &chrome, st, extras & 4 != 0);
    }
    // Top case (roof rack pick) and a rear hitch bar.
    if extras & 1 != 0 {
        let (tx, ty) = p(-60.0, -62.0);
        let mut case = Mask::new(tx - 2, ty - 2, 34, 22);
        case.add_rect(tx, ty, 30, 16);
        c.paint(&case, |x, y, m| {
            let mut t = 0.7 - (y - ty) as f32 * 0.035;
            if m.depth(x, y, lsx, lsy, 3) <= 1 {
                t += 0.3;
            }
            Some(body_ramp.dither(t, x, y))
        });
        c.rect(tx, ty + 16, 30, 2, chrome.tone(3));
    }
    if extras & 2 != 0 {
        let (tx, ty) = p(-72.0, -22.0);
        c.rect(tx, ty, 14, 3, chrome.tone(3));
        c.disc(tx as f32 + 2.0, ty as f32 - 1.0, 3.0, chrome.tone(5));
    }

    Drawn {
        left: cx - 66,
        right: cx + 66,
        top: ground - 75,
        bottom: ground,
        port: (cx - 10, ground - 48),
    }
}
