// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import CoreGraphics
import Foundation

// Where every floating window goes. Pure CoreGraphics (no SwiftUI) so the
// layout sweep runs it without an app host. `WindowRegistry` feeds it the
// live screen and the open windows and hands the frames to the views, so
// no view keeps its own alignment, padding or width for a floating window.
//
// Deviations from design-screens.md section 1 (accepted by the coordinator):
//  1. (Undone, B7: the right stack ends at the screen edge, under the strip.)
//  2. On a phone the open card sits beside the strip, not between the strip
//     and the menu (that left under 120 pt on a 402x874 screen).
//  3. While driving, the left-column cards stop at the instruments wall.

/// Every kind of floating window. One slot each.
enum WindowSlot: String, CaseIterable, Hashable, Sendable {
    case banners, popup, iconColumn, leftMenu, settings, vehicleLimits, risk
    case tripPill, infoCard, directions, bottomBar, cards, instruments, rest
    case checkIn, call
}

/// The four screens the windows are placed for.
enum WindowState: String, CaseIterable, Hashable, Sendable {
    case planning, routes, tripOptions, driving
}

/// Decided by the SHORT side of the screen, not by the size class: an
/// iPhone in landscape stays a phone.
enum WindowClass: String, Hashable, Sendable {
    case phone, medium, wide

    static func of(_ screen: CGSize) -> WindowClass {
        let short = min(screen.width, screen.height)
        // The small-screen rule (`GoldenScale.small`): text's golden share
        // of the screen is too small to read, so menus take the screen.
        if GoldenScale(size: screen).small { return .phone }
        return short < 900 ? .medium : .wide
    }
}

/// Safe-area insets, kept here so the file needs no SwiftUI.
struct WindowInsets: Equatable, Sendable {
    var top: CGFloat = 0
    var leading: CGFloat = 0
    var bottom: CGFloat = 0
    var trailing: CGFloat = 0
}

struct WindowLayoutInput: Equatable, Sendable {
    var screen: CGSize
    /// The window the golden metrics and the class come from, when the
    /// layout area is smaller than the window (the keyboard shrank it).
    var goldenSize: CGSize?
    var safe = WindowInsets()
    var state: WindowState = .planning
    /// Open windows, oldest first (the phone keeps the LAST of its cards).
    var open: [WindowSlot] = []
    /// Measured height of the pop-up while one shows.
    var popupHeight: CGFloat?
    /// Measured height of the banners while any show.
    var bannersHeight: CGFloat = 0
    /// Measured content heights per window (defaults fill any missing).
    var contentHeights: [WindowSlot: CGFloat] = [:]
    /// Round icons in the strip: gear, Vehicle Limits, and the rest.
    var iconCount = 2
    /// Mac and iPad: the right-side items in their one fixed order (empty =
    /// the older strip-then-cards layout, which phones and driving keep).
    var column: [ColumnEntry] = []
    /// The drive bar's drawn width (nil = as wide as the screen allows).
    var barWidth: CGFloat?
    /// Phone, driving: the banners reach out to the directions card's left
    /// edge (a red shelter alert with no call and the gauge tucked away).
    var bannersFlushLeft = false
}

/// One right-side item: its icon key, and the window that replaces the icon
/// while it is open.
struct ColumnEntry: Equatable, Sendable {
    var key: String
    var slot: WindowSlot?
}

struct WindowLayoutResult: Equatable, Sendable {
    var frames: [WindowSlot: CGRect] = [:]
    /// Windows that were open but are shown as their icon (no room).
    var collapsed: [WindowSlot] = []
    var windowClass = WindowClass.phone
    /// Frame of each icon in the strip, in order (wraps into strips).
    var iconFrames: [CGRect] = []
    /// Column layout: where each entry's icon draws (absent while its window shows).
    var entryIcons: [String: CGRect] = [:]
    /// Width of the banner and pop-up band (always set, so the views can
    /// measure their content at the right width before any band shows).
    var bandWidth: CGFloat = 0
    /// The banners' own width: the band's, or wider when they sit flush left.
    var bannersWidth: CGFloat = 0
    /// Where the left menu draws: the menu's slot, but on a portrait phone
    /// the whole column above the bottom, so a menu that grows is never
    /// clamped to the height it had when it was measured.
    var menuRender: CGRect = .zero
    /// Driving: how tall the instruments wall may stand. Its frame is only
    /// as tall as what it shows.
    var instrumentRoom: CGFloat = 0

    func frame(_ slot: WindowSlot) -> CGRect? { frames[slot] }
}

enum WindowLayout {
    // Every length below is written in points beside 17 pt body text and
    // multiplied by `GoldenScale.unit`, so it is one share of the screen on
    // any screen (owner, 2026-11-15) and the points as written on a phone.

    /// Smallest a window may be before it collapses to its icon.
    static let minWindowHeight: CGFloat = 120
    /// The trip pill is a slender strip by design (W4): its floor is its own
    /// small height, not the card floor.
    static func minHeight(for slot: WindowSlot, unit: CGFloat) -> CGFloat {
        (slot == .tripPill ? 40 : minWindowHeight) * unit
    }
    /// The least room a column window takes before it turns into its icon. A
    /// window whose whole content is shorter than the floor fits as it is: the
    /// map key with few rows measured under 120 and was sent to its icon with
    /// the whole column free, where it could never be measured again.
    static func floorHeight(_ slot: WindowSlot, natural: CGFloat, unit: CGFloat) -> CGFloat {
        let floor: CGFloat = slot == .vehicleLimits ? 60 * unit : minHeight(for: slot, unit: unit)
        return natural > 0.5 ? min(floor, natural) : floor
    }
    /// Width of the right wall of driving instruments.
    static func instrumentWidth(_ golden: GoldenScale) -> CGFloat { golden.points(96) }
    /// The least width a banner or pop-up needs for its words.
    static let popupLeastWidth: CGFloat = 480
    /// The least width a card needs for its words.
    static let cardLeastWidth: CGFloat = 340

    /// Used when a window has not been measured yet.
    static let defaultHeights: [WindowSlot: CGFloat] = [
        .vehicleLimits: 220, .tripPill: 64, .risk: 180, .infoCard: 220,
        .rest: 64, .cards: 300, .directions: 96, .bottomBar: 120,
        .checkIn: 96, .leftMenu: 260, .call: 64,
    ]

    /// The shared widths: `g` pad, `I` icon, `c` card, `m` left menu.
    struct Metrics: Equatable, Sendable {
        var g: CGFloat
        var icon: CGFloat
        var card: CGFloat
        var menu: CGFloat
        var cardMax: CGFloat
        var choicesHeight: CGFloat
        /// `GoldenScale.unit`: what a length written in points is drawn at.
        var unit: CGFloat
        /// Width of the driving instruments wall.
        var instrument: CGFloat
        /// Widest a banner or pop-up draws.
        var popupMax: CGFloat
    }

    static func metrics(_ screen: CGSize) -> Metrics {
        let golden = GoldenScale(size: screen)
        let unit = golden.unit
        let card: CGFloat
        let menu: CGFloat
        if golden.small {
            // A small screen: a menu takes the whole width.
            card = screen.width - 2 * golden.pad
            menu = card
        } else {
            // The width's golden share, and never less than its words need.
            card = max(golden.sideColumn, cardLeastWidth * unit)
            menu = golden.sidePanel
        }
        return Metrics(
            g: golden.pad, icon: golden.iconCircle, card: card, menu: menu,
            cardMax: golden.cardMax, choicesHeight: golden.choicesPanelHeight,
            unit: unit, instrument: instrumentWidth(golden),
            popupMax: max(golden.sidePanel, popupLeastWidth * unit))
    }

    // MARK: - Layout

    static func layout(_ input: WindowLayoutInput) -> WindowLayoutResult {
        let basis = input.goldenSize ?? input.screen
        let cls = WindowClass.of(basis)
        let m = metrics(basis)
        var result = WindowLayoutResult()
        result.windowClass = cls
        let safe = CGRect(
            x: input.safe.leading, y: input.safe.top,
            width: max(input.screen.width - input.safe.leading - input.safe.trailing, 0),
            height: max(input.screen.height - input.safe.top - input.safe.bottom, 0))
        let bounds = safe.insetBy(dx: m.g, dy: m.g)
        let landscape = basis.width > basis.height
        let phonePortrait = cls == .phone && !landscape
        func height(_ slot: WindowSlot) -> CGFloat {
            input.contentHeights[slot] ?? (defaultHeights[slot] ?? 100) * m.unit
        }
        let isOpen = { (slot: WindowSlot) in input.open.contains(slot) }

        // Banners, then the pop-up, share one band at the top.
        // While driving the directions window stands still at the top centre
        // and nothing is ever placed above it: banners and pop-ups come
        // under it (owner, 2026-11-15).
        let driving = input.state == .driving
        var cursor = bounds.minY + (driving ? height(.directions) + m.g : 0)
        let bandWidth: CGFloat
        if phonePortrait, !(driving && input.iconCount > 0) {
            bandWidth = bounds.width
        } else {
            // While driving on a phone too: the band stops one icon short of
            // each edge, so the round icons stand right under the directions,
            // beside the notices, never below them (owner, 2026-11-17).
            bandWidth = min(m.popupMax, max(bounds.width - 2 * (m.icon + m.g), 0))
        }
        result.bandWidth = bandWidth
        result.bannersWidth =
            input.bannersFlushLeft && cls == .phone && driving
            ? bounds.midX + bandWidth / 2 - bounds.minX : bandWidth
        if input.bannersHeight > 0 {
            // Flush left: the left edge lines up with the directions card, the
            // right edge stays where the centred band had it.
            let flush = input.bannersFlushLeft && cls == .phone && driving
            let left = flush ? bounds.minX : bounds.midX - bandWidth / 2
            result.frames[.banners] = CGRect(
                x: left, y: cursor, width: bounds.midX + bandWidth / 2 - left,
                height: input.bannersHeight)
            cursor += input.bannersHeight + m.g
        }
        if let popup = input.popupHeight, popup > 0 {
            result.frames[.popup] = CGRect(
                x: bounds.midX - bandWidth / 2, y: cursor, width: bandWidth, height: popup)
            cursor += popup + m.g
        }
        let columnTop = cursor

        if input.state == .driving {
            layoutDriving(
                input: input, metrics: m, bounds: bounds, cls: cls,
                columnTop: bounds.minY, bandBottom: columnTop, height: height, result: &result)
        } else {
            layoutPlanning(
                input: input, metrics: m, bounds: bounds, cls: cls,
                landscape: landscape, columnTop: columnTop, height: height,
                isOpen: isOpen, result: &result)
        }

        // Settings: placed with the right stack on Mac and iPad (never over the
        // gear), here for the phone and while driving.
        if isOpen(.settings), result.frames[.settings] == nil {
            result.frames[.settings] = settingsFrame(
                input: input, metrics: m, bounds: bounds, safe: safe, cls: cls,
                columnTop: columnTop, result: result)
        }
        // While driving, Settings takes the right wall: the gauge under it
        // waits (as it does on the phone) so the two never lie over each other.
        if input.state == .driving, let settings = result.frames[.settings],
            let gauge = result.frames[.instruments], settings.intersects(gauge)
        {
            result.frames[.instruments] = nil
        }
        // Every frame stays inside the screen minus the padding.
        for (slot, rect) in result.frames {
            let limit = slot == .settings && cls == .phone && input.state != .driving ? safe : bounds
            let clamped = rect.intersection(limit)
            result.frames[slot] = clamped.isNull ? .zero : clamped
        }
        return result
    }

    // MARK: Icon strip

    /// The strip of round icons at the right edge: items `g` apart, the
    /// first `g` below the top; wrapped into more strips to its left when
    /// the height runs out. Returns every icon's frame.
    static func strip(
        count: Int, top: CGFloat, bottom: CGFloat, right: CGFloat, metrics m: Metrics
    ) -> [CGRect] {
        guard count > 0 else { return [] }
        let room = max(bottom - top, m.icon)
        let perStrip = max(Int((room + m.g) / (m.icon + m.g)), 1)
        return (0..<count).map { index in
            let column = index / perStrip
            let row = index % perStrip
            return CGRect(
                x: right - m.icon - CGFloat(column) * (m.icon + m.g),
                y: top + CGFloat(row) * (m.icon + m.g), width: m.icon, height: m.icon)
        }
    }

    private static func union(_ rects: [CGRect]) -> CGRect {
        rects.dropFirst().reduce(rects.first ?? .zero) { $0.union($1) }
    }

    // MARK: Right column (Mac and iPad)

    /// The right side as ONE column in a fixed order. Each entry is its icon,
    /// or its window while that window is open. Everything packs from the top
    /// with one gap between items; an open window is never covered, because
    /// the items after it simply sit below it. Icons that no longer fit under
    /// the windows go in a column to the LEFT of them, never over them.
    private static func layoutColumn(
        input: WindowLayoutInput, metrics m: Metrics, bounds: CGRect, leftUsed: CGFloat,
        infoOnLeft: Bool, placed done: Set<WindowSlot> = [], bottom: CGFloat? = nil,
        isOpen: (WindowSlot) -> Bool, height: (WindowSlot) -> CGFloat,
        result: inout WindowLayoutResult
    ) {
        let bottom = bottom ?? bounds.maxY
        let stackWidth = min(m.card, max(bounds.maxX - (bounds.minX + leftUsed), 0))
        let entries = input.column.filter {
            !($0.slot == .infoCard && infoOnLeft) && !($0.slot.map(done.contains) ?? false)
        }
        result.iconFrames = []
        result.entryIcons = [:]
        var y = bounds.minY
        var windowLeft = bounds.maxX - m.icon
        var overflow: [String] = []
        var placed: [CGRect] = []
        for (index, entry) in entries.enumerated() {
            if let slot = entry.slot, isOpen(slot), !result.collapsed.contains(slot) {
                let isSettings = slot == .settings
                // Room is kept for the icons that follow, so a tall window never
                // pushes them out (Settings is the owner's full height).
                let icons = entries[(index + 1)...].filter { !($0.slot.map(isOpen) ?? false) }.count
                // Icons never leave the column: a window also leaves the smallest
                // height of each open window after it, so the last window shrinks
                // first (it scrolls inside) and, only when even its minimum cannot
                // fit, the window above it shrinks too.
                let laterMinimums = entries[(index + 1)...].reduce(CGFloat(0)) { sum, later in
                    guard let s = later.slot, isOpen(s) else { return sum }
                    return sum + floorHeight(s, natural: height(s), unit: m.unit) + m.g
                }
                let reserve = isSettings ? 0 : CGFloat(icons) * (m.icon + m.g) + laterMinimums
                let width = isSettings ? m.card : stackWidth
                // In a narrow window the pop-up band reaches over this column:
                // a window it would cover starts below it (no window covers
                // another; Settings over the gear is the one case).
                var top = y
                if !isSettings, let popup = result.frames[.popup], popup.height > 0,
                    popup.maxX > bounds.maxX - width, popup.maxY + m.g > y
                {
                    top = popup.maxY + m.g
                }
                let room = max(bottom - top - reserve, 0)
                let h = isSettings ? room : min(height(slot), room)
                let floor = floorHeight(slot, natural: height(slot), unit: m.unit)
                // Half a point of slack: the window above leaves exactly this
                // minimum, and the sums can land a hair under it.
                if h >= floor - 0.5, isSettings || slot == .vehicleLimits || stackWidth >= 200 * m.unit {
                    let rect = CGRect(x: bounds.maxX - width, y: top, width: width, height: h)
                    result.frames[slot] = rect
                    windowLeft = min(windowLeft, rect.minX)
                    y = top + h + m.g
                    continue
                }
                result.collapsed.append(slot)
            }
            if y + m.icon <= bottom + 0.5 {
                let rect = CGRect(x: bounds.maxX - m.icon, y: y, width: m.icon, height: m.icon)
                result.entryIcons[entry.key] = rect
                placed.append(rect)
                y += m.icon + m.g
            } else {
                overflow.append(entry.key)
            }
        }
        // The icons with no room: columns beside the windows, packed from the top.
        let perColumn = max(Int((bottom - bounds.minY + m.g) / (m.icon + m.g)), 1)
        for (index, key) in overflow.enumerated() {
            let column = index / perColumn
            let rect = CGRect(
                x: windowLeft - m.g - m.icon - CGFloat(column) * (m.icon + m.g),
                y: bounds.minY + CGFloat(index % perColumn) * (m.icon + m.g),
                width: m.icon, height: m.icon)
            result.entryIcons[key] = rect
            placed.append(rect)
        }
        result.iconFrames = placed
        if !placed.isEmpty { result.frames[.iconColumn] = union(placed) }
    }

    // MARK: Planning, Routes, Trip Options

    private static func layoutPlanning(
        input: WindowLayoutInput, metrics m: Metrics, bounds: CGRect, cls: WindowClass,
        landscape: Bool, columnTop: CGFloat, height: (WindowSlot) -> CGFloat,
        isOpen: (WindowSlot) -> Bool, result: inout WindowLayoutResult
    ) {
        let phonePortrait = cls == .phone && !landscape
        // The strip drops below the bands only where they span its column.
        let stripTop = phonePortrait ? columnTop : bounds.minY
        let icons = strip(
            count: input.iconCount, top: stripTop, bottom: bounds.maxY,
            right: bounds.maxX, metrics: m)
        result.iconFrames = icons
        if !icons.isEmpty { result.frames[.iconColumn] = union(icons) }
        let stripLeft = result.frames[.iconColumn]?.minX ?? bounds.maxX + m.g
        let rightEdge = stripLeft - m.g
        let columnBottom = bounds.maxY
        let avail = max(columnBottom - columnTop, 0)
        let menuOpen = isOpen(.leftMenu)

        // The cards that share the right side. The pill belongs to Routes
        // and Trip Options only.
        var cards: [WindowSlot] = input.open.filter {
            [.vehicleLimits, .tripPill, .risk, .infoCard].contains($0)
        }
        if input.state == .planning { cards.removeAll { $0 == .tripPill } }

        if cls == .phone {
            layoutPhoneCards(
                input: input, metrics: m, bounds: bounds, landscape: landscape,
                columnTop: columnTop, rightEdge: rightEdge, menuOpen: menuOpen,
                height: height, result: &result)
            return
        }

        let wanted = Set(cards)
        // Planning (the main screen, as at 3efb08a): the planner hangs from the
        // bottom centre and the map key sits in the bottom-left corner. The
        // info card is a pop-up, so it stands at the top centre like every
        // other one (owner, 2026-11-16 and 2026-11-17); it used to sit right
        // above the planner. Routes and Trip Options keep the
        // menu down the left.
        let planning = input.state == .planning
        let menuX = planning ? bounds.midX - m.menu / 2 : bounds.minX
        // Left menu (M/W), with the info card above it when there is room.
        var menuTop = columnTop
        var infoOnLeft = false
        var infoH: CGFloat = 0
        if wanted.contains(.infoCard) {
            infoH = height(.infoCard)
            if menuOpen, avail - infoH - m.g >= 240 * m.unit {
                result.frames[.infoCard] = CGRect(
                    x: menuX, y: columnTop, width: m.menu, height: infoH)
                menuTop = columnTop + infoH + m.g
                infoOnLeft = true
            } else if !menuOpen, infoH <= avail {
                result.frames[.infoCard] = CGRect(
                    x: menuX, y: columnTop, width: m.menu, height: infoH)
                infoOnLeft = true
            }
        }
        if menuOpen {
            let full = max(columnBottom - menuTop, 0)
            let menuH = min(height(.leftMenu), full)
            // The window is as tall as its content, so the planned box is the
            // drawn box; the render area is the whole column, which nothing
            // else shares on M/W.
            let menuY = planning ? columnBottom - menuH : menuTop
            result.frames[.leftMenu] = CGRect(x: menuX, y: menuY, width: m.menu, height: menuH)
            result.menuRender = CGRect(x: menuX, y: menuTop, width: m.menu, height: full)
        }
        // The map key stands in the bottom RIGHT corner whenever it is open,
        // with the trip bar (start and end) right above it (owner,
        // 2026-11-15). The icons and the other windows pack from the top and
        // end above the two. With no room, each shows as its icon.
        let menuRight = planning ? bounds.midX + m.menu / 2 - bounds.minX : m.menu
        let used = (menuOpen || infoOnLeft) ? menuRight + m.g : 0
        var cornerDone: Set<WindowSlot> = []
        var cornerTop = columnBottom
        if !input.column.isEmpty, !isOpen(.settings) {
            let width = min(m.card, max(bounds.maxX - (bounds.minX + used), 0))
            // Room is kept for every icon of the column and the least height
            // of each other open window.
            var reserve: CGFloat = 0
            for entry in input.column where entry.slot != .risk && entry.slot != .tripPill {
                if entry.slot == .infoCard, infoOnLeft { continue }
                if let s = entry.slot, isOpen(s) {
                    reserve += floorHeight(s, natural: height(s), unit: m.unit) + m.g
                } else {
                    reserve += m.icon + m.g
                }
            }
            let pillWanted = wanted.contains(.tripPill)
            let pillH = pillWanted ? height(.tripPill) : 0
            var room = max(avail - reserve, 0)
            if wanted.contains(.risk) {
                let natural = height(.risk)
                let floor = floorHeight(.risk, natural: natural, unit: m.unit)
                // The trip bar keeps its place above the key when both fit.
                let withPill = room - (pillWanted ? pillH + m.g : 0)
                let h = min(natural, withPill >= floor ? withPill : room)
                if width >= 200 * m.unit, h >= floor - 0.5 {
                    result.frames[.risk] = CGRect(
                        x: bounds.maxX - width, y: columnBottom - h, width: width, height: h)
                    cornerDone.insert(.risk)
                    cornerTop = columnBottom - h - m.g
                    room -= h + m.g
                } else {
                    result.collapsed.append(.risk)
                }
            }
            if pillWanted {
                if width >= 200 * m.unit, pillH <= room + 0.5 {
                    result.frames[.tripPill] = CGRect(
                        x: bounds.maxX - width, y: cornerTop - pillH, width: width, height: pillH)
                    cornerDone.insert(.tripPill)
                    cornerTop -= pillH + m.g
                } else {
                    result.collapsed.append(.tripPill)
                }
            }
        }

        if !input.column.isEmpty {
            layoutColumn(
                input: input, metrics: m, bounds: bounds, leftUsed: used, infoOnLeft: infoOnLeft,
                placed: cornerDone, bottom: cornerTop, isOpen: isOpen, height: height,
                result: &result)
            return
        }

        // Right stack: vehicleLimits, tripPill, risk (infoCard last, if here).
        let order: [WindowSlot] = [.vehicleLimits, .tripPill, .risk, .infoCard]
        var stack = order.filter { wanted.contains($0) && !($0 == .infoCard && infoOnLeft) }
        let leftUsed = (menuOpen || infoOnLeft) ? m.menu + m.g : 0
        // As at 3efb08a: the stack ends at the screen edge, under the icon strip
        // (not left of it), starting a gap below the strip's last icon.
        var stackTop = max(columnTop, (result.frames[.iconColumn]?.maxY).map { $0 + m.g } ?? columnTop)
        let stackWidth = min(m.card, max(bounds.maxX - (bounds.minX + leftUsed), 0))
        // Settings (Mac, iPad) is m.card wide and the full right-side height
        // (owner): it covers the gear it opened from. The other cards make room
        // by shrinking to their icons.
        if isOpen(.settings) {
            let top = bounds.minY
            let h = bounds.maxY - top
            result.frames[.settings] = CGRect(
                x: bounds.maxX - m.card, y: top, width: m.card, height: h)
            stackTop = max(stackTop, top + h + m.g)
            // Nothing fits below it, so every stack card (Vehicle Limits
            // too) is shown as its icon rather than a zero-height frame.
            result.collapsed.append(contentsOf: stack)
            stack = []
        }
        let stackAvail = max(columnBottom - stackTop, 0)
        func total(_ items: [WindowSlot]) -> CGFloat {
            items.map { height($0) }.reduce(0, +) + CGFloat(max(items.count - 1, 0)) * m.g
        }
        for drop in [WindowSlot.tripPill, .risk, .infoCard] where total(stack) > stackAvail {
            if stack.contains(drop) {
                stack.removeAll { $0 == drop }
                result.collapsed.append(drop)
            }
        }
        if stackWidth < 200 * m.unit {
            for slot in stack where slot != .vehicleLimits { result.collapsed.append(slot) }
            stack = stack.filter { $0 == .vehicleLimits }
        }
        var y = stackTop
        for slot in stack {
            let h = min(height(slot), max(columnBottom - y, 0))
            if h < minHeight(for: slot, unit: m.unit), slot != .vehicleLimits {
                result.collapsed.append(slot)
                continue
            }
            result.frames[slot] = CGRect(
                x: bounds.maxX - stackWidth, y: y, width: stackWidth, height: h)
            y += h + m.g
        }
    }

    /// Phone: one expanded card at a time (the last one opened). Portrait:
    /// the menu is bottom-anchored and full width; the card sits above it,
    /// left of the strip. Landscape: the menu takes the left half and the
    /// card the right half.
    private static func layoutPhoneCards(
        input: WindowLayoutInput, metrics m: Metrics, bounds: CGRect, landscape: Bool,
        columnTop: CGFloat, rightEdge: CGFloat, menuOpen: Bool,
        height: (WindowSlot) -> CGFloat, result: inout WindowLayoutResult
    ) {
        var cardSlots: [WindowSlot] = [.vehicleLimits, .tripPill, .risk, .infoCard]
        if input.state == .planning { cardSlots.removeAll { $0 == .tripPill } }
        let openCards = input.open.filter { cardSlots.contains($0) }
        let keep = openCards.last
        for slot in openCards where slot != keep { result.collapsed.append(slot) }
        guard menuOpen || keep != nil else { return }

        if landscape {
            // Half of the room LEFT of the icon strip: the card is right-aligned
            // to `rightEdge`, so measuring from the window edge overlapped the menu.
            let half = (rightEdge - bounds.minX - m.g) / 2
            let menuW = min(m.menu, half)
            if menuOpen {
                result.frames[.leftMenu] = CGRect(
                    x: bounds.minX, y: columnTop, width: menuW,
                    height: min(height(.leftMenu), max(bounds.maxY - columnTop, 0)))
                result.menuRender = CGRect(
                    x: bounds.minX, y: columnTop, width: menuW,
                    height: max(bounds.maxY - columnTop, 0))
            }
            if let keep {
                let w = min(m.card, half)
                let h = min(height(keep), max(bounds.maxY - columnTop, 0))
                if h < floorHeight(keep, natural: height(keep), unit: m.unit), keep != .vehicleLimits {
                    result.collapsed.append(keep)
                } else if keep == .infoCard, !menuOpen {
                    // A tapped place's box is a pop-up: top centre, the same
                    // margin on both sides (owner, 2026-11-16).
                    let side = bounds.maxX - rightEdge
                    let centred = min(m.card, max(bounds.width - 2 * side, 0))
                    result.frames[keep] = CGRect(
                        x: bounds.midX - centred / 2, y: columnTop, width: centred, height: h)
                } else {
                    // The map key hugs the bottom right corner: the screen's
                    // own corner when it sits below the icons.
                    let top = keep == .risk ? bounds.maxY - h : columnTop
                    let stripBottom = result.frames[.iconColumn]?.maxY ?? columnTop
                    let right = keep == .risk && top >= stripBottom + m.g ? bounds.maxX : rightEdge
                    result.frames[keep] = CGRect(x: right - w, y: top, width: w, height: h)
                }
            }
            return
        }

        var menuTop = bounds.maxY
        if menuOpen {
            // The planner may use the whole height (it is typed into); the
            // route list keeps the map in view.
            let cap = input.state == .planning ? CGFloat.infinity : m.choicesHeight
            let h = min(height(.leftMenu), cap, max(bounds.maxY - columnTop, 0))
            menuTop = bounds.maxY - h
            result.frames[.leftMenu] = CGRect(
                x: bounds.minX, y: menuTop, width: bounds.width, height: h)
            // Drawn bottom-anchored in the whole column up to the cap.
            let renderH = max(bounds.maxY - columnTop, 0)
            let renderCap = input.state == .planning ? renderH : min(renderH, m.choicesHeight)
            result.menuRender = CGRect(
                x: bounds.minX, y: bounds.maxY - renderCap, width: bounds.width,
                height: renderCap)
        }
        if let keep {
            let room = menuTop - (menuOpen ? m.g : 0) - columnTop
            let h = min(height(keep), max(room, 0))
            if h < floorHeight(keep, natural: height(keep), unit: m.unit), keep != .vehicleLimits {
                result.collapsed.append(keep)
            } else if keep == .risk {
                // The map key hugs the bottom right of its room (owner,
                // 2026-11-15), and the trip bar goes right above it when it
                // is open too and fits.
                let top = columnTop + max(room, 0) - h
                let pillH = height(.tripPill)
                let pillFits = openCards.contains(.tripPill) && top - m.g - pillH >= columnTop
                // Below the icon strip the pair takes the whole width, as
                // the menus do, so the key reaches the right edge; beside
                // the strip it stops short of the icons.
                let highest = pillFits ? top - m.g - pillH : top
                let stripBottom = result.frames[.iconColumn]?.maxY ?? columnTop
                let width =
                    highest >= stripBottom + m.g ? bounds.width : max(rightEdge - bounds.minX, 0)
                result.frames[.risk] = CGRect(x: bounds.minX, y: top, width: width, height: h)
                if pillFits {
                    result.frames[.tripPill] = CGRect(
                        x: bounds.minX, y: top - m.g - pillH, width: width, height: pillH)
                    result.collapsed.removeAll { $0 == .tripPill }
                }
            } else {
                // A tapped place's box is a pop-up: it gives up the icon
                // column's width on the left too, so it stays centred
                // (owner, 2026-11-16: every pop-up is centred at the top).
                let side = keep == .infoCard ? bounds.maxX - rightEdge : 0
                result.frames[keep] = CGRect(
                    x: bounds.minX + side, y: columnTop,
                    width: max(rightEdge - bounds.minX - side, 0), height: h)
            }
        }
    }

    // MARK: Driving

    private static func layoutDriving(
        input: WindowLayoutInput, metrics m: Metrics, bounds: CGRect, cls: WindowClass,
        columnTop: CGFloat, bandBottom: CGFloat, height: (WindowSlot) -> CGFloat,
        result: inout WindowLayoutResult
    ) {
        let phone = cls == .phone
        // The directions stand alone at the top centre and never move: every
        // banner and pop-up goes under them (owner, 2026-11-15).
        let directionsWidth =
            phone ? bounds.width : min(m.cardMax, bounds.width - 2 * (m.icon + 2 * m.g))
        let directions = CGRect(
            x: bounds.midX - max(directionsWidth, 0) / 2, y: columnTop,
            width: max(directionsWidth, 0), height: height(.directions))
        let underBand = max(directions.maxY + m.g, bandBottom)
        result.frames[.directions] = directions

        let bottomH = height(.bottomBar)
        let bottom = CGRect(
            x: bounds.minX, y: bounds.maxY - bottomH, width: bounds.width, height: bottomH)
        result.frames[.bottomBar] = bottom
        var floor = bottom.minY - m.g
        if input.open.contains(.checkIn) {
            let h = height(.checkIn)
            let w = min(m.popupMax, bounds.width)
            result.frames[.checkIn] = CGRect(
                x: bounds.midX - w / 2, y: floor - h, width: w, height: h)
            floor -= h + m.g
        }

        // The strip: under the directions on a phone (W9), at the top right
        // beside them on iPad and Mac.
        // A phone on its side: the pop-up band stops one icon short of each
        // edge, so the strip starts right under the directions, beside the
        // pop-up. Under it there was no room left and the icons sat on the
        // drive bar.
        let bandClear = result.bandWidth <= bounds.width - 2 * (m.icon + m.g) + 0.5
        let stripTop = phone ? (bandClear ? directions.maxY + m.g : underBand) : columnTop
        let icons = strip(
            count: input.iconCount, top: stripTop, bottom: floor, right: bounds.maxX,
            metrics: m)
        result.iconFrames = icons
        if !icons.isEmpty { result.frames[.iconColumn] = union(icons) }
        let stripBottom = result.frames[.iconColumn]?.maxY ?? stripTop

        // The instruments: the right wall, under the strip, so their top is
        // where their own icon stood (owner, 2026-11-14). Where the drive bar
        // stops short of the wall they may stand down to the window's foot.
        // On a phone the notices' band reaches into the instruments' wall, so
        // the instruments also start under the notices.
        let upright = phone && bounds.width <= bounds.height
        let wallTop = upright ? max(stripBottom + m.g, underBand) : stripBottom + m.g
        let barRight = bounds.midX + min(input.barWidth ?? bounds.width, bounds.width) / 2
        let wallFloor =
            barRight + m.g <= bounds.maxX - m.instrument && !input.open.contains(.checkIn)
            ? bounds.maxY : floor
        let wallRoom = max(wallFloor - wallTop, 0)
        result.instrumentRoom = wallRoom
        if phone, input.open.contains(.instruments), wallRoom < m.instrument - 0.5 {
            // A phone on its side with a pop-up up: even the dial and the
            // miles left do not fit above the drive bar. The gauge waits as
            // its icon and comes back when the room does.
            result.collapsed.append(.instruments)
        } else {
            result.frames[.instruments] = CGRect(
                x: bounds.maxX - m.instrument, y: wallTop, width: m.instrument,
                height: input.contentHeights[.instruments].map { min($0, wallRoom) } ?? wallRoom)
        }

        // The left column: the open card, under the top-centre pop-ups.
        let columnLeft = bounds.minX
        // A phone is narrow: while the instruments are tucked away the
        // column and the bar's window run out to the icon strip instead of
        // leaving the instruments' wall empty (a stop list cut its names).
        let wallLeft =
            phone && !input.open.contains(.instruments)
            ? (result.frames[.iconColumn]?.minX ?? bounds.maxX + m.g) - m.g
            : bounds.maxX - m.instrument - m.g
        let columnWidth = phone ? wallLeft - columnLeft : min(m.cardMax, wallLeft - columnLeft)
        var y = underBand
        // Every pop-up sits at the top centre, under the directions and the
        // pop-ups already up (owner, 2026-11-16): the rest window, then the
        // call window (it stood on the left wall before that rule). Only
        // what stands in a window's own rows limits it: above the gauge it
        // may reach the icon strip, so it stays centred on a phone.
        //
        // They stand widest on top (owner, 2026-11-16): the box of a place
        // tapped on the map is as wide as the pop-up cards, so where that is
        // wider than a strip it goes first and the strips follow under it.
        let stack: [WindowSlot] = input.open.filter {
            [.infoCard, .vehicleLimits, .risk].contains($0)
        }
        let iconStrip = result.frames[.iconColumn]
        let popupRect = { (y: CGFloat, h: CGFloat, wish: CGFloat) -> CGRect in
            let rows = CGRect(x: bounds.minX, y: y, width: bounds.width, height: h + m.g)
            var right = bounds.maxX
            if let strip = iconStrip, strip.intersects(rows) {
                right = min(right, strip.minX - m.g)
            }
            let w = max(min(right - columnLeft, wish), 0)
            let x = max(min(bounds.midX - w / 2, right - w), columnLeft)
            return CGRect(x: x, y: y, width: w, height: h)
        }
        let stripWish = 280 * m.unit
        var boxEarly: CGRect?
        if stack.last == .infoCard, result.bandWidth > stripWish + 0.5 {
            let h = min(height(.infoCard), max(floor - y, 0))
            if h >= floorHeight(.infoCard, natural: height(.infoCard), unit: m.unit) - 0.5 {
                boxEarly = popupRect(y, h, result.bandWidth)
                y += h + m.g
            }
        }
        for slot in [WindowSlot.rest, .call] where input.open.contains(slot) {
            let h = height(slot)
            if y + h <= floor + 0.5 {
                result.frames[slot] = popupRect(y, h, stripWish)
                y += h + m.g
            } else {
                // No room for the whole strip (a phone on its side with a
                // pop-up up): it waits as its icon instead of showing half
                // of itself under the drive bar.
                result.collapsed.append(slot)
            }
        }
        // A centred strip wins its rows: where the gauge would stand in them
        // (a phone), the gauge starts under the strips instead of pushing
        // them off centre (owner, 2026-11-16: every pop-up is centred).
        if let wall = result.frames[.instruments] {
            let strips = [WindowSlot.rest, .call].compactMap { result.frames[$0] }
            let under = (strips + [boxEarly].compactMap { $0 })
                .filter { $0.insetBy(dx: -m.g, dy: -m.g).intersects(wall) }
                .map { $0.maxY + m.g }.max()
            if let top = under, top > wall.minY {
                let room = max(wallFloor - top, 0)
                result.instrumentRoom = room
                if phone, room < m.instrument - 0.5 {
                    result.frames[.instruments] = nil
                    result.collapsed.append(.instruments)
                } else {
                    result.frames[.instruments] = CGRect(
                        x: wall.minX, y: top, width: wall.width,
                        height: input.contentHeights[.instruments].map { min($0, room) } ?? room)
                }
            }
        }
        // The window the drive bar opens (radio, towing, a stop list): right
        // above the bar, no wider than it, and as far above it as the bar is
        // from the window's bottom edge (owner, 2026-11-14). It grows upward
        // from there, at most to the directions. It never covers the
        // instruments, or Settings while that is open.
        var barWindow: CGRect?
        if input.open.contains(.cards) {
            // A small screen: the bar's window takes the whole width under
            // the directions and their pop-ups, one window at a time, so its
            // words stay readable (owner, 2026-11-15). The rest window and
            // the instruments it would lie over wait until it closes; the
            // directions are never covered.
            if phone {
                // A phone on its side: between the directions and the drive
                // bar only a strip was left (a radio list of one row). There
                // the bar steps aside while its window is open, as it does
                // for Settings, and comes back when the window closes. A
                // crash check-in keeps the bar.
                let sideways = bounds.width > bounds.height && !input.open.contains(.checkIn)
                let cardFloor = sideways ? bounds.maxY : floor
                let room = max(cardFloor - underBand, 0)
                let h = min(height(.cards), room)
                if h >= floorHeight(.cards, natural: height(.cards), unit: m.unit) - 0.5 {
                    let rect = CGRect(x: bounds.minX, y: cardFloor - h, width: bounds.width, height: h)
                    let near = rect.insetBy(dx: 0, dy: -m.g)
                    for slot in [WindowSlot.rest, .call] {
                        if let strip = result.frames[slot], strip.intersects(near) {
                            result.frames[slot] = nil
                            result.collapsed.append(slot)
                            y = min(y, strip.minY)
                        }
                    }
                    if let wall = result.frames[.instruments], wall.intersects(near) {
                        result.frames[.instruments] = nil
                    }
                    // The strip's icons it would lie under wait too (they
                    // pack from the top, so those are always the last ones).
                    let clear = icons.filter { $0.maxY <= near.minY }
                    if clear.count != icons.count {
                        result.iconFrames = clear
                        result.frames[.iconColumn] = clear.isEmpty ? nil : union(clear)
                    }
                    result.frames[.cards] = rect
                    barWindow = rect
                } else {
                    result.collapsed.append(.cards)
                }
            } else {
                let barW = min(input.barWidth ?? bounds.width, bounds.width)
                let left = max(bounds.midX - barW / 2, columnLeft)
                var right = min(bounds.midX + barW / 2, wallLeft)
                if !phone, input.open.contains(.settings) {
                    right = min(right, bounds.maxX - m.card - m.g)
                }
                var top = underBand
                if let call = result.frames[.call], left < call.maxX + m.g, right > call.minX - m.g {
                    top = call.maxY + m.g
                }
                if let rest = result.frames[.rest], left < rest.maxX + m.g, right > rest.minX - m.g {
                    top = max(top, rest.maxY + m.g)
                    // A phone on its side with a pop-up up: under the rest window
                    // there was no room, so a tap on Radio showed only an icon
                    // until the pop-up left. The one opened last shows and the
                    // other waits as its icon, as with the cards below.
                    let least = floorHeight(.cards, natural: height(.cards), unit: m.unit) - 0.5
                    let cardsNewer =
                        (input.open.lastIndex(of: .cards) ?? -1) > (input.open.lastIndex(of: .rest) ?? -1)
                    if cardsNewer, min(height(.cards), max(floor - top, 0)) < least,
                        min(height(.cards), max(floor - underBand, 0)) >= least
                    {
                        result.frames[.rest] = nil
                        result.collapsed.append(.rest)
                        top = result.frames[.call].map { $0.maxY + m.g } ?? underBand
                        y = underBand
                    }
                }
                let h = min(height(.cards), max(floor - top, 0))
                if h >= floorHeight(.cards, natural: height(.cards), unit: m.unit) - 0.5, right - left >= 120 * m.unit {
                    let rect = CGRect(x: left, y: floor - h, width: right - left, height: h)
                    result.frames[.cards] = rect
                    barWindow = rect
                } else {
                    result.collapsed.append(.cards)
                }
            }
        }

        // One at a time in the left column while driving (W14), the last
        // opened.
        if let slot = stack.last {
            let early = slot == .infoCard ? boxEarly : nil
            let h = early?.height ?? min(height(slot), max(floor - y, 0))
            // The map key hugs the bottom right: against the instruments wall,
            // down on the drive bar (owner, 2026-11-15).
            var rect =
                slot == .risk
                ? CGRect(
                    x: wallLeft - max(columnWidth, 0), y: floor - h, width: max(columnWidth, 0),
                    height: h)
                : CGRect(x: columnLeft, y: y, width: max(columnWidth, 0), height: h)
            // The box of a place tapped on the map is a pop-up: top centre
            // under the directions and the strips, as wide as the pop-up
            // cards (owner, 2026-11-16). It stood on the left wall, pushed
            // off centre by the gauge on a phone.
            if slot == .infoCard {
                rect = early ?? popupRect(y, h, result.bandWidth)
            }
            // A card shorter than the floor fits as it is (a place card with a
            // name and two buttons measured under 120 and was sent to its
            // icon for good, where a tap could not bring it back).
            let fits = h >= floorHeight(slot, natural: height(slot), unit: m.unit) - 0.5
            // Where the bar's window would lie over it, the one opened last
            // shows and the other waits as its icon.
            let clash = barWindow.map { $0.insetBy(dx: -m.g, dy: -m.g).intersects(rect) } ?? false
            let cardsNewer =
                (input.open.lastIndex(of: .cards) ?? -1) > (input.open.lastIndex(of: slot) ?? -1)
            if !fits || (clash && cardsNewer) {
                result.collapsed.append(slot)
                // The box went to its icon: the strips under it move up
                // into its rows.
                if let early {
                    for strip in [WindowSlot.rest, .call] {
                        if let frame = result.frames[strip], frame.minY > early.minY {
                            result.frames[strip] = popupRect(
                                frame.minY - early.height - m.g, frame.height, stripWish)
                        }
                    }
                }
            } else {
                if clash {
                    result.frames[.cards] = nil
                    result.collapsed.append(.cards)
                }
                result.frames[slot] = rect
                // The centred box wins its rows as the strips do: the gauge
                // starts under it where the two would meet (a phone).
                if slot == .infoCard, let wall = result.frames[.instruments],
                    rect.insetBy(dx: -m.g, dy: -m.g).intersects(wall), rect.maxY + m.g > wall.minY
                {
                    let top = rect.maxY + m.g
                    let room = max(wallFloor - top, 0)
                    result.instrumentRoom = room
                    if phone, room < m.instrument - 0.5 {
                        result.frames[.instruments] = nil
                        result.collapsed.append(.instruments)
                    } else {
                        result.frames[.instruments] = CGRect(
                            x: wall.minX, y: top, width: wall.width,
                            height: input.contentHeights[.instruments].map { min($0, room) } ?? room)
                    }
                }
            }
            for other in stack.dropLast() { result.collapsed.append(other) }
        }
    }

    // MARK: Settings

    private static func settingsFrame(
        input: WindowLayoutInput, metrics m: Metrics, bounds: CGRect, safe: CGRect,
        cls: WindowClass, columnTop: CGFloat, result: WindowLayoutResult
    ) -> CGRect {
        if cls == .phone, input.state != .driving { return safe }
        if input.state == .driving {
            let top = max((result.frames[.directions]?.maxY ?? columnTop) + m.g, columnTop)
            var bottom = (result.frames[.bottomBar]?.minY ?? bounds.maxY) - m.g
            if cls == .phone {
                // Typing in Settings: the keyboard took the lower screen, so
                // the drive bar steps aside and Settings keeps the room. A
                // phone on its side has the same squeeze all the time: two
                // lines of Settings showed between the directions and the
                // bar. There Settings takes the whole room under the
                // directions, one window at a time.
                if input.goldenSize != nil || bounds.width > bounds.height { bottom = bounds.maxY }
                return CGRect(
                    x: bounds.minX, y: top, width: bounds.width, height: max(bottom - top, 0))
            }
            // Mac and iPad: the right wall, under the icon strip. It starts
            // below the pop-up band only where the band reaches over it; a
            // band that stops short left it needlessly small.
            let left = bounds.maxX - m.card
            var wallTop = (result.frames[.directions]?.maxY ?? bounds.minY) + m.g
            if let strip = result.frames[.iconColumn] { wallTop = max(wallTop, strip.maxY + m.g) }
            for slot in [WindowSlot.banners, .popup, .rest] {
                if let band = result.frames[slot], band.height > 0, band.maxX + m.g > left {
                    wallTop = max(wallTop, band.maxY + m.g)
                }
            }
            return CGRect(x: left, y: wallTop, width: m.card, height: max(bottom - wallTop, 0))
        }
        let top = bounds.minY
        let menuHeight = result.frames[.leftMenu]?.height ?? (bounds.maxY - top)
        return CGRect(
            x: bounds.maxX - m.card, y: top, width: m.card,
            height: min(max(menuHeight, minHeight(for: .settings, unit: m.unit)), bounds.maxY - top))
    }
}
