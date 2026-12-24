// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import CoreGraphics
import SwiftUI

/// What the garage picture shows beyond the room itself.
struct GarageShow {
    typealias Tone = WalkthroughMarkSlider.Mark.Tone

    /// The picked vehicle alone, and its picture.
    var layer: PixelScenes.VehicleLayer?
    var image: CGImage?
    /// The bar that hangs from the roof at the Height slider's value: the
    /// height picked, the height FLOWS knows for the vehicle, and the colour
    /// of the slider's stretch. Nil before the height question.
    var bar: (feet: Double, known: Double?, tone: Tone?)?
    /// The jacks under the nose at the Steepest road slider's value, in
    /// degrees. Nil away from the steepest-road question.
    var lift: (degrees: Double, tone: Tone?)?
}

/// One walkthrough scene from the painted pictures (owner, 2026-11-14), laid
/// out on the 2000 x 667 stage every background shares and moved by the
/// clock. The radio and its notes show only while the radio is not muted;
/// the sky follows the "Screen light" pick.
struct PaintedSceneView: View {
    let scene: PixelScenes.Scene
    /// Seconds on the clock; 0 holds the still picture (Reduce Motion).
    let time: Double
    let light: WalkthroughArt.Light
    let muted: Bool
    /// Sound is really coming out of the station: the radio thumps.
    var playing = false
    /// The height of what covers the bottom of the window, in points.
    var clearBottom: CGFloat = 0
    /// The width of the card in the middle of the window's foot, in points
    /// (0 when it is not known).
    var clearMiddle: CGFloat = 0
    var garage = GarageShow()
    /// The wall clock's hands: hours (0..<12, with the part hour) and minutes.
    var clock: (hour: Double, minute: Double) = (10, 10)

    var body: some View {
        Canvas { gc, size in
            gc.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Self.darkFill))
            let name = WalkthroughArt.background(scene)
            guard let back = WalkthroughArt.image(name), size.width > 0, size.height > 0 else { return }
            let plan = Self.plan(scene)
            let room = max(size.height - clearBottom, 1)
            let stage = WalkthroughArt.stage
            var scale = max(size.width / stage.width, min(room / plan.ground, size.width / plan.mustSpan))
            var top = room - plan.ground * scale
            var middle = plan.focus
            var beside = false
            // The picture filling the whole window is best, when what matters
            // still shows: above the card, or beside it in a wide window.
            let cover = max(size.width / stage.width, size.height / stage.height)
            let side = (size.width - clearMiddle) / 2
            if plan.ground * cover <= room + 1 {
                scale = cover
                top = min(0, max(room - plan.ground * scale, size.height - stage.height * scale))
            } else if let subject = plan.subject, clearMiddle > 0 {
                let wide = subject.upperBound - subject.lowerBound
                let fit = min(cover, (side - 8) / wide)
                if fit >= scale, fit >= size.width / stage.width {
                    scale = fit
                    top = size.height - stage.height * scale
                    middle = (subject.lowerBound + subject.upperBound) / 2 + (size.width / 2 - side / 2) / scale
                    beside = true
                }
            }
            let shown = size.width / scale
            if beside {
                // Held still: the people stay beside the card.
            } else if scene == .cliffRoad {
                // The view follows the car when the window cannot show the whole road.
                middle = Self.carMiddle(time)
            } else if shown < plan.span.upperBound - plan.span.lowerBound, time != 0 {
                // A narrow window pans slowly over what matters.
                let slack = plan.span.upperBound - plan.span.lowerBound - shown
                middle = plan.span.lowerBound + shown / 2 + slack * (0.5 - 0.5 * cos(time * 2 * .pi / 24))
            }
            middle = min(max(middle, shown / 2), stage.width - shown / 2)
            let origin = CGPoint(x: size.width / 2 - middle * scale, y: top)

            var g = gc
            g.translateBy(x: origin.x, y: origin.y)
            g.scaleBy(x: scale, y: scale)

            // Room the picture does not reach: its first and last rows, smoothed
            // and stretched (drawn on the stage, so the sky's light tints them too).
            var soft = g
            soft.addFilter(.blur(radius: 46))
            if origin.y > 0, let high = WalkthroughArt.edge(name, top: true) {
                put(
                    &soft, high,
                    CGRect(
                        x: -200, y: -origin.y / scale - 200, width: stage.width + 400, height: origin.y / scale + 400))
            }
            let foot = origin.y + stage.height * scale
            if foot < size.height, let low = WalkthroughArt.edge(name, top: false) {
                put(
                    &soft, low,
                    CGRect(
                        x: -200, y: stage.height - 200, width: stage.width + 400,
                        height: (size.height - foot) / scale + 400))
            }

            switch scene {
            case .cliffRoad: drawCoast(&g, back)
            case .beach:
                // The radio stands where the card does not cover it.
                let left = middle - shown / 2
                drawBeach(&g, back, radioAt: beside ? left + ((size.width + clearMiddle) / 2 + 96) / scale : 1340)
            case .garage: drawGarage(&g, back)
            case .cottage: drawBedroom(&g, back)
            }
        }
        .accessibilityHidden(true)
    }

    private static let darkFill = Color(red: 0.07, green: 0.08, blue: 0.10)

    // MARK: - Framing

    /// How a scene sits in the window: the stage column kept in the middle,
    /// the stretch that matters (a narrower window pans over it), the least
    /// width a window must show, and the row that stays above the card.
    private struct Plan {
        let focus: CGFloat
        let span: ClosedRange<CGFloat>
        let mustSpan: CGFloat
        let ground: CGFloat
        /// The people a wide window may show beside the card instead of above it.
        var subject: ClosedRange<CGFloat>? = nil
    }

    private static func plan(_ scene: PixelScenes.Scene) -> Plan {
        switch scene {
        case .cliffRoad: Plan(focus: 1000, span: 0...2000, mustSpan: 420, ground: 500)
        case .beach: Plan(focus: 845, span: 600...1110, mustSpan: 480, ground: 650, subject: 640...1070)
        case .garage: Plan(focus: 1000, span: 330...1670, mustSpan: 1100, ground: 650)
        case .cottage: Plan(focus: 1000, span: 20...1960, mustSpan: 900, ground: 655)
        }
    }

    // MARK: - Small tools

    private func put(_ g: inout GraphicsContext, _ image: CGImage, _ rect: CGRect, hard: Bool = false) {
        let picture = Image(decorative: image, scale: 1)
        g.draw(g.resolve(hard ? picture.interpolation(.none) : picture), in: rect)
    }

    /// A named cut-out with its feet (bottom middle) at a spot, this tall.
    private func stand(_ g: inout GraphicsContext, _ name: String, feet: CGPoint, tall: CGFloat) {
        guard let image = WalkthroughArt.image(name) else { return }
        let wide = tall * CGFloat(image.width) / CGFloat(image.height)
        put(&g, image, CGRect(x: feet.x - wide / 2, y: feet.y - tall, width: wide, height: tall))
    }

    /// A cut-out with part of it (hair) moved by the wind. The part is given
    /// in shares of the picture; its rows slide sideways, more the farther
    /// they are from the held edge (`heldAtTop`), so the hair stays joined to
    /// the head.
    private func windblown(
        _ g: inout GraphicsContext, _ image: CGImage, _ rect: CGRect, parts: [(part: CGRect, heldAtTop: Bool)],
        reach: CGFloat
    ) {
        let places = parts.map {
            CGRect(
                x: rect.minX + $0.part.minX * rect.width, y: rect.minY + $0.part.minY * rect.height,
                width: $0.part.width * rect.width, height: $0.part.height * rect.height)
        }
        var rest = Path(rect.insetBy(dx: -reach * 2, dy: -2))
        for place in places { rest.addRect(place) }
        var still = g
        still.clip(to: rest, style: FillStyle(eoFill: true))
        put(&still, image, rect)
        guard time != 0 else {
            for place in places {
                var whole = g
                whole.clip(to: Path(place))
                put(&whole, image, rect)
            }
            return
        }
        let rows = 12
        for (place, held) in zip(places, parts.map(\.heldAtTop)) {
            for row in 0..<rows {
                let share = (CGFloat(row) + 0.5) / CGFloat(rows)
                let far = held ? share : 1 - share
                let slide = reach * far * far * CGFloat(sin(time * 5.2 - Double(far) * 3.4) * 0.7 - 0.5)
                var strip = g
                strip.clip(
                    to: Path(
                        CGRect(
                            x: place.minX - reach * 2, y: place.minY + place.height * CGFloat(row) / CGFloat(rows),
                            width: place.width + reach * 2.5, height: place.height / CGFloat(rows) + 0.5)))
                strip.translateBy(x: slide, y: 0)
                put(&strip, image, rect)
            }
        }
    }

    /// White gulls crossing the sky, wings beating.
    private func gulls(_ g: inout GraphicsContext, rows: [CGFloat], span: CGFloat) {
        for (n, row) in rows.enumerated() {
            let speed = 46 + Double(n) * 13
            let along = (time * speed + Double(n) * 730).truncatingRemainder(dividingBy: 2400) - 200
            let x = CGFloat(n % 2 == 0 ? along : 2000 - along)
            let y = row + CGFloat(sin(time * 0.7 + Double(n) * 2)) * 14
            let beat = CGFloat(sin(time * 7 + Double(n) * 1.7))
            let tip = span * (0.12 + 0.30 * beat)
            var wings = Path()
            wings.move(to: CGPoint(x: x - span / 2, y: y - tip))
            wings.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: x - span / 4, y: y - tip - span * 0.16))
            wings.addQuadCurve(
                to: CGPoint(x: x + span / 2, y: y - tip), control: CGPoint(x: x + span / 4, y: y - tip - span * 0.16))
            let line = StrokeStyle(lineWidth: span * 0.16, lineCap: .round, lineJoin: .round)
            g.stroke(
                wings, with: .color(.black.opacity(0.35)),
                style: StrokeStyle(lineWidth: span * 0.24, lineCap: .round, lineJoin: .round))
            g.stroke(wings, with: .color(.white), style: line)
        }
    }

    /// How much taller the radio stands right now: a quick swell that dies
    /// away, twice a second, only while sound is really playing. It is a
    /// steady thump, not the song's own beat: reading the beat out of a
    /// streamed station needs an audio tap with unsafe callbacks.
    private var thump: CGFloat {
        guard playing, !muted, time != 0 else { return 1 }
        let part = (time * 2).truncatingRemainder(dividingBy: 1)
        return 1 + 0.04 * CGFloat(exp(-6 * part))
    }

    /// Music notes rising from a spot (only while the radio plays aloud).
    private func notes(_ g: inout GraphicsContext, from spot: CGPoint, size: CGFloat) {
        guard !muted else { return }
        for n in 0..<3 {
            let life =
                time == 0 ? 0.3 + Double(n) * 0.25 : (time / 3.2 + Double(n) / 3).truncatingRemainder(dividingBy: 1)
            let x = spot.x + CGFloat(sin(life * 6 + Double(n) * 2)) * size * 0.5 + CGFloat(n - 1) * size * 0.5
            let y = spot.y - CGFloat(life) * size * 3
            var note = g
            note.opacity = min(1, life * 5) * (1 - life)
            let mark = Text(n == 1 ? "♫" : "♪").font(.system(size: size, weight: .bold))
            note.draw(mark.foregroundColor(.black.opacity(0.5)), at: CGPoint(x: x + 2, y: y + 2))
            note.draw(mark.foregroundColor(.white), at: CGPoint(x: x, y: y))
        }
    }

    /// The whole picture tinted for the "Screen light" pick: the painted
    /// sunset stays as it is, daytime turns the sky blue, night goes moonlit.
    private func tint(
        _ g: inout GraphicsContext, sky: Path, sun: CGPoint, sunRadius: CGFloat, horizon: CGFloat, sea: CGFloat = 130,
        water: Path? = nil, skyCutOut: (mask: CGImage, at: CGRect)? = nil
    ) {
        let all = Path(CGRect(x: 0, y: -3000, width: WalkthroughArt.stage.width, height: 6667))
        var sky = sky
        sky.addRect(CGRect(x: 0, y: -3000, width: WalkthroughArt.stage.width, height: 3000))
        switch light {
        case .sunset: return
        case .day:
            // One sun only: the painted setting sun is covered with sky first,
            // so the passes below turn that patch blue with the rest.
            var cover = g
            cover.clip(to: Path(CGRect(x: 0, y: -3000, width: WalkthroughArt.stage.width, height: 3000 + horizon)))
            cover.addFilter(.blur(radius: 16))
            cover.fill(
                Path(
                    ellipseIn: CGRect(
                        x: sun.x - sunRadius * 1.5, y: sun.y - sunRadius * 1.5, width: sunRadius * 3,
                        height: sunRadius * 3)),
                with: .color(Color(red: 0.98, green: 0.60, blue: 0.36)))
            let passes: [(GraphicsContext.BlendMode, Color)] = [
                (.hue, Color(red: 0.25, green: 0.55, blue: 0.95)),
                (.softLight, Color(red: 0.80, green: 0.92, blue: 1.0).opacity(0.75)),
            ]
            for (mode, colour) in passes {
                var pass = g
                pass.blendMode = mode
                pass.fill(sky, with: .color(colour))
                // Sky seen between trees: only where the cut-out says sky.
                guard let skyCutOut else { continue }
                pass.drawLayer { layer in
                    layer.fill(Path(skyCutOut.at), with: .color(colour))
                    layer.blendMode = .destinationIn
                    put(&layer, skyCutOut.mask, skyCutOut.at, hard: true)
                }
            }
            var cool = g
            cool.blendMode = .color
            cool.opacity = 0.55
            cool.fill(
                water ?? Path(CGRect(x: 0, y: horizon, width: WalkthroughArt.stage.width, height: sea)),
                with: .color(Color(red: 0.25, green: 0.50, blue: 0.80)))
            // The daytime sun stands high.
            let noon = CGPoint(x: sun.x, y: horizon * 0.34)
            let small = sunRadius * 0.62
            g.fill(
                Path(
                    ellipseIn: CGRect(
                        x: noon.x - small * 1.5, y: noon.y - small * 1.5, width: small * 3, height: small * 3)),
                with: .color(Color(red: 1.0, green: 0.98, blue: 0.85).opacity(0.28)))
            g.fill(
                Path(ellipseIn: CGRect(x: noon.x - small, y: noon.y - small, width: small * 2, height: small * 2)),
                with: .color(Color(red: 1.0, green: 0.97, blue: 0.80)))
        case .moon:
            // Moonlight has little colour: the sunset's orange is drained first.
            var pale = g
            pale.blendMode = .saturation
            pale.opacity = 0.6
            pale.fill(all, with: .color(.gray))
            var night = g
            night.blendMode = .multiply
            night.fill(all, with: .color(Color(red: 0.30, green: 0.38, blue: 0.70)))
            var disc = g
            disc.clip(to: Path(CGRect(x: 0, y: 0, width: WalkthroughArt.stage.width, height: horizon)))
            disc.fill(
                Path(
                    ellipseIn: CGRect(
                        x: sun.x - sunRadius, y: sun.y - sunRadius, width: sunRadius * 2, height: sunRadius * 2)),
                with: .color(Color(red: 0.90, green: 0.93, blue: 1.0)))
        }
    }

    /// The sky seen through a window: one sun or moon and a few far clouds
    /// passing behind the frame.
    private func windowSky(_ g: inout GraphicsContext, _ rect: CGRect, sun: CGPoint) {
        var sky = g
        sky.clip(to: Path(rect))
        let (high, low, disc, cloud): (Color, Color, Color, Color) =
            switch light {
            case .sunset:
                (
                    Color(red: 0.42, green: 0.26, blue: 0.56), Color(red: 1.0, green: 0.60, blue: 0.32),
                    Color(red: 1.0, green: 0.86, blue: 0.52), Color(red: 1.0, green: 0.74, blue: 0.70)
                )
            case .day:
                (
                    Color(red: 0.30, green: 0.58, blue: 0.93), Color(red: 0.74, green: 0.88, blue: 0.99),
                    Color(red: 1.0, green: 0.97, blue: 0.78), Color.white
                )
            case .moon:
                (
                    Color(red: 0.03, green: 0.05, blue: 0.14), Color(red: 0.12, green: 0.17, blue: 0.34),
                    Color(red: 0.92, green: 0.94, blue: 1.0), Color(red: 0.30, green: 0.35, blue: 0.52)
                )
            }
        sky.fill(
            Path(rect),
            with: .linearGradient(
                Gradient(colors: [high, low]), startPoint: CGPoint(x: rect.midX, y: rect.minY),
                endPoint: CGPoint(x: rect.midX, y: rect.maxY)))
        if light == .moon {
            for n in 0..<26 {
                let x = rect.minX + CGFloat((n * 389 + 71) % 1000) / 1000 * rect.width
                let y = rect.minY + CGFloat((n * 613 + 17) % 1000) / 1000 * rect.height * 0.8
                let glow = time == 0 ? 0.8 : 0.55 + 0.4 * sin(time * 1.6 + Double(n))
                sky.fill(Path(CGRect(x: x, y: y, width: 3, height: 3)), with: .color(.white.opacity(glow)))
            }
        }
        let spot = light == .sunset ? sun : CGPoint(x: sun.x, y: rect.minY + rect.height * 0.36)
        sky.fill(Path(ellipseIn: CGRect(x: spot.x - 34, y: spot.y - 34, width: 68, height: 68)), with: .color(disc))
        for n in 0..<3 {
            let lane = rect.width + 360
            let along = (time * (5 + Double(n) * 1.5) + Double(n) * 430 + 120).truncatingRemainder(
                dividingBy: Double(lane))
            let x = rect.minX - 180 + CGFloat(along)
            let y = rect.minY + rect.height * (0.22 + 0.2 * CGFloat(n))
            var puff = Path()
            puff.addEllipse(in: CGRect(x: x, y: y, width: 96, height: 26))
            puff.addEllipse(in: CGRect(x: x + 22, y: y - 14, width: 52, height: 30))
            puff.addEllipse(in: CGRect(x: x + 50, y: y - 6, width: 60, height: 26))
            sky.fill(puff, with: .color(cloud.opacity(0.9)))
        }
    }

    // MARK: - Coast

    /// The car's length on the stage, and where its middle is at a moment:
    /// across the whole road, left to right, every 26 seconds.
    private static let carLong: CGFloat = 230
    private static let roadRow: CGFloat = 457

    static func carMiddle(_ time: Double) -> CGFloat {
        guard time != 0 else { return 1000 }
        let lap = time.truncatingRemainder(dividingBy: 26) / 26
        return -carLong + CGFloat(lap) * (2000 + carLong * 2)
    }

    private func drawCoast(_ g: inout GraphicsContext, _ back: CGImage) {
        let stage = WalkthroughArt.stage
        put(&g, back, CGRect(origin: .zero, size: stage))

        // Light on the water.
        if time != 0 {
            for n in 0..<46 {
                let open = n < 34
                let x = open ? 1010 + CGFloat((n * 577 + 13) % 970) : 900 + CGFloat((n * 331) % 330)
                let y = open ? 318 + CGFloat((n * 263 + 31) % 84) : 512 + CGFloat((n * 127) % 70)
                let glow = sin(time * 2.3 + Double(n) * 1.9)
                guard glow > 0.2 else { continue }
                g.fill(
                    Path(CGRect(x: x, y: y, width: 9, height: 2)),
                    with: .color(Color(red: 1.0, green: 0.95, blue: 0.82).opacity(glow * 0.7)))
            }
        }

        // People on the little beach under the bridge, far away and small.
        let walkers: [(String, CGFloat, CGFloat, CGFloat)] = [
            ("wt_peopleA-1", 850, 628, 30), ("wt_peopleA-2", 905, 640, 26), ("wt_peopleB-2", 1010, 636, -44),
            ("wt_peopleB-4", 1070, 648, 22),
        ]
        for (n, walker) in walkers.enumerated() {
            let sway = CGFloat(sin(time * 0.5 + Double(n) * 1.3)) * walker.3
            let hop = abs(CGFloat(sin(time * 5 + Double(n)))) * 1.5
            stand(&g, walker.0, feet: CGPoint(x: walker.1 + sway, y: walker.2 - hop), tall: 30)
        }
        stand(&g, "wt_peopleA-3", feet: CGPoint(x: 940, y: 612), tall: 30)
        stand(&g, "wt_peopleB-1", feet: CGPoint(x: 1040, y: 612), tall: 30)
        let toss = time == 0 ? 0.5 : 0.5 - 0.5 * cos(time * 2.2)
        g.fill(
            Path(ellipseIn: CGRect(x: 950 + 80 * toss - 2.5, y: 586 - 26 * sin(toss * .pi) - 2.5, width: 5, height: 5)),
            with: .color(.white))

        // The car: its painted body, two wheels that turn, hair in the wind.
        if let car = WalkthroughArt.image("wt_car") {
            let long = Self.carLong
            let tall = long * CGFloat(car.height) / CGFloat(car.width)
            let wheel = long * 0.172
            let left = Self.carMiddle(time) - long / 2
            let top = Self.roadRow - wheel * 0.5 - tall * 0.87
            if let tyre = WalkthroughArt.image("wt_wheel") {
                let turn = Double(left) / Double(wheel / 2)
                for share in [0.238, 0.872] {
                    var spin = g
                    spin.translateBy(x: left + long * share, y: Self.roadRow - wheel / 2)
                    spin.rotate(by: .radians(turn))
                    put(&spin, tyre, CGRect(x: -wheel / 2, y: -wheel / 2, width: wheel, height: wheel))
                }
            }
            windblown(
                &g, car, CGRect(x: left, y: top, width: long, height: tall),
                parts: [
                    (CGRect(x: 0.300, y: 0.03, width: 0.072, height: 0.44), true),
                    (CGRect(x: 0.425, y: 0.0, width: 0.065, height: 0.10), false),
                ], reach: 3.5)
        }

        gulls(&g, rows: [120, 190, 250], span: 30)
        var sky = Path()
        sky.addLines([
            CGPoint(x: 300, y: 0), CGPoint(x: 2000, y: 0), CGPoint(x: 2000, y: 300), CGPoint(x: 1190, y: 300),
            // Down the far ridge, right to left.
            CGPoint(x: 1150, y: 301), CGPoint(x: 1135, y: 297), CGPoint(x: 1100, y: 288), CGPoint(x: 1050, y: 277),
            CGPoint(x: 1000, y: 267), CGPoint(x: 950, y: 252), CGPoint(x: 900, y: 237), CGPoint(x: 865, y: 228),
            CGPoint(x: 800, y: 232), CGPoint(x: 750, y: 229), CGPoint(x: 700, y: 214), CGPoint(x: 675, y: 204),
            CGPoint(x: 630, y: 187), CGPoint(x: 600, y: 174), CGPoint(x: 530, y: 176), CGPoint(x: 500, y: 169),
            CGPoint(x: 450, y: 149), CGPoint(x: 415, y: 136), CGPoint(x: 350, y: 142), CGPoint(x: 300, y: 137),
        ])
        sky.closeSubpath()
        // The open water, between the far shore and the road.
        var water = Path()
        water.addLines([
            CGPoint(x: 1190, y: 302), CGPoint(x: 2000, y: 302), CGPoint(x: 2000, y: 375), CGPoint(x: 1890, y: 415),
            CGPoint(x: 790, y: 415), CGPoint(x: 900, y: 372), CGPoint(x: 980, y: 345), CGPoint(x: 1160, y: 322),
        ])
        water.closeSubpath()
        // Left of the sky shape the sky shows between the trees.
        let between = WalkthroughArt.image("wt_coast_sky").map {
            (mask: $0, at: CGRect(x: 0, y: 0, width: 300, height: 140))
        }
        tint(&g, sky: sky, sun: CGPoint(x: 1626, y: 300), sunRadius: 60, horizon: 300, water: water, skyCutOut: between)
    }

    // MARK: - Beach

    private func drawBeach(_ g: inout GraphicsContext, _ back: CGImage, radioAt: CGFloat) {
        let stage = WalkthroughArt.stage
        let whole = CGRect(origin: .zero, size: stage)
        put(&g, back, whole)

        // The sea: each band of rows slides a little, out of step with the next.
        if time != 0 {
            let bands = 14
            for band in 0..<bands {
                let y = 300 + CGFloat(band) * 10
                var row = g
                row.clip(to: Path(CGRect(x: 0, y: y, width: stage.width, height: 10)))
                row.translateBy(x: CGFloat(sin(time * 1.1 + Double(band) * 0.8)) * (2 + CGFloat(band) * 0.45), y: 0)
                put(&row, back, whole.insetBy(dx: -12, dy: 0))
            }
        }
        // Daytime tints the sky and the sea only, so it goes on before the people;
        // moonlight falls on everything, so it goes on last.
        let beachTint = { (g: inout GraphicsContext) in
            tint(
                &g, sky: Path(CGRect(x: 0, y: 0, width: stage.width, height: 282)), sun: CGPoint(x: 1364, y: 282),
                sunRadius: 62, horizon: 282, sea: 190)
        }
        if light == .day { beachTint(&g) }
        gulls(&g, rows: [110, 170, 225], span: 34)

        if let couple = WalkthroughArt.image("wt_couple") {
            let wide: CGFloat = 430
            let tall = wide * CGFloat(couple.height) / CGFloat(couple.width)
            windblown(
                &g, couple, CGRect(x: 640, y: 628 - tall, width: wide, height: tall),
                parts: [
                    (CGRect(x: 0.20, y: 0.13, width: 0.26, height: 0.42), true),
                    (CGRect(x: 0.47, y: 0.0, width: 0.23, height: 0.16), false),
                ], reach: 5)
        }
        if !muted {
            stand(&g, "wt_radio", feet: CGPoint(x: radioAt, y: 626), tall: 112 * thump)
            notes(&g, from: CGPoint(x: radioAt, y: 505), size: 40)
        }
        if light != .day { beachTint(&g) }
    }

    // MARK: - Garage

    /// Stage pixels for each of the vehicle layer's pixels, and the floor row
    /// the tyres stand on.
    private static let vehicleScale: CGFloat = 4.4
    private static let garageFloor: CGFloat = 612

    private func colour(_ tone: GarageShow.Tone?) -> Color {
        switch tone {
        case .green?: Theme.riskGreen
        case .yellow?: Theme.riskYellow
        case .red?: Theme.riskRed
        case nil: Color(white: 0.75)
        }
    }

    private func drawGarage(_ g: inout GraphicsContext, _ back: CGImage) {
        let stage = WalkthroughArt.stage
        windowSky(&g, CGRect(x: 470, y: 96, width: 1060, height: 232), sun: CGPoint(x: 1000, y: 262))
        put(&g, back, CGRect(origin: .zero, size: stage))

        // The wall clock shows the real time.
        let middle = CGPoint(x: 1596, y: 194)
        for (turn, long, wide) in [(clock.hour / 12, 24.0, 5.0), (clock.minute / 60, 36.0, 3.5)] {
            let angle = turn * 2 * .pi
            var hand = Path()
            hand.move(to: middle)
            hand.addLine(
                to: CGPoint(x: middle.x + CGFloat(sin(angle) * long), y: middle.y - CGFloat(cos(angle) * long)))
            g.stroke(hand, with: .color(Color(white: 0.15)), style: StrokeStyle(lineWidth: wide, lineCap: .round))
        }
        g.fill(
            Path(ellipseIn: CGRect(x: middle.x - 4, y: middle.y - 4, width: 8, height: 8)),
            with: .color(Color(white: 0.15)))

        // Labels on the shelf boxes.
        let boxes: [CGPoint] = [
            CGPoint(x: 1750, y: 270), CGPoint(x: 1825, y: 282), CGPoint(x: 1750, y: 394), CGPoint(x: 1825, y: 404),
        ]
        for (n, box) in boxes.enumerated() {
            guard let label = WalkthroughArt.image("wt_label-\(n + 1)") else { continue }
            let wide: CGFloat = n % 2 == 0 ? 44 : 30
            let tall = wide * CGFloat(label.height) / CGFloat(label.width)
            put(&g, label, CGRect(x: box.x - wide / 2, y: box.y - tall / 2, width: wide, height: tall))
        }

        // The radio stands on the bench, and plays only while it is not muted.
        if !muted {
            stand(&g, "wt_radio", feet: CGPoint(x: 268, y: 412), tall: 84 * thump)
            notes(&g, from: CGPoint(x: 268, y: 318), size: 34)
        }

        // Steam from the mug.
        for n in 0..<2 {
            var wisp = Path()
            let base = CGPoint(x: 398 + CGFloat(n) * 12, y: 372)
            wisp.move(to: base)
            for step in 1...8 {
                let up = CGFloat(step) * 6
                let sway = CGFloat(sin(time * 2.2 + Double(step) * 0.8 + Double(n) * 2)) * (1.5 + up * 0.09)
                wisp.addLine(to: CGPoint(x: base.x + sway, y: base.y - up))
            }
            g.stroke(
                wisp, with: .color(.white.opacity(0.42)),
                style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
        }

        // The woman sweeps, looking out of the window.
        let sweep = time == 0 ? 0 : [0, 1, 2, 1][Int(time / 0.42) % 4]
        if let sweeper = WalkthroughArt.image("wt_sweeper-\(sweep + 1)") {
            let tall: CGFloat = 256
            let wide = tall * CGFloat(sweeper.width) / CGFloat(sweeper.height)
            put(&g, sweeper, CGRect(x: 520, y: 588 - tall, width: wide, height: tall))
        }

        guard let layer = garage.layer, let vehicle = garage.image else { return }
        let k = Self.vehicleScale
        let floor = Self.garageFloor
        let left = 1000 - CGFloat(layer.left + layer.right) / 2 * k
        let top = floor - CGFloat(layer.tyreRow) * k
        let rear = left + CGFloat(layer.rearWheel) * k
        let front = left + CGFloat(layer.frontWheel) * k

        // The vehicle's shadow on the floor.
        let span = CGFloat(layer.right - layer.left) * k
        g.fill(
            Path(ellipseIn: CGRect(x: 1000 - span / 2 - 14, y: floor - 9, width: span + 28, height: 30)),
            with: .color(.black.opacity(0.34)))

        // The same man under the car, his wrench at work up in the underside
        // (never past the top of the wheels), rolling a little.
        let work = time == 0 ? 0 : [0, 1, 2, 1][Int(time / 0.3) % 4]
        if let man = WalkthroughArt.image("wt_creeper-\(work + 1)") {
            let wide: CGFloat = 280
            let tall = wide * CGFloat(man.height) / CGFloat(man.width)
            let roll = CGFloat(sin(time * 0.9)) * 7
            var under = g
            under.clip(
                to: Path(CGRect(x: 0, y: floor - CGFloat(layer.wheelRadius) * k * 1.9, width: stage.width, height: 400))
            )
            put(
                &under, man,
                CGRect(x: (rear + front) / 2 - wide / 2 + roll, y: floor + 10 - tall, width: wide, height: tall))
        }

        // The vehicle; the jacks lift its nose by the steepest road picked.
        // The real angle picked, held back only so the roof stays in the room.
        let reach = max(left + CGFloat(layer.right) * k - rear, 1)
        let headroom = max(floor - CGFloat(layer.tyreRow - layer.top) * k - 40, 0)
        let steepest = Double(asin(min(headroom / reach, 1))) * 180 / .pi
        let shownTilt = min(garage.lift?.degrees ?? 0, steepest)
        var body = g
        body.translateBy(x: rear, y: floor)
        body.rotate(by: .degrees(-shownTilt))
        body.translateBy(x: -rear, y: -floor)
        put(
            &body, vehicle,
            CGRect(x: left, y: top, width: CGFloat(PixelScenes.width) * k, height: CGFloat(PixelScenes.height) * k),
            hard: true)

        if let lift = garage.lift {
            let rise = (front - rear) * CGFloat(sin(shownTilt * .pi / 180))
            let paint = colour(lift.tone)
            let edge = Color(white: 0.12)
            for x in [front - CGFloat(layer.wheelRadius) * k - 34, front + CGFloat(layer.wheelRadius) * k + 30] {
                let head = floor - CGFloat(layer.wheelRadius) * k * 0.75 - rise * (x - rear) / max(front - rear, 1)
                var jack = Path()
                jack.addLines([
                    CGPoint(x: x - 34, y: floor + 6), CGPoint(x: x + 34, y: floor + 6),
                    CGPoint(x: x + 13, y: floor - 20),
                    CGPoint(x: x - 13, y: floor - 20),
                ])
                jack.closeSubpath()
                jack.addRect(CGRect(x: x - 7, y: head, width: 14, height: floor - 20 - head))
                jack.addRect(CGRect(x: x - 18, y: head - 8, width: 36, height: 9))
                g.fill(jack, with: .color(paint))
                g.stroke(jack, with: .color(edge), lineWidth: 2.5)
            }
        }

        // The bar that hangs from the roof in front of the vehicle.
        if let bar = garage.bar {
            let perFoot = bar.known.map { CGFloat(layer.tyreRow - layer.top) * k / CGFloat(max($0, 1)) } ?? 46
            let y = max(26, floor - CGFloat(bar.feet) * perFoot)
            let from = left + CGFloat(layer.left) * k - 70
            let to = left + CGFloat(layer.right) * k + 70
            for x in [from + 24, to - 24] {
                var rope = Path()
                rope.move(to: CGPoint(x: x, y: 0))
                rope.addLine(to: CGPoint(x: x, y: y))
                g.stroke(rope, with: .color(Color(white: 0.2)), style: StrokeStyle(lineWidth: 4, dash: [9, 5]))
            }
            let beam = Path(roundedRect: CGRect(x: from, y: y - 13, width: to - from, height: 13), cornerRadius: 4)
            g.fill(beam, with: .color(colour(bar.tone)))
            g.stroke(beam, with: .color(Color(white: 0.12)), lineWidth: 2.5)
        }
    }

    // MARK: - Bedroom

    private func drawBedroom(_ g: inout GraphicsContext, _ back: CGImage) {
        let stage = WalkthroughArt.stage
        windowSky(&g, CGRect(x: 940, y: 70, width: 340, height: 290), sun: CGPoint(x: 1110, y: 290))
        put(&g, back, CGRect(origin: .zero, size: stage))

        // The man asleep, breathing.
        if let sleeper = WalkthroughArt.image("wt_sleeper") {
            let wide: CGFloat = 374
            let breath = 1 + 0.018 * CGFloat(sin(time * 1.25))
            let tall = wide * CGFloat(sleeper.height) / CGFloat(sleeper.width) * breath
            put(&g, sleeper, CGRect(x: 182, y: 440 - tall, width: wide, height: tall))
        }

        // The cat on its cushion, its tail moving smoothly.
        let pose = time == 0 ? 0 : [0, 1, 2, 3, 4, 3, 2, 1][Int(time / 0.24) % 8]
        if let cat = WalkthroughArt.image("wt_cat-\(pose + 1)") {
            let grow: CGFloat = 1.08
            let wide = CGFloat(cat.width) * grow
            let tall = CGFloat(cat.height) * grow
            put(&g, cat, CGRect(x: 486 - wide, y: 620 - tall, width: wide, height: tall))
        }

        // The words she types stay inside the screen.
        let screen = CGRect(x: 1697, y: 225, width: 84, height: 70)
        var words = g
        words.clip(to: Path(screen))
        let (columns, lines) = (11, 6)
        let typed = time == 0 ? 40 : Int(time * 7) % (columns * lines + 14)
        let ink = Color(red: 0.72, green: 1.0, blue: 0.74)
        for spot in 0..<min(typed, columns * lines) where (spot * 7 + spot / columns * 3) % 5 != 0 {
            words.fill(
                Path(
                    CGRect(
                        x: screen.minX + 5 + CGFloat(spot % columns) * 7,
                        y: screen.minY + 6 + CGFloat(spot / columns) * 10, width: 5, height: 6)),
                with: .color(ink))
        }
        if typed < columns * lines, Int(time * 3) % 2 == 0 {
            words.fill(
                Path(
                    CGRect(
                        x: screen.minX + 5 + CGFloat(typed % columns) * 7,
                        y: screen.minY + 6 + CGFloat(typed / columns) * 10, width: 6, height: 7)),
                with: .color(.white))
        }

        if let typist = WalkthroughArt.image("wt_typist") {
            let tall: CGFloat = 290
            let wide = tall * CGFloat(typist.width) / CGFloat(typist.height)
            put(&g, typist, CGRect(x: 1474, y: 286, width: wide, height: tall))
        }
        notes(&g, from: CGPoint(x: 1742, y: 196), size: 34)
    }
}
