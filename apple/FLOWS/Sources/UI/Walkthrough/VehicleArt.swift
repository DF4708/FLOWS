// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import SwiftUI

/// Hand-drawn vehicle art for the shapes the symbol set has no real views for:
/// the 18 wheeler, box truck, van, pickup, motorcycle and bus. Each has a
/// top, rear, front and side drawing, so the marker faces the way it is
/// driving: the back while the camera follows, the roof from above, the side
/// in a turn (owner, 2026-11-19).
///
/// A drawing is a short list of layers on a 100 by 100 sheet: the body in the
/// vehicle's colour, tyres, glass, lights and shading on top. Rear, front and
/// top views stand upright (the nose of the top view points up, so turning the
/// marker turns the nose); side views point right and the caller flips them.
/// A drawing's name is `flows.<shape>.<aspect>`, which is how the marker tells
/// it from an SF Symbol.
enum VehicleArt {
    enum Role { case body, tire, glass, shade, shine, seam, trim, tail, head, amber }

    struct Layer {
        let path: Path
        let role: Role
        /// Above zero the path is a line of this width, not a filled shape.
        var width: CGFloat = 0
    }

    static let prefix = "flows."

    static func isCustom(_ name: String) -> Bool { name.hasPrefix(prefix) }

    /// The name that draws `shape` from `aspect` (`flows.semi.rear`).
    static func name(shape: String, aspect: String) -> String {
        "\(prefix)\(shape).\(aspect)"
    }

    /// Does this drawing show the front or back, where a turn leans it?
    static func isUpright(_ name: String) -> Bool {
        name.hasSuffix(".rear") || name.hasSuffix(".front")
    }

    static func layers(for name: String) -> [Layer] {
        let parts = name.split(separator: ".").map(String.init)
        guard parts.count == 3 else { return [] }
        var b = Builder()
        switch (parts[1], parts[2]) {
        case ("semi", "rear"): b.semiRear()
        case ("box", "rear"): b.boxRear()
        case ("van", "rear"): b.vanRear()
        case ("pickup", "rear"): b.pickupRear()
        case ("motorcycle", "rear"): b.motorcycleRear()
        case ("bus", "rear"): b.busRear()
        case ("semi", "front"): b.semiFront()
        case ("box", "front"): b.boxFront()
        case ("van", "front"): b.vanFront()
        case ("pickup", "front"): b.pickupFront()
        case ("motorcycle", "front"): b.motorcycleFront()
        case ("bus", "front"): b.busFront()
        case ("semi", "top"): b.semiTop()
        case ("box", "top"): b.boxTop()
        case ("van", "top"): b.vanTop()
        case ("pickup", "top"): b.pickupTop()
        case ("motorcycle", "top"): b.motorcycleTop()
        case ("bus", "top"): b.busTop()
        case ("semi", "side"): b.semiSide()
        case ("box", "side"): b.boxSide()
        case ("van", "side"): b.vanSide()
        case ("pickup", "side"): b.pickupSide()
        case ("motorcycle", "side"): b.motorcycleSide()
        case ("bus", "side"): b.busSide()
        default: break
        }
        return b.layers
    }
}

// MARK: - The view

/// Draws one named drawing at the marker's size, with the white edge the
/// symbol glyph has (`outline`) or as a plain white shape for the disc
/// marker (`mono`).
struct VehicleArtCanvas: View {
    let name: String
    let tint: Color
    var outline = true
    /// White shape with dim details, for the round marker.
    var mono = false
    /// Degrees the back or front view leans into a turn: it also narrows and
    /// slants, so the vehicle reads as turning, not just tilted.
    var lean: Double = 0

    var body: some View {
        Canvas { context, size in
            var c = context
            let unit = min(size.width, size.height) / 100 * 0.9
            c.translateBy(x: size.width / 2, y: size.height / 2)
            if VehicleArt.isUpright(name), lean != 0 {
                let r = lean * .pi / 180
                c.concatenate(CGAffineTransform(a: cos(r * 1.2), b: 0, c: sin(r * 0.7), d: 1, tx: 0, ty: 0))
            }
            c.scaleBy(x: unit, y: unit)
            c.translateBy(x: -50, y: -50)
            let layers = VehicleArt.layers(for: name)
            let edge = 3.2 / unit
            if outline {
                for l in layers where l.width == 0 && Self.hasEdge(l.role) {
                    c.stroke(
                        l.path, with: .color(.white),
                        style: StrokeStyle(lineWidth: edge, lineCap: .round, lineJoin: .round))
                    c.fill(l.path, with: .color(.white))
                }
            }
            for l in layers {
                let shading = GraphicsContext.Shading.color(color(for: l.role))
                if l.width > 0 {
                    c.stroke(
                        l.path, with: shading,
                        style: StrokeStyle(lineWidth: l.width, lineCap: .round, lineJoin: .round))
                } else {
                    c.fill(l.path, with: shading)
                }
            }
        }
    }

    private static func hasEdge(_ role: VehicleArt.Role) -> Bool {
        role == .body || role == .tire || role == .trim
    }

    private func color(for role: VehicleArt.Role) -> Color {
        switch role {
        case .body: return mono ? .white : tint
        case .tire: return mono ? .white : Color(white: 0.12)
        case .glass: return mono ? .black.opacity(0.45) : Color(red: 0.10, green: 0.17, blue: 0.27)
        case .shade: return .black.opacity(mono ? 0.3 : 0.26)
        case .shine: return .white.opacity(mono ? 0 : 0.34)
        case .seam: return .black.opacity(mono ? 0.35 : 0.42)
        case .trim: return mono ? .white : Color(white: 0.84)
        case .tail: return mono ? .black.opacity(0.4) : Color(red: 0.92, green: 0.10, blue: 0.10)
        case .head: return mono ? .black.opacity(0.25) : Color(red: 1.0, green: 0.96, blue: 0.72)
        case .amber: return mono ? .black.opacity(0.3) : Color(red: 1.0, green: 0.62, blue: 0.05)
        }
    }
}

// MARK: - Drawing helpers

extension VehicleArt {
    struct Builder {
        var layers: [Layer] = []

        mutating func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat, _ role: Role) {
            layers.append(
                Layer(path: Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r), role: role))
        }

        mutating func oval(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ role: Role) {
            layers.append(Layer(path: Path(ellipseIn: CGRect(x: x, y: y, width: w, height: h)), role: role))
        }

        mutating func wheel(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat) {
            oval(cx - r, cy - r, r * 2, r * 2, .tire)
            oval(cx - r * 0.5, cy - r * 0.5, r, r, .trim)
            oval(cx - r * 0.18, cy - r * 0.18, r * 0.36, r * 0.36, .shade)
        }

        mutating func poly(_ pts: [(CGFloat, CGFloat)], _ r: CGFloat, _ role: Role) {
            layers.append(Layer(path: Self.rounded(pts, r), role: role))
        }

        mutating func line(
            _ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat, _ w: CGFloat,
            _ role: Role = .seam
        ) {
            var p = Path()
            p.move(to: CGPoint(x: x1, y: y1))
            p.addLine(to: CGPoint(x: x2, y: y2))
            layers.append(Layer(path: p, role: role, width: w))
        }

        /// A closed shape through `pts` with every corner rounded to `r`.
        static func rounded(_ pts: [(CGFloat, CGFloat)], _ r: CGFloat) -> Path {
            var p = Path()
            let n = pts.count
            guard n > 2 else { return p }
            let pt = pts.map { CGPoint(x: $0.0, y: $0.1) }
            let first = CGPoint(x: (pt[0].x + pt[n - 1].x) / 2, y: (pt[0].y + pt[n - 1].y) / 2)
            p.move(to: first)
            for i in 0..<n {
                let next = pt[(i + 1) % n]
                p.addArc(tangent1End: pt[i], tangent2End: next, radius: r)
            }
            p.closeSubpath()
            return p
        }
    }
}

// MARK: - Rear views (the camera behind the vehicle)

extension VehicleArt.Builder {
    /// Mud flap, dual tyres seen from behind.
    private mutating func rearTyres(_ xs: [CGFloat], top: CGFloat, w: CGFloat, h: CGFloat) {
        for x in xs { rect(x, top, w, h, w * 0.35, .tire) }
    }

    mutating func semiRear() {
        rearTyres([11, 77], top: 64, w: 12, h: 30)
        rect(24, 64, 52, 12, 2, .shade)
        rect(20, 5, 60, 70, 4, .body)
        rect(20, 5, 60, 7, 3, .shine)
        for y in [20, 33, 46] as [CGFloat] { rect(22, y, 56, 1.4, 0.7, .shade) }
        rect(48.8, 12, 2.4, 52, 1, .seam)
        for y in [18, 40, 60] as [CGFloat] {
            rect(26, y, 3, 7, 1.5, .trim)
            rect(71, y, 3, 7, 1.5, .trim)
        }
        rect(22, 66, 56, 2.2, 1, .amber)
        rect(21, 58, 9, 7, 2, .tail)
        rect(70, 58, 9, 7, 2, .tail)
        rect(26, 76, 48, 4.5, 2, .trim)
        rect(30, 82, 10, 12, 2.5, .shade)
        rect(60, 82, 10, 12, 2.5, .shade)
        rect(16, 20, 4, 14, 2, .tire)
        rect(80, 20, 4, 14, 2, .tire)
    }

    mutating func boxRear() {
        rearTyres([14, 74], top: 62, w: 12, h: 30)
        rect(22, 7, 56, 66, 5, .body)
        rect(22, 7, 56, 7, 3.5, .shine)
        rect(27, 18, 46, 46, 2, .shade)
        for y in [24, 30, 36, 42, 48, 54, 60] as [CGFloat] { rect(27, y, 46, 1.2, 0.6, .seam) }
        rect(44, 64, 12, 3, 1.5, .trim)
        rect(23, 60, 8, 9, 2, .tail)
        rect(69, 60, 8, 9, 2, .tail)
        rect(24, 74, 52, 6, 3, .trim)
        rect(40, 82, 20, 5, 1.5, .shade)
        rect(18, 24, 4, 12, 2, .tire)
        rect(78, 24, 4, 12, 2, .tire)
    }

    mutating func vanRear() {
        rearTyres([19, 69], top: 64, w: 12, h: 28)
        rect(25, 8, 50, 70, 10, .body)
        rect(30, 9, 40, 6, 3, .shine)
        rect(30, 15, 17, 28, 4, .glass)
        rect(53, 15, 17, 28, 4, .glass)
        rect(48.9, 15, 2.2, 56, 1, .seam)
        rect(26, 46, 6, 18, 3, .tail)
        rect(68, 46, 6, 18, 3, .tail)
        rect(41, 62, 18, 8, 2, .trim)
        rect(23, 73, 54, 7, 3.5, .trim)
        rect(20, 28, 5, 9, 2, .tire)
        rect(75, 28, 5, 9, 2, .tire)
    }

    mutating func pickupRear() {
        rearTyres([12, 76], top: 60, w: 12, h: 30)
        rect(27, 6, 46, 36, 9, .body)
        rect(32, 12, 36, 17, 4, .glass)
        rect(20, 36, 60, 40, 5, .body)
        rect(20, 36, 60, 5, 2.5, .shine)
        rect(24, 44, 52, 28, 3, .shade)
        rect(44, 47, 12, 3, 1.5, .trim)
        rect(21, 42, 7, 16, 3, .tail)
        rect(72, 42, 7, 16, 3, .tail)
        rect(22, 74, 56, 6, 3, .trim)
        rect(41, 60, 18, 8, 2, .trim)
        rect(21, 22, 6, 10, 2, .tire)
        rect(73, 22, 6, 10, 2, .tire)
    }

    mutating func motorcycleRear() {
        rect(43.5, 58, 13, 38, 6.5, .tire)
        rect(37, 50, 26, 20, 9, .body)
        rect(59, 66, 7, 24, 3.5, .trim)
        rect(14, 31, 72, 5, 2.5, .tire)
        rect(8, 22, 12, 9, 3, .trim)
        rect(80, 22, 12, 9, 3, .trim)
        line(22, 33, 36, 40, 5, .shade)
        line(78, 33, 64, 40, 5, .shade)
        rect(33, 22, 34, 34, 12, .body)
        rect(37, 22, 26, 8, 4, .shine)
        rect(32, 14, 36, 8, 4, .body)
        oval(36, 2, 28, 22, .tire)
        rect(42, 52, 16, 7, 2.5, .tail)
    }

    mutating func busRear() {
        rearTyres([11, 77], top: 64, w: 12, h: 30)
        rect(17, 8, 66, 68, 8, .body)
        rect(30, 3, 40, 8, 4, .shade)
        rect(17, 8, 66, 6, 3, .shine)
        rect(24, 15, 52, 22, 4, .glass)
        rect(24, 42, 52, 16, 2, .shade)
        for y in [46, 51, 56] as [CGFloat] { rect(26, y, 48, 1.4, 0.7, .seam) }
        rect(19, 60, 9, 9, 2, .tail)
        rect(72, 60, 9, 9, 2, .tail)
        rect(46, 62, 8, 5, 1.5, .amber)
        rect(18, 76, 64, 6, 3, .trim)
        rect(14, 22, 3, 12, 1.5, .tire)
        rect(83, 22, 3, 12, 1.5, .tire)
    }
}

// MARK: - Front views (the camera facing the vehicle)

extension VehicleArt.Builder {
    mutating func semiFront() {
        rect(16, 0, 4, 44, 2, .trim)
        rect(80, 0, 4, 44, 2, .trim)
        rect(12, 66, 12, 28, 4, .tire)
        rect(76, 66, 12, 28, 4, .tire)
        rect(24, 8, 52, 68, 9, .body)
        rect(26, 8, 48, 7, 3.5, .shine)
        rect(28, 16, 44, 26, 4, .glass)
        rect(49, 16, 2, 26, 1, .seam)
        rect(30, 46, 40, 20, 3, .trim)
        for x in [36, 42, 48, 54, 60] as [CGFloat] { rect(x, 48, 1.8, 16, 0.9, .shade) }
        rect(24, 50, 9, 12, 3, .head)
        rect(67, 50, 9, 12, 3, .head)
        rect(21, 70, 58, 8, 3.5, .trim)
        rect(8, 22, 6, 18, 3, .tire)
        rect(86, 22, 6, 18, 3, .tire)
    }

    mutating func boxFront() {
        rect(21, 2, 58, 24, 4, .shade)
        rect(12, 64, 12, 28, 4, .tire)
        rect(76, 64, 12, 28, 4, .tire)
        rect(25, 20, 50, 56, 9, .body)
        rect(27, 20, 46, 6, 3, .shine)
        rect(29, 26, 42, 22, 4, .glass)
        rect(49, 26, 2, 22, 1, .seam)
        rect(33, 52, 34, 14, 3, .trim)
        for x in [39, 45, 51, 57] as [CGFloat] { rect(x, 54, 1.6, 10, 0.8, .shade) }
        rect(25, 52, 9, 10, 3, .head)
        rect(66, 52, 9, 10, 3, .head)
        rect(22, 70, 56, 7, 3, .trim)
        rect(10, 30, 6, 16, 3, .tire)
        rect(84, 30, 6, 16, 3, .tire)
    }

    mutating func vanFront() {
        rect(19, 64, 12, 28, 4, .tire)
        rect(69, 64, 12, 28, 4, .tire)
        rect(25, 8, 50, 70, 13, .body)
        rect(30, 9, 40, 5, 2.5, .shine)
        rect(30, 14, 40, 26, 6, .glass)
        rect(49, 14, 2, 26, 1, .seam)
        rect(36, 52, 28, 11, 3, .shade)
        rect(41, 54, 18, 7, 2, .trim)
        rect(26, 48, 10, 9, 3.5, .head)
        rect(64, 48, 10, 9, 3.5, .head)
        rect(23, 72, 54, 7, 3.5, .trim)
        rect(18, 32, 6, 11, 3, .tire)
        rect(76, 32, 6, 11, 3, .tire)
    }

    mutating func pickupFront() {
        rect(13, 60, 12, 30, 4, .tire)
        rect(75, 60, 12, 30, 4, .tire)
        rect(28, 6, 44, 34, 9, .body)
        rect(31, 10, 38, 22, 5, .glass)
        rect(49, 10, 2, 22, 1, .seam)
        rect(22, 32, 56, 44, 9, .body)
        rect(25, 33, 50, 5, 2.5, .shine)
        rect(32, 50, 36, 16, 3, .trim)
        for x in [38, 44, 50, 56] as [CGFloat] { rect(x, 52, 1.8, 12, 0.9, .shade) }
        rect(23, 46, 11, 10, 3.5, .head)
        rect(66, 46, 11, 10, 3.5, .head)
        rect(21, 71, 58, 7, 3, .trim)
        rect(19, 22, 6, 10, 2.5, .tire)
        rect(75, 22, 6, 10, 2.5, .tire)
    }

    mutating func motorcycleFront() {
        rect(43.5, 56, 13, 40, 6.5, .tire)
        line(40, 56, 46, 36, 3.5, .trim)
        line(60, 56, 54, 36, 3.5, .trim)
        rect(27, 46, 12, 24, 6, .body)
        rect(61, 46, 12, 24, 6, .body)
        rect(33, 22, 34, 28, 12, .body)
        rect(14, 28, 72, 5, 2.5, .tire)
        rect(8, 18, 12, 9, 3, .trim)
        rect(80, 18, 12, 9, 3, .trim)
        rect(38, 34, 24, 24, 11, .body)
        rect(41, 36, 18, 6, 3, .shine)
        oval(40, 42, 20, 16, .head)
        oval(34, 2, 32, 24, .tire)
        rect(40, 10, 20, 8, 3.5, .glass)
    }

    mutating func busFront() {
        rect(11, 64, 12, 30, 4, .tire)
        rect(77, 64, 12, 30, 4, .tire)
        rect(17, 8, 66, 68, 10, .body)
        rect(19, 8, 62, 6, 3, .shine)
        rect(23, 14, 54, 30, 5, .glass)
        rect(49, 14, 2, 30, 1, .seam)
        rect(35, 9, 30, 5, 2, .amber)
        rect(38, 54, 24, 12, 3, .shade)
        for x in [42, 47, 52, 57] as [CGFloat] { rect(x, 56, 1.4, 8, 0.7, .trim) }
        rect(21, 54, 12, 10, 4, .head)
        rect(67, 54, 12, 10, 4, .head)
        rect(17, 72, 66, 7, 3.5, .trim)
        rect(6, 22, 7, 18, 3, .tire)
        rect(87, 22, 7, 18, 3, .tire)
    }
}

// MARK: - Top views (nose up)

extension VehicleArt.Builder {
    mutating func semiTop() {
        rect(30, 14, 5, 16, 2, .tire)
        rect(65, 14, 5, 16, 2, .tire)
        rect(31, 66, 4, 26, 2, .tire)
        rect(65, 66, 4, 26, 2, .tire)
        rect(34, 36, 32, 62, 3, .body)
        rect(34, 36, 32, 4, 2, .shine)
        for y in [48, 58, 68, 78, 88] as [CGFloat] { rect(34, y, 32, 1.3, 0.6, .seam) }
        rect(40, 32, 20, 10, 3, .shade)
        rect(33, 4, 34, 33, 9, .body)
        rect(35, 6, 30, 7, 3, .glass)
        rect(38, 18, 24, 12, 3, .shade)
        rect(38, 18, 24, 3, 1.5, .shine)
        rect(24, 9, 9, 3.5, 1.7, .tire)
        rect(67, 9, 9, 3.5, 1.7, .tire)
    }

    mutating func boxTop() {
        rect(30, 12, 5, 14, 2, .tire)
        rect(65, 12, 5, 14, 2, .tire)
        rect(31, 66, 4, 24, 2, .tire)
        rect(65, 66, 4, 24, 2, .tire)
        rect(32, 34, 36, 62, 3, .body)
        rect(36, 38, 28, 54, 2, .shade)
        for y in [50, 62, 74] as [CGFloat] { rect(32, y, 36, 1.3, 0.6, .seam) }
        rect(33, 5, 34, 30, 9, .body)
        rect(35, 7, 30, 8, 3, .glass)
        rect(38, 20, 24, 10, 3, .shade)
        rect(38, 20, 24, 3, 1.5, .shine)
        rect(25, 10, 8, 3.5, 1.7, .tire)
        rect(67, 10, 8, 3.5, 1.7, .tire)
    }

    mutating func vanTop() {
        rect(30, 14, 4, 16, 2, .tire)
        rect(66, 14, 4, 16, 2, .tire)
        rect(30, 68, 4, 18, 2, .tire)
        rect(66, 68, 4, 18, 2, .tire)
        rect(33, 4, 34, 92, 13, .body)
        rect(36, 8, 28, 12, 4, .glass)
        rect(37, 26, 26, 50, 5, .shade)
        rect(37, 26, 26, 4, 2, .shine)
        rect(38, 84, 24, 5, 2, .glass)
        rect(25, 24, 8, 3.5, 1.7, .tire)
        rect(67, 24, 8, 3.5, 1.7, .tire)
    }

    mutating func pickupTop() {
        rect(30, 12, 4, 16, 2, .tire)
        rect(66, 12, 4, 16, 2, .tire)
        rect(30, 66, 4, 18, 2, .tire)
        rect(66, 66, 4, 18, 2, .tire)
        rect(33, 4, 34, 42, 10, .body)
        rect(36, 20, 28, 8, 3, .glass)
        rect(37, 29, 26, 14, 3, .shade)
        rect(37, 29, 26, 3, 1.5, .shine)
        rect(40, 8, 20, 8, 3, .shade)
        rect(33, 46, 34, 50, 4, .body)
        rect(36, 49, 28, 43, 2.5, .shade)
        rect(36, 49, 28, 43, 2.5, .shade)
        rect(33, 93, 34, 3.5, 1.7, .trim)
        rect(25, 18, 8, 3.5, 1.7, .tire)
        rect(67, 18, 8, 3.5, 1.7, .tire)
    }

    mutating func motorcycleTop() {
        rect(47, 3, 6, 24, 3, .tire)
        rect(46, 76, 8, 22, 4, .tire)
        line(50, 18, 50, 30, 3.5, .trim)
        rect(28, 24, 44, 4.5, 2.2, .tire)
        rect(23, 20, 9, 5, 2.5, .trim)
        rect(68, 20, 9, 5, 2.5, .trim)
        rect(41, 26, 18, 24, 8, .body)
        rect(44, 28, 12, 5, 2.5, .shine)
        rect(43, 58, 14, 24, 7, .body)
        rect(35, 44, 30, 22, 10, .body)
        line(36, 38, 30, 26, 4.5, .shade)
        line(64, 38, 70, 26, 4.5, .shade)
        oval(41, 46, 18, 18, .tire)
    }

    mutating func busTop() {
        rect(30, 12, 4, 16, 2, .tire)
        rect(66, 12, 4, 16, 2, .tire)
        rect(30, 68, 4, 20, 2, .tire)
        rect(66, 68, 4, 20, 2, .tire)
        rect(33, 3, 34, 94, 8, .body)
        rect(35, 5, 30, 7, 3, .glass)
        for y in [20, 34, 48] as [CGFloat] { rect(38, y, 24, 9, 2.5, .shade) }
        rect(36, 62, 28, 22, 4, .shade)
        rect(36, 62, 28, 3, 1.5, .shine)
        rect(35, 90, 30, 4.5, 2, .glass)
        rect(25, 10, 8, 3.5, 1.7, .tire)
        rect(67, 10, 8, 3.5, 1.7, .tire)
    }
}

// MARK: - Side views (pointing right)

extension VehicleArt.Builder {
    mutating func semiSide() {
        rect(4, 66, 94, 5, 2, .shade)
        rect(4, 14, 60, 54, 3.5, .body)
        rect(4, 14, 60, 6, 3, .shine)
        for x in [16, 28, 40, 52] as [CGFloat] { rect(x, 18, 1.3, 46, 0.6, .seam) }
        rect(4, 56, 60, 1.6, 0.8, .amber)
        rect(3, 52, 2.5, 8, 1, .tail)
        rect(64, 8, 3, 38, 1.5, .trim)
        poly([(66, 70), (66, 30), (74, 22), (84, 22), (90, 44), (98, 48), (98, 70)], 4, .body)
        poly([(70, 30), (75, 25), (83, 25), (87, 42), (70, 42)], 2, .glass)
        rect(70, 44, 14, 14, 2, .shade)
        rect(95, 56, 4, 7, 1.5, .head)
        rect(88, 62, 12, 6, 2, .trim)
        wheel(88, 74, 9)
        wheel(70, 74, 9)
        wheel(56, 74, 9)
        wheel(26, 74, 9)
        wheel(13, 74, 9)
    }

    mutating func boxSide() {
        rect(4, 66, 78, 5, 2, .shade)
        rect(3, 12, 60, 56, 4, .body)
        rect(3, 12, 60, 6, 3, .shine)
        rect(8, 22, 50, 38, 2, .shade)
        for y in [30, 38, 46, 54] as [CGFloat] { rect(8, y, 50, 1.2, 0.6, .seam) }
        rect(2, 56, 3, 9, 1, .tail)
        poly([(66, 70), (66, 30), (72, 22), (84, 22), (90, 42), (98, 48), (98, 70)], 4, .body)
        poly([(70, 30), (74, 25), (83, 25), (87, 40), (70, 40)], 2, .glass)
        rect(70, 44, 12, 12, 2, .shade)
        rect(95, 56, 4, 7, 1.5, .head)
        rect(88, 62, 12, 6, 2, .trim)
        wheel(86, 74, 9)
        wheel(26, 74, 9)
        wheel(14, 74, 9)
    }

    mutating func vanSide() {
        poly(
            [(3, 70), (3, 34), (9, 20), (60, 20), (80, 22), (90, 44), (98, 50), (98, 70)],
            6, .body)
        rect(5, 22, 54, 5, 2.5, .shine)
        poly([(10, 26), (28, 26), (28, 42), (10, 42)], 2, .glass)
        poly([(33, 26), (56, 26), (56, 42), (33, 42)], 2, .glass)
        poly([(62, 26), (74, 26), (85, 44), (62, 44)], 2, .glass)
        line(31, 24, 31, 62, 1.4)
        line(60, 24, 60, 62, 1.4)
        rect(3, 52, 3, 10, 1.2, .tail)
        rect(95, 55, 4, 7, 1.5, .head)
        rect(2, 62, 96, 5, 2.5, .trim)
        rect(14, 50, 14, 2, 1, .shade)
        wheel(24, 72, 10)
        wheel(78, 72, 10)
    }

    mutating func pickupSide() {
        poly(
            [(3, 72), (3, 42), (48, 42), (50, 24), (72, 24), (85, 42), (98, 47), (98, 72)],
            5, .body)
        rect(5, 42, 44, 4, 2, .shine)
        rect(6, 46, 40, 8, 2, .shade)
        poly([(54, 28), (71, 28), (80, 41), (54, 41)], 2, .glass)
        line(53, 29, 53, 62, 1.4)
        line(70, 42, 70, 62, 1.4)
        rect(3, 50, 3, 9, 1.2, .tail)
        rect(95, 54, 4, 7, 1.5, .head)
        rect(2, 66, 96, 5, 2.5, .trim)
        rect(56, 48, 7, 2, 1, .trim)
        wheel(22, 72, 10)
        wheel(78, 72, 10)
    }

    mutating func motorcycleSide() {
        wheel(20, 68, 15)
        wheel(80, 68, 15)
        line(80, 68, 70, 38, 3.6, .trim)
        rect(34, 52, 28, 14, 4, .shade)
        rect(24, 66, 26, 4, 2, .trim)
        poly([(24, 50), (28, 44), (46, 44), (54, 50), (42, 56), (28, 56)], 3, .body)
        poly([(44, 32), (64, 34), (68, 44), (56, 48), (44, 46)], 5, .body)
        rect(44, 33, 18, 4, 2, .shine)
        rect(22, 40, 26, 7, 3.5, .shade)
        poly([(32, 46), (38, 26), (50, 22), (58, 38), (50, 48)], 6, .body)
        line(52, 30, 68, 34, 5, .shade)
        oval(46, 4, 18, 18, .tire)
        rect(53, 9, 11, 6, 3, .glass)
        rect(70, 32, 6, 8, 3, .head)
        rect(15, 46, 7, 3, 1.5, .tail)
    }

    mutating func busSide() {
        rect(3, 12, 95, 58, 9, .body)
        rect(3, 12, 95, 6, 3, .shine)
        for x in [8, 24, 40, 56] as [CGFloat] { rect(x, 20, 13, 20, 2.5, .glass) }
        rect(72, 20, 8, 38, 2, .glass)
        rect(82, 20, 14, 24, 3, .glass)
        line(71, 18, 71, 62, 1.4)
        rect(3, 46, 95, 3, 1.5, .shade)
        rect(3, 52, 3, 8, 1.2, .tail)
        rect(95, 54, 4, 8, 1.5, .head)
        rect(3, 64, 95, 5, 2.5, .trim)
        rect(30, 5, 36, 8, 4, .shade)
        wheel(22, 72, 10)
        wheel(76, 72, 10)
    }
}
