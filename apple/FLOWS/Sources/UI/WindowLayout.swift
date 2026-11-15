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
    case checkIn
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
        if short < 500 { return .phone }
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
    /// Where the left menu draws: the menu's slot, but on a portrait phone
    /// the whole column above the bottom, so a menu that grows is never
    /// clamped to the height it had when it was measured.
    var menuRender: CGRect = .zero

    func frame(_ slot: WindowSlot) -> CGRect? { frames[slot] }
}

enum WindowLayout {
    /// Smallest a window may be before it collapses to its icon.
    static let minWindowHeight: CGFloat = 120
    /// The trip pill is a slender strip by design (W4): its floor is its own
    /// small height, not the card floor.
    static func minHeight(for slot: WindowSlot) -> CGFloat {
        slot == .tripPill ? 40 : minWindowHeight
    }
    /// Width of the right wall of driving instruments.
    static let instrumentWidth: CGFloat = 96
    static let popupMaxWidth: CGFloat = 480

    /// Used when a window has not been measured yet.
    static let defaultHeights: [WindowSlot: CGFloat] = [
        .vehicleLimits: 220, .tripPill: 64, .risk: 180, .infoCard: 220,
        .rest: 64, .cards: 300, .directions: 96, .bottomBar: 120,
        .checkIn: 96, .leftMenu: 260,
    ]

    /// The shared widths: `g` pad, `I` icon, `c` card, `m` left menu.
    struct Metrics: Equatable, Sendable {
        var g: CGFloat
        var icon: CGFloat
        var card: CGFloat
        var menu: CGFloat
        var cardMax: CGFloat
        var choicesHeight: CGFloat
    }

    static func metrics(_ screen: CGSize) -> Metrics {
        let golden = GoldenScale(size: screen)
        let cls = WindowClass.of(screen)
        let card: CGFloat
        let menu: CGFloat
        if cls == .phone {
            card = screen.width - 2 * golden.pad
            menu = card
        } else {
            card = max(golden.sideColumn, 340)
            menu = golden.sidePanel
        }
        return Metrics(
            g: golden.pad, icon: golden.iconCircle, card: card, menu: menu,
            cardMax: golden.cardMax, choicesHeight: golden.choicesPanelHeight)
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
            input.contentHeights[slot] ?? defaultHeights[slot] ?? 100
        }
        let isOpen = { (slot: WindowSlot) in input.open.contains(slot) }

        // Banners, then the pop-up, share one band at the top.
        var cursor = bounds.minY
        let bandWidth: CGFloat
        if phonePortrait {
            bandWidth = bounds.width
        } else {
            bandWidth = min(popupMaxWidth, max(bounds.width - 2 * (m.icon + m.g), 0))
        }
        result.bandWidth = bandWidth
        if input.bannersHeight > 0 {
            result.frames[.banners] = CGRect(
                x: bounds.midX - bandWidth / 2, y: cursor, width: bandWidth,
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
                columnTop: columnTop, height: height, result: &result)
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
        infoOnLeft: Bool, isOpen: (WindowSlot) -> Bool, height: (WindowSlot) -> CGFloat,
        result: inout WindowLayoutResult
    ) {
        let bottom = bounds.maxY
        let stackWidth = min(m.card, max(bounds.maxX - (bounds.minX + leftUsed), 0))
        let entries = input.column.filter { !($0.slot == .infoCard && infoOnLeft) }
        result.iconFrames = []
        result.entryIcons = [:]
        var y = bounds.minY
        var windowLeft = bounds.maxX - m.icon
        var overflow: [String] = []
        var placed: [CGRect] = []
        for (index, entry) in entries.enumerated() {
            if let slot = entry.slot, isOpen(slot) {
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
                    return sum + (s == .vehicleLimits ? 60 : minHeight(for: s)) + m.g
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
                let floor = slot == .vehicleLimits ? 60 : minHeight(for: slot)
                // Half a point of slack: the window above leaves exactly this
                // minimum, and the sums can land a hair under it.
                if h >= floor - 0.5, isSettings || slot == .vehicleLimits || stackWidth >= 200 {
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
        // Left menu (M/W), with the info card above it when there is room.
        var menuTop = columnTop
        var infoOnLeft = false
        if wanted.contains(.infoCard) {
            let infoH = height(.infoCard)
            if menuOpen, avail - infoH - m.g >= 240 {
                result.frames[.infoCard] = CGRect(
                    x: bounds.minX, y: columnTop, width: m.menu, height: infoH)
                menuTop = columnTop + infoH + m.g
                infoOnLeft = true
            } else if !menuOpen, infoH <= avail {
                result.frames[.infoCard] = CGRect(
                    x: bounds.minX, y: columnTop, width: m.menu, height: infoH)
                infoOnLeft = true
            }
        }
        if menuOpen {
            let full = max(columnBottom - menuTop, 0)
            // The window is as tall as its content, so the planned box is the
            // drawn box; the render area is the whole column, which nothing
            // else shares on M/W.
            result.frames[.leftMenu] = CGRect(
                x: bounds.minX, y: menuTop, width: m.menu, height: min(height(.leftMenu), full))
            result.menuRender = CGRect(
                x: bounds.minX, y: menuTop, width: m.menu, height: full)
        }

        if !input.column.isEmpty {
            let used = (menuOpen || infoOnLeft) ? m.menu + m.g : 0
            layoutColumn(
                input: input, metrics: m, bounds: bounds, leftUsed: used, infoOnLeft: infoOnLeft,
                isOpen: isOpen, height: height, result: &result)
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
        if stackWidth < 200 {
            for slot in stack where slot != .vehicleLimits { result.collapsed.append(slot) }
            stack = stack.filter { $0 == .vehicleLimits }
        }
        var y = stackTop
        for slot in stack {
            let h = min(height(slot), max(columnBottom - y, 0))
            if h < minHeight(for: slot), slot != .vehicleLimits {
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
                if h < minHeight(for: keep), keep != .vehicleLimits {
                    result.collapsed.append(keep)
                } else {
                    result.frames[keep] = CGRect(
                        x: rightEdge - w, y: columnTop, width: w, height: h)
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
            if h < minHeight(for: keep), keep != .vehicleLimits {
                result.collapsed.append(keep)
            } else {
                result.frames[keep] = CGRect(
                    x: bounds.minX, y: columnTop, width: max(rightEdge - bounds.minX, 0),
                    height: h)
            }
        }
    }

    // MARK: Driving

    private static func layoutDriving(
        input: WindowLayoutInput, metrics m: Metrics, bounds: CGRect, cls: WindowClass,
        columnTop: CGFloat, height: (WindowSlot) -> CGFloat, result: inout WindowLayoutResult
    ) {
        let phone = cls == .phone
        let directionsWidth = phone ? bounds.width : bounds.width - (m.icon + 2 * m.g)
        let directions = CGRect(
            x: bounds.minX, y: columnTop, width: max(directionsWidth, 0),
            height: height(.directions))
        result.frames[.directions] = directions

        let bottomH = height(.bottomBar)
        let bottom = CGRect(
            x: bounds.minX, y: bounds.maxY - bottomH, width: bounds.width, height: bottomH)
        result.frames[.bottomBar] = bottom
        var floor = bottom.minY - m.g
        if input.open.contains(.checkIn) {
            let h = height(.checkIn)
            let w = min(popupMaxWidth, bounds.width)
            result.frames[.checkIn] = CGRect(
                x: bounds.midX - w / 2, y: floor - h, width: w, height: h)
            floor -= h + m.g
        }

        // The strip: under the directions on a phone (W9), at the top right
        // beside them on iPad and Mac.
        let stripTop = phone ? directions.maxY + m.g : columnTop
        let icons = strip(
            count: input.iconCount, top: stripTop, bottom: floor, right: bounds.maxX,
            metrics: m)
        result.iconFrames = icons
        if !icons.isEmpty { result.frames[.iconColumn] = union(icons) }
        let stripBottom = result.frames[.iconColumn]?.maxY ?? stripTop

        // The instruments: the right wall, under the strip.
        let wallTop = stripBottom + m.g
        result.frames[.instruments] = CGRect(
            x: bounds.maxX - instrumentWidth, y: wallTop, width: instrumentWidth,
            height: max(floor - wallTop, 0))

        // The left column: the rest window, then the open card.
        let wallLeft = bounds.maxX - instrumentWidth - m.g
        let columnWidth = phone ? wallLeft - bounds.minX : min(m.cardMax, wallLeft - bounds.minX)
        var y = directions.maxY + m.g
        if input.open.contains(.rest) {
            let h = min(height(.rest), max(floor - y, 0))
            result.frames[.rest] = CGRect(
                x: bounds.minX, y: y, width: min(columnWidth, 280), height: h)
            y += h + m.g
        }
        let stack: [WindowSlot] = input.open.filter {
            [.infoCard, .vehicleLimits, .risk, .cards].contains($0)
        }
        // One at a time while driving (W14), the last opened.
        if let slot = stack.last {
            let h = min(height(slot), max(floor - y, 0))
            if h >= minWindowHeight || slot == .vehicleLimits {
                result.frames[slot] = CGRect(
                    x: bounds.minX, y: y, width: max(columnWidth, 0), height: h)
            } else {
                result.collapsed.append(slot)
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
            let top = (result.frames[.directions]?.maxY ?? columnTop) + m.g
            let bottom = (result.frames[.bottomBar]?.minY ?? bounds.maxY) - m.g
            if cls == .phone {
                return CGRect(
                    x: bounds.minX, y: top, width: bounds.width, height: max(bottom - top, 0))
            }
            return CGRect(
                x: bounds.maxX - m.card, y: top, width: m.card, height: max(bottom - top, 0))
        }
        let top = bounds.minY
        let menuHeight = result.frames[.leftMenu]?.height ?? (bounds.maxY - top)
        return CGRect(
            x: bounds.maxX - m.card, y: top, width: m.card,
            height: min(max(menuHeight, minWindowHeight), bounds.maxY - top))
    }
}
