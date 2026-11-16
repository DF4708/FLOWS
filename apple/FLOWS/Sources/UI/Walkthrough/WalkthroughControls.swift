// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import SwiftUI

/// Back (bottom left), Next or Finish (bottom right) and the mute speaker
/// (top right), laid over the walkthrough picture.
struct WalkthroughControls: View {
    let isFirst: Bool
    let isLast: Bool
    let canAdvance: Bool
    let radioAvailable: Bool
    let muted: Bool
    let onBack: () -> Void
    let onForward: () -> Void
    let onMute: () -> Void
    /// The drawn width of Back (true) or of Next and Finish (false), so the
    /// caller knows whether they fit beside the question card.
    var onButtonWidth: (Bool, CGFloat) -> Void = { _, _ in }

    var body: some View {
        VStack {
            HStack {
                Spacer()
                if radioAvailable {
                    Button(action: onMute) {
                        Image(systemName: muted ? "speaker.slash" : "speaker.wave.2")
                            .scaledFont(size: 13, weight: .semibold)
                            .goldenFrame(width: 32, height: 32)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(muted ? "Turn the radio on" : "Mute the radio")
                }
            }
            Spacer()
            HStack {
                if !isFirst {
                    Button(action: onBack) {
                        Label("Back", systemImage: "chevron.left")
                            .scaledFont(size: 15, weight: .bold)
                            .goldenPadding(.horizontal, 16)
                            .goldenFrame(minHeight: Theme.tapMinimum)
                            .background(.ultraThinMaterial, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .onGeometryChange(for: CGFloat.self) {
                        $0.size.width
                    } action: {
                        onButtonWidth(true, $0)
                    }
                }
                Spacer()
                Button(action: onForward) {
                    HStack(spacing: GoldenLive.gap(6)) {
                        Text(isLast ? "Finish" : "Next")
                        Image(systemName: isLast ? "checkmark" : "chevron.right")
                    }
                    .scaledFont(size: 15, weight: .bold)
                    .foregroundStyle(canAdvance ? Theme.onCTA : Color.white)
                    .goldenPadding(.horizontal, 18)
                    .goldenFrame(minHeight: Theme.tapMinimum)
                    .background(canAdvance ? Theme.cta : Color.gray, in: Capsule())
                }
                .buttonStyle(.plain)
                .onGeometryChange(for: CGFloat.self) {
                    $0.size.width
                } action: {
                    onButtonWidth(false, $0)
                }
                // Never switched off: a press with something missing says
                // what is missing (owner, 2026-11-14).
                .accessibilityHint(canAdvance ? "" : "Something on this page still needs an answer")
            }
        }
        .goldenPadding(16)
    }
}

// MARK: - One look for every option

extension View {
    /// The one font every walkthrough question, option, slider label and
    /// switch label shares.
    func walkthroughOptionFont() -> some View {
        scaledFont(.callout, weight: .semibold)
    }

    /// The one size of every walkthrough body line (help text, notes, errors);
    /// the option font above is the same size in a heavier weight.
    func walkthroughBodyFont() -> some View {
        scaledFont(.callout)
    }

    /// The one size of every walkthrough title, on every page.
    func walkthroughTitleFont() -> some View {
        scaledFont(size: 18, weight: .bold)
    }
}

/// The one face of every option button: the same font, weight, height,
/// padding, corner and colours. Picked is Theme.cta with Theme.onCTA text.
struct WalkthroughOptionLabel: View {
    let title: String
    var systemImage: String?
    var on = false
    /// A pop-up menu shows a chevron at its right end.
    var chevron = false

    var body: some View {
        HStack(spacing: GoldenLive.gap(6)) {
            if let systemImage { Image(systemName: systemImage) }
            Text(title).lineLimit(2).multilineTextAlignment(.center)
            if chevron {
                Spacer(minLength: 4)
                Image(systemName: "chevron.up.chevron.down")
            }
        }
        .walkthroughOptionFont()
        .foregroundStyle(on ? Theme.onCTA : Color.primary)
        .goldenPadding(.horizontal, 12)
        .goldenFrame(maxWidth: .infinity, minHeight: Theme.tapMinimum)
        .background(
            on ? Theme.cta : Color.primary.opacity(0.14),
            in: RoundedRectangle(cornerRadius: GoldenLive.gap(10))
        )
        .overlay(
            RoundedRectangle(cornerRadius: GoldenLive.gap(10))
                .stroke(Color.primary.opacity(on ? 0 : 0.3), lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: GoldenLive.gap(10)))
    }
}

/// A pick-one menu drawn with the option face.
struct WalkthroughMenuPicker: View {
    let placeholder: String
    @Binding var selection: String
    let options: [String]

    var body: some View {
        Menu {
            Button(placeholder) { selection = "" }
            ForEach(options, id: \.self) { name in
                Button(name) { selection = name }
            }
        } label: {
            WalkthroughOptionLabel(
                title: selection.isEmpty ? placeholder : selection, on: !selection.isEmpty,
                chevron: true)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
    }
}

// MARK: - Sliding switches

/// A Yes or No switch that slides like the phone's own, in FLOWS colours,
/// with its word on the track (owner, 2026-11-14). `nil` is "not answered
/// yet": the knob waits in the middle and the first press says Yes.
struct WalkthroughSwitch: View {
    @Binding var isOn: Bool?
    var onWord = "Yes"
    var offWord = "No"
    /// What the switch is about, for VoiceOver.
    var label = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let width: CGFloat = 74
    private static let height: CGFloat = 32
    private static let knob: CGFloat = 26

    var body: some View {
        let travel = (Self.width - Self.knob) / 2 - 3
        let x: CGFloat = isOn == nil ? 0 : (isOn == true ? travel : -travel)
        ZStack {
            Capsule()
                .fill(isOn == true ? Theme.cta : Color.primary.opacity(isOn == nil ? 0.14 : 0.3))
                .overlay(Capsule().stroke(Color.primary.opacity(isOn == true ? 0 : 0.3), lineWidth: 1))
            if let isOn {
                // The word sits on the side the knob left.
                Text(isOn ? onWord : offWord)
                    .scaledFont(size: 13, weight: .bold)
                    .lineLimit(1)
                    .foregroundStyle(isOn ? Theme.onCTA : Color.primary)
                    .offset(x: isOn ? -Self.knob / 2 : Self.knob / 2)
                    .transition(.opacity)
            }
            Circle()
                .fill(Color.white)
                .shadow(color: .black.opacity(0.3), radius: 1.5, y: 1)
                .frame(width: Self.knob, height: Self.knob)
                .offset(x: x)
        }
        .frame(width: Self.width, height: Self.height)
        .goldenFrame(minHeight: Theme.tapMinimum)
        .contentShape(Rectangle())
        .onTapGesture { set(!(isOn ?? false)) }
        .gesture(
            DragGesture(minimumDistance: 8).onEnded { drag in
                if abs(drag.translation.width) > abs(drag.translation.height) {
                    set(drag.translation.width > 0)
                }
            }
        )
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(isOn.map { $0 ? onWord : offWord } ?? "Not answered")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { set(!(isOn ?? false)) }
    }

    private func set(_ on: Bool) {
        if reduceMotion {
            isOn = on
        } else {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) { isOn = on }
        }
    }
}

/// One option of a sliding choice: its value, its word and a small picture.
struct WalkthroughOption<Value: Hashable> {
    let value: Value
    let title: String
    var icon: String?
}

/// A choice between a few words on one track: the coloured pill slides to
/// the word that is picked.
struct WalkthroughSlideChoice<Value: Hashable>: View {
    let options: [WalkthroughOption<Value>]
    @Binding var selection: Value?
    @Namespace private var track
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options.indices, id: \.self) { index in
                let option = options[index]
                let on = selection == option.value
                Button {
                    if reduceMotion {
                        selection = option.value
                    } else {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                            selection = option.value
                        }
                    }
                } label: {
                    HStack(spacing: GoldenLive.gap(4)) {
                        if let icon = option.icon { Image(systemName: icon) }
                        Text(option.title).lineLimit(1)
                    }
                    .scaledFont(size: 13, weight: .bold)
                    .foregroundStyle(on ? Theme.onCTA : Color.primary)
                    .goldenPadding(.horizontal, 10)
                    .goldenFrame(height: 26)
                    .background {
                        if on {
                            Capsule().fill(Theme.cta)
                                .matchedGeometryEffect(id: "pill", in: track)
                        }
                    }
                    .goldenFrame(minHeight: Theme.tapMinimum)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .goldenPadding(.horizontal, 3)
        .background(
            Capsule().fill(Color.primary.opacity(0.14))
                .overlay(Capsule().stroke(Color.primary.opacity(0.3), lineWidth: 1))
                .goldenFrame(height: 32)
        )
        .fixedSize()
    }
}

/// One question on one line: a small picture, the question, an optional
/// link in brackets, and the control at the end.
struct WalkthroughQuestionRow<Control: View>: View {
    let icon: String
    let question: String
    var linkTitle: String?
    var linkAction: () -> Void = {}
    @ViewBuilder let control: Control

    var body: some View {
        HStack(spacing: GoldenLive.gap(8)) {
            Image(systemName: icon)
                .scaledFont(size: 15, weight: .semibold)
                .foregroundStyle(Theme.cta)
                .goldenFrame(width: 24)
                .accessibilityHidden(true)
            Text(question).walkthroughOptionFont().lineLimit(2).minimumScaleFactor(0.8)
            if let linkTitle {
                Button(action: linkAction) {
                    Text("(\(linkTitle))")
                        .walkthroughBodyFont()
                        .underline()
                        .foregroundStyle(.blue)
                        .lineLimit(1)
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 4)
            control
        }
        .frame(minHeight: WalkthroughQuestionRow<EmptyView>.height)
    }
}

extension WalkthroughQuestionRow where Control == EmptyView {
    /// The height of one question row, and the gap between two: the screen
    /// counts how many rows fit the question window from these.
    static var height: CGFloat { Theme.tapMinimum }
    static var gap: CGFloat { 6 }
}

/// A slider with upright green, yellow and red lines (owner, 2026-11-14):
/// each line stands at the highest value of its colour, and the label beside
/// the slider takes the colour of the stretch the thumb is in.
struct WalkthroughMarkSlider: View {
    struct Mark: Equatable, Sendable {
        enum Tone: Sendable { case green, yellow, red }
        let value: Double
        let tone: Tone

        var color: Color {
            switch tone {
            case .green: Theme.riskGreen
            case .yellow: Theme.riskYellow
            case .red: Theme.riskRed
            }
        }
    }

    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    /// In rising order of value; none draws a plain slider.
    let marks: [Mark]
    let label: String

    /// The thumb's centre stops half a thumb short of each end of the track.
    #if os(macOS)
        private static let thumbInset: CGFloat = 10
    #else
        private static let thumbInset: CGFloat = 14
    #endif

    /// The colour of the stretch `value` is in: the first line at or above it.
    static func tone(of value: Double, marks: [Mark]) -> Mark.Tone? {
        marks.first { value <= $0.value + 1e-9 }?.tone ?? marks.last?.tone
    }

    var body: some View {
        Slider(value: $value, in: range, step: step)
            .overlay {
                GeometryReader { geo in
                    let span = range.upperBound - range.lowerBound
                    ForEach(Array(marks.enumerated()), id: \.offset) { _, mark in
                        let share = span > 0 ? min(max((mark.value - range.lowerBound) / span, 0), 1) : 0
                        let x = Self.thumbInset + share * max(geo.size.width - 2 * Self.thumbInset, 0)
                        Rectangle()
                            .fill(mark.color)
                            .frame(width: 2.5, height: geo.size.height + 4)
                            .position(x: x, y: geo.size.height / 2)
                    }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .accessibilityLabel(label)
    }
}
