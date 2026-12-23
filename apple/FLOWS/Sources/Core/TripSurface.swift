// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import CoreLocation
import Foundation
import MapKit

/// The fuel question on the driving screen. The screen counts the seconds
/// and calls `dismissPrompt(.fuel)`; nothing here closes it by itself.
struct FuelPrompt: Equatable, Sendable {
    /// Which fuel line was crossed; nil for the stop-at-a-station question.
    var lineIndex: Int?
    var colour: FuelColour?
    var visibleSeconds: Double { 10 }
}

/// "Not enough fuel stations were selected to safely reach your destination. Please consider adding more." Shown five seconds.
struct ShortFuelPrompt: Equatable, Sendable {
    let text: String
    let shortfallMiles: Double
    var visibleSeconds: Double { 5 }
}

enum PromptKind: Equatable, Sendable {
    case fuel, charge, trafficAhead, tooLong, shortFuel, deliveryArrival, deliveryRefusal, deliveryOffer
}

enum AddStopResult: Equatable, Sendable {
    case added
    case noLegalRoute(String)
    case notReady
}

extension AppModel {
    // MARK: - Prompts

    /// Clear one prompt. Safe to call again.
    func dismissPrompt(_ kind: PromptKind) {
        switch kind {
        case .fuel:
            if refuelPrompt { refuelPrompt = false }
            if fuelPrompt != nil { fuelPrompt = nil }
        case .charge:
            if chargePrompt { chargePrompt = false }
        case .trafficAhead:
            if trafficAheadPrompt != nil { trafficAheadPrompt = nil }
        case .tooLong:
            if tooLongPrompt != nil { tooLongPrompt = nil }
        case .shortFuel:
            if shortFuelPrompt != nil { shortFuelPrompt = nil }
        case .deliveryArrival:
            finishDeliveryDrop()
        case .deliveryRefusal:
            if deliveryRefusal != nil { deliveryRefusal = nil }
        case .deliveryOffer:
            if deliveryRun?.accepted == false { forgetDelivery() }
        }
    }

    /// The driver says how full the tank is now: 10, 33, 50 or 75 percent.
    /// A pop-up nobody answers changes nothing.
    func answerFuelPrompt(percent: Int) {
        let level = min(1, max(0, Double(percent) / 100))
        answerRefuelPrompt(didFill: true, levelNow: level)
        dismissPrompt(.fuel)
    }

    /// "Did you charge?" Yes sets the charge to at least 80 percent; No
    /// leaves it. Either way this departure is not asked again.
    func answerChargePrompt(charged: Bool) {
        if charged {
            vehicle.setFuelLevel(ChargeAsk.levelAfterYes(current: vehicle.displayedFuelFraction))
        }
        ChargeAskStore.shared.markAsked()
        dismissPrompt(.charge)
    }

    // MARK: - Fuel plan

    /// A fuel stop the driver added: its mile mark joins the plan.
    func noteFuelStop(addedFuel: Bool, leg1: PlannedRoute, coordinate: CLLocationCoordinate2D) {
        guard addedFuel else { return }
        let mile = leg1.distanceMeters / 1609.344
        if !fuelStops.contains(where: { abs($0.mile - mile) < 0.1 }) {
            fuelStops.append(FuelStop(mile: mile, coordinate: coordinate))
        }
        recomputeFuelPlan()
    }

    /// The plan for the route being driven or looked at. Called on a route
    /// change and on every station pick or removal; the screens only read it.
    func recomputeFuelPlan() {
        // Before the drive the plan is for the road picked in Trip Options,
        // with the fuel stations added there. It only draws: the pop-up waits
        // until the driver leaves the Fuel stations list (warnShortFuelPlan).
        if navigation.route == nil {
            guard mode == .choosing, let id = fuelPlanRouteID,
                let route = routeChoices.first(where: { $0.id == id })
            else {
                if fuelPlan != nil { fuelPlan = nil }
                // The planning pop-up closes on its own; a trip that ended takes it down.
                if mode != .choosing, shortFuelPrompt != nil { shortFuelPrompt = nil }
                return
            }
            let stops = plannedStops.filter(\.isFuel).compactMap { stop -> FuelStop? in
                let at = stop.item.placemark.coordinate
                guard let mile = PlacesAlongRoute.milesAlong(of: at, route: route) else { return nil }
                return FuelStop(mile: mile, coordinate: at)
            }
            let tripMiles = route.distanceMeters / 1609.344
            let plan = FuelPoints.compute(
                route: route, vehicle: vehicle, stops: stops, milesPastEnd: milesPastEnd(route)
            ).latestStretch(stopCount: stops.filter { $0.mile > 0 && $0.mile < tripMiles }.count)
            if plan != fuelPlan { fuelPlan = plan }
            return
        }
        guard let route = navigation.route else { return }
        let before = fuelPlan?.status
        // On the drive the lines show the tank as it really is: a station
        // still ahead does not move them; only the fill there does (owner,
        // 2026-11-19). They run on past an added stop along the road on
        // from it. Whether the stops cover the trip still decides the
        // warning, so a planned stop keeps it quiet.
        let tank = FuelPoints.compute(
            route: route, vehicle: vehicle, stops: [],
            milesPastEnd: upcomingLeg == nil ? milesPastEnd(route) : 0,
            continuation: upcomingLeg)
        let check = FuelPoints.compute(
            route: route, vehicle: vehicle, stops: fuelStops, milesPastEnd: milesPastEnd(route))
        let plan = FuelPlan(
            points: tank.points, status: check.status, shortfallMiles: check.shortfallMiles)
        if plan != fuelPlan { fuelPlan = plan }
        if plan.status == .short {
            // At the pump the fuel question comes first; its answer redoes this.
            if before != .short, shortFuelPrompt == nil, !refuelPrompt {
                shortFuelPrompt = ShortFuelPrompt(
                    text: FuelWarning.shortFuelText, shortfallMiles: plan.shortfallMiles)
            }
        } else if shortFuelPrompt != nil {
            shortFuelPrompt = nil
        }
    }

    /// The drive from the end of `route` to its nearest station, when the
    /// Fuel stations list has found it; else 0.
    private func milesPastEnd(_ route: PlannedRoute) -> Double {
        guard let known = fuelMilesPastEnd, known.routeID == route.id else { return 0 }
        return known.miles
    }

    /// The driver left the Fuel stations list while planning: say so, once,
    /// when the stations picked do not cover the trip (P9).
    func warnShortFuelPlan() {
        guard navigation.route == nil, let plan = fuelPlan, plan.status == .short else { return }
        shortFuelPrompt = ShortFuelPrompt(
            text: FuelWarning.shortFuelText, shortfallMiles: plan.shortfallMiles)
    }

    // MARK: - Voice

    /// Speak with the voice that serves the picked slot, once the driver has
    /// picked one.
    func applyVoiceSlot() {
        guard UserDefaults.standard.object(forKey: "flows.voiceSlot") != nil else { return }
        VoiceAnnouncer.shared.setVoice(id: VoiceChoices.shared.pick(slot: voiceSlot))
    }

    // MARK: - Picks and links

    /// Look up a row that has no point yet (an Apple completion) under the
    /// planning time limits.
    func resolveSuggestion(_ s: DestinationSearch.Suggestion) async -> PlannerPick? {
        if let pick = s.pick { return pick }
        let found = await Deadline.race(Deadline.geocodeSeconds) { [router, location] () -> PlannerPick? in
            guard let (point, name) = try? await router.geocode(s.searchText, near: location.coordinate)
            else { return nil }
            return PlannerPick(text: s.searchText, coordinate: point, name: s.title.isEmpty ? name : s.title)
        }
        return found
    }

    /// A link was opened: a good plan is opened, a bad one is refused and
    /// nothing changes.
    func openSharedLink(_ url: URL) {
        switch TripShareLink.decode(url) {
        case .plan(let plan):
            openSharedPlan(plan)
        case .refused(let why):
            plannerNotice = why
        }
    }

    /// Plan a shared trip: where it ends, and where it starts when it says.
    /// The stops are looked up with it; a name that cannot be found stops the
    /// plan with the reason.
    func openSharedPlan(_ plan: SharedPlan) {
        if let h = plan.avoidHighways { setRouteFilter(.noHighways, on: h) }
        Task { [weak self] in
            guard let self else { return }
            let from: PlannerEndpoint
            if let s = plan.start {
                from = .coordinate(s.coordinate, name: s.name.isEmpty ? "Start" : s.name)
            } else if let here = self.bestKnownPosition {
                from = .coordinate(here.coordinate, name: here.label)
            } else {
                self.plannerNotice = "FLOWS does not know where you are. Allow location and try again."
                return
            }
            let to = PlannerEndpoint.coordinate(
                plan.end.coordinate, name: plan.end.name.isEmpty ? "Destination" : plan.end.name)
            let via = plan.stops.map {
                PlannerEndpoint.coordinate($0.coordinate, name: $0.name.isEmpty ? "Stop" : $0.name)
            }
            switch await PlanRun.run(from: from, to: to, via: via) {
            case .routes(let routes, let notice):
                self.present(routes: routes)
                if let notice { self.plannerNotice = notice }
            case .failed(let why):
                self.plannerNotice = why
            }
        }
    }

    private func setRouteFilter(_ filter: RouteFilter, on: Bool) {
        if on { routeFilters.insert(filter) } else { routeFilters.remove(filter) }
    }
}
