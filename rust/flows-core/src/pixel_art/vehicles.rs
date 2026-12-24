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
            // A 1950s open convertible: long low shell, tail fin, a thin raked
            // windshield and an open cockpit between the rear deck and the cowl.
            body: vec![vec![
                (-80.0, -12.0),
                (-83.0, -24.0),
                (-83.0, -40.0),
                (-82.0, -47.0),
                (-70.0, -41.0),
                (-58.0, -34.0),
                (20.0, -34.0),
                (26.0, -36.0),
                (44.0, -38.0),
                (66.0, -36.0),
                (78.0, -30.0),
                (81.0, -22.0),
                (79.0, -12.0),
            ]],
            glass: vec![vec![
                (24.0, -37.0),
                (13.0, -51.0),
                (17.0, -51.0),
                (29.0, -37.0),
            ]],
            wheels: vec![(-50.0, 12.5), (52.0, 12.5)],
            nose: 81.0,
            tail: -83.0,
            belt: -34.0,
            seams: vec![(-36.0, -34.0, -14.0), (12.0, -34.0, -14.0)],
            handles: vec![(-12.0, -30.0)],
            head: (74.0, -29.0),
            taillamp: (-80.0, -31.0),
            mirror: (20.0, -38.0),
            roof: (-78.0, -40.0, -41.0),
            port: (-68.0, -30.0),
            stack: None,
        },
        Kind::Suv => Layout {
            body: vec![
                vec![
                    (-84.0, -14.0),
                    (-87.0, -28.0),
                    (-86.0, -43.0),
                    (40.0, -45.0),
                    (70.0, -41.0),
                    (84.0, -33.0),
                    (86.0, -22.0),
                    (84.0, -14.0),
                ],
                vec![(-86.0, -42.0), (-80.0, -70.0), (22.0, -72.0), (46.0, -44.0)],
            ],
            glass: vec![
                vec![
                    (-80.0, -46.0),
                    (-75.0, -67.0),
                    (-32.0, -68.0),
                    (-32.0, -46.0),
                ],
                vec![(-26.0, -46.0), (-26.0, -68.0), (4.0, -69.0), (4.0, -46.0)],
                vec![(10.0, -46.0), (10.0, -69.0), (22.0, -69.0), (40.0, -46.0)],
            ],
            wheels: vec![(-52.0, 14.5), (54.0, 14.5)],
            nose: 86.0,
            tail: -87.0,
            belt: -45.0,
            seams: vec![
                (4.0, -45.0, -15.0),
                (-30.0, -45.0, -15.0),
                (-84.0, -42.0, -20.0),
            ],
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
                vec![
                    (-100.0, -16.0),
                    (-102.0, -44.0),
                    (-30.0, -46.0),
                    (-30.0, -16.0),
                ],
                vec![
                    (-30.0, -16.0),
                    (-30.0, -48.0),
                    (-24.0, -74.0),
                    (14.0, -76.0),
                    (28.0, -50.0),
                    (70.0, -47.0),
                    (96.0, -43.0),
                    (101.0, -30.0),
                    (99.0, -16.0),
                ],
            ],
            glass: vec![
                vec![(-23.0, -51.0), (-19.0, -72.0), (6.0, -73.0), (6.0, -51.0)],
                vec![(11.0, -51.0), (11.0, -73.0), (14.0, -73.0), (25.0, -51.0)],
            ],
            wheels: vec![(-64.0, 15.0), (62.0, 15.0)],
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
                (-95.0, -14.0),
                (-97.0, -40.0),
                (-93.0, -82.0),
                (18.0, -86.0),
                (46.0, -72.0),
                (80.0, -46.0),
                (92.0, -38.0),
                (95.0, -20.0),
                (93.0, -14.0),
            ]],
            glass: vec![
                vec![(24.0, -81.0), (45.0, -69.0), (64.0, -53.0), (24.0, -53.0)],
                vec![
                    (-70.0, -78.0),
                    (-70.0, -56.0),
                    (-24.0, -56.0),
                    (-24.0, -78.0),
                ],
                vec![(-18.0, -79.0), (-18.0, -56.0), (16.0, -56.0), (16.0, -80.0)],
            ],
            wheels: vec![(-60.0, 15.5), (58.0, 15.5)],
            nose: 95.0,
            tail: -97.0,
            belt: -50.0,
            seams: vec![
                (-76.0, -80.0, -16.0),
                (-22.0, -80.0, -16.0),
                (20.0, -82.0, -16.0),
            ],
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
                vec![
                    (-118.0, -28.0),
                    (-118.0, -104.0),
                    (24.0, -104.0),
                    (24.0, -28.0),
                ],
                vec![
                    (-118.0, -28.0),
                    (-118.0, -20.0),
                    (98.0, -20.0),
                    (98.0, -28.0),
                ],
                vec![
                    (30.0, -22.0),
                    (30.0, -84.0),
                    (40.0, -94.0),
                    (70.0, -94.0),
                    (94.0, -62.0),
                    (99.0, -40.0),
                    (98.0, -22.0),
                ],
            ],
            glass: vec![vec![
                (42.0, -89.0),
                (66.0, -89.0),
                (88.0, -62.0),
                (42.0, -62.0),
            ]],
            wheels: vec![(-74.0, 17.0), (66.0, 17.0)],
            nose: 99.0,
            tail: -118.0,
            belt: -62.0,
            seams: vec![
                (28.0, -100.0, -26.0),
                (-100.0, -100.0, -30.0),
                (-40.0, -100.0, -30.0),
            ],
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
                // The trailer, a separate box with its nose short of the cab.
                vec![
                    (-170.0, -38.0),
                    (-170.0, -108.0),
                    (20.0, -108.0),
                    (20.0, -38.0),
                ],
                // The tractor: cab with sleeper and roof fairing.
                vec![
                    (28.0, -26.0),
                    (28.0, -112.0),
                    (36.0, -117.0),
                    (70.0, -117.0),
                    (86.0, -103.0),
                    (92.0, -92.0),
                    (92.0, -26.0),
                ],
                // The long hood.
                vec![
                    (92.0, -26.0),
                    (92.0, -72.0),
                    (100.0, -77.0),
                    (132.0, -75.0),
                    (142.0, -62.0),
                    (143.0, -26.0),
                ],
            ],
            glass: vec![vec![
                (46.0, -110.0),
                (70.0, -110.0),
                (84.0, -98.0),
                (88.0, -84.0),
                (46.0, -84.0),
            ]],
            wheels: vec![
                (-132.0, 16.0),
                (-104.0, 16.0),
                (-6.0, 16.0),
                (22.0, 16.0),
                (118.0, 16.0),
            ],
            nose: 143.0,
            tail: -170.0,
            belt: -84.0,
            seams: vec![
                (44.0, -112.0, -30.0),
                (92.0, -92.0, -30.0),
                (-150.0, -106.0, -40.0),
                (-20.0, -106.0, -40.0),
            ],
            handles: vec![(56.0, -76.0)],
            head: (137.0, -46.0),
            taillamp: (-168.0, -52.0),
            mirror: (88.0, -100.0),
            roof: (30.0, 76.0, -117.0),
            port: (26.0, -50.0),
            stack: Some((96.0, -78.0)),
        },
        Kind::Motorcycle => Layout {
            body: vec![
                // Tank and seat cowl.
                vec![
                    (-8.0, -54.0),
                    (14.0, -60.0),
                    (26.0, -52.0),
                    (12.0, -40.0),
                    (-12.0, -42.0),
                ],
                vec![
                    (-46.0, -50.0),
                    (-30.0, -44.0),
                    (-12.0, -44.0),
                    (-12.0, -52.0),
                    (-36.0, -52.0),
                ],
            ],
            glass: vec![vec![
                (26.0, -66.0),
                (34.0, -58.0),
                (32.0, -56.0),
                (24.0, -62.0),
            ]],
            wheels: vec![(-44.0, 19.0), (44.0, 19.0)],
            nose: 52.0,
            tail: -64.0,
            belt: -44.0,
            seams: vec![],
            handles: vec![],
            head: (38.0, -52.0),
            taillamp: (-61.0, -48.0),
            mirror: (22.0, -68.0),
            roof: (-30.0, 0.0, -52.0),
            port: (-10.0, -48.0),
            stack: None,
        },
        Kind::Bus => Layout {
            body: vec![vec![
                (-142.0, -19.0),
                (-144.0, -100.0),
                (-138.0, -108.0),
                (116.0, -108.0),
                (136.0, -96.0),
                (142.0, -40.0),
                (140.0, -19.0),
            ]],
            glass: vec![
                vec![
                    (-130.0, -94.0),
                    (-130.0, -62.0),
                    (-100.0, -62.0),
                    (-100.0, -94.0),
                ],
                vec![
                    (-94.0, -94.0),
                    (-94.0, -62.0),
                    (-64.0, -62.0),
                    (-64.0, -94.0),
                ],
                vec![
                    (-58.0, -94.0),
                    (-58.0, -62.0),
                    (-28.0, -62.0),
                    (-28.0, -94.0),
                ],
                vec![(-22.0, -94.0), (-22.0, -62.0), (8.0, -62.0), (8.0, -94.0)],
                vec![(14.0, -94.0), (14.0, -62.0), (44.0, -62.0), (44.0, -94.0)],
                vec![(50.0, -94.0), (50.0, -62.0), (80.0, -62.0), (80.0, -94.0)],
                vec![
                    (100.0, -94.0),
                    (112.0, -94.0),
                    (130.0, -90.0),
                    (132.0, -50.0),
                    (100.0, -50.0),
                ],
            ],
            wheels: vec![(-92.0, 19.0), (84.0, 19.0)],
            nose: 142.0,
            tail: -144.0,
            belt: -60.0,
            seams: vec![
                (88.0, -100.0, -20.0),
                (98.0, -100.0, -20.0),
                (-146.0, -100.0, -20.0),
            ],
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
    let mut m = Mask::new(
        x0.floor() as i32 - 2,
        y0.floor() as i32 - 2,
        (x1 - x0) as i32 + 6,
        (y1 - y0) as i32 + 6,
    );
    for p in polys {
        m.add_poly(p);
    }
    m
}

const TYRE: [Rgb; 6] = [0x07070A, 0x101015, 0x1A1A21, 0x26262F, 0x35353F, 0x4A4A56];
const CHROME: [Rgb; 7] = [
    0x2E3038, 0x50545E, 0x7C828E, 0xA9B0BC, 0xD2D8E0, 0xEEF2F6, 0xFFFFFF,
];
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
    // The wheel wells: each arch is dark inside, with a darker lip on the
    // body around it, and the tyre sits low in it.
    let full = mask_of(&body_polys);
    for &(wx, r) in &lay.wheels {
        let (ax, ay, ar) = (cxf + wx, gy - r, r + 4.5);
        let (x0, x1) = ((ax - ar - 2.0) as i32, (ax + ar + 2.0) as i32);
        let (y0, y1) = ((ay - ar - 2.0) as i32, ay as i32 + 1);
        for y in y0..=y1 {
            for x in x0..=x1 {
                let d = ((x as f32 + 0.5 - ax).powi(2) + (y as f32 + 0.5 - ay).powi(2)).sqrt();
                if d <= ar && full.inside(x, y) {
                    // Darker toward the top of the well.
                    c.put(
                        x,
                        y,
                        mix(
                            0x050507,
                            0x15151C,
                            ((y as f32 - (ay - ar)) / ar).clamp(0.0, 1.0),
                        ),
                    );
                } else if d <= ar + 1.4 && m.inside(x, y) {
                    c.tint(x, y, 0x050507, 0.55);
                }
            }
        }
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
    for gp in glass_polys.iter().filter(|_| kind != Kind::Car) {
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
    // Side mirror (the Bel Air has none drawn).
    let (mx, my) = ((cxf + lay.mirror.0) as i32, (gy + lay.mirror.1) as i32);
    if kind != Kind::Car {
        c.rect(mx, my, 6, 4, shade(st.body, 0.55));
        c.rect(mx + 1, my, 4, 1, chrome.tone(4));
    }

    // Bumpers, grille and trim.
    for (x0, w) in [(lay.nose - 9.0, 11.0), (lay.tail - 2.0, 11.0)] {
        let (x, y) = ((cxf + x0) as i32, (gy - 22.0) as i32);
        c.fill(x, y, w as i32, 9, |px, py| {
            let t = 0.3 + (py - y) as f32 * -0.04 + (px as f32 > cxf) as i32 as f32 * 0.1;
            chrome.dither(if py - y < 1 { 0.8 } else { t }, px, py)
        });
    }
    let nx = (cxf + lay.nose - 8.0) as i32;
    for k in 0..4 {
        if kind != Kind::Car {
            c.rect(nx, (gy - 38.0) as i32 + k * 4, 6, 1, 0x0B0B10);
        }
    }
    if kind == Kind::Car {
        bel_air_trim(c, cxf, gy, st, &chrome);
    }

    if kind == Kind::Semi {
        semi_parts(c, cxf, gy, st, &chrome);
    }
    // Wheels.
    for &(wx, r) in &lay.wheels {
        wheel(
            c,
            cxf + wx,
            gy - r,
            r,
            &tyre,
            &chrome,
            st,
            extras & 4 != 0,
            if kind == Kind::Motorcycle { 0.74 } else { 0.62 },
            if kind == Kind::Motorcycle { 10 } else { 5 },
        );
        if kind == Kind::Car {
            whitewall(c, cxf + wx, gy - r, r, 0.62);
        }
    }

    // Lamps.
    lamp(
        c,
        cxf + lay.head.0,
        gy + lay.head.1,
        5.0,
        3.0,
        st.lamps,
        true,
    );
    lamp(
        c,
        cxf + lay.taillamp.0,
        gy + lay.taillamp.1,
        3.0,
        4.0,
        st.lamps,
        false,
    );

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
            if kind != Kind::Bus && kind != Kind::Semi {
                let ex = (cxf + lay.tail - 1.0) as i32;
                let ey = if kind == Kind::Car {
                    (gy - 13.0) as i32
                } else {
                    (gy - 8.0) as i32
                };
                c.rect(ex, ey, 4, 3, chrome.tone(1));
                c.rect(ex, ey, 4, 1, chrome.tone(3));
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

/// Each wheel of the kind: its middle, across from the vehicle's middle, and
/// its radius.
#[must_use]
pub fn wheels_of(kind: Kind) -> Vec<(f32, f32)> {
    layout(kind).wheels
}

/// Where the charge port will be, so the cable can be drawn first.
pub fn port_of(kind: Kind, cx: i32, ground: i32) -> (i32, i32) {
    let lay = layout(kind);
    (
        (cx as f32 + lay.port.0) as i32,
        (ground as f32 + lay.port.1) as i32,
    )
}

/// What makes the 18 wheeler read as a tractor pulling a trailer: the
/// trailer's ribs, underside and landing gear, the fifth wheel plate in the
/// gap, the air lines across it, the chassis rail, the sleeper window and
/// the tall grille.
fn semi_parts(c: &mut Canvas, cx: f32, gy: f32, st: &Style, chrome: &Ramp) {
    let ix = |v: f32| (cx + v) as i32;
    let iy = |v: f32| (gy + v) as i32;
    // Trailer ribs and a dark skirt along its lower edge.
    for k in 0..15 {
        let x = ix(-160.0 + k as f32 * 11.5);
        for y in iy(-104.0)..iy(-48.0) {
            c.tint(x, y, 0x000000, 0.14);
            c.tint(x + 1, y, 0xFFFFFF, 0.05);
        }
    }
    c.rect(ix(-170.0), iy(-47.0), 190, 9, shade(st.body, 0.5));
    c.rect(ix(-170.0), iy(-47.0), 190, 1, shade(st.body, 0.8));
    // The trailer's underside beam, and landing gear legs with a foot.
    c.rect(ix(-166.0), iy(-38.0), 182, 5, 0x14151B);
    c.rect(ix(-166.0), iy(-38.0), 182, 1, 0x3A3C46);
    for lx in [-50.0, -42.0] {
        c.rect(ix(lx), iy(-33.0), 3, 19, chrome.tone(1));
        c.rect(ix(lx), iy(-33.0), 1, 19, chrome.tone(3));
    }
    c.rect(ix(-54.0), iy(-15.0), 16, 3, chrome.tone(1));
    c.rect(ix(-54.0), iy(-15.0), 16, 1, chrome.tone(3));
    // Rear underride bar struts up to the trailer floor.
    for sx in [-170.0, -163.0] {
        c.rect(ix(sx), iy(-33.0), 2, 12, chrome.tone(1));
        c.rect(ix(sx), iy(-33.0), 1, 12, chrome.tone(3));
    }
    // Mudflaps behind the trailer wheels.
    c.rect(ix(-86.0), iy(-30.0), 3, 22, 0x0B0B10);
    // The tractor's chassis rail and the fifth wheel plate that carries the
    // trailer across the gap.
    c.rect(ix(-20.0), iy(-26.0), 163, 6, 0x14151B);
    c.rect(ix(-20.0), iy(-26.0), 163, 1, 0x3A3C46);
    c.rect(ix(-8.0), iy(-37.0), 38, 7, chrome.tone(1));
    c.rect(ix(-8.0), iy(-37.0), 38, 1, chrome.tone(4));
    c.rect(ix(4.0), iy(-41.0), 20, 4, chrome.tone(2));
    // Air lines hanging across the gap, one red and one blue.
    for (col, drop) in [(0xC03A2A, 7.0_f32), (0x2A6AC0, 11.0)] {
        let mut prev = (ix(20.0), iy(-92.0));
        for s in 1..=12 {
            let t = s as f32 / 12.0;
            let p = (
                ix(20.0 + 8.0 * t),
                iy(-92.0 + (t * std::f32::consts::PI).sin() * drop),
            );
            c.line(prev.0, prev.1, p.0, p.1, col, 1);
            prev = p;
        }
    }
    // Sleeper window and marker lights along the trailer top.
    c.rect(ix(32.0), iy(-102.0), 8, 14, 0x1A2230);
    c.rect(ix(32.0), iy(-102.0), 8, 1, st.glass_top);
    for k in 0..6 {
        c.rect(ix(-160.0 + k as f32 * 32.0), iy(-107.0), 3, 2, 0xFFA030);
    }
    // Tall grille on the hood.
    let (gx, gtop) = (ix(131.0), iy(-72.0));
    c.fill(gx, gtop, 11, 44, |x, y| {
        if y == gtop || y == gtop + 43 || x == gx || x == gx + 10 {
            chrome.tone(5)
        } else if (x - gx) % 2 == 0 {
            chrome.tone(3)
        } else {
            0x0B0B10
        }
    });
    // Front bumper and a headlamp bezel.
    c.rect(ix(130.0), iy(-24.0), 14, 6, chrome.tone(3));
    c.rect(ix(130.0), iy(-24.0), 14, 1, chrome.tone(6));
}

fn rack(c: &mut Canvas, lay: &Layout, cx: f32, gy: f32, chrome: &Ramp) {
    let (a, b, y) = lay.roof;
    let (xa, xb, yy) = (
        (cx + a + 6.0) as i32,
        (cx + b - 6.0) as i32,
        (gy + y) as i32,
    );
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

/// One wheel: a dark sidewall tyre with a lit edge, then a rim with a bright
/// lip, a dark dished face, spokes and a hub. `rim_k` is the rim's share of
/// the radius; `spokes` how many.
#[allow(clippy::too_many_arguments)]
fn wheel(
    c: &mut Canvas,
    cx: f32,
    cy: f32,
    r: f32,
    tyre: &Ramp,
    chrome: &Ramp,
    st: &Style,
    sensor: bool,
    rim_k: f32,
    spokes: i32,
) {
    let (ldx, ldy) = (st.light.dx, st.light.dy);
    // Tyre: flat tones. The outer tread is the darkest, the sidewall a
    // touch lighter on the side facing the light.
    c.ellipse(cx, cy, r, r, |x, y| {
        let nx = (x as f32 + 0.5 - cx) / r;
        let ny = (y as f32 + 0.5 - cy) / r;
        let rad = (nx * nx + ny * ny).sqrt();
        let lit = nx * ldx + ny * ldy;
        let t = if rad > 0.9 {
            0.05
        } else if rad > rim_k + 0.04 && rad < rim_k + 0.13 && lit > 0.2 {
            0.78
        } else {
            0.22 + lit * 0.12
        };
        Some(tyre.pick(t))
    });
    // The rim.
    let rr = r * rim_k;
    c.ellipse(cx, cy, rr, rr, |x, y| {
        let nx = (x as f32 + 0.5 - cx) / rr;
        let ny = (y as f32 + 0.5 - cy) / rr;
        let rad = (nx * nx + ny * ny).sqrt();
        let lit = nx * ldx + ny * ldy;
        let t = if rad > 0.8 {
            0.52 + lit * 0.34
        } else if rad > 0.28 {
            0.16 + lit * 0.07 + (1.0 - rad) * 0.1
        } else {
            0.4 - lit * 0.1
        };
        Some(chrome.pick(t))
    });
    // Spokes from the hub to the lip.
    let width = if rr >= 9.0 { 2 } else { 1 };
    for k in 0..spokes {
        let ang = k as f32 / spokes as f32 * std::f32::consts::TAU + 0.31;
        let (ex, ey) = (cx + ang.cos() * rr * 0.84, cy + ang.sin() * rr * 0.84);
        let lit = ang.cos() * ldx + ang.sin() * ldy;
        c.line(
            cx as i32,
            cy as i32,
            ex as i32,
            ey as i32,
            chrome.pick(0.5 + lit * 0.28),
            width,
        );
    }
    // Hub cap with a bright dot toward the light.
    c.disc(cx, cy, (rr * 0.26).max(1.5), chrome.tone(2));
    c.put(
        (cx - ldx * 0.8) as i32,
        (cy - ldy * 0.8) as i32,
        chrome.tone(6),
    );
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
        (
            Ramp::new(&[0x2A0508, 0x6A0A10, 0xC01820, 0xFF4A44, 0xFF9A88]),
            0xFF3A30,
        )
    };
    c.ellipse(x, y, rx, ry, |px, py| {
        let t = if on {
            0.55 + (1.0 - ((py as f32 - y) / ry).abs()) * 0.45
        } else {
            0.35
        };
        Some(ramp.dither(t - (px as f32 - x) * 0.02, px, py))
    });
    if on {
        c.glow(
            x,
            y,
            if front { 26.0 } else { 14.0 },
            glow,
            if front { 0.9 } else { 0.7 },
        );
        if front {
            // A short beam, dithered, thinning out.
            for dx in 4..40 {
                let spread = 2.0 + dx as f32 * 0.22;
                let fade = 1.0 - dx as f32 / 40.0;
                for dy in -(spread as i32)..=(spread as i32) {
                    let k = fade * 0.38 * (1.0 - (dy as f32 / spread).abs());
                    let q = (k * 4.0 + super::canvas::bayer(x as i32 + dx, y as i32 + dy) - 0.5)
                        .floor()
                        .max(0.0)
                        / 4.0;
                    if q > 0.0 {
                        c.tint(x as i32 + dx, y as i32 + dy, 0xFFE2A0, q.min(0.6));
                    }
                }
            }
        }
    }
}

/// A fender arc over a wheel: `from`..`to` in degrees (0 = right, 90 = down).
#[allow(clippy::too_many_arguments)]
fn fender(c: &mut Canvas, cx: f32, cy: f32, r: f32, from: f32, to: f32, col: Rgb, hi: Rgb) {
    let steps = 24;
    let mut prev: Option<(i32, i32)> = None;
    for i in 0..=steps {
        let a = (from + (to - from) * i as f32 / steps as f32).to_radians();
        let q = ((cx + a.cos() * r) as i32, (cy + a.sin() * r) as i32);
        if let Some(p) = prev {
            c.line(p.0, p.1, q.0, q.1, col, 2);
            c.line(p.0, p.1 - 1, q.0, q.1 - 1, hi, 1);
        }
        prev = Some(q);
    }
}

fn motorcycle(
    c: &mut Canvas,
    lay: &Layout,
    cx: i32,
    ground: i32,
    st: &Style,
    extras: u32,
) -> Drawn {
    let (cxf, gy) = (cx as f32, ground as f32);
    let chrome = Ramp::new(&CHROME);
    let tyre = Ramp::new(&TYRE);
    let body_ramp = Ramp::from_base(st.body);
    let dark = Ramp::new(&[0x07070A, 0x14141A, 0x22222A, 0x33333D, 0x4A4A56]);
    let (lsx, lsy) = st.light.step();
    let seed = c.seed;
    let p = |x: f32, y: f32| ((cxf + x) as i32, (gy + y) as i32);
    let rod = |c: &mut Canvas, a: P, b: P, col: Rgb, w: i32| {
        let (a, b) = (p(a.0, a.1), p(b.0, b.1));
        c.line(a.0, a.1, b.0, b.1, col, w);
    };

    // Wheels first; the frame and fork sit in front of their hubs.
    for &(wx, r) in &lay.wheels {
        wheel(
            c,
            cxf + wx,
            gy - r,
            r,
            &tyre,
            &chrome,
            st,
            extras & 4 != 0,
            0.74,
            10,
        );
    }
    let (rw, fw) = ((cxf - 44.0, gy - 19.0), (cxf + 44.0, gy - 19.0));
    fender(
        c,
        rw.0,
        rw.1,
        22.5,
        232.0,
        336.0,
        shade(st.body, 0.62),
        shade(st.body, 1.1),
    );
    fender(
        c,
        fw.0,
        fw.1,
        22.5,
        204.0,
        290.0,
        shade(st.body, 0.62),
        shade(st.body, 1.1),
    );

    // Frame: swingarm from the rear axle to the pivot, the rear frame up to
    // the seat, the backbone to the steering head, the downtube and cradle.
    rod(c, (-14.0, -27.0), (-44.0, -19.0), dark.tone(3), 4);
    rod(c, (-14.0, -28.0), (-44.0, -20.0), dark.tone(4), 1);
    rod(c, (-14.0, -48.0), (-14.0, -27.0), dark.tone(2), 4);
    rod(c, (-14.0, -48.0), (-44.0, -46.0), dark.tone(2), 3);
    rod(c, (31.0, -58.0), (-14.0, -48.0), dark.tone(2), 3);
    rod(c, (30.0, -56.0), (14.0, -24.0), dark.tone(2), 3);
    rod(c, (14.0, -24.0), (-14.0, -27.0), dark.tone(2), 3);
    // Rear shock, with its spring.
    rod(c, (-34.0, -45.0), (-24.0, -26.0), chrome.tone(1), 3);
    for k in 0..5 {
        let t = 0.15 + k as f32 * 0.16;
        let (sx, sy) = p(-34.0 + 10.0 * t, -45.0 + 19.0 * t);
        c.rect(sx - 2, sy, 5, 1, 0xC8A030);
    }

    // Engine block: cooling fins on the cylinder, a round clutch cover on
    // the crankcase, lit along its top edge.
    let eng = [
        (-2.0, -46.0),
        (18.0, -44.0),
        (22.0, -28.0),
        (20.0, -18.0),
        (-6.0, -20.0),
        (-10.0, -32.0),
    ];
    let em = mask_of(&[shift(&eng, cxf, gy)]);
    c.paint(&em, |x, y, m| {
        let mut t = 0.32 + (x as f32 - cxf) * 0.006 + (hash01(x / 2, y / 2, seed) - 0.5) * 0.1;
        if (y as f32) < gy - 31.0 {
            // Fins: alternate rows.
            t += if (y % 3) == 0 { 0.3 } else { -0.06 };
        }
        if m.depth(x, y, lsx, lsy, 3) <= 1 {
            t += 0.3;
        }
        Some(dark.dither(t, x, y))
    });
    let (ccx, ccy) = p(6.0, -25.0);
    c.disc(ccx as f32, ccy as f32, 6.5, dark.tone(1));
    c.disc(ccx as f32, ccy as f32, 5.5, chrome.tone(2));
    c.disc(ccx as f32 + 0.5, ccy as f32 + 0.5, 3.0, chrome.tone(1));
    c.put(ccx - 2, ccy - 3, chrome.tone(6));
    c.rect(cx - 10, ground - 20, 30, 2, dark.tone(1));

    // Exhaust: a pipe down from the cylinder and back under the engine to a
    // tapered muffler.
    let pipe = [
        (20.0, -42.0),
        (25.0, -32.0),
        (23.0, -22.0),
        (12.0, -17.0),
        (-20.0, -19.0),
        (-36.0, -26.0),
    ];
    for w in pipe.windows(2) {
        rod(c, w[0], w[1], chrome.tone(2), 4);
        rod(
            c,
            (w[0].0, w[0].1 - 1.0),
            (w[1].0, w[1].1 - 1.0),
            chrome.tone(5),
            1,
        );
    }
    let muff = [
        (-34.0, -31.0),
        (-64.0, -36.0),
        (-64.0, -29.0),
        (-34.0, -23.0),
    ];
    let mm = mask_of(&[shift(&muff, cxf, gy)]);
    c.paint(&mm, |_x, y, _| {
        let f = (y as f32 - (gy - 36.0)) / 13.0;
        Some(chrome.pick(0.88 - f * 0.7))
    });
    let (mx0, my0) = p(-64.0, -33.0);
    c.disc(mx0 as f32, my0 as f32, 3.2, 0x0B0B10);

    // Fork: two legs down from the head to the front axle, chrome sliders.
    rod(c, (32.0, -58.0), (44.0, -19.0), dark.tone(3), 4);
    rod(c, (33.5, -58.0), (45.5, -19.0), chrome.tone(5), 1);
    rod(c, (38.0, -40.0), (44.0, -19.0), chrome.tone(3), 4);
    let (ax, ay) = p(44.0, -19.0);
    c.disc(ax as f32, ay as f32, 2.4, chrome.tone(4));

    // Tank, painted: a rounded shape lit along its top.
    let tank = [
        (-6.0, -62.0),
        (12.0, -68.0),
        (26.0, -63.0),
        (31.0, -56.0),
        (16.0, -50.0),
        (-8.0, -52.0),
    ];
    let tm = mask_of(&[shift(&tank, cxf, gy)]);
    let (_, ty0, _, ty1) = bounds(&[shift(&tank, cxf, gy)]);
    c.paint(&tm, |x, y, m| {
        let f = (y as f32 - ty0) / (ty1 - ty0).max(1.0);
        let mut t = 0.88 - f * 0.62;
        let d = m.depth(x, y, lsx, lsy, 4);
        if d <= 1 {
            t += 0.34;
        } else if d <= 2 {
            t += 0.12;
        }
        Some(body_ramp.dither(t, x, y))
    });
    // Seat: dark leather, a bright top edge, and a tail cowl behind it.
    let seat = [
        (-46.0, -52.0),
        (-30.0, -54.0),
        (-8.0, -55.0),
        (-7.0, -50.0),
        (-28.0, -47.0),
        (-47.0, -48.0),
    ];
    let sm = mask_of(&[shift(&seat, cxf, gy)]);
    c.paint(&sm, |x, y, m| {
        let mut t = 0.38 - (y as f32 - (gy - 55.0)) * 0.02;
        if m.depth(x, y, lsx, lsy, 3) <= 1 {
            t += 0.34;
        }
        Some(dark.dither(t, x, y))
    });
    let cowl = [
        (-62.0, -50.0),
        (-46.0, -55.0),
        (-46.0, -45.0),
        (-58.0, -43.0),
    ];
    let cm = mask_of(&[shift(&cowl, cxf, gy)]);
    c.paint(&cm, |x, y, m| {
        let mut t = 0.7 - (y as f32 - (gy - 55.0)) * 0.04;
        if m.depth(x, y, lsx, lsy, 3) <= 1 {
            t += 0.3;
        }
        Some(body_ramp.dither(t, x, y))
    });

    // Handlebar: a stem, the bar back toward the rider, a grip, a mirror.
    rod(c, (31.0, -60.0), (28.0, -70.0), dark.tone(3), 3);
    rod(c, (28.0, -70.0), (14.0, -73.0), dark.tone(3), 3);
    rod(c, (15.0, -73.0), (9.0, -73.0), 0x0B0B10, 4);
    rod(c, (24.0, -72.0), (20.0, -82.0), dark.tone(3), 1);
    let (mx, my) = p(20.0, -84.0);
    c.disc(mx as f32, my as f32, 3.0, chrome.tone(4));
    c.put(mx - 1, my - 1, chrome.tone(6));

    // Headlight, windscreen, taillamp.
    rod(c, (32.0, -56.0), (37.0, -52.0), dark.tone(3), 2);
    let glass_ramp = Ramp::new(&[
        shade(st.glass_top, 0.4),
        st.glass_top,
        mix(st.glass_top, st.glass_low, 0.6),
        st.glass_low,
    ]);
    let gm = mask_of(&[shift(&lay.glass[0], cxf, gy)]);
    c.paint(&gm, |x, y, _| {
        Some(glass_ramp.dither(((y as f32 - gy + 66.0) / 10.0).clamp(0.0, 1.0), x, y))
    });
    lamp(
        c,
        cxf + lay.head.0,
        gy + lay.head.1,
        6.0,
        5.5,
        st.lamps,
        true,
    );
    lamp(
        c,
        cxf + lay.taillamp.0,
        gy + lay.taillamp.1,
        3.0,
        3.0,
        st.lamps,
        false,
    );
    // A footpeg.
    c.rect(cx - 6, ground - 18, 9, 2, chrome.tone(3));

    // Top case (roof rack pick) and a rear hitch bar.
    if extras & 1 != 0 {
        let (tx, ty) = p(-62.0, -72.0);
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
        c.rect(tx + 12, ty + 18, 3, 8, chrome.tone(2));
    }
    if extras & 2 != 0 {
        let (tx, ty) = p(-72.0, -22.0);
        c.rect(tx, ty, 14, 3, chrome.tone(3));
        c.disc(tx as f32 + 2.0, ty as f32 - 1.0, 3.0, chrome.tone(5));
    }

    Drawn {
        left: cx - 66,
        right: cx + 66,
        top: ground - 90,
        bottom: ground,
        port: (cx - 10, ground - 48),
    }
}

/// The 1950s Chevrolet Bel Air's chrome: the side spear that dips between
/// the wheels, the bullet bumper guards and the wraparound windshield (its
/// pillar leans forward at the cowl and sweeps back to a short header).
fn bel_air_trim(c: &mut Canvas, cx: f32, gy: f32, st: &Style, chrome: &Ramp) {
    let ix = |v: f32| (cx + v) as i32;
    let iy = |v: f32| (gy + v) as i32;
    // The side spear: along the shoulder, down between the wheels, back up.
    let spear: [(f32, f32); 6] = [
        (74.0, -30.0),
        (40.0, -30.0),
        (30.0, -23.0),
        (-28.0, -23.0),
        (-38.0, -31.0),
        (-79.0, -31.0),
    ];
    for w in spear.windows(2) {
        c.line(
            ix(w[0].0),
            iy(w[0].1),
            ix(w[1].0),
            iy(w[1].1),
            chrome.tone(2),
            2,
        );
        c.line(
            ix(w[0].0),
            iy(w[0].1) - 1,
            ix(w[1].0),
            iy(w[1].1) - 1,
            chrome.tone(5),
            1,
        );
    }
    // Bullet guard on the front bumper.
    c.disc(cx + 74.0, gy - 17.5, 2.4, chrome.tone(4));
    c.put(ix(74.0) - 1, iy(-18.0), chrome.tone(6));
    // Rear: a plain chrome bumper bar with a red tail light above it.
    c.rect(ix(-82.0), iy(-19.0), 10, 3, chrome.tone(2));
    c.rect(ix(-82.0), iy(-19.0), 10, 1, chrome.tone(5));
    c.rect(ix(-82.0), iy(-17.0), 10, 1, chrome.tone(0));
    c.rect(ix(-81.0), iy(-26.0), 3, 6, 0x8A0A12);
    c.rect(ix(-81.0), iy(-26.0), 2, 5, 0xE01824);
    c.put(ix(-81.0), iy(-26.0), 0xFF8A80);
    // The windshield: a pale blue-tinted glass pane that curves round the
    // front corner, inside a thin chrome frame.
    let sky = mix(st.glass_top, 0xD8EAF8, 0.55);
    let glass = [
        (31.0, -37.0),
        (26.0, -44.0),
        (14.0, -53.0),
        (9.0, -53.0),
        (12.0, -46.0),
        (19.0, -40.0),
        (24.0, -37.0),
    ];
    let pts: Vec<(f32, f32)> = glass.iter().map(|p| (cx + p.0, gy + p.1)).collect();
    c.poly(&pts, |_, y| {
        let k = ((y as f32 - gy + 53.0) / 16.0).clamp(0.0, 1.0);
        Some(mix(0xDCEEFF, 0x9CC4E8, k))
    });
    c.line(ix(27.0), iy(-39.0), ix(15.0), iy(-50.0), 0xF4FAFF, 1);
    c.line(ix(24.0), iy(-37.0), ix(19.0), iy(-40.0), chrome.tone(4), 1);
    c.line(ix(19.0), iy(-40.0), ix(12.0), iy(-46.0), chrome.tone(3), 1);
    c.line(ix(12.0), iy(-46.0), ix(9.0), iy(-53.0), chrome.tone(3), 1);
    c.line(ix(31.0), iy(-37.0), ix(26.0), iy(-44.0), chrome.tone(3), 2);
    c.line(ix(26.0), iy(-44.0), ix(14.0), iy(-53.0), chrome.tone(3), 2);
    c.line(ix(24.0), iy(-43.0), ix(13.0), iy(-52.0), sky, 1);
    c.line(ix(14.0), iy(-54.0), ix(9.0), iy(-54.0), chrome.tone(5), 1);
    c.line(ix(15.0), iy(-53.0), ix(10.0), iy(-53.0), chrome.tone(2), 1);
    c.put(ix(30.0), iy(-38.0), chrome.tone(6));
}

/// White sidewalls: a cream ring between the rim and the tread.
fn whitewall(c: &mut Canvas, cx: f32, cy: f32, r: f32, rim_k: f32) {
    c.ellipse(cx, cy, r * 0.88, r * 0.88, |x, y| {
        let nx = (x as f32 + 0.5 - cx) / r;
        let ny = (y as f32 + 0.5 - cy) / r;
        let rad = (nx * nx + ny * ny).sqrt();
        if rad < rim_k + 0.1 {
            return None;
        }
        Some(mix(
            0xF6F2E6,
            0xB4AC9E,
            (ny * 0.5 + 0.5).clamp(0.0, 1.0) * 0.6,
        ))
    });
}
