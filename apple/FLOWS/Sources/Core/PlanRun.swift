// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import CoreLocation
import FlowsBridge
import Foundation

/// One end of a trip as the screen has it: typed words, a picked row, or a
/// point already known.
struct PlannerEndpoint: Sendable {
    var text: String
    var pick: PlannerPick?
    var coordinate: CLLocationCoordinate2D?
    var name: String?

    /// Words the driver typed, looked up when the plan runs.
    static func typed(_ text: String) -> PlannerEndpoint {
        PlannerEndpoint(text: text, pick: nil, coordinate: nil, name: nil)
    }

    /// A row the driver picked; stands while the words are unchanged.
    static func pick(_ pick: PlannerPick, text: String? = nil) -> PlannerEndpoint {
        PlannerEndpoint(text: text ?? pick.text, pick: pick, coordinate: nil, name: nil)
    }

    /// A point already known (GPS, a map tap); no lookup.
    static func coordinate(_ c: CLLocationCoordinate2D, name: String) -> PlannerEndpoint {
        PlannerEndpoint(text: name, pick: nil, coordinate: c, name: name)
    }
}

enum PlanOutcome: Sendable {
    case routes([PlannedRoute], notice: String?)
    case failed(String)
}

/// The planning run (T1). Every step has a time limit and the whole plan has
/// one too; the run always ends, and `isRunning` always goes back to false.
/// The state machine is in rust/flows-core/src/plan_run.rs.
@MainActor
final class PlanRun: ObservableObject {
    static let shared = PlanRun()
    @Published private(set) var isRunning = false

    /// What the race hands back: routes, or why there are none.
    private enum Answer: Sendable {
        case routes([PlannedRoute], String?)
        case failed(String)
    }

    // State and event numbers of the Rust machine.
    private enum State {
        static let resolving: Int64 = 1
        static let timedOut: Int64 = 6
    }
    private enum Event {
        static let start: Int64 = 0
        static let resolved: Int64 = 1
        static let routed: Int64 = 2
        static let presented: Int64 = 3
        static let failed: Int64 = 4
    }

    /// Plan `from` to `to`. A run already going is not started twice.
    /// The first stop on the way (`via`) is looked up and the roads are
    /// planned through it (head and tail); a bad name or a stop with no road
    /// fails here. FLOWS plans one stop on the way, so any more are named in
    /// the notice, never dropped without a word.
    static func run(
        from: PlannerEndpoint, to: PlannerEndpoint, via: [PlannerEndpoint] = []
    ) async -> PlanOutcome {
        let run = PlanRun.shared
        guard !run.isRunning else { return .failed("A plan is already running.") }
        guard let model = AppModel.shared else { return .failed("FLOWS is not ready yet. Try again.") }
        run.isRunning = true
        defer { run.isRunning = false }

        let began = Date()
        func elapsedMs() -> Double { Date().timeIntervalSince(began) * 1000 }
        var state = flows_plan_next(0, Event.start, 0)

        let answer = await Deadline.race(Deadline.wholePlanSeconds) { @Sendable () async -> Answer? in
            await Self.work(model: model, from: from, to: to, via: via)
        }
        switch answer {
        case .some(.routes(let routes, let notice)):
            state = flows_plan_next(state, Event.resolved, elapsedMs())
            state = flows_plan_next(state, Event.routed, elapsedMs())
            state = flows_plan_next(state, Event.presented, elapsedMs())
            if state == State.timedOut { return .failed(RouteError.tookTooLong.errorDescription ?? "") }
            return .routes(routes, notice: notice)
        case .some(.failed(let text)):
            _ = flows_plan_next(state, Event.failed, elapsedMs())
            return .failed(text)
        case .none:
            // The whole-plan bound passed.
            FlowsDiag.log(.warn, "plan", "whole plan passed its time limit")
            _ = flows_plan_next(state, Event.failed, Deadline.wholePlanSeconds * 1000)
            model.plannerNotice = nil
            return .failed(RouteError.tookTooLong.errorDescription ?? "Planning took too long.")
        }
    }

    private static func work(
        model: AppModel, from: PlannerEndpoint, to: PlannerEndpoint, via: [PlannerEndpoint]
    ) async -> Answer? {
        do {
            FlowsDiag.log(.info, "plan", "run: resolving start")
            let start = try await resolve(model: model, from)
            FlowsDiag.log(.info, "plan", "run: start resolved, resolving destination")
            let end = try await resolve(model: model, to)
            var stop: (coordinate: CLLocationCoordinate2D, name: String)?
            if let first = via.first {
                guard !model.walkingMode else {
                    return .failed("A stop on the way is planned for driving. Switch to driving and try again.")
                }
                let (point, name) = try await resolve(model: model, first)
                stop = (point, name)
            }
            // Every extra stop is looked up too, so a bad name fails here.
            var unplanned: [String] = []
            for extra in via.dropFirst() { unplanned.append(try await resolve(model: model, extra).1) }
            FlowsDiag.log(.info, "plan", "run: destination resolved, routing")
            let routes = try await model.plan(
                from: start.0, fromName: start.1, to: end.0, toName: end.1, via: stop)
            if Task.isCancelled { return nil }
            FlowsDiag.log(.info, "plan", "run: routed \(routes.count)")
            var notice = model.plannerNotice
            if !unplanned.isEmpty {
                let more =
                    "FLOWS plans one stop on the way. Not on this route: "
                    + unplanned.joined(separator: ", ") + ". Add them from the route screen."
                notice = [notice, more].compactMap { $0 }.joined(separator: " ")
            }
            return .routes(routes, notice)
        } catch is CancellationError {
            return nil
        } catch {
            return .failed(RouteError.plainMessage(for: error))
        }
    }

    private static func resolve(model: AppModel, _ end: PlannerEndpoint) async throws
        -> (CLLocationCoordinate2D, String)
    {
        if let c = end.coordinate { return (c, end.name ?? end.text) }
        if let pick = end.pick, pick.stands(for: end.text) { return (pick.coordinate, pick.name) }
        return try await model.router.geocode(end.text, near: model.location.coordinate)
    }
}
