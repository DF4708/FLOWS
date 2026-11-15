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
    /// The same card with nothing reading through it, for the drive
    /// screen's card column (`solidCards`).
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

    static let cardRadius: CGFloat = 16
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

/// The web app's pill CTA (Search / Plan route buttons) as a ButtonStyle.
struct PillCTAStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .bold))
            .frame(maxWidth: .infinity, minHeight: Theme.tapMinimum)
            .background(Theme.cta.opacity(configuration.isPressed ? 0.75 : 1.0))
            .foregroundStyle(Theme.onCTA)
            .clipShape(Capsule())
    }
}

private struct SolidCardsKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Floating cards draw fully opaque: the drive screen's card column
    /// sets it, so no card's words ever read through another's.
    var solidCards: Bool {
        get { self[SolidCardsKey.self] }
        set { self[SolidCardsKey.self] = newValue }
    }
}

/// Floating card container matching .route-card / .notice-card.
struct FloatingCard: ViewModifier {
    @Environment(\.golden) private var golden
    @Environment(\.solidCards) private var solid

    func body(content: Content) -> some View {
        content
            .padding(golden.padCard)
            .background(solid ? Theme.cardBackgroundSolid : Theme.cardBackground)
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
    @ViewBuilder var content: Content
    /// The content's own height, measured inside the scroll view. Zero until
    /// the first measurement, so a new region opens instead of claiming the
    /// whole window for a moment.
    @State private var contentHeight: CGFloat = 0

    var body: some View {
        if holdsNoState {
            ViewThatFits(in: .vertical) {
                content
                ScrollView(showsIndicators: false) { content }
            }
        } else {
            ScrollView(.vertical, showsIndicators: false) {
                // A stack, so an empty region still measures (zero) and
                // gives back its height when its last row goes.
                VStack(spacing: 0) {
                    content
                }
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.height
                } action: { height in
                    contentHeight = growsOnly ? max(contentHeight, height) : height
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: min(contentHeight, maxHeight))
        }
    }
}

/// A menu's later parts, built one frame after its first (W13): the tap only
/// flips a flag, the shell draws at once, and the content fills the placeholder
/// of its final height.
struct DeferredContent<Content: View>: View {
    let height: CGFloat
    @ViewBuilder var content: Content
    @State private var ready = false

    var body: some View {
        Group {
            if ready {
                content
            } else {
                Color.clear.frame(height: height)
            }
        }
        .task {
            await Task.yield()
            ready = true
        }
    }
}

/// A fixed point size that STILL grows with the text-size setting.
///
/// `.font(.system(size: 14))` is frozen: it ignores Dynamic Type and the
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
            let points = base * TextScale.factor(typeSize)
        #else
            let points = size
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
                .onGeometryChange(for: CGRect.self) {
                    $0.frame(in: .named("chrome"))
                } action: {
                    SweepState.shared.drawn[id] = $0
                    SweepState.shared.frameStamp &+= 1
                }
                .onDisappear {
                    SweepState.shared.drawn[id] = nil
                    SweepState.shared.frameStamp &+= 1
                }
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
