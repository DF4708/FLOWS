// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import CoreLocation
import Foundation

/// The delivery a link brought: offered, then driven drop by drop. Held in
/// memory only; nothing about it is saved.
struct DeliveryRun {
    /// Tells a replacement delivery from the one before it.
    let id = UUID()
    let delivery: Delivery
    var index = 0
    var accepted = false
    /// Arrived at the drop; "Send notification of arrival" waits.
    var atDock = false
    /// The next drop is planned when this drive ends.
    var nextDue = false
    /// Road metres to the drop, once the quiet plan has them.
    var meters: Double?

    var drop: DeliveryDrop { delivery.drops[index] }
    var nextName: String? {
        index + 1 < delivery.drops.count ? delivery.drops[index + 1].name : nil
    }

    /// The offer's second line.
    var offerLine: String {
        var parts = [drop.name]
        if let meters { parts.append(TripReadouts.plannerMilesText(meters)) }
        if let nextName { parts.append("then \(nextName)") }
        return parts.joined(separator: " · ")
    }
}

/// Roads planned ahead of the Yes, and what they were planned from.
struct DeliveryQuietPlan {
    let runID: UUID
    let from: CLLocationCoordinate2D
    let fromName: String
    let tollFree: Bool
    let routes: [PlannedRoute]
    let notice: String?
}

extension AppModel {
    /// A plan made from farther back than this is planned again.
    private static var deliveryPlanStaleMeters: Double { 500 }

    /// A delivery link was opened: a good one replaces any delivery before
    /// it, a bad one is refused and nothing changes.
    func openDeliveryLink(_ url: URL) {
        switch DeliveryLink.decode(url) {
        case .delivery(let delivery):
            deliveryRefusal = nil
            forgetDelivery()
            deliveryRun = DeliveryRun(delivery: delivery)
            planDeliveryQuietly()
        case .refused(let why):
            deliveryRefusal = why
        }
    }

    /// "Yes": the drop goes in "Where to?" and its route cards come up.
    func acceptDelivery() {
        guard var run = deliveryRun, !run.accepted else { return }
        run.accepted = true
        deliveryRun = run
        showDeliveryDrop(run)
    }

    /// "Not now" to the offer, or the last drop is done.
    func forgetDelivery() {
        dropDeliveryPlan()
        deliveryRun = nil
    }

    /// The final destination was reached: ask about the unloaders when it is
    /// the drop the driver accepted.
    func deliveryArrived(at end: CLLocationCoordinate2D?) {
        guard let end, var run = deliveryRun, run.accepted, !run.atDock,
            DeliveryLink.reached(run.drop, endLatitude: end.latitude, endLongitude: end.longitude)
        else { return }
        run.atDock = true
        run.nextDue = false
        deliveryRun = run
    }

    /// "Send": the words go to the system sheet, where the driver sends them.
    func sendDeliveryArrival() {
        guard let run = deliveryRun, run.atDock else { return }
        DeliverySend.open(
            words: "The driver has arrived at \(run.drop.name).", phone: run.delivery.dockPhone)
        finishDeliveryDrop()
    }

    /// The arrival notice is answered: this drop is done.
    func finishDeliveryDrop() {
        guard var run = deliveryRun, run.atDock else { return }
        guard run.index + 1 < run.delivery.drops.count else {
            forgetDelivery()
            return
        }
        run.atDock = false
        run.index += 1
        run.nextDue = true
        run.meters = nil
        deliveryRun = run
        // The drive may already be over (Done pressed before the answer).
        if mode != .navigating { planNextDeliveryDrop() }
    }

    /// A drive ended: the next drop's cards, or the miles for an offer that
    /// waited for it.
    func deliveryDriveEnded() {
        if deliveryRun?.nextDue == true {
            planNextDeliveryDrop()
        } else {
            planDeliveryQuietly()
        }
    }

    private func planNextDeliveryDrop() {
        guard var run = deliveryRun, run.nextDue else { return }
        run.nextDue = false
        deliveryRun = run
        showDeliveryDrop(run)
    }

    private func dropDeliveryPlan() {
        deliveryPlanTask?.cancel()
        deliveryPlanTask = nil
        deliveryPlan = nil
    }

    /// Plan to the offered drop without touching the screen. A walk, no
    /// position or no road leaves the offer without miles.
    private func planDeliveryQuietly() {
        guard mode != .navigating, !walkingMode, let run = deliveryRun, !run.accepted,
            let here = bestKnownPosition
        else { return }
        dropDeliveryPlan()
        let to = CLLocationCoordinate2D(latitude: run.drop.latitude, longitude: run.drop.longitude)
        let tollFree = routeFilters.contains(.noTolls)
        deliveryPlanTask = Task { [weak self] in
            guard
                let found = try? await self?.quietPlan(
                    from: here.coordinate, fromName: here.label, to: to, toName: run.drop.name),
                let self, !Task.isCancelled, self.deliveryRun?.id == run.id,
                self.deliveryRun?.accepted == false
            else { return }
            self.deliveryPlan = DeliveryQuietPlan(
                runID: run.id, from: here.coordinate, fromName: here.label, tollFree: tollFree,
                routes: found.routes, notice: found.notice)
            self.deliveryRun?.meters = found.routes.first?.distanceMeters
        }
    }

    /// The drop's name in "Where to?" and its route cards. The place is the
    /// link's own point, never a search for the name.
    private func showDeliveryDrop(_ run: DeliveryRun) {
        let drop = run.drop
        let to = CLLocationCoordinate2D(latitude: drop.latitude, longitude: drop.longitude)
        let ready = deliveryPlan
        dropDeliveryPlan()
        plannerDestination = drop.name
        plannerDestinationPick = PlannerPick(text: drop.name, coordinate: to, name: drop.name)
        if let ready, ready.runID == run.id, !walkingMode, !ready.routes.isEmpty,
            ready.tollFree == routeFilters.contains(.noTolls),
            let here = bestKnownPosition,
            POIRanking.meters(here.coordinate, ready.from) <= Self.deliveryPlanStaleMeters
        {
            adoptQuietPlan(
                from: ready.from, fromName: ready.fromName, to: to, toName: drop.name,
                notice: ready.notice)
            present(routes: ready.routes)
            return
        }
        Task { [weak self] in
            guard let self else { return }
            guard let here = self.bestKnownPosition else {
                self.plannerNotice = "FLOWS does not know where you are. Allow location and try again."
                return
            }
            switch await PlanRun.run(
                from: .coordinate(here.coordinate, name: here.label),
                to: .coordinate(to, name: drop.name))
            {
            case .routes(let routes, let notice):
                self.present(routes: routes)
                if let notice { self.plannerNotice = notice }
            case .failed(let why):
                self.plannerNotice = why
            }
        }
    }
}
