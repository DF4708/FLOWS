// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import Foundation

/// The 1950s convertible the first and third scenes share, side-on and
/// facing right: tail fins, white-wall tyres, chrome strips and bumpers. It
/// carries no badge, no lettering, no grille emblem and no hood ornament.
/// The colours come from the scene's palette, so a re-palette (the owner's
/// chosen colour) recolours it.
///
/// Letters it reads: `M` body, `N` body shade, `I` black, `J` white, `K`
/// grey, `L` chrome, `Y` gold (the headlight).
enum PixelCar {
    static let width = 50
    static let height = 22
    /// The wheel centres, from the car's top-left.
    static let wheelCentres = [(11, 15), (39, 15)]

    /// Draws the car with its top-left at (x, y). With `spin` the spokes turn
    /// four whole turns per loop.
    static func draw(
        _ f: inout PixelFrame, x: Int, y: Int, colors c: [Character: UInt32],
        p: Double, spin: Bool
    ) {
        let body = c["M"] ?? 0
        let shade = c["N"] ?? 0
        let black = c["I"] ?? 0
        let white = c["J"] ?? 0
        let grey = c["K"] ?? 0
        let chrome = c["L"] ?? 0
        let gold = c["Y"] ?? 0

        // Lower body and the shade along its foot.
        f.rect(x + 1, y + 8, 48, 6, body)
        f.rect(x + 1, y + 12, 48, 2, shade)
        // Rear deck and the tail fin.
        f.rect(x, y + 7, 32, 1, body)
        f.rect(x + 1, y + 6, 6, 1, body)
        f.rect(x + 1, y + 5, 4, 1, body)
        f.rect(x + 1, y + 4, 2, 1, body)
        f.px(x + 1, y + 3, chrome)
        // Hood.
        f.rect(x + 34, y + 7, 14, 1, body)
        // Cabin: two seat backs, the windshield pillar leaning back.
        f.rect(x + 9, y + 3, 3, 5, grey)
        f.rect(x + 19, y + 3, 3, 5, grey)
        f.line(x + 28, y + 2, x + 33, y + 7, chrome)
        // Door seams and handle.
        f.rect(x + 14, y + 8, 1, 4, black)
        f.rect(x + 27, y + 8, 1, 4, black)
        f.px(x + 24, y + 9, chrome)
        // The side chrome and the sill.
        f.rect(x + 4, y + 10, 40, 1, chrome)
        f.rect(x + 6, y + 13, 36, 1, grey)
        // Bumpers, the grille bars and the headlight.
        f.rect(x + 48, y + 11, 3, 3, chrome)
        f.rect(x, y + 12, 2, 2, chrome)
        f.rect(x + 48, y + 8, 2, 1, chrome)
        f.rect(x + 48, y + 10, 2, 1, chrome)
        f.rect(x + 47, y + 7, 2, 2, gold)
        f.px(x, y + 9, white)

        for (cx, cy) in wheelCentres {
            wheel(&f, cx: x + cx, cy: y + cy, p: p, spin: spin, c: c)
        }
    }

    /// A wheel: a black arch and tyre, a white wall, a chrome hub, and four
    /// spokes that turn four whole turns a loop.
    static func wheel(
        _ f: inout PixelFrame, cx: Int, cy: Int, p: Double, spin: Bool,
        c: [Character: UInt32]
    ) {
        let black = c["I"] ?? 0
        let white = c["J"] ?? 0
        let grey = c["K"] ?? 0
        let chrome = c["L"] ?? 0
        f.disc(cx, cy, 7, black, maxY: cy)
        f.disc(cx, cy, 6, black)
        f.disc(cx, cy, 4, white)
        f.disc(cx, cy, 2, chrome)
        let turn = spin ? 2 * Double.pi * 4 * p : 0
        for k in 0..<4 {
            let a = turn + Double(k) * Double.pi / 2
            for t in 1...3 {
                f.px(
                    cx + Int((Double(t) * cos(a)).rounded()),
                    cy + Int((Double(t) * sin(a)).rounded()), grey)
            }
        }
        f.px(cx, cy, grey)
    }
}

/// People and small things the scenes share.
enum PixelPeople {
    /// A head: skin disc with hair on top (and behind when `hairBack`).
    static func head(
        _ f: inout PixelFrame, cx: Int, cy: Int, skin: UInt32, hair: UInt32,
        hairBack: Int = 0
    ) {
        f.disc(cx, cy, 3, skin)
        f.rect(cx - 3, cy - 3, 7, 2, hair)
        if hairBack > 0 {
            f.rect(cx - 3 - hairBack, cy - 2, hairBack, 3, hair)
        }
    }

    /// A music note: a stem and a head.
    static func note(_ f: inout PixelFrame, x: Int, y: Int, _ rgb: UInt32) {
        f.rect(x + 2, y, 1, 5, rgb)
        f.rect(x, y + 4, 3, 2, rgb)
        f.px(x + 3, y, rgb)
    }
}
