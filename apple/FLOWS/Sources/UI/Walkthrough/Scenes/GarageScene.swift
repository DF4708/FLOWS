// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import Foundation

/// Scene 3: a 1950s garage. The same convertible, a man under it with a
/// wrench, a radio on the bench, two windows with the sunset and one work
/// lamp. The car takes the owner's chosen colour (a re-palette). The
/// wrench, the speaker and the notes repeat whole times per loop.
struct GarageScene: PixelScene {
    var tint: PixelTint?

    static let colors: [Character: UInt32] = [
        "A": 0x2A2230, "B": 0x4A3B50, "C": 0xF59A3E, "D": 0xFFD36E,
        "E": 0x7A5230, "F": 0x3B6FA0, "Y": 0xFFD36E, "H": 0x6B4A2A,
        "I": 0x16141A, "J": 0xF4F0E6, "K": 0x8C9399, "L": 0xCFD6DC,
        "M": 0xC8302B, "N": 0x8A1F22, "O": 0xE8B48A, "P": 0x6FA8C8,
    ]

    func draw(_ p: Double) -> PixelFrame {
        let c = tint?.apply(to: Self.colors) ?? Self.colors
        var f = PixelFrame()
        let floorY = 71

        // Back wall with board lines, and the floor.
        f.rect(0, 0, 160, floorY, c["A"] ?? 0)
        for x in stride(from: 0, to: 160, by: 16) {
            f.rect(x, 0, 1, floorY, c["B"] ?? 0)
        }
        f.rect(0, floorY, 160, 19, c["E"] ?? 0)
        f.rect(0, floorY, 160, 1, c["I"] ?? 0)

        // Two windows with the sunset in them.
        for wx in [18, 56] {
            f.rect(wx - 1, 9, 30, 24, c["K"] ?? 0)
            f.rect(wx, 10, 28, 22, c["C"] ?? 0)
            f.rect(wx, 22, 28, 10, c["D"] ?? 0)
            f.disc(wx + 14, 32, 8, c["Y"] ?? 0, maxY: 31)
            f.rect(wx + 13, 10, 2, 22, c["K"] ?? 0)
            f.rect(wx, 20, 28, 1, c["K"] ?? 0)
        }

        // The work lamp on a cord, and its warm glow as a dither.
        f.rect(112, 0, 1, 14, c["I"] ?? 0)
        f.rect(108, 14, 9, 3, c["K"] ?? 0)
        f.rect(109, 17, 7, 2, c["D"] ?? 0)
        for fy in (3 * 19)..<(3 * 46) {
            let half = (fy - 51) / 2 + 9
            for fx in (337 - half)...(337 + half) where (fx + fy) % 2 == 0 {
                f.fpx(fx, fy, c["Y"] ?? 0)
            }
        }

        // The bench, with the radio on it: a pulsing speaker and notes.
        f.rect(100, 56, 56, 4, c["H"] ?? 0)
        f.rect(102, 60, 3, 11, c["H"] ?? 0)
        f.rect(151, 60, 3, 11, c["H"] ?? 0)
        f.rect(124, 46, 20, 10, c["I"] ?? 0)
        f.rect(125, 47, 18, 1, c["L"] ?? 0)
        f.disc(131, 52, 3 + PixelMotion.beat(p, 5), c["K"] ?? 0)
        f.disc(131, 52, 1, c["I"] ?? 0)
        f.rect(137, 50, 4, 1, c["K"] ?? 0)
        f.rect(137, 53, 4, 1, c["K"] ?? 0)
        for (i, offset) in [0.0, 0.33, 0.66].enumerated() {
            let rise = PixelMotion.rise(p, offset: offset, 30)
            PixelPeople.note(&f, x: 3 * (126 + i * 6), y: 3 * 42 - rise, c["Y"] ?? 0)
        }

        // The man under the car, on a creeper: boots toward the back, the
        // wrench hand working (three strokes a loop).
        let carX = 14
        let carY = 50
        let overalls = c["F"] ?? 0
        f.rect(carX + 14, 67, 30, 4, overalls)
        f.rect(carX + 12, 68, 2, 3, c["I"] ?? 0)
        f.rect(carX + 44, 67, 3, 4, c["I"] ?? 0)
        PixelPeople.head(
            &f, cx: 3 * (carX + 18) + 1, cy: 3 * 67 + 1, skin: c["O"] ?? 0, hair: c["H"] ?? 0)
        let work = PixelMotion.swing(p, 3, 1.0)
        f.frect(3 * (carX + 22), 3 * 65 + 1 + work, 24, 2, c["O"] ?? 0)
        f.frect(3 * (carX + 29), 3 * 64 + 1 + work, 9, 2, c["L"] ?? 0)
        f.rect(carX + 16, 70, 24, 1, c["K"] ?? 0)

        PixelCar.draw(&f, x: carX, y: carY, colors: c, p: p, spin: false)
        return f
    }
}
