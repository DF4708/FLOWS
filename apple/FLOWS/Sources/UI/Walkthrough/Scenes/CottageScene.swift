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
            f.frect(
                3 * (67 + i * 4) + 1, 3 * (13 + (i * 5) % 9) + 1, 2, 2,
                lit ? (c["C"] ?? 0) : (c["E"] ?? 0))
        }
        f.rect(79, 10, 2, 30, c["K"] ?? 0)
        f.rect(64, 25, 32, 1, c["K"] ?? 0)
        // The sill, and a faint moonbeam across the floor.
        f.rect(60, 42, 40, 3, c["M"] ?? 0)
        // A fine dither, one pixel in every other row and column.
        for fy in stride(from: 3 * 46, to: 3 * 80, by: 2) {
            let w = 3 * (20 + (fy / 3 - 46) / 2)
            for fx in stride(from: 3 * 70, to: 3 * 70 + w, by: 2) where (fx / 2 + fy / 2) % 2 == 0 {
                f.fpx(fx, fy, c["B"] ?? 0)
            }
        }
        // The cat on the sill, tail swaying two cycles a loop.
        f.rect(86, 36, 8, 6, c["O"] ?? 0)
        f.disc(90, 34, 3, c["O"] ?? 0)
        // Two pointed ears: tall triangles rising from the top of the head.
        for earCentre in [265, 278] {
            for r in 0..<10 {
                let half = Int(Double(r) * 0.6) + 1
                f.frect(earCentre - half, 85 + r, 2 * half, 1, c["O"] ?? 0)
            }
        }
        f.frect(3 * 89 + 1, 3 * 34 + 1, 2, 2, c["D"] ?? 0)
        f.frect(3 * 91 + 1, 3 * 34 + 1, 2, 2, c["D"] ?? 0)
        let tail = PixelMotion.swing(p, 2, 2.0)
        f.fline(3 * 94 + 1, 3 * 41 + 1, 3 * 97 + 1 + tail, 3 * 37 + 1, c["O"] ?? 0, thick: 3)

        // The floor.
        f.rect(0, 72, 160, 18, c["O"] ?? 0)
        f.rect(0, 72, 160, 1, c["I"] ?? 0)

        // Left: the bed, the sleeper, the dog, the warm low lamp.
        f.rect(4, 56, 52, 16, c["H"] ?? 0)
        f.rect(6, 52, 48, 8, c["E"] ?? 0)
        f.rect(6, 52, 10, 5, c["J"] ?? 0)
        let breath = PixelMotion.swing(p, 2, 1.0)
        PixelPeople.head(&f, cx: 3 * 11 + 1, cy: 3 * 52 + 1, skin: c["L"] ?? 0, hair: c["H"] ?? 0)
        // The sleeper under a blanket: a mound that rises at the shoulders
        // and the hips and dips at the waist and the knees, breathing, with
        // a thin arm and a hand resting on top.
        let lift = max(breath, 0)
        for x in 48..<150 {
            let dx = Double(x)
            let shoulders = 6.0 * exp(-pow((dx - 60) / 9, 2))
            let hips = 4.0 * exp(-pow((dx - 112) / 12, 2))
            let feet = 2.0 * exp(-pow((dx - 144) / 5, 2))
            let top = 168 - Int((6 + shoulders + hips + feet).rounded()) - lift
            f.frect(x, top, 1, 175 - top, c["B"] ?? 0)
            f.frect(x, top, 1, 2, c["E"] ?? 0)
        }
        f.fline(54, 156 - lift, 68, 151 - lift, c["J"] ?? 0, thick: 4)
        f.fline(68, 151 - lift, 78, 152 - lift, c["L"] ?? 0, thick: 3)
        f.fdisc(80, 152 - Double(lift), 3.5, c["L"] ?? 0)
        // The dog at the foot, curled, with a tail that wags three times.
        f.rect(42, 46, 11, 6, c["N"] ?? 0)
        f.disc(43, 46, 3, c["N"] ?? 0)
        f.frect(3 * 41, 3 * 43 + 1, 3, 2, c["O"] ?? 0)
        let wag = PixelMotion.swing(p, 3, 2.0)
        f.fline(3 * 53 + 1, 3 * 48 + 1, 3 * 56 + 1, 3 * 46 + 1 + wag, c["N"] ?? 0, thick: 3)
        // The nightstand and the lamp, with a warm glow dither.
        f.rect(56, 60, 8, 12, c["H"] ?? 0)
        f.rect(58, 54, 4, 6, c["P"] ?? 0)
        f.rect(57, 53, 6, 1, c["D"] ?? 0)
        for fy in (3 * 46)..<(3 * 72) {
            for fx in (3 * 44)..<(3 * 76) where (fx + fy) % 2 == 0 {
                let dx = fx - 181
                let dy = fy - 172
                if dx * dx + dy * dy < 1350 { f.fpx(fx, fy, c["D"] ?? 0) }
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
            let y = 3 * (39 + i * 4) - scroll
            if y >= 3 * 38 && y + 2 <= 3 * 55 {
                // Four line lengths in turn, so the picture repeats every
                // four lines and the scroll loops without a seam.
                f.frect(3 * 126, y, 3 * (6 + (((i % 4) + 4) % 4) * 4), 2, c["F"] ?? 0)
            }
        }
        f.rect(128, 58, 14, 2, c["K"] ?? 0)
        // Her: lit green on the side that faces the screen.
        let type = PixelMotion.beat(p, 5)
        f.rect(100, 56, 10, 4, c["M"] ?? 0)
        f.rect(100, 60, 3, 12, c["M"] ?? 0)
        // Her body: a neck, rounded shoulders, a torso that narrows to the
        // waist, the screen's green along the side that faces it.
        f.frect(323, 130, 8, 6, c["L"] ?? 0)
        f.fdisc(318, 147, 7, c["E"] ?? 0)
        f.fdisc(337, 147, 7, c["E"] ?? 0)
        f.frect(318, 140, 19, 6, c["E"] ?? 0)
        f.frect(316, 147, 23, 14, c["E"] ?? 0)
        f.frect(318, 161, 19, 13, c["E"] ?? 0)
        f.frect(334, 144, 5, 30, c["F"] ?? 0)
        f.fdisc(337, 147, 7, c["F"] ?? 0, minY: 140, maxY: 143)
        PixelPeople.head(
            &f, cx: 3 * 109 + 1, cy: 3 * 40 + 1, skin: c["L"] ?? 0, hair: c["H"] ?? 0,
            hairBack: 6)
        // A thin arm: upper arm and forearm in the sleeve, then the hand,
        // tapping the keys.
        f.fline(338, 150, 349, 163, c["E"] ?? 0, thick: 4)
        f.fline(349, 163, 366, 161, c["E"] ?? 0, thick: 4)
        f.fline(366, 161, 372, 161 + 3 * type, c["L"] ?? 0, thick: 3)
        f.fdisc(375, 163 + Double(3 * type), 4.5, c["L"] ?? 0)
        for k in 0..<3 {
            f.frect(378 + k, 161 + 3 * type + k * 2, 3, 2, c["L"] ?? 0)
        }
        // The screen's green on her face and on the desk.
        f.rect(111, 38, 2, 5, c["F"] ?? 0)
        return f
    }
}
