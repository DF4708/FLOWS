// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import Foundation

/// Scene 1: a red 1950s convertible on a cliff road at sunset. Driver and
/// passenger, music notes over the car, the driver's hand tapping the door,
/// a metal guard rail, grass and flowers, a beach with two palms, waves, a
/// half sun and small clouds. The road dashes, clouds, waves, palms, wheel
/// spokes, notes and the tapping hand each repeat a whole number of times
/// per loop.
struct CliffRoadScene: PixelScene {
    var tint: PixelTint?

    static let colors: [Character: UInt32] = [
        "A": 0x2B1B4A, "B": 0x7A2F6B, "C": 0xD9534F, "D": 0xF59A3E,
        "Y": 0xFFD36E, "F": 0xE3C98F, "G": 0x2E6B34, "H": 0x6B4A2A,
        "I": 0x16141A, "J": 0xF4F0E6, "K": 0x8C9399, "L": 0xCFD6DC,
        "M": 0xC8302B, "N": 0x8A1F22, "O": 0xE8B48A, "P": 0x6FA8C8,
    ]

    func draw(_ p: Double) -> PixelFrame {
        let c = tint?.apply(to: Self.colors) ?? Self.colors
        var f = PixelFrame()
        let horizon = 38

        // Sky in bands, the sea under it.
        f.rect(0, 0, 160, 9, c["A"] ?? 0)
        f.rect(0, 9, 160, 9, c["B"] ?? 0)
        f.rect(0, 18, 160, 9, c["C"] ?? 0)
        f.rect(0, 27, 160, 7, c["D"] ?? 0)
        f.rect(0, 34, 160, horizon - 34, c["Y"] ?? 0)
        f.rect(0, horizon, 160, 14, c["A"] ?? 0)

        // The half sun, and its glint on the water (one slow shimmer a loop).
        f.disc(112, horizon, 14, c["D"] ?? 0, maxY: horizon - 1)
        f.disc(112, horizon, 12, c["Y"] ?? 0, maxY: horizon - 1)
        for row in 0..<6 {
            let y = horizon + 1 + row * 2
            let w = 14 - row * 2
            let shift = PixelMotion.swing(p, 1, 2.0, phase: Double(row) * 0.13)
            f.rect(112 - w / 2 + shift, y, w, 1, c["Y"] ?? 0)
        }

        // Waves: dashes of lighter sea that slide two whole cycles a loop.
        for (rowIndex, y) in [40, 44, 48].enumerated() {
            for i in 0..<12 {
                let shift = PixelMotion.swing(
                    p, 2, 3, phase: Double(i) * 0.37 + Double(rowIndex) * 0.21)
                f.rect(i * 14 + 3 + shift + rowIndex * 4, y, 6, 1, c["B"] ?? 0)
            }
        }

        // Small clouds, drifting one cloud spacing (80 px) a loop.
        let drift = PixelMotion.drift(p, 80)
        for (cx, cy) in [(14, 12), (50, 22), (30, 31)] {
            for k in -1...2 {
                Self.cloud(&f, x: cx + k * 80 - drift, y: cy, c["C"] ?? 0)
            }
        }

        // The beach and the foam line.
        f.rect(0, 52, 160, 6, c["F"] ?? 0)
        f.rect(0, 51, 160, 1, c["J"] ?? 0)
        // Palms, swaying one cycle a loop.
        let sway = PixelMotion.swing(p, 1, 2.0)
        Self.palm(&f, baseX: 16, sway: sway, c)
        Self.palm(&f, baseX: 142, sway: -sway, c)

        // Grass and flowers.
        f.rect(0, 58, 160, 6, c["G"] ?? 0)
        for i in 0..<22 {
            let colour = i % 2 == 0 ? (c["Y"] ?? 0) : (c["B"] ?? 0)
            f.px(i * 7 + 3, 59 + (i * 5) % 4, colour)
        }

        // The guard rail: posts and two bars, over the shadow under it.
        f.rect(0, 64, 160, 4, c["A"] ?? 0)
        f.rect(0, 63, 160, 2, c["K"] ?? 0)
        f.rect(0, 63, 160, 1, c["L"] ?? 0)
        for i in 0..<16 {
            f.rect(i * 10 + 2, 62, 2, 6, c["K"] ?? 0)
        }

        // The road: black, white edge lines, centre dashes one period a loop.
        f.rect(0, 68, 160, 18, c["I"] ?? 0)
        f.rect(0, 69, 160, 1, c["J"] ?? 0)
        f.rect(0, 83, 160, 1, c["J"] ?? 0)
        let dash = PixelMotion.drift(p, 20)
        for k in -1...8 {
            f.rect(k * 20 - dash, 76, 10, 1, c["J"] ?? 0)
        }
        f.rect(0, 86, 160, 4, c["A"] ?? 0)

        // The car, its people and the notes.
        let carX = 54
        let carY = 63
        PixelCar.draw(&f, x: carX, y: carY, colors: c, p: p, spin: true)
        Self.people(&f, carX: carX, carY: carY, p: p, c)
        for (i, offset) in [0.0, 0.31, 0.62].enumerated() {
            let rise = PixelMotion.rise(p, offset: offset, 28)
            PixelPeople.note(&f, x: carX + 14 + i * 12, y: 58 - rise, c["Y"] ?? 0)
        }
        return f
    }

    private static func cloud(_ f: inout PixelFrame, x: Int, y: Int, _ rgb: UInt32) {
        f.rect(x + 3, y, 8, 1, rgb)
        f.rect(x, y + 1, 14, 1, rgb)
        f.rect(x + 2, y + 2, 10, 1, rgb)
    }

    /// A palm: a leaning trunk and six fronds that move with the sway.
    private static func palm(
        _ f: inout PixelFrame, baseX: Int, sway: Int, _ c: [Character: UInt32]
    ) {
        let topX = baseX + 3 + sway / 2
        let topY = 38
        f.line(baseX, 57, topX, topY, c["H"] ?? 0)
        f.line(baseX + 1, 57, topX + 1, topY, c["H"] ?? 0)
        let green = c["G"] ?? 0
        let tips: [(Int, Int)] = [(-11, 5), (-7, 1), (-3, -3), (5, -3), (9, 1), (13, 5)]
        for (dx, dy) in tips {
            f.line(topX, topY, topX + dx + sway, topY + dy + abs(sway) / 2, green)
            f.line(topX, topY + 1, topX + dx + sway, topY + dy + 1 + abs(sway) / 2, green)
        }
        f.disc(topX, topY, 1, c["H"] ?? 0)
    }

    /// The driver (right seat) and the passenger (left), the wind in her
    /// hair, and the driver's hand tapping the door five beats a loop.
    private static func people(
        _ f: inout PixelFrame, carX: Int, carY: Int, p: Double,
        _ c: [Character: UInt32]
    ) {
        let skin = c["O"] ?? 0
        let hair = c["H"] ?? 0
        let shirt = c["P"] ?? 0
        let white = c["J"] ?? 0
        // Passenger.
        let flutter = 1 + PixelMotion.swing(p, 3, 1.0)
        f.rect(carX + 14, carY + 3, 5, 5, white)
        PixelPeople.head(
            &f, cx: carX + 16, cy: carY + 1, skin: skin, hair: hair,
            hairBack: 2 + flutter)
        // Driver.
        f.rect(carX + 24, carY + 3, 5, 5, shirt)
        PixelPeople.head(&f, cx: carX + 26, cy: carY + 1, skin: skin, hair: hair)
        // The arm out to the door and the tapping hand.
        let tap = PixelMotion.beat(p, 5)
        f.rect(carX + 27, carY + 5, 4, 2, skin)
        f.rect(carX + 30, carY + 6 + tap, 3, 2, skin)
    }
}
