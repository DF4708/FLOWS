// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import CoreLocation
import SwiftUI

// The live screen sweep (design-screens section 11, layer 2). The whole file
// is compiled only when `FLOWS_SWEEP` is a compilation condition, which the
// Debug configuration of both app targets sets; a Release build has none of
// it. Nothing here runs unless the environment names a sweep:
//
//   FLOWS_SWEEP=seed:count          the seed and how many events to fire
//   FLOWS_SWEEP_SIZE=WxH            a virtual screen (the root is clamped to it)
//   FLOWS_SWEEP_STATE=planning|routes|tripOptions|driving
//
// The driver does not make touches. It runs the same state changes the
// buttons make (the tray, the limit filter, the detail card, Settings, the
// driving menus the HUD registers), in a seeded random order, waits two
// display ticks, then reads the live `chromeRegion` frames and checks them.
#if FLOWS_SWEEP

    /// A small seeded generator: the same seed always plays the same events.
    struct SweepRandom {
        private var state: UInt64
        init(seed: UInt64) { state = seed }

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }

        mutating func below(_ bound: Int) -> Int {
            Int(next() % UInt64(max(bound, 1)))
        }
    }

    /// What the environment asked for.
    struct SweepConfig: Sendable {
        let seed: UInt64
        let count: Int
        let size: CGSize?
        let state: WindowState

        static let current: SweepConfig? = {
            let env = ProcessInfo.processInfo.environment
            guard let raw = env["FLOWS_SWEEP"] else { return nil }
            let parts = raw.split(separator: ":")
            let seed = parts.first.flatMap { UInt64($0) } ?? 1
            let count = parts.count > 1 ? (Int(parts[1]) ?? 60) : 60
            var size: CGSize?
            if let text = env["FLOWS_SWEEP_SIZE"] {
                let sides = text.lowercased().split(separator: "x").compactMap { Double($0) }
                if sides.count == 2, sides[0] >= 200, sides[1] >= 200 {
                    size = CGSize(width: sides[0], height: sides[1])
                }
            }
            let state = WindowState(rawValue: env["FLOWS_SWEEP_STATE"] ?? "") ?? .planning
            return SweepConfig(seed: seed, count: max(count, 1), size: size, state: state)
        }()
    }

    /// The sweep's shared state: the virtual screen and the last frames the
    /// chrome reported.
    @MainActor
    final class SweepState: ObservableObject {
        static let shared = SweepState()
        @Published var size: CGSize?
        var frames: [String: CGRect] = [:]
        var frameStamp = 0
        /// Each window box as it really drew (the anchor reports can stay on
        /// the frame from before a resize).
        var drawn: [String: CGRect] = [:]
        /// Which view on screen made each report (see `SweepDrawnReport`).
        var drawnOwner: [String: UUID] = [:]
    }

    /// The sweep asks every box on screen for its place right before it
    /// judges. An observer can miss a move that follows another measurement
    /// in the same frame; a fresh read cannot.
    @MainActor
    final class SweepPulse: ObservableObject {
        static let shared = SweepPulse()
        @Published var count = 0
    }

    /// A box's place at one ask.
    struct SweepRead: Equatable {
        var frame: CGRect
        var pulse: Int
    }

    /// The state changes the driving HUD can make that live in its own
    /// `@State` (the menu cards), registered by the HUD so the driver calls
    /// the very code the buttons call.
    @MainActor
    final class SweepActions {
        static let shared = SweepActions()
        var table: [String: () -> Void] = [:]
    }

    /// The checks of layer 1, run against the live SwiftUI layout.
    @MainActor
    enum SweepCheck {
        /// P10: every point of each drawn meal outline lies within 3 km of the
        /// road between its two miles.
        static func mealOutlineViolations(_ ovals: [MealOval]) -> [String] {
            var found: [String] = []
            for oval in ovals where oval.path.count >= 2 {
                var worst = 0.0
                for point in MealOvalsLayer.outline(oval) {
                    let here = CLLocation(latitude: point.latitude, longitude: point.longitude)
                    let near =
                        oval.path.map {
                            here.distance(from: CLLocation(latitude: $0.latitude, longitude: $0.longitude))
                        }.min() ?? 0
                    worst = max(worst, near)
                }
                if worst > 3000 {
                    found.append("meal outline \(oval.meal) strays \(Int(worst)) m from the road (limit 3000)")
                }
            }
            return found
        }

        static func violations(
            registry: WindowRegistry, model: AppModel, size: CGSize
        ) -> [String] {
            // Each region as it really drew: the anchor reports can stay on a
            // frame, or a region, from before the last change.
            let frames = SweepState.shared.drawn
            var found: [String] = []
            let bounds = CGRect(origin: .zero, size: size).insetBy(dx: -1, dy: -1)
            for (id, rect) in frames.sorted(by: { $0.key < $1.key })
            where rect.width > 0 && rect.height > 0 {
                if !bounds.contains(rect) {
                    found.append("outside \(id) \(describe(rect)) in \(describe(size))")
                }
            }
            let chrome = frames.map { ChromeFrame(id: $0.key, rect: $0.value) }
            for (a, b, shared) in ChromeLayout.overlaps(chrome)
            where a != "window.settings" && b != "window.settings" {
                found.append("overlap \(a) \(b) by \(describe(shared.size))")
            }
            // Each drawn window is where the registry put it.
            for slot in WindowSlot.allCases {
                guard var planned = registry.frame(for: slot),
                    let drawn = frames["window.\(slot.rawValue)"]
                else { continue }
                // The drive bar's row is the whole width; the card stands in
                // its middle, as wide as its buttons and never wider.
                if slot == .bottomBar, drawn.width <= planned.width + 1 {
                    planned = CGRect(
                        x: planned.midX - drawn.width / 2, y: planned.minY, width: drawn.width,
                        height: planned.height)
                }
                if abs(planned.minX - drawn.minX) > 1 || abs(planned.minY - drawn.minY) > 1
                    || abs(planned.width - drawn.width) > 1 || abs(planned.height - drawn.height) > 1
                {
                    let measured = registry.measuredHeight(slot).map { "\(Int($0))" } ?? "none"
                    found.append(
                        "slot \(slot.rawValue) planned \(describe(planned)) drew \(describe(drawn))"
                            + " measured \(measured) open "
                            + registry.open.map(\.rawValue).joined(separator: ","))
                }
            }
            // The panel windows are one width.
            let widths = ["settings", "vehicleLimits", "risk", "tripPill"].compactMap { name in
                frames["window.\(name)"].map { (name, $0.width) }
            }
            if let low = widths.map(\.1).min(), let high = widths.map(\.1).max(), high - low > 1 {
                found.append("widths differ \(widths.map { "\($0.0)=\(Int($0.1))" }.joined(separator: " "))")
            }
            // A limit filter on the route screen always leaves the window or its icon.
            let limitsOn =
                model.mode == .choosing
                && (model.routeFilters.contains(.lowBridges)
                    || model.routeFilters.contains(.mountainGrades)
                    || model.routeFilters.contains(.bridgeWeight))
            // While Settings is open every other right-side window and icon is
            // hidden until it closes (owner), so the rule waits for that.
            if limitsOn, !model.showSettings,
                frames["window.vehicleLimits"] == nil, frames["icon.tucked.sliders"] == nil,
                frames["icon.noroom.vehicleLimits"] == nil
            {
                let seen = frames.keys.sorted().joined(separator: " ")
                let why =
                    "state \(registry.state.rawValue), class \(registry.windowClass), open "
                    + registry.open.map(\.rawValue).joined(separator: ",")
                    + ", no room " + registry.collapsedSlots.map(\.rawValue).joined(separator: ",")
                    + ", planned \(registry.frame(for: .vehicleLimits).map(describe) ?? "none")"
                    + ", tucked " + model.collapsedPanels.order.joined(separator: ",")
                found.append("vehicle limits has neither its window nor its icon (on screen: \(seen); \(why))")
            }
            // The slender trip pill never collapses to its icon while there is room.
            // Not on a phone: there one card shows at a time and the last opened
            // wins (design-screens.md, section 1, rule 5), so the pill gives way
            // to the limits window however much room an upright phone has.
            if model.mode == .choosing, size.height >= 600, registry.windowClass != .phone,
                !model.collapsedPanels.contains("summary"),
                frames["icon.noroom.tripPill"] != nil
            {
                let seen = frames.sorted { $0.key < $1.key }.map { "\($0.key) \(describe($0.value))" }.joined(
                    separator: ", ")
                found.append("trip pill collapsed to its icon with room to spare (in \(describe(size)): \(seen))")
            }
            // Every X is one size (owner: one X size app-wide, the size of the
            // travel buttons), and square.
            // The Routes X is the size of the travel icons beside it (owner,
            // 2026-11-15), so it is not one of the line-high ones.
            let closes = registry.closeButtonSizes.filter { $0.key != "routes-x" }.sorted(by: { $0.key < $1.key })
            if let first = closes.first {
                for (id, button) in closes
                where abs(button.width - first.value.width) > 1 || abs(button.height - button.width) > 1 {
                    found.append(
                        "close button \(id) is \(describe(button)), \(first.key) is \(describe(first.value))")
                }
            }
            // The icons of one column are evenly spaced.
            let icons = frames.filter { $0.key.hasPrefix("icon.") }.map(\.value)
            for column in Dictionary(grouping: icons, by: { Int($0.minX.rounded()) }).values
            where column.count >= 3 {
                let ordered = column.sorted { $0.minY < $1.minY }
                // An open window stands where its icon would be (owner: fixed
                // order), so a gap that holds a window is not an icon gap.
                let windows = frames.filter { $0.key.hasPrefix("window.") && $0.value.height > 0 }.map(\.value)
                let gaps = zip(ordered, ordered.dropFirst())
                    .filter { above, below in
                        !windows.contains { $0.midY > above.maxY && $0.midY < below.minY }
                    }
                    .map { $1.minY - $0.maxY }
                if let low = gaps.min(), let high = gaps.max(), high - low > 1 {
                    found.append("icon gaps differ \(gaps.map { Int($0) })")
                }
            }
            return found
        }

        private static func describe(_ rect: CGRect) -> String {
            "(\(Int(rect.minX)),\(Int(rect.minY)) \(Int(rect.width))x\(Int(rect.height)))"
        }

        private static func describe(_ size: CGSize) -> String {
            "\(Int(size.width))x\(Int(size.height))"
        }
    }

    /// Times how long a menu takes from the button to its first drawn frame.
    @MainActor
    enum MenuProbe {
        static func open(
            _ name: String, registry: WindowRegistry, run: () -> Void
        ) async -> Int {
            let start = ContinuousClock.now
            run()
            var shown = false
            var last = start
            lastStall = 0
            while start.duration(to: .now) < .seconds(3) {
                try? await Task.sleep(for: .milliseconds(8))
                // The longest the main thread went without a turn: a stall
                // here is work on the main thread, not a late drawing.
                let now = ContinuousClock.now
                lastStall = max(lastStall, millis(last.duration(to: now)))
                if last == start { firstLook = look(registry) }
                last = now
                if let rect = SweepState.shared.drawn["window.cards"],
                    rect.width > 0, rect.height > 0
                {
                    shown = true
                    break
                }
            }
            // The next display tick has to pass before it counts as drawn.
            try? await Task.sleep(for: .milliseconds(17))
            let ms = millis(start.duration(to: .now))
            return shown ? ms : 3000
        }

        /// The longest main-thread stall of the last open, in ms.
        static var lastStall = 0
        /// Where the windows stood one tick after the button.
        static var firstLook = ""

        static func look(_ registry: WindowRegistry) -> String {
            let slots: [WindowSlot] = [.directions, .banners, .popup, .rest, .cards, .bottomBar, .checkIn]
            let frames = slots.compactMap { slot -> String? in
                guard let rect = registry.result.frames[slot] else { return nil }
                return "\(slot.rawValue) y\(Int(rect.minY))+\(Int(rect.height))"
            }
            let icons = registry.result.collapsed.map(\.rawValue).joined(separator: " ")
            let cards = registry.measuredHeight(.cards).map { "\(Int($0))" } ?? "none"
            return frames.joined(separator: ", ") + "; icons: \(icons); cards measured \(cards)"
        }

        private static func millis(_ span: Duration) -> Int {
            Int(span.components.seconds * 1000 + span.components.attoseconds / 1_000_000_000_000_000)
        }
    }

    @MainActor
    final class SweepDriver {
        private static var started = false
        private let config: SweepConfig
        private let model: AppModel
        private let registry: WindowRegistry
        private let stage: PlannerStageModel
        private var events = 0
        private var failures = 0
        private var worstOpen = 0
        private var screen: CGSize

        /// Starts the sweep once, when the environment asks for one.
        static func start(model: AppModel, registry: WindowRegistry, stage: PlannerStageModel) {
            guard let config = SweepConfig.current, !started else { return }
            started = true
            Task { await SweepDriver(config: config, model: model, registry: registry, stage: stage).run() }
        }

        private init(
            config: SweepConfig, model: AppModel, registry: WindowRegistry, stage: PlannerStageModel
        ) {
            self.stage = stage
            self.config = config
            self.model = model
            self.registry = registry
            screen = config.size ?? CGSize(width: 393, height: 852)
        }

        private struct Step {
            let name: String
            let run: () -> Void
        }

        private func report(_ line: String) {
            FileHandle.standardOutput.write(Data("[sweep] \(line)\n".utf8))
            FlowsDiag.log(.warn, "sweep", line)
        }

        private func settle(_ ticks: Int) async {
            try? await Task.sleep(for: .milliseconds(17 * ticks))
            // Then until no frame has moved for 12 ticks (3 s at most): on a
            // busy machine a measure-and-place round can outlast the wait.
            var stamp = SweepState.shared.frameStamp
            var quiet = 0
            var waited = 0
            while quiet < 12, waited < 180 {
                try? await Task.sleep(for: .milliseconds(17))
                waited += 1
                if SweepState.shared.frameStamp == stamp {
                    quiet += 1
                } else {
                    stamp = SweepState.shared.frameStamp
                    quiet = 0
                }
            }
            SweepPulse.shared.count &+= 1
            try? await Task.sleep(for: .milliseconds(34))
        }

        private func check(_ after: String) {
            events += 1
            for line in SweepCheck.violations(registry: registry, model: model, size: screen) {
                failures += 1
                report("VIOLATION seed=\(config.seed) event=\(events) after=\(after) \(line)")
            }
            if config.state == .tripOptions {
                for line in SweepCheck.mealOutlineViolations(stage.ovals) {
                    failures += 1
                    report("VIOLATION seed=\(config.seed) event=\(events) after=\(after) \(line)")
                }
            }
        }

        private func panelToggle(_ id: String) -> Step {
            Step(name: "panel.\(id)") { [model] in
                if model.collapsedPanels.contains(id) {
                    CollapsedPanelTray.restore(id, model: model)
                } else {
                    _ = model.collapsedPanels.insert(id)
                }
            }
        }

        private func steps() -> [Step] {
            var list: [Step] = []
            let sizeNow = { [self] in screen }
            list.append(
                Step(name: "rotate") { [self] in
                    let now = sizeNow()
                    screen = CGSize(width: now.height, height: now.width)
                    SweepState.shared.size = screen
                })
            list.append(
                Step(name: "popup.on") { [model] in
                    model.tooLongPrompt = "You have been driving a long time. Take a break."
                })
            list.append(
                Step(name: "popup.off") { [model] in
                    model.tooLongPrompt = nil
                })
            list.append(
                Step(name: "detail.towing") { [model] in model.showTowingCard.toggle() })
            list.append(
                Step(name: "filter.lowBridges") { [model] in
                    if model.routeFilters.contains(.lowBridges) {
                        model.routeFilters.remove(.lowBridges)
                    } else {
                        model.routeFilters.insert(.lowBridges)
                    }
                })
            #if os(macOS)
                list.append(Step(name: "settings") { [model] in model.showSettings.toggle() })
            #endif
            if config.state != .driving {
                for id in ["planner", "routes", "sliders", "legend", "summary"] {
                    list.append(panelToggle(id))
                }
                list.append(
                    Step(name: "mode") { [model] in
                        model.mode = model.mode == .choosing ? .planning : .choosing
                    })
            } else {
                for id in ["radio", "music", "shelter", "close"] {
                    list.append(Step(name: "menu.\(id)") { SweepActions.shared.table["menu.\(id)"]?() })
                }
                // The call window, shown without dialing anything.
                list.append(
                    Step(name: "call") { [model] in
                        model.activeCall =
                            model.activeCall == nil
                            ? ActiveCall(
                                name: "Sample Fuel Stop", number: "(555) 010-0199", started: Date())
                            : nil
                    })
            }
            return list
        }

        private func run() async {
            let savedPanels = model.collapsedPanels
            let savedFilters = model.routeFilters
            let savedMode = model.mode
            SweepState.shared.size = config.size
            model.mode =
                switch config.state {
                case .driving: .navigating
                case .routes, .tripOptions: .choosing
                case .planning: .planning
                }
            if config.state == .tripOptions {
                stage.openOptions(for: model.routeChoices.first?.id ?? UUID())
            }
            // The first layout, and the driving HUD registering its menus.
            await settle(60)
            check("start")
            let list = steps()
            var random = SweepRandom(seed: config.seed)
            for _ in 0..<config.count {
                let step = list[random.below(list.count)]
                step.run()
                // Window moves animate for 0.2 s; read the frames after they end.
                await settle(18)
                check(step.name)
            }
            if config.state == .driving { await timeMenus() }
            model.activeCall = nil
            model.tooLongPrompt = nil
            stage.backToRoutes()
            model.showTowingCard = false
            model.routeFilters = savedFilters
            model.collapsedPanels = savedPanels
            model.mode = savedMode
            let verdict = failures == 0 ? "pass" : "fail"
            report(
                "RESULT \(verdict) n=\(events) worst_open_ms=\(worstOpen) "
                    + "state=\(config.state.rawValue) size=\(Int(screen.width))x\(Int(screen.height))")
        }

        /// 20 opens of each driving menu; the slowest is reported against
        /// the 500 ms budget (a simulator time is a stand-in).
        private func timeMenus() async {
            let table = { (name: String) in SweepActions.shared.table["menu.\(name)"]?() }
            // A sweep that cannot reach the menus has not timed them.
            guard SweepActions.shared.table["menu.close"] != nil else {
                failures += 1
                report("VIOLATION the driving menus did not register, so none was timed")
                return
            }
            // Settings hides every other right-side window while it is open
            // (owner), so the menus are timed with it closed.
            #if os(macOS)
                model.showSettings = false
            #endif
            await settle(18)
            for id in ["radio", "music", "shelter"] {
                guard SweepActions.shared.table["menu.\(id)"] != nil else {
                    failures += 1
                    report("VIOLATION menu \(id) did not register, so it was not timed")
                    continue
                }
                var slowest = 0
                for round in 0..<20 {
                    table("close")
                    await settle(6)
                    let ms = await MenuProbe.open(id, registry: registry) { table(id) }
                    slowest = max(slowest, ms)
                    if ms > 500 {
                        let open = registry.open.map(\.rawValue).joined(separator: " ")
                        let tucked = registry.result.collapsed.map(\.rawValue).joined(separator: " ")
                        report(
                            "SLOW \(id) round \(round) \(ms) ms, longest stall \(MenuProbe.lastStall) ms, "
                                + "open: \(open), as icons: \(tucked), towing \(model.showTowingCard), "
                                + "popup \(model.tooLongPrompt != nil), call \(model.activeCall != nil)")
                        report("SLOW at the tap: \(MenuProbe.firstLook)")
                        report("SLOW once shown: \(MenuProbe.look(registry))")
                    }
                    // The window is timed at its first drawn frame; its place is
                    // judged once its list has been measured and placed.
                    await settle(2)
                    check("open.\(id)")
                }
                worstOpen = max(worstOpen, slowest)
                if slowest > 500 {
                    failures += 1
                    report("VIOLATION menu \(id) opened in \(slowest) ms, budget 500")
                }
            }
            table("close")
        }
    }

    /// Clamps the root to the virtual screen the sweep asked for.
    private struct SweepSized: ViewModifier {
        @ObservedObject private var sweep = SweepState.shared

        func body(content: Content) -> some View {
            // One view either way: an if/else here gave the whole screen a
            // new identity when the size was set, so for a moment two copies
            // drew and the leaving one overwrote the heights and frames of
            // the one that stayed.
            content
                .frame(width: sweep.size?.width, height: sweep.size?.height)
                // Clipped only while a size is set: with none the screen must
                // still reach under the status bar and the home bar.
                .clipShape(SweepClip(on: sweep.size != nil))
        }
    }

    /// The virtual screen's edge while a sweep size is set, and no edge otherwise.
    private struct SweepClip: Shape {
        let on: Bool

        func path(in rect: CGRect) -> Path {
            Path(on ? rect : rect.insetBy(dx: -10_000, dy: -10_000))
        }
    }

    extension View {
        /// A virtual screen for the live sweep.
        func sweepSized() -> some View { modifier(SweepSized()) }

        /// Starts the live sweep when the environment asks for one.
        func sweepHost(
            model: AppModel, registry: WindowRegistry, stage: PlannerStageModel
        ) -> some View {
            task { SweepDriver.start(model: model, registry: registry, stage: stage) }
        }

        /// Registers a screen's own state changes for the sweep driver. It
        /// registers on every body pass, so the table always holds the
        /// actions of the copy that is on screen (an onAppear registration
        /// could be left holding those of a copy that had gone).
        func sweepActions(_ actions: [String: () -> Void]) -> some View {
            for (name, action) in actions { SweepActions.shared.table[name] = action }
            return self
        }
    }

#endif
