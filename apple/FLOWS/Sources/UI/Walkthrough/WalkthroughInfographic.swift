// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import SwiftUI

/// The walkthrough's first screen (owner, 2026-11-14): a moving picture of
/// what FLOWS is. Seven kinds of official feeds pour into one map, and the
/// twelve things FLOWS does light up one after another. It fills the window
/// in place of a pixel scene and a question card. Reduce Motion shows all of
/// it at rest.
struct WalkthroughInfographic: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var began = Date()

    struct Point: Identifiable, Sendable {
        let id: Int
        let symbol: String
        let title: String
        let detail: String
    }

    /// The feeds that pour into the map, left to right.
    static let feeds: [(symbol: String, name: String)] = [
        ("cloud.bolt.rain.fill", "Weather"), ("drop.fill", "Water"), ("flame.fill", "Fire"),
        ("wind", "Air"), ("atom", "Radiation"), ("waveform.path.ecg", "Quakes"),
        ("road.lanes", "Roads"),
    ]

    static let points: [Point] = [
        Point(
            id: 0, symbol: "lock.shield.fill", title: "Stays on your phone",
            detail: "All data is local. FLOWS collects nothing."),
        Point(
            id: 1, symbol: "square.3.layers.3d.down.right", title: "One map you can read",
            detail: "Weather, water, fire, air, radiation, quake and road feeds in one place."),
        Point(
            id: 2, symbol: "water.waves", title: "Rain or a flooded road",
            detail: "It knows a forecast of rain from a road that is under water now."),
        Point(
            id: 3, symbol: "leaf.fill", title: "Climate and season",
            detail: "Routes fit the place and the time of year."),
        Point(
            id: 4, symbol: "mountain.2.fill", title: "A flood model",
            detail: "It reads the shape of the land to see where water goes."),
        Point(
            id: 5, symbol: "wifi.slash", title: "Open and offline-tough",
            detail: "It shows its sources and keeps working with no signal."),
        Point(
            id: 6, symbol: "truck.box.fill", title: "Trucker mode",
            detail: "Low bridges, weight limits and steep grades."),
        Point(
            id: 7, symbol: "car.side.fill", title: "Vehicle and towing",
            detail: "Fits what you drive and what you pull."),
        Point(
            id: 8, symbol: "tram.fill", title: "Every way to travel",
            detail: "Car, bus, train, ferry or plane, in any mix."),
        Point(
            id: 9, symbol: "brain", title: "Learns your trips",
            detail: "It learns on your phone and nowhere else."),
        Point(
            id: 10, symbol: "map.fill", title: "Risk map",
            detail: "See the risk on the road ahead at a glance."),
        Point(
            id: 11, symbol: "bell.badge.fill", title: "Live alerts",
            detail: "Every official government channel across North America."),
    ]

    private static let ink = Color.white
    private static let accent = Theme.cta

    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { context in
                let t = reduceMotion ? 1000 : context.date.timeIntervalSince(began)
                content(size: geo.size, t: t)
            }
        }
        .background(
            LinearGradient(
                colors: [
                    Color(red: 0.03, green: 0.09, blue: 0.16), Color(red: 0.05, green: 0.19, blue: 0.26),
                ],
                startPoint: .top, endPoint: .bottom
            )
            .ignoresSafeArea()
        )
        .onAppear { began = Date() }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private func content(size: CGSize, t: Double) -> some View {
        let wide = size.width > size.height
        // Room for the mute button on top and Back and Next below.
        let top: CGFloat = wide ? 12 : 44
        let bottom = Theme.tapMinimum + 28
        if wide {
            let columns = size.width * 0.6 > 1000 ? 4 : 3
            // A phone on its side: the tiles need the width, and their top
            // corner is the mute button's.
            let small = size.height < 500
            HStack(alignment: .center, spacing: GoldenLive.gap(20)) {
                VStack(spacing: GoldenLive.gap(12)) {
                    header(compact: size.height < 500)
                    funnel(t: t).frame(maxHeight: size.height < 500 ? 96 : 170)
                }
                .frame(width: size.width * (small ? 0.30 : 0.34))
                grid(columns: columns, t: t, tight: size.height < 500, dense: small)
            }
            .goldenPadding(.leading, 20)
            .padding(.trailing, small ? 60 : 20)
            .padding(.top, top)
            .padding(.bottom, bottom)
            .frame(width: size.width, height: size.height)
        } else {
            VStack(spacing: GoldenLive.gap(10)) {
                header(compact: size.height < 760)
                funnel(t: t).goldenFrame(maxHeight: 110)
                grid(columns: 2, t: t, tight: size.height < 900)
                Spacer(minLength: 0)
            }
            .goldenPadding(.horizontal, 16)
            .padding(.top, top)
            .padding(.bottom, bottom)
            .frame(width: size.width, height: size.height)
        }
    }

    private func header(compact: Bool) -> some View {
        VStack(spacing: GoldenLive.gap(4)) {
            HStack(spacing: GoldenLive.gap(10)) {
                WalkthroughAppIcon(size: compact ? 40 : 56)
                Text("FLOWS")
                    .scaledFont(size: compact ? 26 : 34, weight: .heavy)
                    .foregroundStyle(Self.ink)
            }
            Text("Foster Logistics, Operations, Weather, and Safety")
                .scaledFont(size: compact ? 11 : 13, weight: .semibold)
                .foregroundStyle(Self.ink.opacity(0.85))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// The feeds in a row, dots running down from each into one map.
    private func funnel(t: Double) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(Array(Self.feeds.enumerated()), id: \.offset) { _, feed in
                    VStack(spacing: 2) {
                        Image(systemName: feed.symbol)
                            .scaledFont(size: 14, weight: .semibold)
                            .foregroundStyle(Self.accent)
                            .goldenFrame(height: 18)
                        Text(feed.name)
                            .scaledFont(size: 8, weight: .semibold)
                            .foregroundStyle(Self.ink.opacity(0.8))
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            Canvas { context, size in
                let count = Self.feeds.count
                let end = CGPoint(x: size.width / 2, y: size.height)
                for index in 0..<count {
                    let start = CGPoint(
                        x: size.width * (CGFloat(index) + 0.5) / CGFloat(count), y: 0)
                    var line = Path()
                    line.move(to: start)
                    line.addQuadCurve(to: end, control: CGPoint(x: start.x, y: size.height * 0.7))
                    context.stroke(line, with: .color(Self.ink.opacity(0.12)), lineWidth: 1)
                    for dot in 0..<3 {
                        // Each dot runs the curve in 2.4 s, a third apart.
                        let phase = (t / 2.4 + Double(dot) / 3 + Double(index) * 0.11)
                            .truncatingRemainder(dividingBy: 1)
                        let u = CGFloat(phase)
                        let control = CGPoint(x: start.x, y: size.height * 0.7)
                        let x = (1 - u) * (1 - u) * start.x + 2 * (1 - u) * u * control.x + u * u * end.x
                        let y = (1 - u) * (1 - u) * start.y + 2 * (1 - u) * u * control.y + u * u * end.y
                        let rect = CGRect(x: x - 2.5, y: y - 2.5, width: 5, height: 5)
                        context.fill(
                            Path(ellipseIn: rect), with: .color(Self.accent.opacity(0.35 + 0.65 * (1 - u))))
                    }
                }
            }
            .goldenFrame(minHeight: 24)
            .accessibilityHidden(true)
            Image(systemName: "map.circle.fill")
                .scaledFont(size: 26, weight: .bold)
                .foregroundStyle(Self.accent, Self.ink.opacity(0.15))
                .accessibilityLabel("One map")
        }
    }

    /// The twelve points: each fades in after the one before it, then they
    /// light up in turn.
    private func grid(columns: Int, t: Double, tight: Bool, dense: Bool = false) -> some View {
        let shown = Int(max(t - 0.4, 0) / 0.22)
        let allIn = 0.4 + 0.22 * Double(Self.points.count) + 0.6
        let lit = t > allIn && t < 999 ? Int((t - allIn) / 1.8) % Self.points.count : -1
        return Grid(horizontalSpacing: 8, verticalSpacing: dense ? 4 : tight ? 6 : 8) {
            ForEach(0..<((Self.points.count + columns - 1) / columns), id: \.self) { row in
                GridRow {
                    ForEach(0..<columns, id: \.self) { column in
                        let index = row * columns + column
                        if index < Self.points.count {
                            tile(Self.points[index], lit: index == lit, tight: tight, dense: dense)
                                .opacity(index < shown ? 1 : 0)
                                .offset(y: index < shown ? 0 : 6)
                                .animation(.easeOut(duration: 0.35), value: index < shown)
                        } else {
                            Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                        }
                    }
                }
            }
        }
        // Rows take the height of their words; the grid sits in the middle.
        .fixedSize(horizontal: false, vertical: true)
    }

    private func tile(_ point: Point, lit: Bool, tight: Bool, dense: Bool) -> some View {
        HStack(alignment: .center, spacing: GoldenLive.gap(8)) {
            Image(systemName: point.symbol)
                .scaledFont(size: tight ? 14 : 20, weight: .semibold)
                .foregroundStyle(lit ? Theme.onCTA : Self.accent)
                .frame(width: tight ? 20 : 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(point.title)
                    .scaledFont(size: tight ? 11 : 15, weight: .bold)
                    .foregroundStyle(lit ? Theme.onCTA : Self.ink)
                    // On a small screen the words wrap at one size: shrinking
                    // gave twelve tiles twelve sizes and still cut some short.
                    // Two lines everywhere: one line cut titles short on a
                    // wide screen with narrow tiles ("Stays on your…").
                    .lineLimit(2)
                    .minimumScaleFactor(tight ? 1 : 0.75)
                    .fixedSize(horizontal: false, vertical: true)
                Text(point.detail)
                    .scaledFont(size: tight ? 9 : 12)
                    .foregroundStyle((lit ? Theme.onCTA : Self.ink).opacity(0.85))
                    .lineLimit(tight ? 4 : 3)
                    .minimumScaleFactor(tight ? 1 : 0.75)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .goldenPadding(.horizontal, 8)
        .padding(.vertical, dense ? 3 : tight ? 5 : 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(
            lit ? Self.accent : Self.ink.opacity(0.08),
            in: RoundedRectangle(cornerRadius: GoldenLive.gap(10), style: .continuous)
        )
        .animation(.easeInOut(duration: 0.4), value: lit)
        .accessibilityElement(children: .combine)
    }
}
