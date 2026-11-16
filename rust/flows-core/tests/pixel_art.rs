// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! The walkthrough's pixel scenes (A2): each is a full opaque 480 by 270
//! picture, one seed gives one picture, and every garage pick changes it.

use flows_core::pixel_art::canvas::{H, W};
use flows_core::pixel_art::{render, Picks, BEACH, CLIFF_ROAD, COTTAGE, GARAGE};

const N: usize = (W * H) as usize;
const SCENES: [u32; 4] = [CLIFF_ROAD, BEACH, GARAGE, COTTAGE];

fn picks(shape: i32, colour: i32, fuel: i32, extras: u32) -> Picks {
    Picks {
        shape,
        colour,
        fuel,
        extras,
    }
}

fn differing(a: &[u32], b: &[u32]) -> usize {
    a.iter().zip(b).filter(|(x, y)| x != y).count()
}

#[test]
fn every_scene_is_a_full_opaque_picture_plus_the_car_row() {
    let p = picks(0, -1, 0, 0);
    for s in SCENES {
        let out = render(s, 7, &p);
        assert_eq!(out.len(), N + 1, "scene {s}");
        assert!(
            out[..N].iter().all(|w| w >> 24 == 0xFF),
            "scene {s} has a see-through pixel"
        );
        let row = out[N] as i32;
        assert!((0..H).contains(&row), "scene {s} car row {row}");
        if s == GARAGE || s == CLIFF_ROAD {
            assert!(row > H / 2, "scene {s} car row {row}");
        } else if s == BEACH {
            // Owner decision "Move the people up": the beach reports the couple's
            // lowest row so the walkthrough card never covers them.
            assert!(
                (H / 4..H * 2 / 3).contains(&row),
                "scene {s} people row {row}"
            );
        } else {
            assert_eq!(row, 0);
        }
    }
}

#[test]
fn one_seed_gives_one_picture_and_other_seeds_differ() {
    let p = picks(1, 0x22AA55, 2, 3);
    for s in SCENES {
        assert_eq!(render(s, 11, &p), render(s, 11, &p), "scene {s}");
        let diff = differing(&render(s, 11, &p), &render(s, 12, &p));
        assert!(diff > 300, "scene {s}: seeds differ in only {diff} pixels");
    }
}

#[test]
fn scenes_differ_from_each_other() {
    let p = picks(0, -1, 0, 0);
    for (a, &first) in SCENES.iter().enumerate() {
        for (b, &second) in SCENES.iter().enumerate().skip(a + 1) {
            let d = differing(&render(first, 3, &p)[..N], &render(second, 3, &p)[..N]);
            assert!(d > N / 4, "scenes {a} and {b} look alike ({d})");
        }
    }
}

#[test]
fn every_garage_pick_changes_the_picture() {
    let base = picks(0, 0x3B6FD0, 0, 0);
    let b = render(GARAGE, 5, &base);
    let shapes: Vec<Vec<u32>> = (0..8)
        .map(|s| render(GARAGE, 5, &picks(s, 0x3B6FD0, 0, 0)))
        .collect();
    for i in 0..8 {
        for j in i + 1..8 {
            assert!(
                differing(&shapes[i], &shapes[j]) > 400,
                "shapes {i} and {j} look alike"
            );
        }
    }
    assert!(differing(&b, &render(GARAGE, 5, &picks(0, 0xD03B3B, 0, 0))) > 1500);
    assert!(differing(&b, &render(GARAGE, 5, &picks(0, 0x3B6FD0, 2, 0))) > 150);
    for bit in [1, 2, 4] {
        assert!(
            differing(&b, &render(GARAGE, 5, &picks(0, 0x3B6FD0, 0, bit))) > 20,
            "extra {bit}"
        );
    }
}

#[test]
fn the_picked_colour_is_on_the_body() {
    let reddish = |out: &[u32]| {
        out[..N]
            .iter()
            .filter(|w| {
                let (r, g, b) = ((**w >> 16) & 0xFF, (**w >> 8) & 0xFF, **w & 0xFF);
                r > 140 && r > g * 2 && r > b * 2
            })
            .count()
    };
    let red = reddish(&render(GARAGE, 5, &picks(1, 0xD01818, 0, 0)));
    let blue = reddish(&render(GARAGE, 5, &picks(1, 0x1830D0, 0, 0)));
    assert!(red > blue + 800, "red {red} vs blue {blue}");
}

#[test]
fn a_charger_shows_for_electric_only() {
    // The charger's status light is a colour nothing else in the garage uses.
    let green = |out: &[u32]| {
        out[..N]
            .iter()
            .filter(|w| (**w & 0xFF_FFFF) == 0x3A_E08A)
            .count()
    };
    assert!(green(&render(GARAGE, 5, &picks(0, -1, 2, 0))) > 20);
    assert_eq!(green(&render(GARAGE, 5, &picks(0, -1, 0, 0))), 0);
    assert_eq!(green(&render(GARAGE, 5, &picks(0, -1, 1, 0))), 0);
}

#[test]
fn odd_numbers_are_the_unanswered_picks_and_never_panic() {
    for shape in [-1, 8, 99, i32::MAX] {
        for fuel in [-1, 3, 77] {
            let out = render(GARAGE, 1, &picks(shape, -1, fuel, 255));
            assert_eq!(out.len(), N + 1);
        }
    }
    assert_eq!(render(99, 1, &picks(-1, -1, -1, 0)).len(), N + 1);
    let none = Picks::from_slots(&[]);
    assert_eq!(
        (none.shape, none.colour, none.fuel, none.extras),
        (-1, -1, -1, 0)
    );
    let odd = Picks::from_slots(&[f64::NAN, f64::INFINITY, -9.0, 1e9]);
    assert_eq!((odd.shape, odd.fuel, odd.extras), (-1, -1, 255));
}

/// `PIXEL_DUMP=<dir> cargo test --test pixel_art -- --ignored` writes each
/// scene as a PNG so a person can look at it.
#[test]
#[ignore = "writes pictures for a look; needs PIXEL_DUMP"]
fn dump_pngs_for_a_look() {
    let Ok(dir) = std::env::var("PIXEL_DUMP") else {
        return;
    };
    let mut jobs: Vec<(String, u32, Picks)> = vec![
        ("cliff".into(), CLIFF_ROAD, picks(0, -1, 0, 0)),
        ("beach".into(), BEACH, picks(0, -1, 0, 0)),
        ("cottage".into(), COTTAGE, picks(0, -1, 0, 0)),
    ];
    let names = ["car", "suv", "pickup", "van", "box", "semi", "moto", "bus"];
    for (i, n) in names.iter().enumerate() {
        let fuel = if i % 2 == 0 { 2 } else { 0 };
        let colour = [0xD03B3B, 0x3B6FD0, 0x2FA05A, 0xE0B020][i % 4];
        jobs.push((
            format!("garage_{n}"),
            GARAGE,
            picks(i as i32, colour, fuel, (i % 4) as u32 | 4),
        ));
    }
    for (name, scene, p) in jobs {
        let out = render(scene, 1, &p);
        std::fs::write(format!("{dir}/{name}.png"), png(&out[..N])).unwrap();
    }
}

fn crc(bytes: &[u8]) -> u32 {
    let mut c = 0xFFFF_FFFFu32;
    for b in bytes {
        c ^= u32::from(*b);
        for _ in 0..8 {
            c = if c & 1 == 1 {
                0xEDB8_8320 ^ (c >> 1)
            } else {
                c >> 1
            };
        }
    }
    !c
}

fn chunk(out: &mut Vec<u8>, kind: &[u8; 4], data: &[u8]) {
    out.extend((data.len() as u32).to_be_bytes());
    let mut body = kind.to_vec();
    body.extend(data);
    out.extend(&body);
    out.extend(crc(&body).to_be_bytes());
}

/// A PNG at 3x, with stored deflate blocks.
fn png(px: &[u32]) -> Vec<u8> {
    let k = 3usize;
    let (w, h) = (W as usize * k, H as usize * k);
    let mut raw = Vec::with_capacity((w * 3 + 1) * h);
    for y in 0..h {
        raw.push(0);
        for x in 0..w {
            let v = px[(y / k) * W as usize + x / k];
            raw.extend([(v >> 16) as u8, (v >> 8) as u8, v as u8]);
        }
    }
    let mut z = vec![0x78, 0x01];
    let mut parts = raw.chunks(65_535).peekable();
    while let Some(c) = parts.next() {
        z.push(u8::from(parts.peek().is_none()));
        z.extend((c.len() as u16).to_le_bytes());
        z.extend((!(c.len() as u16)).to_le_bytes());
        z.extend(c);
    }
    let (mut a, mut b) = (1u32, 0u32);
    for v in &raw {
        a = (a + u32::from(*v)) % 65_521;
        b = (b + a) % 65_521;
    }
    z.extend(((b << 16) | a).to_be_bytes());
    let mut out = vec![0x89, b'P', b'N', b'G', 0x0D, 0x0A, 0x1A, 0x0A];
    let mut head = Vec::new();
    head.extend((w as u32).to_be_bytes());
    head.extend((h as u32).to_be_bytes());
    head.extend([8, 2, 0, 0, 0]);
    chunk(&mut out, b"IHDR", &head);
    chunk(&mut out, b"IDAT", &z);
    chunk(&mut out, b"IEND", &[]);
    out
}

/// Share of 4x4 windows that are a perfect two-colour checker (every pixel
/// differs from its left and upper neighbour inside the window).
fn checker_share(out: &[u32]) -> f32 {
    let at = |x: i32, y: i32| out[(y * W + x) as usize];
    // Colours closer than this are the same tone (smooth tints differ by a few levels).
    let same = |a: u32, b: u32| {
        (0..3).all(|k| ((a >> (8 * k)) & 0xFF).abs_diff((b >> (8 * k)) & 0xFF) < 10)
    };
    let (mut hits, mut total) = (0u32, 0u32);
    for y in (0..H - 4).step_by(2) {
        for x in (0..W - 4).step_by(2) {
            total += 1;
            let mut all = true;
            for dy in 0..4 {
                for dx in 0..4 {
                    if (dx > 0 && same(at(x + dx, y + dy), at(x + dx - 1, y + dy)))
                        || (dy > 0 && same(at(x + dx, y + dy), at(x + dx, y + dy - 1)))
                    {
                        all = false;
                    }
                }
            }
            hits += u32::from(all);
        }
    }
    hits as f32 / total as f32
}

#[test]
fn no_scene_is_covered_in_a_fifty_percent_checker() {
    for s in SCENES {
        for shape in [0, 5, 6] {
            let share = checker_share(&render(s, 7, &picks(shape, -1, 0, 0))[..N]);
            assert!(share < 0.01, "scene {s} shape {shape}: {share} of windows are a pure checker (only the thin band where two tones meet may be)");
        }
    }
}

// ---- Loops: every scene moves and closes its 5 second loop. ----

use flows_core::pixel_art::{render_frame, FRAMES};

#[test]
fn a_loop_is_five_seconds_at_24_frames_and_closes_for_every_scene() {
    // Owner, 2026-11-13: the scenes run at 24 frames a second (was 6), still a
    // 5 second loop.
    assert_eq!(FRAMES, 120);
    let p = picks(0, -1, 0, 0);
    for s in SCENES {
        for f in [0, 7, 60, 119] {
            assert_eq!(
                render_frame(s, 3, &p, f),
                render_frame(s, 3, &p, f + FRAMES),
                "scene {s} frame {f}"
            );
        }
        assert_eq!(render(s, 3, &p), render_frame(s, 3, &p, 0));
    }
}

#[test]
fn every_scene_moves_between_the_start_and_the_middle_of_the_loop() {
    let p = picks(0, -1, 0, 0);
    for s in SCENES {
        let d = differing(
            &render_frame(s, 3, &p, 0)[..N],
            &render_frame(s, 3, &p, FRAMES / 2)[..N],
        );
        assert!(d > 200, "scene {s}: only {d} pixels move");
    }
}

#[test]
fn the_default_garage_car_is_a_red_convertible() {
    let reddish = |out: &[u32]| {
        out[..N]
            .iter()
            .filter(|w| {
                let (r, g, b) = ((**w >> 16) & 0xFF, (**w >> 8) & 0xFF, **w & 0xFF);
                r > 140 && r > g * 2 && r > b * 2
            })
            .count()
    };
    let n = reddish(&render(GARAGE, 5, &picks(-1, -1, -1, 0)));
    assert!(n > 300, "only {n} red body pixels in the default garage");
}

#[test]
fn the_cliff_road_lines_are_white() {
    let out = render(CLIFF_ROAD, 5, &picks(0, -1, 0, 0));
    let (mut white, mut off) = (0, 0);
    for y in 200..243 {
        for x in 0..120 {
            let w = out[(y * W + x) as usize];
            let (r, g, b) = ((w >> 16) & 0xFF, (w >> 8) & 0xFF, w & 0xFF);
            if r > 200 {
                if b > 170 && g > 170 {
                    white += 1;
                } else {
                    off += 1;
                }
            }
        }
    }
    assert!(white >= 20, "only {white} white line pixels");
    assert_eq!(
        off, 0,
        "{off} bright road pixels are not white (yellow lines?)"
    );
}

/// `PIXEL_DUMP=<dir> cargo test --test pixel_art -- --include-ignored` also
/// writes four frames of every scene (three times the size).
#[test]
#[ignore = "writes pictures for a look; needs PIXEL_DUMP"]
fn dump_loop_frames_for_a_look() {
    let Ok(dir) = std::env::var("PIXEL_DUMP") else {
        return;
    };
    for (name, s) in [
        ("cliff", CLIFF_ROAD),
        ("beach", BEACH),
        ("garage", GARAGE),
        ("cottage", COTTAGE),
    ] {
        for f in [0u32, 40, 60, 80] {
            let out = render_frame(s, 1, &picks(-1, -1, -1, 0), f);
            std::fs::write(format!("{dir}/{name}_f{f}.png"), png(&out[..N])).unwrap();
        }
    }
}

#[test]
#[ignore = "timing probe: run with --release --include-ignored --nocapture"]
fn time_one_loop_per_scene() {
    for scene in 0..4u32 {
        let t = std::time::Instant::now();
        for f in 0..FRAMES {
            let _ = render_frame(scene, 7, &picks(-1, -1, -1, 0), f);
        }
        let per = t.elapsed().as_secs_f64() * 1000.0 / f64::from(FRAMES);
        println!("scene {scene}: {per:.2} ms per frame");
    }
}

/// The vehicle alone, for the painted garage: see-through round the vehicle,
/// solid on it, its facts inside the picture, and the 18 wheeler without its
/// trailer (owner, 2026-11-14: "18-wheeler cab only").
#[test]
fn the_vehicle_layer_is_the_vehicle_alone_and_the_semi_is_its_cab() {
    use flows_core::pixel_art::{vehicle_layer, LAYER_FACTS, VEHICLE_LAYER};
    let mut widths = Vec::new();
    for shape in 0..8 {
        let p = picks(shape, 0x2E9E4A, 0, 0);
        let out = vehicle_layer(7, &p);
        assert_eq!(out.len(), N + LAYER_FACTS, "shape {shape}");
        assert_eq!(
            out,
            render_frame(VEHICLE_LAYER, 7, &p, 0),
            "shape {shape}: the scene number gives the layer"
        );
        let f = &out[N..];
        let (left, right, top, ground) = (f[0] as i32, f[1] as i32, f[2] as i32, f[3] as i32);
        assert!(
            0 <= left && left < right && right < W,
            "shape {shape} sides {left}..{right}"
        );
        assert!(
            0 <= top && top < ground && ground < H,
            "shape {shape} top {top} ground {ground}"
        );
        assert!(
            (left..=right).contains(&(f[4] as i32)) && (left..=right).contains(&(f[6] as i32)),
            "shape {shape} wheels"
        );
        assert!(f[6] <= f[4] && f[5] > 4, "shape {shape} wheels");
        // The corners are see-through and the middle of the body is solid.
        assert_eq!(out[0] >> 24, 0, "shape {shape}");
        assert_eq!(out[N - 1] >> 24, 0, "shape {shape}");
        let solid = out[..N].iter().filter(|w| *w >> 24 == 0xFF).count();
        let clear = out[..N].iter().filter(|w| *w >> 24 == 0).count();
        assert!(
            solid > 1500 && clear > N / 2,
            "shape {shape}: {solid} solid, {clear} clear"
        );
        // No colour is brighter than its cover allows (it is multiplied in).
        assert!(
            out[..N].iter().all(|w| {
                let a = w >> 24;
                [0, 8, 16].iter().all(|s| (w >> s) & 0xFF <= a)
            }),
            "shape {shape}"
        );
        widths.push(right - left);
    }
    // The cab alone is far shorter than the bus, which the whole rig is not.
    assert!(
        widths[5] < 190,
        "semi layer is {} wide: the trailer is still there",
        widths[5]
    );
    assert!(
        widths[5] < widths[7],
        "semi {} bus {}",
        widths[5],
        widths[7]
    );
}
