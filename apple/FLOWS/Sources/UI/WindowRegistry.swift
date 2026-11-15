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
    private var contentHeights: [WindowSlot: CGFloat] = [:]
    private var baseIconCount = 2
    private var column: [ColumnEntry] = []
    /// The tallest the window has been at this width: the keyboard shrinks
    /// the screen, and the sizes (and the class) must not change with it.
    private var tallest: CGSize = .zero

    /// Where a window goes, or nil when it is closed or shown as its icon.
    func frame(for slot: WindowSlot) -> CGRect? {
        guard let rect = result.frames[slot], rect.width > 0, rect.height > 0 else {
            return nil
        }
        return rect
    }

    func isOpen(_ slot: WindowSlot) -> Bool { open.contains(slot) }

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
    var menuRender: CGRect { result.menuRender }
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
        for slot in open where !wanted.contains(slot) { contentHeights[slot] = nil }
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

    func setBannersHeight(_ height: CGFloat) {
        guard abs(height - bannersHeight) > 0.5 else { return }
        bannersHeight = height
        relayout()
    }

    /// A window's measured natural height. The banner and pop-up bands are
    /// capped (a third and a half of the screen) and scroll past that.
    func setContentHeight(_ slot: WindowSlot, _ height: CGFloat) {
        switch slot {
        case .banners:
            setBannersHeight(min(height, screen.height / 3))
        case .popup:
            setPopupHeight(height > 0.5 ? min(height, screen.height / 2) : nil)
        default:
            // A window that is closing draws empty for a moment. That zero
            // must not stay as its height: the next thing opened in the slot
            // would have "no room" and show only as its icon, where it can
            // never be measured again.
            if height <= 0.5, [.cards, .infoCard, .vehicleLimits, .risk].contains(slot) {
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

    private func relayout() {
        var input = WindowLayoutInput(
            screen: screen, goldenSize: goldenSize, safe: safe, state: state, open: open,
            popupHeight: popupHeight, bannersHeight: bannersHeight,
            contentHeights: contentHeights, iconCount: baseIconCount, column: column)
        var next = WindowLayout.layout(input)
        // A window with no room shows as an icon, and that icon takes a
        // place in the strip, which can take room from the others.
        if !next.collapsed.isEmpty, column.isEmpty {
            input.iconCount = baseIconCount + next.collapsed.count
            let again = WindowLayout.layout(input)
            if again.collapsed.count >= next.collapsed.count { next = again }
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
    @ViewBuilder var content: Content
    @State private var natural: CGFloat = 0

    var body: some View {
        ZStack {
            if probe {
                content
                    .frame(width: max(registry.bandWidth, 1))
                    .fixedSize(horizontal: false, vertical: true)
                    .hidden()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .onGeometryChange(for: CGFloat.self) {
                        $0.size.height
                    } action: {
                        registry.setContentHeight(slot, $0)
                    }
            }
            if let rect = drawRect {
                visible(rect)
            }
        }
    }

    /// Where the window draws: its frame, or for the left menu the render
    /// area (see `WindowLayoutResult.menuRender`).
    private var drawRect: CGRect? {
        guard let frame = registry.frame(for: slot) else { return nil }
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
                            natural = $0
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
                            .frame(height: 16)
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
                    .chromeRegion("window.\(slot.rawValue)")
                    .onGeometryChange(for: CGFloat.self) {
                        $0.size.height
                    } action: {
                        registry.setContentHeight(slot, $0)
                    }
                    .frame(width: rect.width, height: rect.height, alignment: alignment)
            }
        }
        .position(x: rect.midX, y: rect.midY)
    }
}

/// The round X every window shares (W2, W4): as big as the round icons, so
/// the finger that opened the window can close it.
/// The app's one X: the same glyph, size and hit area on every close button
/// (the travel-button size, `golden.iconSmall`). Every close control draws this.
struct CloseGlyph: View {
    @Environment(\.golden) private var golden
    var tint: Color = .secondary

    var body: some View {
        Image(systemName: "xmark.circle.fill")
            .font(.system(size: golden.iconSmall * 0.7))
            .foregroundStyle(tint)
            .frame(width: golden.iconSmall, height: golden.iconSmall)
            .contentShape(Rectangle())
    }
}

struct WindowCloseButton: View {
    @EnvironmentObject private var registry: WindowRegistry
    /// Names the button in the registry's size record (the sweep checks it).
    var id = "window"
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            CloseGlyph()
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
