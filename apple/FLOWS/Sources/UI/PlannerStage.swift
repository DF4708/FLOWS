// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import MapKit
import SwiftUI

/// Sizes the chrome shares, so one number rules both sides of a comparison.
enum ChromeMetrics {
    /// The height of a toggle circle in the Routes header, and of each row of
    /// the Plan Trip toggle beside it.
    static func rowHeight(_ golden: GoldenScale) -> CGFloat { golden.iconSmall }
}

/// The two screens of the left menu once a plan is made (P3).
enum PlannerStage: Equatable {
    case routes
    case tripOptions
}

/// One Trip Options button, in the order the owner gave.
enum TripOption: CaseIterable, Identifiable {
    case tourist, fuel, food, showers, weighStations, hotels, addStop, rest, truckParking

    var id: Self { self }

    var title: String {
        switch self {
        case .tourist: "Tourist stops"
        case .fuel: "Fuel stations"
        case .food: "Food"
        case .showers: "Showers"
        case .weighStations: "Weigh stations"
        case .hotels: "Hotels"
        case .addStop: "Add stop"
        case .rest: "Rest stops"
        case .truckParking: "Truck parking"
        }
    }

    /// The list this button opens; Add stop opens none.
    var kind: PlaceKind? {
        switch self {
        case .tourist: .tourist
        case .fuel: .fuel
        case .food: .food
        case .showers: .showers
        case .weighStations: .weighStations
        case .hotels: .hotels
        case .addStop: nil
        case .rest: .rest
        case .truckParking: .truckParking
        }
    }
}

/// What the left menu is showing, and the Plan Trip answer. It lives in the
/// screen, not in `AppModel`.
@MainActor
final class PlannerStageModel: ObservableObject {
    private static let planTripKey = "flows.planTrip"

    @Published var stage: PlannerStage = .routes
    /// The road chosen on the Routes screen.
    @Published var routeID: UUID?
    /// The Trip Options button that is lit.
    @Published var option: TripOption?
    /// The next tap on the map places a stop.
    @Published var addingStop = false
    @Published var stopNotice: String?
    /// Where each meal falls on the chosen road (drawn as ovals).
    @Published var ovals: [MealOval] = []
    @Published var planTrip: Bool {
        didSet { UserDefaults.standard.set(planTrip, forKey: Self.planTripKey) }
    }

    init() {
        planTrip = UserDefaults.standard.bool(forKey: Self.planTripKey)
    }

    /// Go on a road with Plan Trip Yes: its options open in place.
    func openOptions(for id: UUID) {
        routeID = id
        option = nil
        addingStop = false
        stopNotice = nil
        stage = .tripOptions
    }

    func refreshOvals(route: PlannedRoute?, timed: Bool) {
        guard stage == .tripOptions, timed, let route else {
            ovals = []
            return
        }
        ovals = MealWindows.ovals(route: route, start: Date())
    }

    func backToRoutes() {
        stage = .routes
        option = nil
        addingStop = false
        stopNotice = nil
    }

    /// GO is ready: the options screen is open for a road.
    var tripPlanReady: Bool { stage == .tripOptions && routeID != nil }

    func choose(_ next: TripOption) {
        addingStop = false
        stopNotice = nil
        if next == .addStop {
            option = (option == .addStop) ? nil : .addStop
            addingStop = option == .addStop
        } else {
            option = (option == next) ? nil : next
        }
    }

    /// The map was tapped while Add stop is lit: the point becomes a stop.
    func placeStop(at coordinate: CLLocationCoordinate2D, model: AppModel) {
        guard addingStop else { return }
        addingStop = false
        let name = "Stop at \(coordinate.latitude.fixed(3)), \(coordinate.longitude.fixed(3))"
        let pick = PlannerPick(text: name, coordinate: coordinate, name: name)
        Task { [weak self] in
            if model.mode == .navigating {
                switch await model.addStop(pick) {
                case .added: self?.stopNotice = "Stop added. The road goes there first."
                case .noLegalRoute(let why): self?.stopNotice = why
                case .notReady: self?.stopNotice = "Start the trip first, then add the stop."
                }
            } else {
                let item = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
                item.name = name
                self?.stopNotice = await model.addToTrip(item)
            }
            self?.option = nil
        }
    }
}

/// Plan Trip: two stacked rows, Yes and No (P1). Together they are as tall
/// as the round toggles beside them.
struct PlanTripToggle: View {
    @EnvironmentObject private var stage: PlannerStageModel
    @Environment(\.golden) private var golden

    var body: some View {
        let rowHeight = ChromeMetrics.rowHeight(golden)
        VStack(alignment: .leading, spacing: 0) {
            row("Yes", on: stage.planTrip, height: rowHeight)
            row("No", on: !stage.planTrip, height: rowHeight)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Plan trip")
    }

    private func row(_ title: String, on: Bool, height: CGFloat) -> some View {
        Button {
            stage.planTrip = (title == "Yes")
        } label: {
            HStack(spacing: 6) {
                Image(systemName: on ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(on ? Theme.cta : Color.secondary)
                Text(title)
                    .scaledFont(.caption, weight: .semibold)
                    .lineLimit(1)
            }
            .frame(height: height / 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Plan Trip with its words ahead of the rows.
struct PlanTripGroup: View {
    var body: some View {
        HStack(spacing: 6) {
            Text("Plan trip")
                .scaledFont(.caption, weight: .bold)
                .lineLimit(1)
                .fixedSize()
            PlanTripToggle()
        }
    }
}

/// The nine buttons, the meal timing switch and the list the lit button
/// opens (P3, P7, P10, P12).
struct TripOptionsGrid: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var stage: PlannerStageModel

    let route: PlannedRoute?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            BalancedRowsLayout(minItemWidth: 106, spacing: 6) {
                ForEach(TripOption.allCases) { option in
                    let lit = stage.option == option
                    Button {
                        stage.choose(option)
                    } label: {
                        Text(option.title)
                            .scaledFont(.caption, weight: .semibold)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(lit ? Theme.cta : Theme.fill(0.05))
                            .foregroundStyle(lit ? Theme.onCTA : Color.primary)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            Toggle("Meal timing", isOn: $model.mealTimingOn)
                .scaledFont(.caption, weight: .semibold)
                .toggleStyle(.switch)
                .controlSize(.small)
            if stage.addingStop {
                Text("Tap the map where you want to stop.")
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)
            }
            if let notice = stage.stopNotice {
                Text(notice).scaledFont(.caption).foregroundStyle(.secondary)
            }
            if let kind = stage.option?.kind, let route {
                if kind == .food {
                    if model.mealTimingOn {
                        MealListsView(route: route)
                    } else {
                        FoodSearchBlock(route: route)
                    }
                } else {
                    PlaceListView(kind: kind, route: route)
                }
            }
        }
    }
}

/// GO (P6): round, bottom right of the left menu, only on the options
/// screen. Pressing it starts the drive on the road chosen.
struct GoButton: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var stage: PlannerStageModel
    @Environment(\.golden) private var golden

    /// The room the button takes, so a list never sits under it.
    static func size(_ golden: GoldenScale) -> CGFloat { golden.iconCircle + 8 }

    var body: some View {
        if stage.tripPlanReady,
            let route = model.routeChoices.first(where: { $0.id == stage.routeID })
        {
            Button {
                model.select(route: route)
                stage.backToRoutes()
            } label: {
                Text("GO")
                    .scaledFont(size: 16, weight: .heavy)
                    .foregroundStyle(Theme.onCTA)
                    .frame(width: Self.size(golden), height: Self.size(golden))
                    .background(Theme.cta)
                    .clipShape(Circle())
                    .shadow(color: Theme.cardShadow, radius: 6, y: 2)
            }
            .buttonStyle(.plain)
            .padding(golden.padCard)
            .accessibilityLabel("Go")
        }
    }
}
