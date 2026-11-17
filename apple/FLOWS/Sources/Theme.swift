// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import SwiftUI

/// Shared design language across macOS / iOS / iPadOS — tokens carried over
/// from the retired web app's styles.css (this file is now their sole home):
/// pill controls (border-radius 999px), near-black CTA (#111), floating white
/// cards at 95% opacity, and the FLOWS risk palette.
enum Theme {
    /// A color that changes with the light. One definition, two values —
    /// the platform resolves whichever the current appearance calls for, so
    /// every card and chip using these tokens turns over at dusk without
    /// each view having to ask what time it is.
    static func adaptive(light: Color, dark: Color) -> Color {
        #if os(iOS) || os(tvOS)
            return Color(
                UIColor {
                    $0.userInterfaceStyle == .dark
                        ? UIColor(dark) : UIColor(light)
                })
        #elseif os(macOS)
            return Color(
                NSColor(name: nil) { appearance in
                    appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                        ? NSColor(dark) : NSColor(light)
                })
        #else
            return light
        #endif
    }

    // styles.css: .search-button / .route-button { background:#111 }.
    // After dark the near-black pill would vanish into a near-black card,
    // so it flips to near-white with dark lettering — same weight on the
    // screen, opposite ink.
    static let cta = adaptive(
        light: Color(red: 0x11 / 255.0, green: 0x11 / 255.0, blue: 0x11 / 255.0),
        dark: Color(red: 0xEC / 255.0, green: 0xED / 255.0, blue: 0xEF / 255.0))
    /// The "Buy" button's pink: a paid offer from a partner looks like no
    /// other button (owner, 2026-11-14). Deep enough for white lettering.
    static let buyPink = Color(red: 0xD6 / 255.0, green: 0x33 / 255.0, blue: 0x6C / 255.0)
    /// Lettering ON a CTA pill — the inverse of whatever the pill is.
    static let onCTA = adaptive(
        light: .white,
        dark: Color(
            red: 0x0B / 255.0, green: 0x0E / 255.0,
            blue: 0x12 / 255.0))
    // styles.css: rgba(255,255,255,0.95) floating cards. At night the same
    // card is near-black at the same opacity, so the map still reads through
    // it and the text on it is light-on-dark rather than a white slab in a
    // dark car.
    static let cardBackground = adaptive(
        light: Color.white.opacity(0.95),
        dark: Color(
            red: 0x14 / 255.0, green: 0x17 / 255.0,
            blue: 0x1C / 255.0
        ).opacity(0.95))
    /// The card colour with no see-through of its own. The windows opened
    /// from the drive bar draw it half see-through (`halfClearCards`).
    static let cardBackgroundSolid = adaptive(
        light: Color.white,
        dark: Color(red: 0x14 / 255.0, green: 0x17 / 255.0, blue: 0x1C / 255.0))
    static let cardShadow = adaptive(
        light: Color.black.opacity(0.14),
        dark: Color.black.opacity(0.5))

    /// The faint wash behind a chip, a row, or a bar track. It must be a
    /// TINT OF THE OPPOSITE ink: black at 6% is invisible on a dark card,
    /// which is how a dark mode ends up as a field of unmarked rectangles.
    static func fill(_ level: Double) -> Color {
        adaptive(
            light: Color.black.opacity(level),
            dark: Color.white.opacity(min(level * 2.2, 0.5)))
    }

    /// A surface that is deliberately dark in BOTH appearances — the
    /// maneuver banner, map badges — and the lettering that goes on it.
    static let onDark = Color.white
    /// …and its opposite: lettering on a surface that stays WHITE in both
    /// appearances, such as a pill sitting on a saturated alert banner.
    /// Fixed on purpose — an adaptive ink here turns white-on-white at dusk.
    static let onLight = Color(
        red: 0x11 / 255.0, green: 0x11 / 255.0,
        blue: 0x11 / 255.0)
    // R/risk_constants.R + rust risk.rs palette
    static let riskGreen = Color(red: 0x2e / 255.0, green: 0xcc / 255.0, blue: 0x71 / 255.0)
    /// The Clear band: a pale green, the quiet end of the same scale. It was
    /// blue, and blue is the map's colour for water and flooding — a clear
    /// stretch of road read as a flooded one.
    static let riskClear = Color(red: 0x9e / 255.0, green: 0xdc / 255.0, blue: 0xb4 / 255.0)
    static let riskYellow = Color(red: 0xf1 / 255.0, green: 0xc4 / 255.0, blue: 0x0f / 255.0)
    static let riskRed = Color(red: 0xdc / 255.0, green: 0x35 / 255.0, blue: 0x45 / 255.0)
    // ui.R theme-color meta
    static let chrome = Color(red: 0x0b / 255.0, green: 0x0e / 255.0, blue: 0x12 / 255.0)

    /// The corner of a card: 16 points beside 17 pt text, at its share.
    @MainActor static var cardRadius: CGFloat { GoldenLive.gap(16) }
    static let tapMinimum: CGFloat = 44  // Apple HIG minimum hit target
    /// The golden ratio — every window-proportional size below derives from
    /// it, so chrome keeps the same visual proportions on any screen, shape,
    /// or orientation.
    static let phi: CGFloat = goldenRatio
}

private struct GoldenScaleKey: EnvironmentKey {
    static let defaultValue = GoldenScale()
}

extension EnvironmentValues {
    var golden: GoldenScale {
        get { self[GoldenScaleKey.self] }
        set { self[GoldenScaleKey.self] = newValue }
    }
}

/// A short list of choices runs along the axis that has the room: side by
/// side on a wide screen, stacked on a tall one (owner, 2026-11-15). The
/// stack is plain rows with a check mark, so every choice shows at once.
struct WideOrTallChoice<Value: Hashable>: View {
    struct Option {
        let value: Value
        let title: String
        var symbol: String?
    }

    let title: String
    @Binding var selection: Value
    let options: [Option]
    @Environment(\.golden) private var golden

    var body: some View {
        if golden.wide {
            Picker(title, selection: $selection) {
                ForEach(options.indices, id: \.self) { index in
                    Text(options[index].title).tag(options[index].value)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        } else {
            VStack(spacing: GoldenLive.gap(6)) {
                ForEach(options.indices, id: \.self) { index in
                    row(options[index])
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(title)
        }
    }

    private func row(_ option: Option) -> some View {
        let picked = option.value == selection
        return Button {
            selection = option.value
        } label: {
            HStack(spacing: GoldenLive.gap(10)) {
                if let symbol = option.symbol {
                    Image(systemName: symbol).goldenFrame(width: 28)
                }
                Text(option.title)
                Spacer(minLength: 0)
                if picked { Image(systemName: "checkmark") }
            }
            .scaledFont(.callout, weight: picked ? .semibold : .regular)
            .foregroundStyle(picked ? Theme.onCTA : Color.primary)
            .goldenPadding(.horizontal, 12)
            .goldenFrame(maxWidth: .infinity, minHeight: Theme.tapMinimum)
            .background(
                picked ? Theme.cta : Color.primary.opacity(0.08),
                in: RoundedRectangle(cornerRadius: GoldenLive.gap(10), style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(picked ? .isSelected : [])
    }
}

/// The web app's pill CTA (Search / Plan route buttons) as a ButtonStyle.
struct PillCTAStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .goldenFont(size: 16, weight: .bold)
            .goldenFrame(maxWidth: .infinity, minHeight: Theme.tapMinimum)
            .background(Theme.cta.opacity(configuration.isPressed ? 0.75 : 1.0))
            .foregroundStyle(Theme.onCTA)
            .clipShape(Capsule())
    }
}

private struct HalfClearCardsKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Floating cards draw their background half see-through, and only the
    /// background: the windows opened from the drive bar set it (owner,
    /// 2026-11-14: they had a black background). One window shows at a time
    /// there, so no card's words read through another's.
    var halfClearCards: Bool {
        get { self[HalfClearCardsKey.self] }
        set { self[HalfClearCardsKey.self] = newValue }
    }
}

/// Floating card container matching .route-card / .notice-card.
struct FloatingCard: ViewModifier {
    @Environment(\.golden) private var golden
    @Environment(\.halfClearCards) private var halfClear
    @Environment(\.colorScheme) private var colorScheme

    private var glow: Color { colorScheme == .dark ? .black : .white }

    func body(content: Content) -> some View {
        content
            .padding(golden.padCard)
            // On a see-through window every word and icon gets a tight glow
            // against its ink, so it reads over whatever part of the map
            // shows through: a small black glow behind white words, a small
            // white glow behind black words (owner, 2026-11-16).
            .shadow(color: halfClear ? glow : .clear, radius: halfClear ? 1.5 : 0)
            .shadow(color: halfClear ? glow.opacity(0.8) : .clear, radius: halfClear ? 3 : 0)
            .background {
                if halfClear {
                    // Half see-through, over a blur: the map's colours come
                    // through, its names do not (they read between the
                    // window's own words).
                    Rectangle().fill(.ultraThinMaterial)
                        .overlay(Theme.cardBackgroundSolid.opacity(0.5))
                } else {
                    Theme.cardBackground
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
            .shadow(color: Theme.cardShadow, radius: 14, y: 5)
    }
}

extension View {
    /// Presenter-side appearance. NOTE: this does NOT reach a sheet.
    ///
    /// A sheet is presented into its own environment root, so a
    /// `preferredColorScheme` on the view that presents it — which is all
    /// this is — stops at the presenter. Every sheet root applies
    /// `.preferredColorScheme(model.resolvedColorScheme)` itself, inside
    /// the `.sheet { }` closure; that is the fix, and this alias is kept
    /// only for the presenter. Its old doc said the opposite, and settings
    /// opened bright white at two in the morning for a while because of it.
    func presentationColorScheme(_ scheme: ColorScheme?) -> some View {
        preferredColorScheme(scheme)
    }

    func floatingCard() -> some View { modifier(FloatingCard()) }
    /// A menu that minimizes instead of vanishing: its X button tucks it
    /// into a small round icon at the window's top right (CollapsedPanelTray
    /// restores it). This modifier just hides the menu while it's tucked.
    func collapsibleMenu(_ id: String) -> some View {
        modifier(CollapsiblePanel(id: id))
    }
}

/// Visibility half of minimize-to-icon: menus hidden while their id sits in
/// AppModel.collapsedPanels (set by each menu's X button, shown again by the
/// top-right tray). On the model so rotation can't forget it.
struct CollapsiblePanel: ViewModifier {
    @EnvironmentObject private var model: AppModel
    let id: String

    func body(content: Content) -> some View {
        if !model.collapsedPanels.contains(id) {
            content
        }
    }
}

/// Text with a SOLID outline — eight offset copies drawn behind the glyphs,
/// not a shadow. Yellow is the app's least legible color on a light card, and
/// a soft glow only smears it; a hard edge is what makes it read.
///
/// This is a view rather than a modifier on purpose: a modifier receives an
/// already-styled view, and re-coloring it can't override a `foregroundStyle`
/// already applied inside — which produced eight YELLOW copies and a smudge.
/// Taking the string and both colors keeps the layering unambiguous.
struct OutlinedText: View {
    let text: String
    var color: Color
    var outline: Color = .black
    var font: Font = .body
    var width: CGFloat = 1

    private static let offsets: [(CGFloat, CGFloat)] = [
        (-1, 0), (1, 0), (0, -1), (0, 1),
        (-1, -1), (1, -1), (-1, 1), (1, 1),
    ]

    var body: some View {
        ZStack {
            ForEach(Array(Self.offsets.enumerated()), id: \.offset) { _, o in
                Text(text)
                    .font(font)
                    .foregroundStyle(outline)
                    .offset(x: o.0 * width, y: o.1 * width)
            }
            Text(text)
                .font(font)
                .foregroundStyle(color)
        }
        .monospacedDigit()
    }
}

/// The middle rung of the efficiency ladder, drawn as literally half of
/// each neighbour: the leaf's corner above a diagonal, the exhaust's corner
/// below it. A generic "average" glyph said nothing about which two states
/// it sits between; this one shows them.
///
/// The whole thing carries a solid black outline (eight offset copies), so
/// the yellow-green and red read against a light card at instrument size.
struct MixedEfficiencyIcon: View {
    var size: CGFloat = 20

    /// Upper-left of the diagonal — the leaf's corner.
    private struct UpperLeft: Shape {
        func path(in r: CGRect) -> Path {
            Path { p in
                p.move(to: CGPoint(x: r.minX, y: r.minY))
                p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
                p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
                p.closeSubpath()
            }
        }
    }

    /// Lower-right of the diagonal — the exhaust's corner.
    private struct LowerRight: Shape {
        func path(in r: CGRect) -> Path {
            Path { p in
                p.move(to: CGPoint(x: r.maxX, y: r.minY))
                p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
                p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
                p.closeSubpath()
            }
        }
    }

    private static let offsets: [(CGFloat, CGFloat)] = [
        (-1, 0), (1, 0), (0, -1), (0, 1),
        (-1, -1), (1, -1), (-1, 1), (1, 1),
    ]

    private var halves: some View {
        ZStack {
            Image(systemName: "leaf.fill")
                .font(.system(size: size, weight: .bold))
                .foregroundStyle(Theme.riskGreen)
                .clipShape(UpperLeft())
            Image(systemName: "smoke.fill")
                .font(.system(size: size, weight: .bold))
                .foregroundStyle(Theme.riskRed)
                .clipShape(LowerRight())
        }
    }

    var body: some View {
        ZStack {
            // Solid outline: the same eight-offset trick the yellow numbers
            // use, since a thin two-color glyph needs an edge to read.
            ForEach(Array(Self.offsets.enumerated()), id: \.offset) { _, o in
                halves
                    .foregroundStyle(.black)
                    .colorMultiply(.black)
                    .offset(x: o.0, y: o.1)
            }
            halves
            // The dividing slash itself, bottom-left to top-right.
            GeometryReader { geo in
                Path { p in
                    p.move(to: CGPoint(x: 0, y: geo.size.height))
                    p.addLine(to: CGPoint(x: geo.size.width, y: 0))
                }
                .stroke(Color.black, lineWidth: 1.6)
            }
        }
        .frame(width: size * 1.15, height: size * 1.15)
    }
}

/// Scrolls only when the content is too tall for the space offered — tall
/// cards keep their natural size when there's room and become scrollable in
/// short windows (a phone on its side) instead of being clipped.
///
/// ONE copy of the content, always inside one scroll view that is never
/// taller than the content. It used to be a ViewThatFits holding the content
/// twice — plain, and inside a ScrollView — and each copy kept its own state.
/// When the room changed and the other copy took over, a dragged fuel needle
/// snapped back, the trip-share chooser closed itself, a tourist stop
/// refetched its ratings, and on the Mac a click landed on a row that had
/// just been replaced.
///
/// A scroll view also takes the map's drags across its whole width, beside
/// narrow content too. Content that holds no state of its own (plain chips,
/// labels and buttons that act on the model) passes `holdsNoState: true`: it
/// lies flat while it fits, so the map beside it still pans, and is copied
/// into a scroll view only when it does not.
///
/// A cap goes in `maxHeight`, not in a `.frame(maxHeight:)` around the
/// region: a frame with a maximum grows to whatever it is offered up to that
/// maximum and centres the region in it, so one suggestion sat in the middle
/// of a tall empty box. (Only the one-copy form takes the cap.)
///
/// `growsOnly` keeps the tallest height measured while the region stays up:
/// a list whose rows arrive in waves (typed suggestions) would otherwise
/// shrink and grow on every keystroke and move what sits above it.
struct ScrollWhenTight<Content: View>: View {
    var holdsNoState = false
    var maxHeight: CGFloat = .infinity
    var growsOnly = false
    /// Show the scroll bar: for a long list whose end is far below (the
    /// radio card).
    var showsBar = false
    /// Fade the foot out while the content is taller than `maxHeight`, so no
    /// row shows cut in half at rest and the cut reads as "more below" (the
    /// same cue the drive-screen windows give).
    var fadesFoot = false
    /// Show only this many rows at rest; the rest are a scroll away (owner,
    /// 2026-11-16: the top three, so the road stays in view). Rows say which
    /// they are with `.topRow(_:)`.
    var topRows: Int?
    /// Told when the list is rolled off its top and when it is back there,
    /// so a list can hold its rows still under the finger (the food list
    /// sorted itself again while it was being rolled, and lost its place).
    var scrolled: (@MainActor (Bool) -> Void)? = nil
    @ViewBuilder var content: Content
    @State private var rowEdges = TopRowEdges()
    /// The room at rest, kept while the list is rolled: a top row that
    /// grows a line off screen must not resize the list under the finger.
    @State private var heldCap: CGFloat?
    /// The content's own height, measured inside the scroll view. Zero until
    /// the first measurement, so a new region opens instead of claiming the
    /// whole window for a moment.
    @State private var contentHeight: CGFloat = 0

    /// The room at rest: the cap, or the foot of the last top row if lower.
    private var cap: CGFloat {
        guard let topRows, topRows > 0, let foot = rowEdges.bottoms[topRows - 1] else { return maxHeight }
        return min(maxHeight, foot)
    }

    var body: some View {
        if holdsNoState {
            ViewThatFits(in: .vertical) {
                content
                ScrollView(showsIndicators: false) { content }
            }
        } else {
            ScrollView(.vertical, showsIndicators: showsBar) {
                // A stack, so an empty region still measures (zero) and
                // gives back its height when its last row goes.
                VStack(spacing: 0) {
                    content
                }
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.height
                } action: { height in
                    let next = growsOnly ? max(contentHeight, height) : height
                    if abs(next - contentHeight) > 0.5 { contentHeight = next }
                }
                .onGeometryChange(for: Bool.self) { proxy in
                    proxy.frame(in: .scrollView).minY < -8
                } action: { away in
                    heldCap = away ? cap : nil
                    scrolled?(away)
                }
                .coordinateSpace(name: TopRowEdges.space)
                .environment(rowEdges)
                .environment(\.topRowsWanted, topRows)
            }
            .scrollBounceBehavior(.basedOnSize)
            .footFade((fadesFoot || topRows != nil) && contentHeight > (heldCap ?? cap) + 0.5)
            .frame(maxHeight: min(contentHeight, heldCap ?? cap))
        }
    }
}

extension View {
    /// Fade the foot of a list that is taller than its room, so a row cut
    /// at the edge reads as "more below" and not as a drawing fault. One
    /// fade for every scrolling list.
    func footFade(_ on: Bool) -> some View {
        mask(alignment: .bottom) {
            if on {
                VStack(spacing: 0) {
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                        .goldenFrame(height: 16)
                }
            } else {
                Color.black
            }
        }
    }

    /// The same fade for a row that scrolls sideways: its right edge fades,
    /// so a button cut there reads as "more this way". The row keeps a gap
    /// that wide after its last button, so the end of the row is never dim.
    /// Once the row has been rolled, its left edge fades the same way: the
    /// button cut there reads as "more back that way".
    func sideFade(leading: Bool = false) -> some View {
        mask(alignment: .trailing) {
            HStack(spacing: 0) {
                if leading {
                    LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                        .goldenFrame(width: 16)
                }
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                    .goldenFrame(width: 16)
            }
        }
    }

}

/// A pop-up picker on a Settings page. On iOS the system draws a menu
/// picker's label at its own size (larger than the bold title above it, and
/// set in by 12 points), so there the label is ours: the chosen words at the
/// title's size, on the same left edge as the words around it. A title is
/// never smaller than the words under it (owner, 2026-11-15). The Mac keeps
/// its own pop-up button.
struct SettingsMenuPicker<PickerView: View>: View {
    /// What the picker chooses ("Music app"), for VoiceOver.
    let name: String
    /// The chosen option's words.
    let chosen: String
    var symbol: String?
    @ViewBuilder var picker: PickerView

    var body: some View {
        #if os(iOS)
            Menu {
                picker
            } label: {
                HStack(spacing: GoldenLive.gap(4)) {
                    if let symbol {
                        Image(systemName: symbol)
                    }
                    Text(chosen)
                        .lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down")
                        .scaledFont(size: 10, weight: .semibold)
                }
                .scaledFont(size: 14)
                .goldenPadding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("\(name), \(chosen)")
        #else
            picker
                .pickerStyle(.menu)
                .labelsHidden()
        #endif
    }
}

/// A row of buttons that rolls sideways when it is wider than its room. Its
/// right edge always fades; its left edge fades once the row has been rolled,
/// so a button cut at either edge reads as "more that way".
struct SideFadeRow<Content: View>: View {
    @ViewBuilder var content: Content
    @State private var rolled = false

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            content
                .goldenPadding(.trailing, 16)
                .background {
                    GeometryReader { proxy in
                        Color.clear.onChange(
                            of: proxy.frame(in: .named("sideFadeRow")).minX < -1, initial: true
                        ) { _, now in
                            rolled = now
                        }
                    }
                }
        }
        .coordinateSpace(.named("sideFadeRow"))
        .sideFade(leading: rolled)
    }
}

/// A point size that follows the screen (its golden share, `GoldenScale.unit`)
/// and STILL grows with the text-size setting, which is a small step up or
/// down from that share.
///
/// `.goldenFont(size: 14)` is frozen: it ignores Dynamic Type and the
/// in-app text-size slider entirely. That silently broke the promise the
/// slider makes — nearly half the app's type never moved. `@ScaledMetric`
/// scales the point size the same way body text scales, so the HUD keeps
/// its exact tuned proportions at the default size and actually enlarges
/// for a driver who needs it. The root `.dynamicTypeSize(...)` clamp still
/// caps how far it can go, so text can't outgrow its card.
private struct ScaledFont: ViewModifier {
    @ScaledMetric private var size: CGFloat
    @Environment(\.dynamicTypeSize) private var typeSize
    private let base: CGFloat
    private let weight: Font.Weight
    private let design: Font.Design

    init(
        size: CGFloat, weight: Font.Weight, design: Font.Design,
        relativeTo style: Font.TextStyle
    ) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: style)
        base = size
        self.weight = weight
        self.design = design
    }

    func body(content: Content) -> some View {
        #if os(macOS)
            // No Dynamic Type on the Mac: @ScaledMetric never moves, so the
            // slider's pinned step (the root clamps the environment to it) is
            // applied by hand. Before this, the text-size setting changed
            // nothing on a Mac.
            let points = base * TextScale.factor(typeSize) * GoldenLive.shared.unit
        #else
            let points = size * GoldenLive.shared.unit
        #endif
        content.font(.system(size: points, weight: weight, design: design))
    }
}

extension View {
    /// The semantic styles (`.caption`, `.footnote`…) through the same
    /// scaling as a fixed size. A plain `.font(.caption)` follows Dynamic
    /// Type on iOS and nothing at all on macOS, so the in-app text-size
    /// slider never moved the menus there — two thirds of the menu text
    /// was written that way.
    func scaledFont(_ style: Font.TextStyle, weight: Font.Weight = .regular) -> some View {
        scaledFont(size: TextScale.baseSize(style), weight: weight, relativeTo: style)
    }

    /// Drop-in replacement for `.font(.system(size:weight:))` that scales.
    func scaledFont(
        size: CGFloat, weight: Font.Weight = .regular,
        design: Font.Design = .default,
        relativeTo style: Font.TextStyle = .body
    ) -> some View {
        modifier(
            ScaledFont(
                size: size, weight: weight, design: design,
                relativeTo: style))
    }
}

// MARK: - Sizes written in points, drawn as a share of the screen

/// The screen's unit (`GoldenScale.unit`), kept in one observed place.
/// A size helper reads it while a view's body runs, so that body draws
/// again when the window changes size, and a row pays nothing for it: an
/// environment read on every frame, padding and font made the Radio list
/// open in over a second.
@MainActor
@Observable
final class GoldenLive {
    static let shared = GoldenLive()
    private(set) var unit: CGFloat = 1

    /// A scaled length in whole points. A bar that hugs its content asks
    /// "does this fit?" twice, and a width with a fraction answers yes
    /// while sizing and no once it is snapped to a pixel: the drive bar
    /// drew its three-row form in the room planned for two.
    nonisolated static func whole(_ length: CGFloat) -> CGFloat {
        length.isFinite ? length.rounded() : length
    }

    /// The gap between rows or items inside a window, written in points
    /// and drawn at its share in whole points.
    static func gap(_ written: CGFloat) -> CGFloat { whole(written * shared.unit) }

    func set(_ scale: GoldenScale) {
        let next = scale.unit
        if abs(next - unit) > 0.0005 { unit = next }
    }
}

extension View {
    /// `.frame(width:height:)` with sizes written in points beside 17 pt
    /// body text and drawn as that share of the screen (owner, 2026-11-15:
    /// one setting for every screen). A phone draws the points as written.
    func goldenFrame(
        width: CGFloat? = nil, height: CGFloat? = nil, alignment: Alignment = .center
    ) -> some View {
        let u = GoldenLive.shared.unit
        return frame(
            width: width.map { GoldenLive.whole($0 * u) }, height: height.map { GoldenLive.whole($0 * u) },
            alignment: alignment)
    }

    /// The flexible `.frame(minWidth:…)`, sized the same way.
    func goldenFrame(
        minWidth: CGFloat? = nil, idealWidth: CGFloat? = nil, maxWidth: CGFloat? = nil,
        minHeight: CGFloat? = nil, idealHeight: CGFloat? = nil, maxHeight: CGFloat? = nil,
        alignment: Alignment = .center
    ) -> some View {
        let u = GoldenLive.shared.unit
        return frame(
            minWidth: minWidth.map { GoldenLive.whole($0 * u) },
            idealWidth: idealWidth.map { GoldenLive.whole($0 * u) },
            maxWidth: maxWidth.map { GoldenLive.whole($0 * u) }, minHeight: minHeight.map { GoldenLive.whole($0 * u) },
            idealHeight: idealHeight.map { GoldenLive.whole($0 * u) },
            maxHeight: maxHeight.map { GoldenLive.whole($0 * u) },
            alignment: alignment)
    }

    /// `.padding(_:_:)` with the length drawn as its share of the screen.
    func goldenPadding(_ edges: Edge.Set = .all, _ length: CGFloat) -> some View {
        padding(edges, GoldenLive.whole(length * GoldenLive.shared.unit))
    }

    func goldenPadding(_ length: CGFloat) -> some View {
        padding(.all, GoldenLive.whole(length * GoldenLive.shared.unit))
    }

    /// `.font(.system(size:weight:design:))` drawn as its share of the screen.
    func goldenFont(
        size: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .default
    ) -> some View {
        font(.system(size: size * GoldenLive.shared.unit, weight: weight, design: design))
    }
}

/// THE band→color mapping — review finding: three drifting copies existed,
/// one of which used `== .blue` as a "clear band" sentinel.
extension RiskBand {
    var color: Color {
        switch self {
        case .clear: return Theme.riskClear
        case .green: return Theme.riskGreen
        case .yellow: return Theme.riskYellow
        case .red: return Theme.riskRed
        }
    }
}

/// Frames of every registered piece of floating chrome, by id.
struct ChromeFramesKey: PreferenceKey {
    static var defaultValue: [String: Anchor<CGRect>] { [:] }
    static func reduce(
        value: inout [String: Anchor<CGRect>],
        nextValue: () -> [String: Anchor<CGRect>]
    ) {
        value.merge(nextValue()) { first, _ in first }
    }
}

extension View {
    /// Registers this view as floating chrome so ContentView can prove that
    /// nothing covers it: any overlap is written to the journal as a
    /// [layout] line, the map key steps aside from it, and ids beginning
    /// "top." or "bottom." tell the driving camera how much of the map the
    /// chrome covers. Register only leaves — never a container whose rows
    /// are registered too.
    func chromeRegion(_ id: String) -> some View {
        anchorPreference(key: ChromeFramesKey.self, value: .bounds) { [id: $0] }
            #if FLOWS_SWEEP
                // The screen sweep reads each region as it really drew: an
                // anchor can stay on the frame from before a resize.
                .modifier(SweepDrawnReport(id: id))
            #endif
    }
}

/// A row whose children are all as wide as the widest of them, stretched to
/// the row's width when it is offered more — the drive bar's stop buttons
/// were each as wide as their own word, "Parking" wider than "Rest".
struct EqualWidthHStack: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(
        proposal: ProposedViewSize, subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let ideal = subviews.map { $0.sizeThatFits(.unspecified) }
        let widest = ideal.map(\.width).max() ?? 0
        let tallest = ideal.map(\.height).max() ?? 0
        let gaps = spacing * CGFloat(subviews.count - 1)
        let natural = widest * CGFloat(subviews.count) + gaps
        // Offered more room than they need, they share it equally.
        if let offered = proposal.width, offered.isFinite, offered > natural {
            return CGSize(width: offered, height: tallest)
        }
        return CGSize(width: natural, height: tallest)
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize,
        subviews: Subviews, cache: inout ()
    ) {
        guard !subviews.isEmpty else { return }
        let n = CGFloat(subviews.count)
        let width = (bounds.width - spacing * (n - 1)) / n
        var x = bounds.minX
        for subview in subviews {
            subview.place(
                at: CGPoint(x: x, y: bounds.minY), anchor: .topLeading,
                proposal: ProposedViewSize(width: width, height: bounds.height))
            x += width + spacing
        }
    }
}

/// Buttons in even rows (BalancedRows): as many per row as fit at their
/// widest label (or `minItemWidth`), shared evenly, each row's buttons one
/// width filling the row.
struct BalancedRowsLayout: Layout {
    var minItemWidth: CGFloat = 96
    var spacing: CGFloat = 6

    private func itemWidth(_ subviews: Subviews) -> CGFloat {
        max(minItemWidth, subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0)
    }

    private func rows(width: CGFloat, subviews: Subviews) -> [Int] {
        let fit = Int((width + spacing) / (itemWidth(subviews) + spacing))
        return BalancedRows.counts(items: subviews.count, fitPerRow: fit)
    }

    private func rowWidth(_ count: Int, width: CGFloat) -> CGFloat {
        (width - spacing * CGFloat(count - 1)) / CGFloat(count)
    }

    func sizeThatFits(
        proposal: ProposedViewSize, subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let natural =
            itemWidth(subviews) * CGFloat(subviews.count)
            + spacing * CGFloat(subviews.count - 1)
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? natural
        var height: CGFloat = 0
        var start = 0
        let counts = rows(width: width, subviews: subviews)
        for count in counts {
            let w = rowWidth(count, width: width)
            let tallest =
                subviews[start..<(start + count)]
                .map { $0.sizeThatFits(ProposedViewSize(width: w, height: nil)).height }
                .max() ?? 0
            height += tallest
            start += count
        }
        height += spacing * CGFloat(max(counts.count - 1, 0))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize,
        subviews: Subviews, cache: inout ()
    ) {
        guard !subviews.isEmpty else { return }
        var y = bounds.minY
        var start = 0
        for count in rows(width: bounds.width, subviews: subviews) {
            let w = rowWidth(count, width: bounds.width)
            let row = subviews[start..<(start + count)]
            let tallest =
                row.map { $0.sizeThatFits(ProposedViewSize(width: w, height: nil)).height }
                .max() ?? 0
            var x = bounds.minX
            for subview in row {
                subview.place(
                    at: CGPoint(x: x, y: y), anchor: .topLeading,
                    proposal: ProposedViewSize(width: w, height: tallest))
                x += w + spacing
            }
            y += tallest + spacing
            start += count
        }
    }
}

#if FLOWS_SWEEP
    /// Reports where a piece of chrome really drew, for the screen sweep.
    ///
    /// Each view on screen reports under its own token. When SwiftUI swaps one
    /// view for another with the same id (a window closed and opened again in
    /// one pass), the old one can leave AFTER the new one has reported; it
    /// then took the new report away with it, and the sweep saw a window that
    /// was on screen as missing. A view now removes only its own report.
    private struct SweepDrawnReport: ViewModifier {
        let id: String
        @State private var token = UUID()
        @State private var last: CGRect?
        @ObservedObject private var pulse = SweepPulse.shared

        func body(content: Content) -> some View {
            content
                // Read from the view update itself, on every move and again
                // each time the sweep asks. `onGeometryChange` missed a move
                // that followed another measurement in the same frame (the
                // radio window growing from its title to its list): the
                // screen drew the new box, the record kept the old.
                .background {
                    GeometryReader { proxy in
                        Color.clear.onChange(
                            of: SweepRead(
                                frame: proxy.frame(in: .named("chrome")), pulse: pulse.count),
                            initial: true
                        ) { _, read in
                            last = read.frame
                            guard
                                SweepState.shared.drawn[id] != read.frame
                                    || SweepState.shared.drawnOwner[id] != token
                            else { return }
                            SweepState.shared.drawn[id] = read.frame
                            SweepState.shared.drawnOwner[id] = token
                            SweepState.shared.frameStamp &+= 1
                        }
                    }
                }
                .onAppear {
                    // Back on screen at the frame it had before: no geometry
                    // change fires, so report that frame again.
                    guard let last else { return }
                    SweepState.shared.drawn[id] = last
                    SweepState.shared.drawnOwner[id] = token
                    SweepState.shared.frameStamp &+= 1
                }
                .onDisappear {
                    guard SweepState.shared.drawnOwner[id] == token else { return }
                    SweepState.shared.drawn[id] = nil
                    SweepState.shared.drawnOwner[id] = nil
                    SweepState.shared.frameStamp &+= 1
                }
        }
    }
#endif

#if os(iOS)
    /// The system switch, pulled in by the 2 points its ring is drawn past
    /// its own frame, so a column of switches ends on the same right edge as
    /// the words and rules around it.
    struct EdgeSwitchStyle: ToggleStyle {
        func makeBody(configuration: Configuration) -> some View {
            Toggle(configuration)
                .toggleStyle(.switch)
                .padding(.trailing, 2)
        }
    }
#endif

/// A column whose rows stand widest on top, each centred: the pop-ups under
/// the live directions (owner, 2026-11-16). Rows of one width keep the order
/// they were written in.
struct WidestFirstVStack: Layout {
    var spacing: CGFloat = 8

    private func sizes(_ subviews: Subviews, width: CGFloat?) -> [CGSize] {
        subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)) }
    }

    func sizeThatFits(
        proposal: ProposedViewSize, subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        let all = sizes(subviews, width: proposal.width)
        let gaps = spacing * CGFloat(max(all.count - 1, 0))
        return CGSize(
            width: all.map(\.width).max() ?? 0,
            height: all.map(\.height).reduce(0, +) + gaps)
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize,
        subviews: Subviews, cache: inout ()
    ) {
        let all = sizes(subviews, width: bounds.width)
        let order = all.indices.sorted {
            let a = all[$0].width.rounded()
            let b = all[$1].width.rounded()
            return a == b ? $0 < $1 : a > b
        }
        var y = bounds.minY
        for index in order {
            subviews[index].place(
                at: CGPoint(x: bounds.midX, y: y), anchor: .top,
                proposal: ProposedViewSize(width: bounds.width, height: nil))
            y += all[index].height + spacing
        }
    }
}

/// One pop-up drawn no wider than its words need (owner, 2026-11-16: "If a
/// pop-up has blank space in its width, it should be shrunk, if possible, and
/// fit within a golden-ratio division"). The width is the smallest golden cut
/// of the offered width that still holds the content, centred in its place.
struct GoldenHug: Layout {
    /// Golden cuts of the whole: each step down by the golden ratio, with the
    /// two golden cuts of the piece between two steps.
    static let shares: [CGFloat] = {
        let phi: CGFloat = 1.618_033_988_749_895
        var out: [CGFloat] = []
        var step: CGFloat = 1
        for _ in 0..<4 {
            out.append(step)
            out.append(step * (1 - 1 / (phi * phi * phi * phi)))
            out.append(step * (1 - 1 / (phi * phi * phi)))
            step /= phi
        }
        return out
    }()

    static func width(content: CGFloat, offered: CGFloat) -> CGFloat {
        let fits = shares.map { ($0 * offered).rounded() }.filter { $0 >= content - 0.5 }
        return fits.min() ?? offered
    }

    private func width(_ subviews: Subviews, offered: CGFloat?) -> CGFloat {
        let content = subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        guard let offered, offered.isFinite else { return content }
        return Self.width(content: content, offered: offered)
    }

    func sizeThatFits(
        proposal: ProposedViewSize, subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        let w = width(subviews, offered: proposal.width)
        let h =
            subviews.map {
                $0.sizeThatFits(ProposedViewSize(width: w, height: nil)).height
            }.max() ?? 0
        return CGSize(width: w, height: h)
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize,
        subviews: Subviews, cache: inout ()
    ) {
        for subview in subviews {
            subview.place(
                at: CGPoint(x: bounds.midX, y: bounds.minY), anchor: .top,
                proposal: ProposedViewSize(width: bounds.width, height: nil))
        }
    }
}

/// Where each numbered row of a top-rows list ends, measured inside the
/// list, so the list can stop at the foot of its third row.
@MainActor
@Observable
final class TopRowEdges {
    nonisolated static let space = "topRows"
    var bottoms: [Int: CGFloat] = [:]
}

private struct TopRowsWantedKey: EnvironmentKey {
    static let defaultValue: Int? = nil
}

extension EnvironmentValues {
    /// How many rows the list around this row shows at rest.
    fileprivate var topRowsWanted: Int? {
        get { self[TopRowsWantedKey.self] }
        set { self[TopRowsWantedKey.self] = newValue }
    }
}

private struct TopRowMark: ViewModifier {
    let index: Int
    @Environment(TopRowEdges.self) private var edges: TopRowEdges?
    @Environment(\.topRowsWanted) private var wanted

    func body(content: Content) -> some View {
        // Only the last row in view sets the cut. When every row of a long
        // list reported its place, each report laid the list out again, and
        // a 30 row radio list took over half a second to open.
        if let wanted, index == wanted - 1 {
            content.onGeometryChange(for: CGFloat.self) { proxy in
                proxy.frame(in: .named(TopRowEdges.space)).maxY
            } action: { foot in
                guard let edges, abs((edges.bottoms[index] ?? -1) - foot) > 0.5 else { return }
                edges.bottoms[index] = foot
            }
        } else {
            content
        }
    }
}

extension View {
    /// Say which row of a `ScrollWhenTight(topRows:)` list this is (0 first).
    func topRow(_ index: Int) -> some View { modifier(TopRowMark(index: index)) }
}
