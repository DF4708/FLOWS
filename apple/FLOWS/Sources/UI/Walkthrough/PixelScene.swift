// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import Foundation

// The walkthrough's pixel art. No image assets: every scene is code that
// fills whole-pixel rectangles on a 480 by 270 grid (three times finer than
// the 160 by 90 scene plan, so a pixel is a third the size). Flat shapes are
// written in scene units (`rect`, `px`, `disc`: one scene unit = 3 pixels);
// curves, slopes, motion and sprites are drawn on the fine grid itself
// (`frect`, `fpx`, `fdisc`, `fline`). This file is Foundation only (no
// SwiftUI), so a scene's frame can be compared pixel for pixel.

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
    /// Grid pixels per scene unit.
    static let scale = 3
    static let width = 160 * scale
    static let height = 90 * scale

    private(set) var runs: [PixelRun] = []

    /// A filled rectangle on the fine grid, clipped to the grid.
    mutating func frect(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ rgb: UInt32) {
        let x0 = max(0, x)
        let y0 = max(0, y)
        let x1 = min(Self.width, x + w)
        let y1 = min(Self.height, y + h)
        guard x1 > x0, y1 > y0 else { return }
        runs.append(PixelRun(x: x0, y: y0, w: x1 - x0, h: y1 - y0, rgb: rgb))
    }

    mutating func fpx(_ x: Int, _ y: Int, _ rgb: UInt32) {
        frect(x, y, 1, 1, rgb)
    }

    /// A filled rectangle in scene units (each unit is `scale` pixels).
    mutating func rect(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ rgb: UInt32) {
        let k = Self.scale
        frect(x * k, y * k, w * k, h * k, rgb)
    }

    /// One scene unit square.
    mutating func px(_ x: Int, _ y: Int, _ rgb: UInt32) {
        rect(x, y, 1, 1, rgb)
    }

    /// A filled disc on the fine grid: centre and radius in pixels, one run
    /// per row, optionally cut to a band of rows (the half sun is cut at the
    /// horizon).
    mutating func fdisc(
        _ cx: Double, _ cy: Double, _ r: Double, _ rgb: UInt32,
        minY: Int = Int.min, maxY: Int = Int.max
    ) {
        guard r > 0 else { return }
        let top = Int((cy - r).rounded(.down))
        let bottom = Int((cy + r).rounded(.up))
        for y in top...bottom {
            if y < minY || y > maxY { continue }
            let dy = Double(y) + 0.5 - cy
            let d2 = r * r - dy * dy
            if d2 < 0 { continue }
            let half = d2.squareRoot()
            let x0 = Int((cx - half - 0.5).rounded(.up))
            let x1 = Int((cx + half - 0.5).rounded(.down))
            if x1 >= x0 { frect(x0, y, x1 - x0 + 1, 1, rgb) }
        }
    }

    /// A disc in scene units: centred on scene pixel (`cx`, `cy`), radius `r`
    /// plus half a unit, cut to rows `minY...maxY` of the scene. It is drawn
    /// round on the fine grid.
    mutating func disc(
        _ cx: Int, _ cy: Int, _ r: Int, _ rgb: UInt32,
        minY: Int = Int.min, maxY: Int = Int.max
    ) {
        let k = Self.scale
        let half = Double(k) / 2
        fdisc(
            Double(cx * k) + half, Double(cy * k) + half, Double(r * k) + half, rgb,
            minY: minY == Int.min ? minY : minY * k,
            maxY: maxY == Int.max ? maxY : maxY * k + k - 1)
    }

    /// A line on the fine grid between two pixels, `thick` pixels wide
    /// (stepped, no smoothing).
    mutating func fline(
        _ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int, _ rgb: UInt32, thick: Int = 1
    ) {
        let steps = max(abs(x1 - x0), abs(y1 - y0))
        let off = thick / 2
        if steps == 0 {
            frect(x0 - off, y0 - off, thick, thick, rgb)
            return
        }
        for i in 0...steps {
            let t = Double(i) / Double(steps)
            frect(
                x0 + Int((Double(x1 - x0) * t).rounded()) - off,
                y0 + Int((Double(y1 - y0) * t).rounded()) - off, thick, thick, rgb)
        }
    }

    /// A sprite on the fine grid: rows of palette characters, `.` and space
    /// are clear. Drawn as horizontal runs, so a sprite costs one rect per
    /// colour stretch.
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
                    frect(x + start, y + dy, end - start, 1, rgb)
                }
                start = end
            }
        }
    }

    /// The finished picture as one colour per pixel (0 = nothing drawn),
    /// which is what two frames are compared by.
    func raster() -> [UInt32] {
        let w = Self.width
        var out = [UInt32](repeating: 0, count: w * Self.height)
        for run in runs {
            let value = 0xFF00_0000 | run.rgb
            for yy in run.y..<(run.y + run.h) {
                let start = yy * w + run.x
                out.replaceSubrange(
                    start..<(start + run.w), with: repeatElement(value, count: run.w))
            }
        }
        return out
    }

    /// The finished picture as rectangles that cover it with no overlap: a
    /// same-colour stretch in a row is one run, and the same stretch in the
    /// rows below it joins it. This is what gets filled on screen, so runs
    /// that were painted over cost nothing.
    func mergedRuns() -> [PixelRun] {
        struct Key: Hashable {
            let x: Int
            let w: Int
            let rgb: UInt32
        }
        let w = Self.width
        let h = Self.height
        let pixels = raster()
        var out: [PixelRun] = []
        var open: [Key: Int] = [:]
        for y in 0...h {
            var current = Set<Key>()
            if y < h {
                var x = 0
                while x < w {
                    let value = pixels[y * w + x]
                    var end = x + 1
                    while end < w, pixels[y * w + end] == value { end += 1 }
                    if value != 0 {
                        current.insert(Key(x: x, w: end - x, rgb: value & 0xFF_FFFF))
                    }
                    x = end
                }
            }
            for (key, startY) in open where !current.contains(key) {
                out.append(PixelRun(x: key.x, y: startY, w: key.w, h: y - startY, rgb: key.rgb))
                open[key] = nil
            }
            for key in current where open[key] == nil { open[key] = y }
        }
        return out
    }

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
/// the same pixel as 0 at its start. Sizes are given in scene units and the
/// answers are in grid pixels (three to a scene unit), so motion steps in
/// the fine pixels.
enum PixelMotion {
    /// A sine with `cycles` whole turns per loop.
    static func wave(_ p: Double, _ cycles: Int, phase: Double = 0) -> Double {
        sin(2 * Double.pi * (Double(cycles) * p + phase))
    }

    /// `amplitude * wave` (amplitude in scene units), in grid pixels.
    static func swing(_ p: Double, _ cycles: Int, _ amplitude: Double, phase: Double = 0) -> Int {
        Int((amplitude * Double(PixelFrame.scale) * wave(p, cycles, phase: phase)).rounded())
    }

    /// A steady drift of `distance` scene units per loop, in grid pixels. `p = 1`
    /// gives exactly `distance` units, which a repeating pattern with that
    /// spacing hides.
    static func drift(_ p: Double, _ distance: Int) -> Int {
        Int((p * Double(distance * PixelFrame.scale) + 1e-9).rounded(.down))
    }

    /// 0 or 1: 1 for the first part of every one of `beats` beats.
    static func beat(_ p: Double, _ beats: Int) -> Int {
        wave(p, beats) > 0.5 ? 1 : 0
    }

    /// A value that climbs from 0 to `height` (scene units) once per loop, in
    /// grid pixels, offset by `offset` of a loop (so three notes can rise
    /// one after another).
    static func rise(_ p: Double, offset: Double, _ height: Int) -> Int {
        var f = p + offset
        f -= f.rounded(.down)
        return Int((f * Double(height * PixelFrame.scale)).rounded(.down))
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
