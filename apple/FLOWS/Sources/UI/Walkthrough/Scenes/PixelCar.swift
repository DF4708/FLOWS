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
/// chosen colour) recolours it. It is drawn on the fine grid (three pixels to
/// a scene unit) with the same outline the scene plan gave it: 50 by 22
/// scene units, 150 by 66 pixels.
///
/// Letters it reads: `M` body, `N` body shade, `I` black, `J` white, `K`
/// grey, `L` chrome, `Y` gold (the headlight).
enum PixelCar {
    /// The size in scene units.
    static let width = 50
    static let height = 22
    /// The wheel centres, from the car's top-left, in scene units.
    static let wheelCentres = [(11, 15), (39, 15)]

    /// Draws the car with its top-left at scene unit (x, y). With `spin` the
    /// spokes turn four whole turns per loop.
    static func draw(
        _ f: inout PixelFrame, x: Int, y: Int, colors c: [Character: UInt32],
        p: Double, spin: Bool
    ) {
        let ox = x * PixelFrame.scale
        let oy = y * PixelFrame.scale
        let body = c["M"] ?? 0
        let shade = c["N"] ?? 0
        let black = c["I"] ?? 0
        let white = c["J"] ?? 0
        let grey = c["K"] ?? 0
        let chrome = c["L"] ?? 0
        let gold = c["Y"] ?? 0

        // Lower body and the shade along its foot.
        f.frect(ox + 3, oy + 24, 144, 18, body)
        f.frect(ox + 3, oy + 36, 144, 6, shade)
        // The front corner and the nose, a little rounded.
        f.frect(ox + 147, oy + 25, 2, 10, body)
        // Rear deck, and the tail fin rising in a smooth slant.
        f.frect(ox, oy + 21, 96, 3, body)
        for r in 12..<21 {
            f.frect(ox + 3, oy + r, 3 + (r - 12) * 2, 1, body)
        }
        f.frect(ox + 3, oy + 9, 3, 3, chrome)
        // Hood, a little crowned toward the front.
        f.frect(ox + 102, oy + 21, 42, 3, body)
        f.frect(ox + 108, oy + 20, 30, 1, body)
        // Cabin: two seat backs with their headrests, the windshield leaning back.
        for seat in [27, 57] {
            f.frect(ox + seat, oy + 9, 9, 15, grey)
            f.frect(ox + seat + 1, oy + 7, 7, 2, grey)
            f.frect(ox + seat + 1, oy + 11, 1, 11, black)
        }
        f.fline(ox + 85, oy + 7, ox + 100, oy + 22, chrome, thick: 2)
        // Door seams and handle.
        f.frect(ox + 42, oy + 25, 2, 11, black)
        f.frect(ox + 81, oy + 25, 2, 11, black)
        f.frect(ox + 72, oy + 27, 5, 2, chrome)
        // The side chrome and the sill.
        f.frect(ox + 12, oy + 30, 120, 2, chrome)
        f.frect(ox + 18, oy + 39, 108, 3, grey)
        // Bumpers, the grille bars and the headlight.
        f.frect(ox + 144, oy + 33, 8, 9, chrome)
        f.frect(ox + 145, oy + 32, 6, 1, chrome)
        f.frect(ox, oy + 36, 6, 6, chrome)
        f.frect(ox + 144, oy + 25, 6, 2, chrome)
        f.frect(ox + 144, oy + 30, 6, 2, chrome)
        f.fdisc(Double(ox + 142), Double(oy + 25), 4.0, gold)
        f.frect(ox, oy + 27, 3, 3, white)

        for (cx, cy) in wheelCentres {
            wheel(
                &f, cx: ox + cx * PixelFrame.scale + 1, cy: oy + cy * PixelFrame.scale + 1,
                p: p, spin: spin, c: c)
        }
    }

    /// A wheel on the fine grid, centred on pixel (`cx`, `cy`): a black arch
    /// and tyre, a white wall, a chrome hub, and four spokes that turn four
    /// whole turns a loop.
    static func wheel(
        _ f: inout PixelFrame, cx: Int, cy: Int, p: Double, spin: Bool,
        c: [Character: UInt32]
    ) {
        let black = c["I"] ?? 0
        let white = c["J"] ?? 0
        let grey = c["K"] ?? 0
        let chrome = c["L"] ?? 0
        let mx = Double(cx) + 0.5
        let my = Double(cy) + 0.5
        f.fdisc(mx, my, 22.5, black, maxY: cy)
        f.fdisc(mx, my, 19.5, black)
        f.fdisc(mx, my, 13.5, white)
        f.fdisc(mx, my, 7.5, chrome)
        let turn = spin ? 2 * Double.pi * 4 * p : 0
        for k in 0..<4 {
            let a = turn + Double(k) * Double.pi / 2
            f.fline(
                cx + Int((3 * cos(a)).rounded()), cy + Int((3 * sin(a)).rounded()),
                cx + Int((12 * cos(a)).rounded()), cy + Int((12 * sin(a)).rounded()), grey,
                thick: 2)
        }
        f.fdisc(mx, my, 2.5, grey)
    }
}

/// People and small things the scenes share. All positions here are on the
/// fine grid (pixels), because people and notes move in fine steps.
enum PixelPeople {
    /// A head centred on pixel (`cx`, `cy`): a skin disc with a cap of hair
    /// on top, and hair streaming behind when `hairBack` (pixels) is above 0.
    static func head(
        _ f: inout PixelFrame, cx: Int, cy: Int, skin: UInt32, hair: UInt32,
        hairBack: Int = 0
    ) {
        let mx = Double(cx) + 0.5
        let my = Double(cy) + 0.5
        f.fdisc(mx, my, 10.5, skin)
        f.fdisc(mx, my, 11.5, hair, maxY: cy - 4)
        if hairBack > 0 {
            f.frect(cx - 10 - hairBack, cy - 6, hairBack + 3, 6, hair)
            f.frect(cx - 10 - hairBack + 3, cy, max(hairBack - 2, 1), 4, hair)
        }
    }

    /// A music note with its top-left at pixel (`x`, `y`): a stem, a round
    /// head and a flag.
    static func note(_ f: inout PixelFrame, x: Int, y: Int, _ rgb: UInt32) {
        f.frect(x + 6, y, 2, 15, rgb)
        f.fdisc(Double(x) + 4.5, Double(y) + 15, 4.5, rgb)
        f.fline(x + 8, y + 1, x + 13, y + 6, rgb, thick: 2)
    }
}
