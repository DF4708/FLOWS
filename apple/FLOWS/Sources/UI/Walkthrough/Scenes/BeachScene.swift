// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import Foundation

/// Scene 2: a couple under a striped umbrella on a towel, a radio beside
/// them with a speaker that pulses and notes that rise, and a crab on the
/// right that clicks its claws. The waves go two cycles a loop, the speaker
/// and the claws five beats, the notes and the sun's glint one cycle.
struct BeachScene: PixelScene {
    static let colors: [Character: UInt32] = [
        "A": 0x5BB5E8, "B": 0xBFE6F5, "C": 0x2D7FB8, "D": 0xF2D8A0,
        "E": 0xE0B86E, "F": 0xD9453C, "G": 0xF4F0E6, "H": 0xE8B48A,
        "I": 0x4A2E1E, "K": 0x16141A, "L": 0x8C9399, "M": 0xFFD36E,
        "N": 0xE8734A, "O": 0x3B6FA0, "P": 0x8A5A2E,
    ]

    func draw(_ p: Double) -> PixelFrame {
        let c = Self.colors
        var f = PixelFrame()

        f.rect(0, 0, 160, 36, c["A"] ?? 0)
        // Sun with a ring, a small cloud row drifting one 80 px spacing.
        f.disc(136, 14, 8, c["B"] ?? 0)
        f.disc(136, 14, 6, c["M"] ?? 0)
        let drift = PixelMotion.drift(p, 80)
        for (cx, cy) in [(10, 8), (40, 20)] {
            for k in -1...2 {
                let x = 3 * (cx + k * 80) - drift
                let y = 3 * cy
                let cloud = c["B"] ?? 0
                f.frect(x + 4, y + 6, 38, 3, cloud)
                f.fdisc(Double(x) + 15, Double(y) + 5, 5.5, cloud)
                f.fdisc(Double(x) + 26, Double(y) + 4, 6.5, cloud)
                f.fdisc(Double(x) + 36, Double(y) + 6, 4.5, cloud)
            }
        }

        // The sea: two cycles of moving wave dashes, and the sun's glint.
        f.rect(0, 36, 160, 15, c["C"] ?? 0)
        for (rowIndex, y) in [39, 43, 47].enumerated() {
            for i in 0..<12 {
                let shift = PixelMotion.swing(
                    p, 2, 3, phase: Double(i) * 0.41 + Double(rowIndex) * 0.23)
                f.frect(3 * (i * 14 + 2 + rowIndex * 5) + shift, 3 * y, 18, 2, c["B"] ?? 0)
            }
        }
        for row in 0..<4 {
            let shift = PixelMotion.swing(p, 1, 2.0, phase: Double(row) * 0.17)
            f.frect(3 * 132 + shift, 3 * (37 + row * 3), 3 * (10 - row), 2, c["M"] ?? 0)
        }

        // The sand, with a darker band at the water's edge.
        f.rect(0, 51, 160, 39, c["D"] ?? 0)
        f.rect(0, 51, 160, 2, c["E"] ?? 0)

        // The towel, striped.
        f.rect(34, 72, 62, 14, c["G"] ?? 0)
        for i in 0..<8 {
            f.rect(34 + i * 8, 72, 4, 14, c["F"] ?? 0)
        }

        // Pole and canopy.
        f.rect(61, 46, 2, 36, c["P"] ?? 0)
        // A round dome 78 pixels across at the rim, drawn row by row on the
        // fine grid, striped every 24 pixels from its left edge.
        let centreX = 3 * 62 + 1
        for dy in 0...66 {
            let y = 3 * 48 + 2 - dy
            let half = Int(Double(78 * 78 - dy * dy).squareRoot())
            var x = centreX - half
            while x < centreX + half {
                let stripe = ((x - 108) / 24) % 2 == 0
                let run = min(24 - ((x - 108) % 24), centreX + half - x)
                f.frect(x, y, run, 1, stripe ? (c["F"] ?? 0) : (c["G"] ?? 0))
                x += run
            }
        }
        // The scalloped edge.
        for i in 0..<7 {
            f.disc(36 + i * 8 + 4, 49, 2, i % 2 == 0 ? (c["F"] ?? 0) : (c["G"] ?? 0), minY: 49)
        }

        // The couple, seated and leaning together.
        Self.person(&f, x: 46, c, shirt: c["O"] ?? 0, hair: c["I"] ?? 0, p: p, seed: 0)
        Self.person(&f, x: 68, c, shirt: c["N"] ?? 0, hair: c["P"] ?? 0, p: p, seed: 1)

        // The radio: a box, a speaker cone pulsing five beats a loop, and
        // three notes rising once.
        f.rect(100, 76, 18, 10, c["K"] ?? 0)
        f.rect(101, 77, 16, 1, c["L"] ?? 0)
        let pulse = PixelMotion.beat(p, 5)
        f.disc(107, 82, 3 + pulse, c["L"] ?? 0)
        f.disc(107, 82, 1, c["K"] ?? 0)
        f.rect(112, 80, 4, 1, c["L"] ?? 0)
        f.rect(112, 83, 4, 1, c["L"] ?? 0)
        for (i, offset) in [0.0, 0.33, 0.66].enumerated() {
            let rise = PixelMotion.rise(p, offset: offset, 26)
            PixelPeople.note(&f, x: 3 * (102 + i * 6), y: 3 * 72 - rise, c["M"] ?? 0)
        }

        // The crab, claws clicking five times a loop.
        Self.crab(&f, x: 128, y: 80, p: p, c)
        return f
    }

    /// A seated person under the umbrella, side-on: head, shirt, legs out
    /// along the towel.
    private static func person(
        _ f: inout PixelFrame, x: Int, _ c: [Character: UInt32], shirt: UInt32,
        hair: UInt32, p: Double, seed: Int
    ) {
        let skin = c["H"] ?? 0
        let breathe = PixelMotion.swing(p, 2, 1.0, phase: Double(seed) * 0.5)
        PixelPeople.head(
            &f, cx: 3 * (x + 4) + 1, cy: 3 * 62 + 1 + breathe, skin: skin, hair: hair,
            hairBack: seed == 1 ? 9 : 0)
        f.frect(3 * x, 3 * 66 + breathe, 27, 24, shirt)
        f.rect(x + 1, 74, 15, 3, skin)
        f.rect(x + 15, 72, 3, 5, skin)
    }

    private static func crab(
        _ f: inout PixelFrame, x: Int, y: Int, p: Double, _ c: [Character: UInt32]
    ) {
        let body = c["N"] ?? 0
        let dark = c["K"] ?? 0
        // All on the fine grid, from the crab's top-left (scene units).
        let ox = 3 * x
        let oy = 3 * y
        f.frect(ox + 13, oy + 2, 16, 14, body)
        f.fdisc(Double(ox) + 13, Double(oy) + 9, 7, body)
        f.fdisc(Double(ox) + 29, Double(oy) + 9, 7, body)
        // Eye stalks.
        f.frect(ox + 12, oy - 6, 2, 6, body)
        f.frect(ox + 27, oy - 6, 2, 6, body)
        f.fdisc(Double(ox) + 13, Double(oy) - 7.5, 2.5, dark)
        f.fdisc(Double(ox) + 28, Double(oy) - 7.5, 2.5, dark)
        // Legs.
        for i in 0..<3 {
            f.frect(ox + 3 - 3 * (i % 2), oy + 15 + 3 * (i % 2), 3, 3, body)
            f.frect(ox + 36 + 3 * (i % 2), oy + 15 + 3 * (i % 2), 3, 3, body)
            f.frect(ox + 9 + i * 9, oy + 15, 3, 4, body)
        }
        // Claws: open on the beat, shut between.
        let open = PixelMotion.beat(p, 5)
        for side in [-1, 1] {
            let ax = side < 0 ? ox - 6 : ox + 39
            f.frect(ax, oy - 3, 6, 9, body)
            f.frect(ax - 3 * open, oy - 9, 3, 6, body)
            f.frect(ax + 3 + 3 * open, oy - 9, 3, 6, body)
        }
    }
}
