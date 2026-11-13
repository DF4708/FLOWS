// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import Foundation

/// Scene 4: a beach cottage at night. Moonlight at the window, a warm low
/// lamp, the man asleep with a dog at the foot of the bed on the left, the
/// woman at an old green-screen computer on the right lit green by it, and
/// a cat at the window. The sleeper's breath goes two cycles a loop, the dog's
/// tail three, the cat's tail two, the typing five beats, the stars one.
struct CottageScene: PixelScene {
    static let colors: [Character: UInt32] = [
        "A": 0x101830, "B": 0x1D2A55, "C": 0xFFF2C4, "D": 0xF59A3E,
        "E": 0x7A2F6B, "F": 0x5BE38A, "G": 0x14301E, "H": 0x6B4A2A,
        "I": 0x0A0A10, "J": 0xDDE3EE, "K": 0x5A6068, "L": 0xE8B48A,
        "M": 0x8A5A2E, "N": 0xB8864E, "O": 0x3A2A1E, "P": 0xFFD36E,
    ]

    func draw(_ p: Double) -> PixelFrame {
        let c = Self.colors
        var f = PixelFrame()
        f.rect(0, 0, 160, 90, c["A"] ?? 0)

        // The window: a night sky, the moon, stars that twinkle once a loop.
        f.rect(62, 8, 36, 34, c["K"] ?? 0)
        f.rect(64, 10, 32, 30, c["B"] ?? 0)
        f.disc(86, 20, 5, c["C"] ?? 0)
        f.disc(88, 19, 4, c["B"] ?? 0)
        for i in 0..<7 {
            let lit = PixelMotion.wave(p, 1, phase: Double(i) * 0.14) > 0
            f.px(67 + i * 4, 13 + (i * 5) % 9, lit ? (c["C"] ?? 0) : (c["E"] ?? 0))
        }
        f.rect(79, 10, 2, 30, c["K"] ?? 0)
        f.rect(64, 25, 32, 1, c["K"] ?? 0)
        // The sill, and a faint moonbeam across the floor.
        f.rect(60, 42, 40, 3, c["M"] ?? 0)
        for y in 46..<80 {
            let w = 20 + (y - 46) / 2
            for x in stride(from: 70, to: 70 + w, by: 2) where (x + y) % 4 == 0 {
                f.px(x, y, c["B"] ?? 0)
            }
        }
        // The cat on the sill, tail swaying two cycles a loop.
        f.rect(86, 36, 8, 6, c["O"] ?? 0)
        f.disc(90, 34, 3, c["O"] ?? 0)
        f.px(88, 31, c["O"] ?? 0)
        f.px(92, 31, c["O"] ?? 0)
        f.px(89, 34, c["D"] ?? 0)
        f.px(91, 34, c["D"] ?? 0)
        let tail = PixelMotion.swing(p, 2, 2.0)
        f.line(94, 41, 97 + tail, 37, c["O"] ?? 0)

        // The floor.
        f.rect(0, 72, 160, 18, c["O"] ?? 0)
        f.rect(0, 72, 160, 1, c["I"] ?? 0)

        // Left: the bed, the sleeper, the dog, the warm low lamp.
        f.rect(4, 56, 52, 16, c["H"] ?? 0)
        f.rect(6, 52, 48, 8, c["E"] ?? 0)
        f.rect(6, 52, 10, 5, c["J"] ?? 0)
        let breath = PixelMotion.swing(p, 2, 1.0)
        f.rect(16, 50 - (breath > 0 ? 1 : 0), 34, 7, c["E"] ?? 0)
        PixelPeople.head(&f, cx: 11, cy: 52, skin: c["L"] ?? 0, hair: c["H"] ?? 0)
        // The dog at the foot, curled, with a tail that wags three times.
        f.rect(42, 46, 11, 6, c["N"] ?? 0)
        f.disc(43, 46, 3, c["N"] ?? 0)
        f.px(41, 43, c["O"] ?? 0)
        let wag = PixelMotion.swing(p, 3, 2.0)
        f.line(53, 48, 56, 46 + wag, c["N"] ?? 0)
        // The nightstand and the lamp, with a warm glow dither.
        f.rect(56, 60, 8, 12, c["H"] ?? 0)
        f.rect(58, 54, 4, 6, c["P"] ?? 0)
        f.rect(57, 53, 6, 1, c["D"] ?? 0)
        for y in 46..<72 {
            for x in 44..<76 where (x + y) % 2 == 0 {
                let dx = x - 60
                let dy = y - 57
                if dx * dx + dy * dy < 150 { f.px(x, y, c["D"] ?? 0) }
            }
        }
        f.rect(58, 54, 4, 6, c["P"] ?? 0)

        // Right: the desk, the old green-screen computer, the woman.
        f.rect(112, 58, 44, 3, c["M"] ?? 0)
        f.rect(114, 61, 3, 11, c["M"] ?? 0)
        f.rect(151, 61, 3, 11, c["M"] ?? 0)
        f.rect(122, 36, 26, 22, c["K"] ?? 0)
        f.rect(124, 38, 22, 17, c["G"] ?? 0)
        // Text lines on the screen, scrolling one line spacing a loop.
        let scroll = PixelMotion.drift(p, 16)
        for i in -1..<10 {
            let y = 39 + i * 4 - scroll
            if y >= 38 && y <= 54 {
                // Four line lengths in turn, so the picture repeats every
                // four lines and the scroll loops without a seam.
                f.rect(126, y, 6 + (((i % 4) + 4) % 4) * 4, 1, c["F"] ?? 0)
            }
        }
        f.rect(128, 58, 14, 2, c["K"] ?? 0)
        // Her: lit green on the side that faces the screen.
        let type = PixelMotion.beat(p, 5)
        f.rect(100, 56, 10, 4, c["M"] ?? 0)
        f.rect(100, 60, 3, 12, c["M"] ?? 0)
        f.rect(104, 44, 10, 14, c["E"] ?? 0)
        f.rect(110, 44, 4, 14, c["F"] ?? 0)
        PixelPeople.head(&f, cx: 109, cy: 40, skin: c["L"] ?? 0, hair: c["H"] ?? 0, hairBack: 2)
        f.rect(113, 48, 12, 2, c["L"] ?? 0)
        f.rect(124, 50 + type, 4, 3, c["L"] ?? 0)
        // The screen's green on her face and on the desk.
        f.rect(111, 38, 2, 5, c["F"] ?? 0)
        return f
    }
}
