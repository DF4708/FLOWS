// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import SwiftUI

/// The one place that knows where every floating window goes. Views read
/// `frame(for:)` and never keep their own alignment, padding or width for a
/// floating window. The math is `WindowLayout` (pure); this class feeds it
/// the live screen, the open windows and the measured heights, and
/// publishes the frames.
@MainActor
final class WindowRegistry: ObservableObject {
    @Published private(set) var result = WindowLayoutResult()
    @Published private(set) var state: WindowState = .planning
    @Published private(set) var open: [WindowSlot] = []
    @Published private(set) var popupHeight: CGFloat?

    private var screen = CGSize(width: 393, height: 852)
    private var goldenSize: CGSize?
    private var safe = WindowInsets()
    private var bannersHeight: CGFloat = 0
    private var bannersFlushLeft = false
    private var contentHeights: [WindowSlot: CGFloat] = [:]
    private var probeHeights: [WindowSlot: [UUID: CGFloat]] = [:]
    /// How wide the drive bar drew (it hugs its buttons on a wide window).
    private var barWidth: CGFloat?
    private var baseIconCount = 2
    private var column: [ColumnEntry] = []
    /// The tallest the window has been at this width: the keyboard shrinks
    /// the screen, and the sizes (and the class) must not change with it.
    private var tallest: CGSize = .zero

    /// The screen is shorter than it has been at this width: on a phone, the
    /// keyboard is up.
    var screenShrunk: Bool { goldenSize != nil }

    /// Where a window goes, or nil when it is closed or shown as its icon.
    func frame(for slot: WindowSlot) -> CGRect? {
        guard let rect = result.frames[slot], rect.width > 0, rect.height > 0 else {
            return nil
        }
        return rect
    }

    func isOpen(_ slot: WindowSlot) -> Bool { open.contains(slot) }

    /// The height a window's content last measured at (the screen sweep
    /// prints it beside a window that drew somewhere else).
    func measuredHeight(_ slot: WindowSlot) -> CGFloat? { contentHeights[slot] }

    /// Open but no room: the window is showing as its icon.
    func isCollapsed(_ slot: WindowSlot) -> Bool { result.collapsed.contains(slot) }

    /// The windows shown as icons because the screen has no room for them.
    var collapsedSlots: [WindowSlot] { result.collapsed }

    /// The pop-up band (section 2): nil when no pop-up shows.
    var popupSlot: CGRect? { frame(for: .popup) }

    var windowClass: WindowClass { result.windowClass }
    var iconFrames: [CGRect] { result.iconFrames }
    /// Column layout: where an entry's icon draws, nil while its window shows.
    func entryIcon(_ key: String) -> CGRect? { result.entryIcons[key] }
    var bandWidth: CGFloat { result.bandWidth }
    var bannersWidth: CGFloat { result.bannersWidth }
    var menuRender: CGRect { result.menuRender }
    var instrumentRoom: CGFloat { result.instrumentRoom }
    var metrics: WindowLayout.Metrics { WindowLayout.metrics(goldenSize ?? screen) }

    /// Which windows are open, in the order they were opened (a window that
    /// stays open keeps its place; a new one goes last), the screen state
    /// and how many round icons the strip has before the windows that had
    /// no room add theirs.
    func sync(
        state newState: WindowState, open wanted: [WindowSlot], icons: Int,
        column newColumn: [ColumnEntry] = []
    ) {
        var next = open.filter { wanted.contains($0) }
        // A window that closed forgets its measured height: a tucked window
        // draws one empty padded frame for a moment, and that stale size came
        // back with it, opening it again at the wrong size.
        for slot in open where !wanted.contains(slot) {
            contentHeights[slot] = nil
            hovered.remove(slot)
        }
        for slot in wanted where !next.contains(slot) { next.append(slot) }
        guard newState != state || next != open || icons != baseIconCount || newColumn != column
        else { return }
        column = newColumn
        state = newState
        open = next
        baseIconCount = icons
        relayout()
    }

    /// Opens a window (it becomes the most recent; a phone keeps only that
    /// one card).
    func openWindow(_ slot: WindowSlot) {
        open.removeAll { $0 == slot }
        open.append(slot)
        relayout()
    }

    func closeWindow(_ slot: WindowSlot) {
        guard open.contains(slot) else { return }
        open.removeAll { $0 == slot }
        relayout()
    }

    /// The live area the windows live in (inside the safe area already, so
    /// the insets are usually zero) and its safe-area insets.
    func setScreen(_ size: CGSize, safe insets: EdgeInsets) {
        let next = WindowInsets(
            top: insets.top, leading: insets.leading, bottom: insets.bottom,
            trailing: insets.trailing)
        #if os(iOS)
            if abs(size.width - tallest.width) > 0.5 {
                tallest = size
            } else {
                tallest.height = max(tallest.height, size.height)
            }
            let basis: CGSize? = tallest == size ? nil : tallest
        #else
            let basis: CGSize? = nil
        #endif
        guard size != screen || next != safe || basis != goldenSize else { return }
        screen = size
        safe = next
        goldenSize = basis
        relayout()
    }

    func setPopupHeight(_ height: CGFloat?) {
        guard height != popupHeight else { return }
        popupHeight = height
        relayout()
    }

    /// Phone, driving: the banners reach out to the directions card's left edge.
    func setBannersFlushLeft(_ flush: Bool) {
        guard flush != bannersFlushLeft else { return }
        bannersFlushLeft = flush
        relayout()
    }

    func setBannersHeight(_ height: CGFloat) {
        guard abs(height - bannersHeight) > 0.5 else { return }
        bannersHeight = height
        relayout()
    }

    /// A band (banners, pop-up) is measured by whichever screen is up. Each
    /// measuring view owns its number and gives it back when it goes away:
    /// the driving screen's last banner height stayed behind after End and
    /// held an empty band open above the route list.
    func setProbeHeight(_ slot: WindowSlot, owner: UUID, _ height: CGFloat?) {
        var owners = probeHeights[slot] ?? [:]
        owners[owner] = height
        probeHeights[slot] = owners
        setContentHeight(slot, owners.values.max() ?? 0)
    }

    /// The drive bar's drawn width: the windows it opens sit above it and are
    /// no wider.
    func setBarWidth(_ width: CGFloat) {
        guard width > 0.5, abs((barWidth ?? 0) - width) > 0.5 else { return }
        barWidth = width
        relayout()
    }

    /// A window's measured natural height. The banner and pop-up bands are
    /// capped (a third and a half of the screen) and scroll past that. The
    /// cap is applied when the windows are placed, so a screen that grows
    /// back (the keyboard going down) gives the band its room back.
    func setContentHeight(_ slot: WindowSlot, _ height: CGFloat) {
        switch slot {
        case .banners:
            setBannersHeight(height)
        case .popup:
            setPopupHeight(height > 0.5 ? height : nil)
        default:
            // A window that is closing draws empty for a moment. That zero
            // must not stay as its height: the next thing opened in the slot
            // would have "no room" and show only as its icon, where it can
            // never be measured again. The left menu too: tucked and brought
            // back, a late zero left it with no frame and no icon, and the
            // driver was stuck with neither (owner, Trip Options). The rest
            // and call windows too: the rest window tucked into its bed icon
            // kept a zero height, so the icon took it out of the pile and
            // nothing came back. The trip bar the same way: its icon did
            // nothing on the Mac route screen.
            if height <= 0.5,
                [.cards, .infoCard, .vehicleLimits, .risk, .leftMenu, .rest, .call, .tripPill]
                    .contains(slot)
            {
                if contentHeights[slot] != nil {
                    contentHeights[slot] = nil
                    relayout()
                }
                return
            }
            if let old = contentHeights[slot], abs(old - height) < 0.5 { return }
            contentHeights[slot] = height
            relayout()
        }
    }

    /// The size each window's X drew at (the screen sweep checks that they
    /// are one size).
    private(set) var closeButtonSizes: [String: CGSize] = [:]

    func recordCloseButton(_ id: String, _ size: CGSize) {
        closeButtonSizes[id] = size
    }

    /// An X that left the screen has no size to compare.
    func forgetCloseButton(_ id: String) {
        closeButtonSizes[id] = nil
    }

    // MARK: room for the road

    /// When each window was last touched, and which the pointer is over. Not
    /// published: nothing redraws for it, a timer reads it.
    private var lastUse: [WindowSlot: Date] = [:]
    private var hovered: Set<WindowSlot> = []

    func noteUse(_ slot: WindowSlot) { lastUse[slot] = Date() }

    func setHover(_ slot: WindowSlot, _ over: Bool) {
        if over { hovered.insert(slot) } else { hovered.remove(slot) }
        lastUse[slot] = Date()
    }

    /// Whether the driver is using a window: the pointer is over it, or it
    /// was touched within `seconds`.
    func inUse(_ slot: WindowSlot, within seconds: TimeInterval) -> Bool {
        if hovered.contains(slot) { return true }
        guard let at = lastUse[slot] else { return false }
        return Date().timeIntervalSince(at) < seconds
    }

    /// The part of the screen no window covers while a road is being chosen:
    /// right of the left menu, left of the right column's windows and icons.
    /// On an upright phone the windows stack up from the bottom and the trip
    /// strip sits at the top, so it is the band between them. (The strip
    /// counted as the highest window, which left no band at all and the
    /// road under the route list.)
    func freeMapArea(_ size: CGSize) -> CGRect {
        // A phone on its side: the menu is at the left and the icons at the
        // right, and the one card beside the menu (the trip bar at the top,
        // the map key at the bottom) cuts the height, not the width.
        if windowClass == .phone, size.width > size.height {
            var left: CGFloat = 0
            var right = size.width
            var top: CGFloat = 0
            var floor = size.height
            for (slot, frame) in result.frames where frame.width > 0 && frame.height > 0 {
                switch slot {
                case .leftMenu: left = max(left, frame.maxX)
                case .iconColumn: right = min(right, frame.minX)
                case .tripPill, .risk, .infoCard, .vehicleLimits:
                    if frame.midY < size.height / 2 {
                        top = max(top, frame.maxY)
                    } else {
                        floor = min(floor, frame.minY)
                    }
                default: break
                }
            }
            return CGRect(x: left, y: top, width: max(right - left, 0), height: max(floor - top, 0))
        }
        // An upright phone stacks its windows: the free part is a band.
        if windowClass == .phone {
            var top: CGFloat = 0
            var floor = size.height
            for (_, frame) in result.frames where frame.width > 0 && frame.height > 0 {
                // Windows only: the icons at the top right are no edge.
                guard frame.width >= size.width * 0.5 else { continue }
                if frame.midY < size.height / 2 {
                    top = max(top, frame.maxY)
                } else {
                    floor = min(floor, frame.minY)
                }
            }
            return CGRect(x: 0, y: top, width: size.width, height: max(floor - top, 0))
        }
        var left: CGFloat = 0
        var right = size.width
        let menu = result.menuRender
        if menu.width > 0, menu.midX < size.width / 2 { left = max(left, menu.maxX) }
        let rightSide: Set<WindowSlot> = [.vehicleLimits, .risk, .tripPill, .infoCard, .iconColumn, .settings]
        for (slot, rect) in result.frames
        where rightSide.contains(slot) && rect.width > 0 && rect.height > 0 && rect.midX > size.width / 2 {
            right = min(right, rect.minX)
        }
        for rect in result.entryIcons.values where rect.width > 0 && rect.midX > size.width / 2 {
            right = min(right, rect.minX)
        }
        return CGRect(x: left, y: 0, width: max(right - left, 0), height: size.height)
    }

    /// The road has too little room: the free part of the map is under the
    /// small golden share (38.2%) of the screen's width or height. A phone on
    /// its side keeps the framing its panel asks for and is never "tight".
    func routeRoomIsTight(_ size: CGSize) -> Bool {
        guard size.width > 0, size.height > 0 else { return false }
        if windowClass == .phone, size.width > size.height { return false }
        let free = freeMapArea(size)
        return free.width < size.width * 0.382 || free.height < size.height * 0.382
    }

    private func relayout() {
        var input = WindowLayoutInput(
            screen: screen, goldenSize: goldenSize, safe: safe, state: state, open: open,
            popupHeight: popupHeight.map { min($0, screen.height / 2) },
            // The golden share of the screen: at a third, a phone cut the
            // weight chip under a tall red alert.
            bannersHeight: min(bannersHeight, screen.height * 0.382),
            contentHeights: contentHeights, iconCount: baseIconCount, column: column,
            barWidth: barWidth, bannersFlushLeft: bannersFlushLeft)
        var next = WindowLayout.layout(input)
        // A window with no room shows as an icon, and that icon takes a
        // place in the strip, which can take room from the others.
        // A longer strip can send one more window to its icon, so this runs
        // until every waiting window has its place in the strip.
        if !next.collapsed.isEmpty, column.isEmpty {
            var counted = 0
            for _ in 0..<4 where next.collapsed.count > counted {
                counted = next.collapsed.count
                input.iconCount = baseIconCount + counted
                let again = WindowLayout.layout(input)
                if again.collapsed.count >= counted { next = again } else { break }
            }
        }
        if next != result { result = next }
    }
}

/// A floating window at its registry frame. The content is measured at its
/// natural height (the registry then sizes the slot to it, or to what room
/// there is); the box scrolls only while the content is taller than the
/// slot, so a card with a list of its own never sits inside a second,
/// always-live scroller (V2). A closed or collapsed window draws nothing.
///
/// `measured: false` is for the left menu, whose own lists scroll: it draws
/// at its own size in the slot (`alignment` says which edge it hugs) and
/// reports the height it drew at.
///
/// `probe` keeps a hidden copy of the content so a window that has no frame
/// yet (the banners, the pop-up) can still be measured; the copy is cheap
/// and only the bands use it.
struct WindowBox<Content: View>: View {
    @EnvironmentObject private var registry: WindowRegistry
    let slot: WindowSlot
    var measured = true
    var probe = false
    var alignment: Alignment = .top
    /// False for a window whose content names its own drawn box (the drive
    /// bar: its row is the whole width, the card you see is not).
    var tagsRegion = true
    @ViewBuilder var content: Content
    @State private var natural: CGFloat = 0
    @State private var owner = UUID()

    var body: some View {
        ZStack {
            if probe {
                content
                    .frame(width: max(slot == .banners ? registry.bannersWidth : registry.bandWidth, 1))
                    .fixedSize(horizontal: false, vertical: true)
                    .hidden()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .onGeometryChange(for: CGFloat.self) {
                        $0.size.height
                    } action: {
                        registry.setProbeHeight(slot, owner: owner, $0)
                    }
                    .onDisappear { registry.setProbeHeight(slot, owner: owner, nil) }
            }
            if let rect = drawRect {
                visible(rect)
            }
        }
    }

    /// Where the window draws: its frame, or for the left menu the render
    /// area (see `WindowLayoutResult.menuRender`).
    private var drawRect: CGRect? {
        guard let frame = registry.frame(for: slot) else {
            // The directions and the drive bar step aside for a keyboard by
            // drawing nothing, which measures as no height. They still need
            // a place to draw in, or they could never be measured again when
            // they come back (the drive bar stayed gone after typing in
            // Settings).
            if slot == .directions || slot == .bottomBar,
                let empty = registry.result.frames[slot], empty.width > 0
            {
                return empty
            }
            return nil
        }
        guard slot == .leftMenu, !measured else { return frame }
        let render = registry.menuRender
        return render.width > 0 && render.height > 0 ? render : frame
    }

    @ViewBuilder
    private func visible(_ rect: CGRect) -> some View {
        Group {
            if measured {
                ScrollView(.vertical, showsIndicators: false) {
                    content
                        .frame(width: rect.width)
                        .onGeometryChange(for: CGFloat.self) {
                            $0.size.height
                        } action: {
                            if abs(natural - $0) > 0.5 { natural = $0 }
                            if !probe { registry.setContentHeight(slot, $0) }
                        }
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollDisabled(natural <= rect.height + 0.5)
                // A window taller than its room scrolls, and fades out at its foot
                // so no row shows cut in half at rest.
                .mask(alignment: .bottom) {
                    if natural > rect.height + 0.5 {
                        VStack(spacing: 0) {
                            Color.black
                            LinearGradient(
                                colors: [.black, .clear], startPoint: .top, endPoint: .bottom
                            )
                            .goldenFrame(height: 16)
                        }
                    } else {
                        Color.black
                    }
                }
                .frame(width: rect.width, height: rect.height, alignment: alignment)
                .chromeRegion("window.\(slot.rawValue)")
            } else {
                content
                    .frame(width: rect.width)
                    .modifier(WindowRegionTag(id: tagsRegion ? "window.\(slot.rawValue)" : nil))
                    .onGeometryChange(for: CGFloat.self) {
                        $0.size.height
                    } action: {
                        registry.setContentHeight(slot, $0)
                    }
                    .frame(width: rect.width, height: rect.height, alignment: alignment)
            }
        }
        // Which window the driver is using (a window not in use steps aside
        // when the road needs the room). Both gestures only watch.
        .onHover { registry.setHover(slot, $0) }
        .simultaneousGesture(TapGesture().onEnded { registry.noteUse(slot) })
        .simultaneousGesture(DragGesture(minimumDistance: 8).onChanged { _ in registry.noteUse(slot) })
        .position(x: rect.midX, y: rect.midY)
    }
}

/// Names a window's drawn box, or leaves it unnamed.
private struct WindowRegionTag: ViewModifier {
    let id: String?

    func body(content: Content) -> some View {
        if let id { content.chromeRegion(id) } else { content }
    }
}

/// The app's one X: the same glyph and size on every close button. Every
/// close control draws this.
///
/// It is as tall as the first line of words beside it and as wide as it is
/// tall (owner, 2026-11-14: the X "should not be raising the height of the
/// Risk % line or the box"; it was the travel-button size before, which made
/// every title row taller). The finger still gets a full-size target: the
/// tap area reaches past the drawn box without taking room in the layout.
struct CloseGlyph: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.golden) private var golden
    @ScaledMetric(relativeTo: .body) private var scaledSide: CGFloat = CloseGlyph.lineHeight
    var tint: Color = .secondary
    /// The point size of the words on the line the X shares (a window title is
    /// 15). A window whose first line is smaller says so, and its X shrinks
    /// with it.
    var lineSize: CGFloat = 15
    /// Set where the X shares its row with round icons (the Routes window):
    /// it is then as big as they are (owner, 2026-11-15).
    var iconSide: CGFloat?

    /// The height of a 15-point first line.
    static let lineHeight: CGFloat = 18

    private var side: CGFloat {
        if let iconSide { return iconSide }
        #if os(macOS)
            // No Dynamic Type on the Mac: the text-size setting is applied by
            // hand, the same way the words are (ScaledFont).
            return (Self.lineHeight * lineSize / 15 * TextScale.factor(typeSize) * golden.unit).rounded()
        #else
            return (scaledSide * lineSize / 15 * golden.unit).rounded()
        #endif
    }

    var body: some View {
        // Sideways the target is a full finger wide; up and down it reaches
        // less, so it never takes a tap meant for the row under the title.
        let across = max((Theme.tapMinimum - side) / 2, 0)
        let upDown = min(across, 8)
        return Group {
            if iconSide != nil {
                // The round glyph fills an icon-sized X edge to edge, like the
                // round icons it stands beside.
                Image(systemName: "xmark.circle.fill").resizable().scaledToFit()
            } else {
                Image(systemName: "xmark.circle.fill").font(.system(size: side * 0.82))
            }
        }
        .foregroundStyle(tint)
        .frame(width: side, height: side)
        .padding(.horizontal, across)
        .padding(.vertical, upDown)
        .contentShape(Rectangle())
        .padding(.horizontal, -across)
        .padding(.vertical, -upDown)
    }
}

struct WindowCloseButton: View {
    @EnvironmentObject private var registry: WindowRegistry
    /// Names the button in the registry's size record (the sweep checks it).
    var id = "window"
    let label: String
    var iconSide: CGFloat?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            CloseGlyph(iconSide: iconSide)
                .onGeometryChange(for: CGSize.self) {
                    $0.size
                } action: {
                    registry.recordCloseButton(id, $0)
                }
                .onDisappear { registry.forgetCloseButton(id) }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .help(label)
    }
}
