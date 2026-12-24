// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import SwiftUI

/// The rest window (W11): "Rest in 87 mi" from the rest clock. Its small X
/// tucks it into a round bed icon in the strip, and the id `"rest"` in
/// `collapsedPanels` remembers that. It breathes yellow when a rest is near
/// and red when it is due, and while the trip-too-long pop-up shows.
enum RestPresence {
    /// The window stands for the whole drive once the clock knows how far the
    /// next rest is (owner, 2026-11-15); it only breathes when a rest is near.
    static func applies(_ state: RestState) -> Bool {
        state.phase != .ok || state.tooLong != .none || state.milesToRest != nil
            || state.minutesToRest != nil
    }

    /// The edge breathes from the warning on; a far-off rest stays calm.
    static func breathes(_ state: RestState, tooLongPopup: Bool, standingStill: Bool) -> Bool {
        // The breathing stops when the driver stops (D4).
        if standingStill { return false }
        return state.phase != .ok || state.tooLong != .none || tooLongPopup
    }

    /// The words in the window.
    static func text(_ state: RestState) -> String {
        if state.phase == .due { return "Time to rest" }
        if let miles = state.milesToRest { return "Rest in \(miles.fixed(0)) mi" }
        if let minutes = state.minutesToRest { return "Rest in \(minutes) min" }
        return state.tooLong == .none ? "Rest soon" : "Long trip. Rest soon"
    }

    /// Red when due, during the pop-up, or when the trip is far too long.
    static func isRed(_ state: RestState, tooLongPopup: Bool) -> Bool {
        state.phase == .due || tooLongPopup || state.tooLong == .hard
    }

    /// The minutes shown on the bed icon: only 1 to 99.
    static func iconMinutes(_ state: RestState) -> Int? {
        guard let minutes = state.minutesToRest, (1...99).contains(minutes) else { return nil }
        return minutes
    }
}

/// The breathing colour edge shared by the window and the icon.
private struct RestBreath: ViewModifier {
    let red: Bool
    var on = true
    var circle = false

    func body(content: Content) -> some View {
        content.overlay(
            Group {
                // Its own view, so the breath starts when the edge first shows
                // (the window is up long before a rest is near).
                if on { RestBreathEdge(red: red, circle: circle) }
            }
            .allowsHitTesting(false)
        )
    }
}

private struct RestBreathEdge: View {
    let red: Bool
    let circle: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var up = false

    var body: some View {
        shape.stroke(colour, lineWidth: 3)
            .opacity(reduceMotion || up ? 1 : 0.3)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) {
                    up = true
                }
            }
    }

    private var shape: AnyShape {
        circle ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: GoldenLive.gap(16), style: .continuous))
    }
    private var colour: Color { red ? Theme.riskRed : Theme.riskYellow }
}

extension View {
    fileprivate func restBreathing(red: Bool, on: Bool, circle: Bool = false) -> some View {
        modifier(RestBreath(red: red, on: on, circle: circle))
    }
}

struct RestWindow: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        // No wider than its words need, on a golden cut of its place.
        GoldenHug { strip }
    }

    private var strip: some View {
        let red = RestPresence.isRed(model.restState, tooLongPopup: model.tooLongPrompt != nil)
        return HStack(spacing: GoldenLive.gap(8)) {
            Image(systemName: "bed.double.fill")
                .scaledFont(size: 15, weight: .bold)
            Text(RestPresence.text(model.restState))
                .scaledFont(size: 15, weight: .bold)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    _ = model.collapsedPanels.insert("rest")
                }
            } label: {
                CloseGlyph(tint: .primary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Tuck the rest window away")
        }
        // A little air round the words, so it reads as a window like the
        // chip above it and the X does not sit on the edge.
        .goldenPadding(.leading, 12)
        .goldenPadding(.trailing, 8)
        .goldenPadding(.vertical, 6)
        .background(Theme.cardBackgroundSolid)
        .clipShape(RoundedRectangle(cornerRadius: GoldenLive.gap(16), style: .continuous))
        .restBreathing(
            red: red,
            on: RestPresence.breathes(
                model.restState, tooLongPopup: model.tooLongPrompt != nil,
                standingStill: model.standingStill)
        )
        .shadow(color: Theme.cardShadow, radius: 8, y: 3)
        .accessibilityElement(children: .combine)
    }
}

/// The round bed icon in the strip once the window is tucked. It shows the
/// whole minutes left when there are 1 to 99, and only the bed otherwise.
struct RestBedIcon: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.golden) private var golden
    let action: () -> Void

    var body: some View {
        let red = RestPresence.isRed(model.restState, tooLongPopup: model.tooLongPrompt != nil)
        Button(action: action) {
            VStack(spacing: 0) {
                Image(systemName: "bed.double.fill")
                    .font(.system(size: golden.iconCircle * 0.34, weight: .semibold))
                if let minutes = RestPresence.iconMinutes(model.restState) {
                    Text("\(minutes)")
                        .font(.system(size: golden.iconCircle * 0.26, weight: .heavy))
                }
            }
            .frame(width: golden.iconCircle, height: golden.iconCircle)
            .background(Theme.cardBackground)
            .clipShape(Circle())
            .restBreathing(
                red: red,
                on: RestPresence.breathes(
                    model.restState, tooLongPopup: model.tooLongPrompt != nil,
                    standingStill: model.standingStill),
                circle: true
            )
            .shadow(color: Theme.cardShadow, radius: 8, y: 3)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Show the rest window")
        .accessibilityValue(RestPresence.text(model.restState))
    }
}
