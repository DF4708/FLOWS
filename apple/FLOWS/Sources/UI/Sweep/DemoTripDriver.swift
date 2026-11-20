// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import CoreLocation
import MapKit
import SwiftUI

// The demo trip: one short scripted drive that checks the whole trip from
// planning to arrival. Like the sweep driver, the file is compiled only in
// Debug builds (`FLOWS_SWEEP`) and runs only when the environment asks:
//
//   FLOWS_DEMO_TRIP=1
//
// It makes no touches. It calls what the buttons call, feeds its own GPS
// fixes (the real ones are held back, and nothing the made-up drive does is
// learned), and prints one `[demo] PASS|FAIL` line for each thing it expects,
// then `[demo] RESULT pass|fail`.
#if FLOWS_SWEEP

    @MainActor
    final class DemoTripDriver {
        private static var started = false
        private let model: AppModel
        private let stage: PlannerStageModel
        private var passed = 0
        private var failed = 0
        /// The made-up clock: one second for each fix, ending before now.
        private var clock = Date().addingTimeInterval(-1800)
        private var lastPoint: CLLocationCoordinate2D?

        /// Metres between fixes (15 m/s, one fix a second on the made-up clock).
        private static let stride = 15.0
        private static let from = CLLocationCoordinate2D(latitude: 43.0747, longitude: -89.3842)
        private static let to = CLLocationCoordinate2D(latitude: 43.0699, longitude: -89.4127)

        static func start(model: AppModel, stage: PlannerStageModel) {
            guard ProcessInfo.processInfo.environment["FLOWS_DEMO_TRIP"] != nil, !started else { return }
            started = true
            Task { await DemoTripDriver(model: model, stage: stage).run() }
        }

        private init(model: AppModel, stage: PlannerStageModel) {
            self.model = model
            self.stage = stage
        }

        // MARK: - Reporting

        private func say(_ line: String) {
            FileHandle.standardOutput.write(Data("[demo] \(line)\n".utf8))
            FlowsDiag.log(.warn, "demo", line)
        }

        /// Added to each picture's name when a virtual screen size was asked for.
        private var sizeTag = ""

        private func expect(_ name: String, _ ok: Bool, _ detail: String = "") {
            if ok { passed += 1 } else { failed += 1 }
            say("\(ok ? "PASS" : "FAIL") \(name)\(detail.isEmpty ? "" : ": \(detail)")")
        }

        private func pause(_ seconds: Double) async {
            try? await Task.sleep(for: .milliseconds(Int(seconds * 1000)))
        }

        /// Waits up to `seconds` for `done` to hold.
        private func wait(_ seconds: Double, _ done: () -> Bool) async -> Bool {
            let tries = Int(seconds / 0.05)
            for _ in 0..<max(tries, 1) {
                if done() { return true }
                await pause(0.05)
            }
            return done()
        }

        // MARK: - Fixes

        private func feed(_ point: CLLocationCoordinate2D) async {
            clock = clock.addingTimeInterval(1)
            var course = -1.0
            if let last = lastPoint, POIRanking.meters(last, point) > 1 {
                let dy = point.latitude - last.latitude
                let dx = (point.longitude - last.longitude) * cos(point.latitude * .pi / 180)
                course = (atan2(dx, dy) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
            }
            lastPoint = point
            model.location.script(
                CLLocation(
                    coordinate: point, altitude: 260, horizontalAccuracy: 5, verticalAccuracy: 5,
                    course: course, speed: Self.stride, timestamp: clock))
            await pause(0.06)
        }

        /// A road as points with the metres travelled to each.
        private struct Path {
            let points: [CLLocationCoordinate2D]
            let along: [Double]
            var length: Double { along.last ?? 0 }

            init(_ route: PlannedRoute) {
                points = route.route.polyline.coordinateList
                var sums: [Double] = []
                var total = 0.0
                for (i, p) in points.enumerated() {
                    if i > 0 { total += POIRanking.meters(points[i - 1], p) }
                    sums.append(total)
                }
                along = sums
            }

            func point(at meters: Double) -> CLLocationCoordinate2D? {
                guard let first = points.first, let last = points.last else { return nil }
                if meters <= 0 { return first }
                if meters >= length { return last }
                guard let i = along.firstIndex(where: { $0 >= meters }), i > 0 else { return first }
                let span = along[i] - along[i - 1]
                let t = span > 0 ? (meters - along[i - 1]) / span : 0
                let a = points[i - 1]
                let b = points[i]
                return CLLocationCoordinate2D(
                    latitude: a.latitude + (b.latitude - a.latitude) * t,
                    longitude: a.longitude + (b.longitude - a.longitude) * t)
            }
        }

        // MARK: - The script

        private func run() async {
            await pause(3)
            if let text = ProcessInfo.processInfo.environment["FLOWS_DEMO_SIZE"] {
                let sides = text.lowercased().split(separator: "x").compactMap { Double($0) }
                if sides.count == 2, sides[0] >= 200, sides[1] >= 200 {
                    SweepState.shared.size = CGSize(width: sides[0], height: sides[1])
                    sizeTag = "-" + text.lowercased()
                }
            }
            await still("planning")
            say("start")
            // Hold the real GPS back from the first step on.
            await feed(Self.from)

            guard let picked = await planning() else {
                finish()
                return
            }
            await driving(picked)
            finish()
        }

        private func finish() {
            if model.mode == .navigating { model.endNavigation() }
            model.location.script(nil)
            say("RESULT \(failed == 0 ? "pass" : "fail") passed=\(passed) failed=\(failed)")
        }

        /// Plan A to B, turn Plan Trip on, open Trip Options, add a stop.
        private func planning() async -> PlannedRoute? {
            let routes =
                (try? await model.plan(
                    from: Self.from, fromName: "Capitol Square", to: Self.to, toName: "Camp Randall")) ?? []
            expect("plan finds a road", !routes.isEmpty, "\(routes.count) road(s)")
            guard !routes.isEmpty else { return nil }
            model.present(routes: routes)
            await pause(0.5)
            expect("roads are shown to pick from", model.mode == .choosing && !model.routeChoices.isEmpty)
            await still("routes")
            expect(
                "Plan Trip starts at No",
                !stage.planTrip || UserDefaults.standard.bool(forKey: PlannerStageModel.stickyKey))

            guard let first = model.routeChoices.first else { return nil }
            stage.planTrip = true
            stage.openOptions(for: first.id)
            await pause(0.3)
            expect("Trip Options opens for the road", stage.stage == .tripOptions && stage.routeID == first.id)
            await still("tripOptions")
            stage.choose(.fuel)
            await pause(0.3)
            expect("an option opens", stage.option == .fuel)
            await still("tripFuel", extra: 6)
            stage.choose(.fuel)
            expect("the same option closes again", stage.option == nil)

            // A stop half way along the road.
            let path = Path(first)
            if let mid = path.point(at: path.length / 2) {
                let item = MKMapItem(placemark: MKPlacemark(coordinate: mid))
                item.name = "Demo stop"
                let answer = await model.addToTrip(item)
                expect(
                    "a stop joins the plan",
                    model.plannedStops.count == 1 && !model.routeChoices.isEmpty, answer)
                expect("still picking a road after the stop", model.mode == .choosing)
            }
            return model.routeChoices.first(where: { $0.id == stage.routeID }) ?? model.routeChoices.first
        }

        /// GO, then the drive with its events, to the arrival.
        private func driving(_ picked: PlannedRoute) async {
            let hadStop = !model.plannedStops.isEmpty
            model.select(route: picked)
            await pause(0.5)
            expect("GO starts the drive", model.mode == .navigating && model.navigation.route != nil)
            expect(
                "Plan Trip is back at No after GO",
                !stage.planTrip || UserDefaults.standard.bool(forKey: PlannerStageModel.stickyKey))
            if hadStop {
                let toStop = await wait(20) {
                    self.model.pendingStopName == "Demo stop" && self.model.navigation.route?.id != picked.id
                }
                expect(
                    "the drive goes to the stop first", toStop,
                    "stop \(model.pendingStopName ?? "none"), new leg \(model.navigation.route?.id != picked.id), "
                        + "queued \(model.plannedStops.count), adding \(model.addingStop)")
            }

            var routeID: UUID?
            var path: Path?
            var along = 0.0
            var legs = 0
            var tick = 0
            var stalled = 0
            var firstRemaining: Double?
            var firstStep: Int?
            var topStep = 0
            var eventsDone = false

            while model.arrivedAt == nil, tick < 3000, stalled < 400 {
                guard let route = model.navigation.route else { break }
                if route.id != routeID {
                    routeID = route.id
                    path = Path(route)
                    along = 0
                    legs += 1
                    stalled = 0
                    say("leg \(legs): \((path?.length ?? 0).rounded()) m")
                }
                guard let road = path, let point = road.point(at: along + Self.stride) else { break }
                if along >= road.length { stalled += 1 }
                along = min(along + Self.stride, road.length)
                await feed(point)
                tick += 1

                if let g = model.navigation.guidance {
                    topStep = max(topStep, g.stepIndex)
                    if firstRemaining == nil {
                        firstRemaining = g.remainingDistance
                        firstStep = g.stepIndex
                        expect("guidance speaks up on the first fixes", !g.instruction.isEmpty, g.instruction)
                    }
                }
                if tick == 12, let before = firstRemaining, let g = model.navigation.guidance {
                    expect(
                        "the distance left falls as the car moves", g.remainingDistance < before,
                        "\(before.rounded()) m to \(g.remainingDistance.rounded()) m")
                }
                if tick == 14, !eventsDone {
                    eventsDone = true
                    await detour(from: point, ahead: road.point(at: along + 30) ?? point)
                    prompts(near: point)
                    await gallery(near: point)
                }
            }

            if let firstStep { expect("the steps move on", topStep > firstStep, "step \(firstStep) to \(topStep)") }
            if hadStop { expect("the stop is reached and the next leg starts", legs >= 2, "\(legs) leg(s)") }
            expect("the trip arrives", model.arrivedAt != nil, model.arrivedAt ?? "no arrival")
            model.endNavigation()
            await pause(0.5)
            expect(
                "End goes back to planning",
                model.mode == .planning && model.navigation.route == nil && stage.stage == .routes)
        }

        /// Leave the road: FLOWS must notice and plan again from where the car is.
        private func detour(from point: CLLocationCoordinate2D, ahead: CLLocationCoordinate2D) async {
            let before = model.navigation.route?.id
            // 150 m straight off to the side of the road, wherever it points.
            let perDegree = 111_320.0
            let shrink = cos(point.latitude * .pi / 180)
            let north = (ahead.latitude - point.latitude) * perDegree
            let east = (ahead.longitude - point.longitude) * perDegree * shrink
            let run = max((north * north + east * east).squareRoot(), 0.001)
            let off = CLLocationCoordinate2D(
                latitude: point.latitude + (-east / run) * 150 / perDegree,
                longitude: point.longitude + (north / run) * 150 / (perDegree * shrink))
            var noticed = false
            for _ in 0..<6 {
                await feed(off)
                if model.navigation.guidance?.isOffRoute == true || model.navigation.isRerouting { noticed = true }
            }
            let gap = model.navigation.metersFromCorridor ?? 0
            expect("leaving the road is noticed", noticed || gap > 60, "\(gap.rounded()) m off")
            let replanned = await wait(25) {
                !self.model.navigation.isRerouting && self.model.navigation.route?.id != before
            }
            expect("a new road is planned from where the car is", replanned)
        }

        /// With `FLOWS_DEMO_HOLD=seconds` each pop-up stays up that long, one
        /// after another, so the screen can be looked at. Checks nothing.
        private func gallery(near point: CLLocationCoordinate2D) async {
            guard let hold = ProcessInfo.processInfo.environment["FLOWS_DEMO_HOLD"].flatMap(Double.init),
                hold > 0
            else { return }
            say("SHOW directions")
            await pause(hold)
            snap("directions")
            model.demoRedAlert(near: point)
            say("SHOW redAlert")
            await pause(hold)
            snap("redAlert")
            model.dismissImminentWarning()
            if !AppModel.isPhoneIdiom {
                model.trafficAheadPrompt = TrafficAhead.prompt(
                    mph: 12, delayMinutes: 9, clearMinutes: 20, toJamMinutes: 4)
                say("SHOW traffic")
                await pause(hold)
                snap("traffic")
                model.trafficAheadPrompt = nil
            }
            model.fuelPrompt = FuelPrompt(lineIndex: 0, colour: .yellow)
            say("SHOW fuel")
            await pause(hold)
            snap("fuel")
            model.fuelPrompt = nil
            model.chargePrompt = true
            say("SHOW charge")
            await pause(hold)
            snap("charge")
            model.chargePrompt = false
            model.shortFuelPrompt = ShortFuelPrompt(
                text:
                    "Not enough fuel stations were selected to safely reach your destination. Please consider adding more.",
                shortfallMiles: 40)
            say("SHOW shortFuel")
            await pause(hold)
            snap("shortFuel")
            model.shortFuelPrompt = nil
            model.tooLongPrompt = AppModel.tooLongText
            say("SHOW tooLong")
            await pause(hold)
            snap("tooLong")
            model.tooLongPrompt = nil
            model.activeCall = ActiveCall(name: "Demo Diner", number: "555 0100", started: Date())
            say("SHOW call")
            await pause(hold)
            snap("call")
            model.activeCall = nil
            model.crash.showCheckInForLayoutDemo()
            say("SHOW crash")
            await pause(hold)
            snap("crash")
            model.crash.standDown()
            say("SHOW done")
        }

        /// Holds a screen still and saves its picture, when a gallery was asked for.
        private func still(_ name: String, extra: Double = 0) async {
            guard let hold = ProcessInfo.processInfo.environment["FLOWS_DEMO_HOLD"].flatMap(Double.init),
                hold > 0
            else { return }
            await pause(hold + extra)
            snap(name)
        }

        /// Saves the window as a picture in the app's own temporary folder.
        private func snap(_ name: String) {
            #if os(macOS)
                guard let view = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil })?.contentView,
                    let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)
                else { return }
                view.cacheDisplay(in: view.bounds, to: rep)
                guard let data = rep.representation(using: .png, properties: [:]) else { return }
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("gallery-\(name)\(sizeTag).png")
                try? data.write(to: url)
                say("SNAP \(url.path)")
            #endif
        }

        /// The pop-ups a trip can raise: each one shows and closes.
        private func prompts(near point: CLLocationCoordinate2D) {
            model.demoRedAlert(near: point)
            expect("a red alert shows", model.imminentWarning != nil)
            model.dismissImminentWarning()
            expect("the red alert closes", model.imminentWarning == nil)

            model.raiseTrafficAhead(mph: 12, delayMinutes: 9, clearMinutes: 20, toJamMinutes: 4)
            if AppModel.isPhoneIdiom {
                expect("traffic ahead is spoken, not shown, on a phone", model.trafficAheadPrompt == nil)
            } else {
                expect(
                    "traffic ahead shows its words", model.trafficAheadPrompt?.text.isEmpty == false)
            }
            model.dismissPrompt(.trafficAhead)
            expect("traffic ahead closes", model.trafficAheadPrompt == nil)

            model.fuelPrompt = FuelPrompt(lineIndex: 0, colour: .yellow)
            expect("the fuel question shows", model.fuelPrompt != nil)
            model.dismissPrompt(.fuel)
            expect("the fuel question closes with no answer", model.fuelPrompt == nil)

            model.tooLongPrompt = AppModel.tooLongText
            expect("the driving-too-long notice shows", model.tooLongPrompt != nil)
            model.dismissPrompt(.tooLong)
            expect("the driving-too-long notice closes", model.tooLongPrompt == nil)

            model.crash.showCheckInForLayoutDemo()
            expect("the crash check-in shows", model.crash.state == .checkingIn(attempt: 1))
            model.crash.standDown()
            expect("\"I'm OK\" closes the crash check-in", model.crash.state == .idle)
        }
    }

    extension View {
        /// Starts the demo trip when the environment asks for one.
        func demoTripHost(model: AppModel, stage: PlannerStageModel) -> some View {
            task { DemoTripDriver.start(model: model, stage: stage) }
        }
    }

#endif
