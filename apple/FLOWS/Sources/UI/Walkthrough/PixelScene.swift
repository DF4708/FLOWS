// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import Foundation

// The walkthrough's pixel art. No image assets: every scene is code that
// fills whole-pixel rectangles on a 160 by 90 grid. This file is Foundation
// only (no SwiftUI), so a scene's frame can be compared pixel for pixel.

/// One horizontal or block run of a single colour, in grid pixels.
struct PixelRun: Equatable, Sendable {
    let x: Int
    let y: Int
    let w: Int
    let h: Int
    let rgb: UInt32
}

/// One drawn picture: a list of runs, painted in order.
struct PixelFrame: Equatable, Sendable {
    static let width = 160
    static let height = 90

    private(set) var runs: [PixelRun] = []

    /// A filled rectangle, clipped to the grid.
    mutating func rect(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ rgb: UInt32) {
        let x0 = max(0, x)
        let y0 = max(0, y)
        let x1 = min(Self.width, x + w)
        let y1 = min(Self.height, y + h)
        guard x1 > x0, y1 > y0 else { return }
        runs.append(PixelRun(x: x0, y: y0, w: x1 - x0, h: y1 - y0, rgb: rgb))
    }

    mutating func px(_ x: Int, _ y: Int, _ rgb: UInt32) {
        rect(x, y, 1, 1, rgb)
    }

    /// A filled disc, drawn as one run per row, optionally cut to a band of
    /// rows (the half sun is cut at the horizon).
    mutating func disc(
        _ cx: Int, _ cy: Int, _ r: Int, _ rgb: UInt32,
        minY: Int = Int.min, maxY: Int = Int.max
    ) {
        guard r >= 0 else { return }
        for dy in -r...r {
            let y = cy + dy
            if y < minY || y > maxY { continue }
            let half = Int((Double(r * r - dy * dy)).squareRoot() + 0.5)
            rect(cx - half, y, 2 * half + 1, 1, rgb)
        }
    }

    /// A one-pixel line between two grid points (stepped, no smoothing).
    mutating func line(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int, _ rgb: UInt32) {
        let steps = max(abs(x1 - x0), abs(y1 - y0))
        if steps == 0 {
            px(x0, y0, rgb)
            return
        }
        for i in 0...steps {
            let t = Double(i) / Double(steps)
            px(
                x0 + Int((Double(x1 - x0) * t).rounded()),
                y0 + Int((Double(y1 - y0) * t).rounded()), rgb)
        }
    }

    /// A sprite: rows of palette characters, `.` and space are clear. Drawn
    /// as horizontal runs, so a sprite costs one rect per colour stretch.
    mutating func sprite(
        _ rows: [String], _ x: Int, _ y: Int, _ colors: [Character: UInt32],
        flipped: Bool = false
    ) {
        for (dy, row) in rows.enumerated() {
            var cells = Array(row)
            if flipped { cells.reverse() }
            var start = 0
            while start < cells.count {
                let key = cells[start]
                var end = start + 1
                while end < cells.count, cells[end] == key { end += 1 }
                if let rgb = colors[key] {
                    rect(x + start, y + dy, end - start, 1, rgb)
                }
                start = end
            }
        }
    }

    /// The finished picture as one colour per pixel (0 = nothing drawn),
    /// which is what two frames are compared by.
    func raster() -> [UInt32] {
        var out = [UInt32](repeating: 0, count: Self.width * Self.height)
        for run in runs {
            for yy in run.y..<(run.y + run.h) {
                for xx in run.x..<(run.x + run.w) {
                    out[yy * Self.width + xx] = 0xFF00_0000 | run.rgb
                }
            }
        }
        return out
    }

    /// The picture drawn finer: every pixel becomes a 3 by 3 block, and the
    /// stair-steps on curves and slants are rounded off (the Scale3x rule), so
    /// the same art shows in pixels a third the size. Colours are unchanged;
    /// pixels with nothing drawn come out black.
    func fine() -> (pixels: [UInt32], width: Int, height: Int) {
        let w = Self.width
        let h = Self.height
        let src = raster()
        let k = Self.fineFactor
        let outW = w * k
        var out = [UInt32](repeating: 0xFF00_0000, count: outW * h * k)
        func at(_ x: Int, _ y: Int) -> UInt32 {
            src[min(max(y, 0), h - 1) * w + min(max(x, 0), w - 1)]
        }
        for y in 0..<h {
            for x in 0..<w {
                let b = at(x, y - 1)
                let d = at(x - 1, y)
                let e = at(x, y)
                let f = at(x + 1, y)
                let hh = at(x, y + 1)
                var cells = [UInt32](repeating: e, count: 9)
                if b != hh, d != f {
                    let a = at(x - 1, y - 1)
                    let c = at(x + 1, y - 1)
                    let g = at(x - 1, y + 1)
                    let i = at(x + 1, y + 1)
                    if d == b { cells[0] = d }
                    if (d == b && e != c) || (b == f && e != a) { cells[1] = b }
                    if b == f { cells[2] = f }
                    if (d == b && e != g) || (d == hh && e != a) { cells[3] = d }
                    if (b == f && e != i) || (hh == f && e != c) { cells[5] = f }
                    if d == hh { cells[6] = d }
                    if (d == hh && e != i) || (hh == f && e != g) { cells[7] = hh }
                    if hh == f { cells[8] = f }
                }
                for cy in 0..<k {
                    for cx in 0..<k {
                        out[(y * k + cy) * outW + x * k + cx] = cells[cy * k + cx]
                    }
                }
            }
        }
        return (out, outW, h * k)
    }

    /// How many times finer `fine()` is than the drawing grid.
    static let fineFactor = 3

    /// The distinct colours in the picture.
    var colorsUsed: Set<UInt32> {
        Set(runs.map(\.rgb))
    }
}

/// A scene: a pure function from the loop phase to a picture. `p` is in
/// [0, 1] and every moving thing is periodic in it with a whole number of
/// cycles, so `draw(0)` and `draw(1)` are the same picture and the loop has
/// no seam.
protocol PixelScene: Sendable {
    /// At most 16 colours.
    static var paletteLimit: Int { get }
    func draw(_ p: Double) -> PixelFrame
}

extension PixelScene {
    static var paletteLimit: Int { 16 }
}

/// The length of one loop, in seconds.
enum PixelLoop {
    static let seconds = 5.0
    static let framesPerSecond = 12.0

    /// The phase for a moment in time.
    static func phase(at seconds: TimeInterval) -> Double {
        let t = seconds.truncatingRemainder(dividingBy: Self.seconds)
        let wrapped = t < 0 ? t + Self.seconds : t
        return wrapped / Self.seconds
    }
}

/// Small periodic helpers shared by the scenes. All round to the nearest
/// pixel (never floor), so a value of -1e-16 at the end of a loop lands on
/// the same pixel as 0 at its start.
enum PixelMotion {
    /// A sine with `cycles` whole turns per loop.
    static func wave(_ p: Double, _ cycles: Int, phase: Double = 0) -> Double {
        sin(2 * Double.pi * (Double(cycles) * p + phase))
    }

    /// `amplitude * wave`, to the nearest pixel.
    static func swing(_ p: Double, _ cycles: Int, _ amplitude: Double, phase: Double = 0) -> Int {
        Int((amplitude * wave(p, cycles, phase: phase)).rounded())
    }

    /// A steady drift of `distance` whole pixels per loop. `p = 1` gives
    /// exactly `distance`, which a repeating pattern with that spacing hides.
    static func drift(_ p: Double, _ distance: Int) -> Int {
        Int((p * Double(distance) + 1e-9).rounded(.down))
    }

    /// 0 or 1: 1 for the first part of every one of `beats` beats.
    static func beat(_ p: Double, _ beats: Int) -> Int {
        wave(p, beats) > 0.5 ? 1 : 0
    }

    /// A value that climbs from 0 to `height` once per loop, offset by
    /// `offset` of a loop (so three notes can rise one after another).
    static func rise(_ p: Double, offset: Double, _ height: Int) -> Int {
        var f = p + offset
        f -= f.rounded(.down)
        return Int((f * Double(height)).rounded(.down))
    }
}

/// The colour letters every scene shares for the car, so the car sprite
/// draws in any scene's palette.
enum CarColors {
    /// The body letters the owner's chosen colour replaces.
    static let body: Character = "M"
    static let shade: Character = "N"
}

/// The owner's chosen car colour, as a light and a dark body colour.
/// `nil` keeps the scene's own red convertible.
struct PixelTint: Equatable, Sendable {
    let light: UInt32
    let dark: UInt32

    /// Builds the dark shade from the light colour, 60 % as bright.
    init(rgb: UInt32) {
        light = rgb & 0xFF_FFFF
        let r = Double((rgb >> 16) & 0xFF) * 0.6
        let g = Double((rgb >> 8) & 0xFF) * 0.6
        let b = Double(rgb & 0xFF) * 0.6
        dark = (UInt32(r) << 16) | (UInt32(g) << 8) | UInt32(b)
    }

    func apply(to colors: [Character: UInt32]) -> [Character: UInt32] {
        var out = colors
        out[CarColors.body] = light
        out[CarColors.shade] = dark
        return out
    }
}
