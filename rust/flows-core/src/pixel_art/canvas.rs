// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! The pixel canvas and its tools: tone ramps, ordered dithering, value
//! noise, shape masks with lit-edge depth. Every picture is built from these.

/// The picture size, one real pixel per pixel.
pub const W: i32 = 480;
pub const H: i32 = 270;

/// A colour as 0xRRGGBB.
pub type Rgb = u32;

#[must_use]
pub fn parts(c: Rgb) -> (f32, f32, f32) {
    (
        ((c >> 16) & 0xFF) as f32,
        ((c >> 8) & 0xFF) as f32,
        (c & 0xFF) as f32,
    )
}

#[must_use]
pub fn from_parts(r: f32, g: f32, b: f32) -> Rgb {
    let q = |v: f32| (v.clamp(0.0, 255.0) + 0.5) as u32;
    (q(r) << 16) | (q(g) << 8) | q(b)
}

/// Linear blend from `a` (t = 0) to `b` (t = 1).
#[must_use]
pub fn mix(a: Rgb, b: Rgb, t: f32) -> Rgb {
    let (ar, ag, ab) = parts(a);
    let (br, bg, bb) = parts(b);
    let t = t.clamp(0.0, 1.0);
    from_parts(ar + (br - ar) * t, ag + (bg - ag) * t, ab + (bb - ab) * t)
}

/// Multiplies the brightness.
#[must_use]
pub fn shade(a: Rgb, k: f32) -> Rgb {
    let (r, g, b) = parts(a);
    from_parts(r * k, g * k, b * k)
}

/// Ordered 4x4 Bayer thresholds, 0..1.
const BAYER: [[f32; 4]; 4] = [
    [0.0, 8.0, 2.0, 10.0],
    [12.0, 4.0, 14.0, 6.0],
    [3.0, 11.0, 1.0, 9.0],
    [15.0, 7.0, 13.0, 5.0],
];

/// How much of each ramp step is dithered (the rest is flat tone).
const DITHER_BAND: f32 = 0.34;

#[must_use]
pub fn bayer(x: i32, y: i32) -> f32 {
    (BAYER[(y & 3) as usize][(x & 3) as usize] + 0.5) / 16.0
}

/// A material's tones, dark to light (five to eight of them).
#[derive(Clone, Debug)]
pub struct Ramp {
    tones: Vec<Rgb>,
}

impl Ramp {
    #[must_use]
    pub fn new(tones: &[Rgb]) -> Self {
        Self {
            tones: tones.to_vec(),
        }
    }

    /// Seven tones from one base colour: shadows lean cool and deep, lights
    /// lean warm and pale.
    #[must_use]
    pub fn from_base(base: Rgb) -> Self {
        let cool = 0x1A1830;
        let warm = 0xFFF0D0;
        Self::new(&[
            mix(base, cool, 0.78),
            mix(base, cool, 0.55),
            mix(base, cool, 0.28),
            base,
            mix(base, warm, 0.22),
            mix(base, warm, 0.46),
            mix(base, warm, 0.78),
        ])
    }

    #[must_use]
    pub fn len(&self) -> usize {
        self.tones.len()
    }

    #[must_use]
    pub fn is_empty(&self) -> bool {
        self.tones.is_empty()
    }

    /// The nearest tone for `t` in 0..1 (no dithering).
    #[must_use]
    pub fn pick(&self, t: f32) -> Rgb {
        let n = self.tones.len();
        let i = (t.clamp(0.0, 1.0) * (n - 1) as f32 + 0.5) as usize;
        self.tones[i.min(n - 1)]
    }

    /// `t` in 0..1 as flat tones, with Bayer dithering only in the narrow
    /// band where two tones meet (the middle `DITHER_BAND` of each step), so
    /// big areas stay clean and the checker shows only along tone edges.
    #[must_use]
    pub fn dither(&self, t: f32, x: i32, y: i32) -> Rgb {
        let n = self.tones.len();
        let s = t.clamp(0.0, 1.0) * (n - 1) as f32;
        let lo = s.floor();
        let q = ((s - lo - 0.5) / DITHER_BAND + 0.5).clamp(0.0, 1.0);
        let i = lo as usize + usize::from(q > bayer(x, y));
        self.tones[i.min(n - 1)]
    }

    #[must_use]
    pub fn tone(&self, i: usize) -> Rgb {
        self.tones[i.min(self.tones.len() - 1)]
    }
}

// --- noise ---------------------------------------------------------------

#[must_use]
pub fn hash(x: i32, y: i32, seed: u32) -> u32 {
    let mut h = (x as u32).wrapping_mul(0x85EB_CA6B)
        ^ (y as u32).wrapping_mul(0xC2B2_AE35)
        ^ seed.wrapping_mul(0x27D4_EB2F);
    h ^= h >> 15;
    h = h.wrapping_mul(0x2C1B_3C6D);
    h ^= h >> 12;
    h = h.wrapping_mul(0x297A_2D39);
    h ^ (h >> 15)
}

#[must_use]
pub fn hash01(x: i32, y: i32, seed: u32) -> f32 {
    (hash(x, y, seed) & 0xFFFF) as f32 / 65535.0
}

fn smooth(t: f32) -> f32 {
    t * t * (3.0 - 2.0 * t)
}

/// Value noise, 0..1, lattice spacing 1.
#[must_use]
pub fn vnoise(x: f32, y: f32, seed: u32) -> f32 {
    let (xi, yi) = (x.floor(), y.floor());
    let (fx, fy) = (smooth(x - xi), smooth(y - yi));
    let (xi, yi) = (xi as i32, yi as i32);
    let a = hash01(xi, yi, seed);
    let b = hash01(xi + 1, yi, seed);
    let c = hash01(xi, yi + 1, seed);
    let d = hash01(xi + 1, yi + 1, seed);
    let top = a + (b - a) * fx;
    let bot = c + (d - c) * fx;
    top + (bot - top) * fy
}

/// Layered value noise, 0..1.
#[must_use]
pub fn fbm(x: f32, y: f32, seed: u32, octaves: u32) -> f32 {
    let (mut sum, mut amp, mut freq, mut norm) = (0.0, 0.5, 1.0, 0.0);
    for o in 0..octaves {
        sum += amp * vnoise(x * freq, y * freq, seed.wrapping_add(o * 101));
        norm += amp;
        amp *= 0.5;
        freq *= 2.0;
    }
    sum / norm
}

/// A tiny seeded generator.
pub struct Rng(pub u64);

impl Rng {
    pub fn next_u32(&mut self) -> u32 {
        self.0 ^= self.0 << 13;
        self.0 ^= self.0 >> 7;
        self.0 ^= self.0 << 17;
        (self.0 >> 16) as u32
    }

    pub fn unit(&mut self) -> f32 {
        (self.next_u32() & 0xFFFF) as f32 / 65535.0
    }

    pub fn range(&mut self, lo: f32, hi: f32) -> f32 {
        lo + self.unit() * (hi - lo)
    }
}

// --- masks ---------------------------------------------------------------

/// A shape as a bitmap over its own bounding box, with the depth of any
/// pixel below the edge that faces the light.
pub struct Mask {
    pub x0: i32,
    pub y0: i32,
    pub w: i32,
    pub h: i32,
    bits: Vec<bool>,
}

impl Mask {
    #[must_use]
    pub fn new(x0: i32, y0: i32, w: i32, h: i32) -> Self {
        let (w, h) = (w.max(1), h.max(1));
        Self {
            x0,
            y0,
            w,
            h,
            bits: vec![false; (w * h) as usize],
        }
    }

    #[must_use]
    pub fn inside(&self, x: i32, y: i32) -> bool {
        let (lx, ly) = (x - self.x0, y - self.y0);
        lx >= 0 && ly >= 0 && lx < self.w && ly < self.h && self.bits[(ly * self.w + lx) as usize]
    }

    pub fn set(&mut self, x: i32, y: i32, on: bool) {
        let (lx, ly) = (x - self.x0, y - self.y0);
        if lx >= 0 && ly >= 0 && lx < self.w && ly < self.h {
            self.bits[(ly * self.w + lx) as usize] = on;
        }
    }

    /// Adds a polygon (even-odd fill).
    pub fn add_poly(&mut self, pts: &[(f32, f32)]) {
        scan_poly(pts, |x, y| self.set(x, y, true));
    }

    pub fn add_ellipse(&mut self, cx: f32, cy: f32, rx: f32, ry: f32) {
        scan_ellipse(cx, cy, rx, ry, |x, y| self.set(x, y, true));
    }

    pub fn add_rect(&mut self, x: i32, y: i32, w: i32, h: i32) {
        for yy in y..y + h {
            for xx in x..x + w {
                self.set(xx, yy, true);
            }
        }
    }

    pub fn cut_ellipse(&mut self, cx: f32, cy: f32, rx: f32, ry: f32) {
        scan_ellipse(cx, cy, rx, ry, |x, y| self.set(x, y, false));
    }

    pub fn cut_poly(&mut self, pts: &[(f32, f32)]) {
        scan_poly(pts, |x, y| self.set(x, y, false));
    }

    /// Steps from (`x`, `y`) along (`dx`, `dy`) until leaving the shape: 1
    /// means the next pixel toward the light is outside (the lit rim).
    /// Capped at `cap`.
    #[must_use]
    pub fn depth(&self, x: i32, y: i32, dx: i32, dy: i32, cap: i32) -> i32 {
        let mut d = 1;
        while d < cap && self.inside(x + dx * d, y + dy * d) {
            d += 1;
        }
        d
    }
}

fn scan_poly(pts: &[(f32, f32)], mut f: impl FnMut(i32, i32)) {
    if pts.len() < 3 {
        return;
    }
    let (mut lo, mut hi) = (f32::MAX, f32::MIN);
    for p in pts {
        lo = lo.min(p.1);
        hi = hi.max(p.1);
    }
    let y0 = (lo.floor() as i32).max(0);
    let y1 = (hi.ceil() as i32).min(H - 1);
    let mut xs: Vec<f32> = Vec::new();
    for y in y0..=y1 {
        let cy = y as f32 + 0.5;
        xs.clear();
        for i in 0..pts.len() {
            let (a, b) = (pts[i], pts[(i + 1) % pts.len()]);
            if (a.1 <= cy && b.1 > cy) || (b.1 <= cy && a.1 > cy) {
                xs.push(a.0 + (cy - a.1) / (b.1 - a.1) * (b.0 - a.0));
            }
        }
        xs.sort_by(f32::total_cmp);
        for pair in xs.chunks(2) {
            if pair.len() == 2 {
                let xa = (pair[0] - 0.5).ceil() as i32;
                let xb = (pair[1] - 0.5).floor() as i32;
                for x in xa.max(0)..=xb.min(W - 1) {
                    f(x, y);
                }
            }
        }
    }
}

fn scan_ellipse(cx: f32, cy: f32, rx: f32, ry: f32, mut f: impl FnMut(i32, i32)) {
    if rx <= 0.0 || ry <= 0.0 {
        return;
    }
    let y0 = ((cy - ry).floor() as i32).max(0);
    let y1 = ((cy + ry).ceil() as i32).min(H - 1);
    for y in y0..=y1 {
        let dy = (y as f32 + 0.5 - cy) / ry;
        let d2 = 1.0 - dy * dy;
        if d2 < 0.0 {
            continue;
        }
        let half = d2.sqrt() * rx;
        let xa = (cx - half - 0.5).ceil() as i32;
        let xb = (cx + half - 0.5).floor() as i32;
        for x in xa.max(0)..=xb.min(W - 1) {
            f(x, y);
        }
    }
}

/// The picture being drawn: 0xFFRRGGBB per pixel.
pub struct Canvas {
    pub px: Vec<u32>,
    /// The seed every texture reads, so one seed gives one picture.
    pub seed: u32,
}

impl Canvas {
    #[must_use]
    pub fn new(seed: u32) -> Self {
        Self {
            px: vec![0xFF00_0000; (W * H) as usize],
            seed,
        }
    }

    /// A canvas that starts from a finished picture (the cached still layer).
    #[must_use]
    pub fn from_pixels(px: Vec<u32>, seed: u32) -> Self {
        Self { px, seed }
    }

    pub fn put(&mut self, x: i32, y: i32, c: Rgb) {
        if x >= 0 && y >= 0 && x < W && y < H {
            self.px[(y * W + x) as usize] = 0xFF00_0000 | c;
        }
    }

    #[must_use]
    pub fn get(&self, x: i32, y: i32) -> Rgb {
        if x >= 0 && y >= 0 && x < W && y < H {
            self.px[(y * W + x) as usize] & 0xFF_FFFF
        } else {
            0
        }
    }

    pub fn rect(&mut self, x: i32, y: i32, w: i32, h: i32, c: Rgb) {
        for yy in y.max(0)..(y + h).min(H) {
            for xx in x.max(0)..(x + w).min(W) {
                self.put(xx, yy, c);
            }
        }
    }

    /// Fills a rectangle with a per-pixel colour.
    pub fn fill(&mut self, x: i32, y: i32, w: i32, h: i32, f: impl Fn(i32, i32) -> Rgb) {
        for yy in y.max(0)..(y + h).min(H) {
            for xx in x.max(0)..(x + w).min(W) {
                self.put(xx, yy, f(xx, yy));
            }
        }
    }

    /// Fills a polygon with a per-pixel colour (`None` leaves the pixel).
    pub fn poly(&mut self, pts: &[(f32, f32)], f: impl Fn(i32, i32) -> Option<Rgb>) {
        let mut hits = Vec::new();
        scan_poly(pts, |x, y| hits.push((x, y)));
        for (x, y) in hits {
            if let Some(c) = f(x, y) {
                self.put(x, y, c);
            }
        }
    }

    pub fn ellipse(
        &mut self,
        cx: f32,
        cy: f32,
        rx: f32,
        ry: f32,
        f: impl Fn(i32, i32) -> Option<Rgb>,
    ) {
        let mut hits = Vec::new();
        scan_ellipse(cx, cy, rx, ry, |x, y| hits.push((x, y)));
        for (x, y) in hits {
            if let Some(c) = f(x, y) {
                self.put(x, y, c);
            }
        }
    }

    pub fn disc(&mut self, cx: f32, cy: f32, r: f32, c: Rgb) {
        self.ellipse(cx, cy, r, r, |_, _| Some(c));
    }

    /// A line, `thick` pixels wide.
    pub fn line(&mut self, x0: i32, y0: i32, x1: i32, y1: i32, c: Rgb, thick: i32) {
        let steps = (x1 - x0).abs().max((y1 - y0).abs()).max(1);
        let off = thick / 2;
        for i in 0..=steps {
            let t = i as f32 / steps as f32;
            let x = x0 as f32 + (x1 - x0) as f32 * t;
            let y = y0 as f32 + (y1 - y0) as f32 * t;
            self.rect(
                x.round() as i32 - off,
                y.round() as i32 - off,
                thick,
                thick,
                c,
            );
        }
    }

    /// Paints a mask's pixels with a per-pixel colour that may ask the mask
    /// for lit-edge depth (`None` leaves the pixel).
    pub fn paint(&mut self, m: &Mask, f: impl Fn(i32, i32, &Mask) -> Option<Rgb>) {
        for y in m.y0.max(0)..(m.y0 + m.h).min(H) {
            for x in m.x0.max(0)..(m.x0 + m.w).min(W) {
                if m.inside(x, y) {
                    if let Some(c) = f(x, y, m) {
                        self.put(x, y, c);
                    }
                }
            }
        }
    }

    /// Lightens (or tints) a pixel toward `c` by `a` in 0..1.
    pub fn tint(&mut self, x: i32, y: i32, c: Rgb, a: f32) {
        if x >= 0 && y >= 0 && x < W && y < H {
            let was = self.get(x, y);
            self.put(x, y, mix(was, c, a));
        }
    }

    /// A soft round light: tints toward `c`, strongest in the middle,
    /// stepped by the Bayer matrix so it reads as a dithered halo, not a
    /// smooth blur.
    pub fn glow(&mut self, cx: f32, cy: f32, r: f32, c: Rgb, strength: f32) {
        let y0 = ((cy - r).floor() as i32).max(0);
        let y1 = ((cy + r).ceil() as i32).min(H - 1);
        let x0 = ((cx - r).floor() as i32).max(0);
        let x1 = ((cx + r).ceil() as i32).min(W - 1);
        for y in y0..=y1 {
            for x in x0..=x1 {
                let d = ((x as f32 - cx).powi(2) + (y as f32 - cy).powi(2)).sqrt() / r;
                if d < 1.0 {
                    let k = (1.0 - d).powi(2) * strength;
                    // Four flat steps, dithered only where two steps meet.
                    let s = k * 4.0;
                    let lo = s.floor();
                    let band = ((s - lo - 0.5) / 0.34 + 0.5).clamp(0.0, 1.0);
                    let q = (lo + if band > bayer(x, y) { 1.0 } else { 0.0 }) / 4.0;
                    if q > 0.0 {
                        self.tint(x, y, c, q.min(1.0));
                    }
                }
            }
        }
    }

    /// Like `glow`, but in a few flat bands with no dithering at all.
    pub fn glow_solid(&mut self, cx: f32, cy: f32, r: f32, c: Rgb, strength: f32) {
        let y0 = ((cy - r).floor() as i32).max(0);
        let y1 = ((cy + r).ceil() as i32).min(H - 1);
        let x0 = ((cx - r).floor() as i32).max(0);
        let x1 = ((cx + r).ceil() as i32).min(W - 1);
        for y in y0..=y1 {
            for x in x0..=x1 {
                let d = ((x as f32 - cx).powi(2) + (y as f32 - cy).powi(2)).sqrt() / r;
                if d < 1.0 {
                    let q = ((1.0 - d).powi(2) * strength * 4.0).floor() / 4.0;
                    if q > 0.0 {
                        self.tint(x, y, c, q.min(1.0));
                    }
                }
            }
        }
    }

    /// Darkens the pixels of a mask toward `c` by `a` (cast shadows).
    pub fn shadow(&mut self, m: &Mask, c: Rgb, a: f32) {
        for y in m.y0.max(0)..(m.y0 + m.h).min(H) {
            for x in m.x0.max(0)..(m.x0 + m.w).min(W) {
                if m.inside(x, y) {
                    self.tint(x, y, c, a);
                }
            }
        }
    }

    /// The finished picture as 0xAARRGGBB words.
    #[must_use]
    pub fn into_pixels(self) -> Vec<u32> {
        self.px
    }
}
