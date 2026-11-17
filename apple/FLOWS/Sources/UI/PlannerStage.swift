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

    /// The picture on the button: one of its own for each.
    var symbol: String {
        switch self {
        case .tourist: "camera.fill"
        case .fuel: "fuelpump.fill"
        case .food: "fork.knife"
        case .showers: "shower.fill"
        case .weighStations: "scalemass.fill"
        case .hotels: "bed.double.fill"
        case .addStop: "mappin.and.ellipse"
        case .rest: "toilet.fill"
        case .truckParking: "box.truck.fill"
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
    @Published var option: TripOption? {
        didSet {
            if option != .food { foodSearch = "" }
            if option != .rest { restPick = nil }
        }
    }
    /// The food kind or name asked for under the Food button. It lives here,
    /// not in the view, so it outlasts the card tucking into its icon.
    @Published var foodSearch = ""
    /// Visitor Centers or Campgrounds, when one is pressed under Rest stops
    /// (owner, 2026-11-17); nil shows the rest stops themselves.
    @Published var restPick: PlaceKind?
    /// The next tap on the map places a stop.
    @Published var addingStop = false
    @Published var stopNotice: String?
    /// Where each meal falls on the chosen road (drawn as ovals).
    @Published var ovals: [MealOval] = []
    /// Settings, "Keep Plan Trip the way I left it": off unless the driver asks.
    static let stickyKey = "flows.planTripSticky"
    private static var sticky: Bool { UserDefaults.standard.bool(forKey: stickyKey) }

    /// Plan Trip starts at No for every trip (owner). Only with the sticky
    /// setting on does it come back the way it was left.
    @Published var planTrip: Bool {
        didSet { UserDefaults.standard.set(planTrip, forKey: Self.planTripKey) }
    }

    init() {
        planTrip = Self.sticky && UserDefaults.standard.bool(forKey: Self.planTripKey)
    }

    /// The trip is over or dropped: the next one starts at No again.
    func tripEnded() {
        backToRoutes()
        if !Self.sticky, planTrip { planTrip = false }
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
        // The ovals belong to the Food button: they show only with it open.
        guard stage == .tripOptions, option == .food, timed, let route else {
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
            if option == next, let rank = TripOption.allCases.firstIndex(of: next) {
                // Every button is always shown, so the pick alone is kept.
                ChoiceLogStore.shared.record(
                    kind: Self.pickKind, options: [.init(shownRank: rank, chosen: true)])
            }
        }
    }

    /// The kind the Trip Options picks are kept under in the choice log (one
    /// of the stores the erase button empties).
    static let pickKind = "tripOption"

    /// The list the driver is likely to open next, from their own past
    /// picks; nil unless one button is picked often enough to pass the
    /// confidence rule (`flows_core::preload`).
    static func likelyOption() -> TripOption? {
        ChoiceLogStore.shared.log.likelyRank(kind: pickKind, of: TripOption.allCases.count)
            .map { TripOption.allCases[$0] }
    }

    /// The map was tapped while Add stop is lit: the point becomes a stop.
    func placeStop(at coordinate: CLLocationCoordinate2D, model: AppModel) {
        guard addingStop else { return }
        addingStop = false
        let name = "Stop at \(coordinate.latitude.fixed(3)), \(coordinate.longitude.fixed(3))"
        let pick = PlannerPick(text: name, coordinate: coordinate, name: name)
        Task { [weak self] in await self?.addPick(pick, model: model) }
    }

    /// A place, from the map or from the search field, becomes a stop.
    func addPick(_ pick: PlannerPick, model: AppModel) async {
        addingStop = false
        if model.mode == .navigating {
            switch await model.addStop(pick) {
            case .added: stopNotice = "Stop added. The road goes there first."
            case .noLegalRoute(let why): stopNotice = why
            case .notReady: stopNotice = "Start the trip first, then add the stop."
            }
        } else {
            let item = MKMapItem(placemark: MKPlacemark(coordinate: pick.coordinate))
            item.name = pick.name
            stopNotice = await model.addToTrip(item)
        }
        option = nil
    }
}

/// A compact two-choice segmented row of a fixed height, so two of them
/// stack to the height of the round toggles beside them (P1). The chosen
/// segment carries `isSelected`.
struct MiniSegmented: View {
    let titles: [String]
    let selected: Int
    let height: CGFloat
    /// Words every segment makes room for, so two toggles stacked on each
    /// other come out the same width.
    var widthOf: [String] = []
    let choose: (Int) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(titles.enumerated()), id: \.offset) { index, title in
                let on = index == selected
                Button {
                    choose(index)
                } label: {
                    ZStack {
                        ForEach(widthOf, id: \.self) { word in
                            Text(word).hidden().accessibilityHidden(true)
                        }
                        Text(title)
                            .foregroundStyle(on ? Theme.onCTA : Color.primary)
                    }
                    .scaledFont(.caption, weight: .semibold)
                    .lineLimit(1)
                    .goldenPadding(.horizontal, 10)
                    // At least the asked height, and taller when the words are:
                    // at a large text step the words stood out of a fixed pill.
                    .frame(minHeight: height)
                    .background(on ? Theme.cta : Color.clear)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .background(Theme.fill(0.06))
        .clipShape(Capsule())
        .fixedSize()
    }
}

/// "Routes [Drive|Walk]" with "Plan trip [Yes|No]" directly under it; the two
/// rows together are as tall as one round travel button.
struct TravelAndPlanTripRows: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var stage: PlannerStageModel
    @Environment(\.golden) private var golden

    let setWalking: (Bool) -> Void

    var body: some View {
        // The two rows together are one travel button tall.
        // The gap is a share of the screen like every other gap, so the two
        // toggles never touch (they did on a phone).
        let gap = max(GoldenLive.gap(4), 2)
        let row = (ChromeMetrics.rowHeight(golden) - gap) / 2
        let words = ["Drive", "Walk", "Yes", "No"]
        Grid(alignment: .leading, horizontalSpacing: 4, verticalSpacing: gap) {
            GridRow {
                Text("Routes")
                    .scaledFont(.caption2, weight: .bold)
                    .lineLimit(1)
                    .fixedSize()
                MiniSegmented(
                    titles: ["Drive", "Walk"], selected: model.walkingMode ? 1 : 0, height: row,
                    widthOf: words
                ) { setWalking($0 == 1) }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Travel by")
            GridRow {
                Text("Plan Trip")
                    .scaledFont(.caption2, weight: .bold)
                    .lineLimit(1)
                    .fixedSize()
                MiniSegmented(
                    titles: ["Yes", "No"], selected: stage.planTrip ? 0 : 1, height: row,
                    widthOf: words
                ) { stage.planTrip = ($0 == 0) }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Plan Trip")
        }
    }
}

/// Add stop by words (P11): a search field with the planner's own place
/// suggestions, and on iPhone and iPad a mic. A picked suggestion becomes a
/// stop, off the route or not. Tapping the map stays a second way.
struct StopSearchField: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var stage: PlannerStageModel
    @StateObject private var search = DestinationSearch()
    @State private var text = ""
    @State private var listening = false
    @State private var working = false

    var body: some View {
        VStack(alignment: .leading, spacing: GoldenLive.gap(4)) {
            HStack(spacing: GoldenLive.gap(6)) {
                // The blue mic sits left of the text box (owner): press it and
                // say the place.
                Button {
                    guard !listening else { return }
                    listening = true
                    VoiceReply.shared.listenForDictation { transcript in
                        listening = false
                        guard let transcript, !transcript.isEmpty else { return }
                        text = transcript
                    }
                } label: {
                    Image(systemName: listening ? "mic.fill" : "mic")
                        .goldenFont(size: 15, weight: .semibold)
                        .foregroundStyle(Color.blue)
                        .goldenFrame(width: 32, height: 32)
                        .background(Color.blue.opacity(listening ? 0.22 : 0.10))
                        .clipShape(Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(listening ? "Listening" : "Say a place")
                HStack(spacing: GoldenLive.gap(6)) {
                    TextField("Type or say a place", text: $text)
                        .textFieldStyle(.plain)
                        .scaledFont(.caption)
                        .onChange(of: text) { _, new in
                            search.update(fragment: new, near: model.location.coordinate)
                        }
                        .onSubmit { Task { await add(text: text, pick: nil) } }
                        .accessibilityLabel("Place to stop at")
                }
                .goldenPadding(.horizontal, 10)
                .goldenFrame(minHeight: 32)
                .background(Theme.fill(0.06))
                .clipShape(Capsule())
            }
            ForEach(search.suggestions.prefix(4)) { row in
                Button {
                    Task { await add(text: row.searchText, pick: row.pick) }
                } label: {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(row.title).scaledFont(.caption, weight: .semibold).lineLimit(1)
                        if !row.subtitle.isEmpty {
                            Text(row.subtitle).scaledFont(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// The picked row's own point, or a lookup of the words, then a stop.
    private func add(text: String, pick: PlannerPick?) async {
        let words = text.trimmingCharacters(in: .whitespaces)
        guard !working, !words.isEmpty else { return }
        working = true
        defer { working = false }
        let resolved: PlannerPick
        if let pick {
            resolved = pick
        } else {
            do {
                let (coordinate, name) = try await model.router.geocode(
                    words, near: model.location.coordinate)
                resolved = PlannerPick(text: words, coordinate: coordinate, name: name)
            } catch {
                stage.stopNotice = "Couldn't find that place. Try another name."
                return
            }
        }
        search.accept()
        self.text = ""
        await stage.addPick(resolved, model: model)
    }
}

/// The nine buttons, the meal timing switch and the list the lit button
/// opens (P3, P7, P10, P12).
struct TripOptionsGrid: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var stage: PlannerStageModel

    let route: PlannedRoute?

    var body: some View {
        VStack(alignment: .leading, spacing: GoldenLive.gap(8)) {
            BalancedRowsLayout(minItemWidth: 106, spacing: GoldenLive.gap(6)) {
                ForEach(TripOption.allCases) { option in
                    let lit = stage.option == option
                    Button {
                        stage.choose(option)
                    } label: {
                        HStack(spacing: GoldenLive.gap(4)) {
                            Image(systemName: option.symbol)
                                .goldenFont(size: 11, weight: .semibold)
                                .accessibilityHidden(true)
                            Text(option.title)
                                .scaledFont(.caption, weight: .semibold)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .goldenPadding(.vertical, 6)
                        .background(lit ? Theme.cta : Theme.fill(0.05))
                        .foregroundStyle(lit ? Theme.onCTA : Color.primary)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            // Meal timing belongs to Food: it shows once Food is pressed.
            if stage.option == .food {
                Toggle("Meal timing", isOn: $model.mealTimingOn)
                    .scaledFont(.caption, weight: .semibold)
                    .toggleStyle(.switch)
                    .controlSize(.small)
            }
            if stage.addingStop {
                StopSearchField()
                Text("Or tap the map where you want to stop.")
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)
            }
            if let notice = stage.stopNotice {
                Text(notice).scaledFont(.caption).foregroundStyle(.secondary)
            }
            if let kind = stage.option?.kind, let route {
                if kind == .food {
                    // The field and cuisine buttons come first either way; the
                    // meal lists wait for a cuisine or a name.
                    FoodSearchBlock(route: route, mealTimed: model.mealTimingOn)
                } else if kind == .rest {
                    // Two buttons under Rest stops; the rest stops show until
                    // one of them is pressed.
                    RestSearchBlock(route: route)
                } else {
                    // No vehicle, no fuel lines: say why instead of showing nothing.
                    if kind == .fuel, model.vehicle.profile == nil {
                        Text("Pick your vehicle in Settings to see where your tank runs low.")
                            .scaledFont(.caption)
                            .foregroundStyle(.secondary)
                    }
                    PlaceListView(kind: kind, route: route)
                }
            }
        }
        // The list this driver most often opens starts loading before its
        // button is pressed (owner 2026-11-15). Food opens its cuisine
        // buttons first, so it has nothing to start. The task hangs on the
        // column itself: an empty row for it added a second gap above GO.
        .task(id: stage.option == nil ? route?.id : nil) {
            guard stage.option == nil, let route else { return }
            if let kind = PlannerStageModel.likelyOption()?.kind, kind != .food {
                PlacesAlongRoute.preload(kind, route: route)
            }
        }
    }
}

/// GO (P6): the same size and shape as an Add button, centred at the bottom of
/// the Trip Options window. Pressing it starts the drive on the road chosen.
struct GoButton: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var stage: PlannerStageModel
    var body: some View {
        if stage.tripPlanReady,
            let route = model.routeChoices.first(where: { $0.id == stage.routeID }),
            model.isOffered(route.id)
        {
            // Nothing drives on a road whose weather is still being checked:
            // the route card's GO opens this window at once, so the wait
            // lives here.
            if !route.weatherScored {
                if model.weatherCheckGaveUp.contains(route.id) {
                    Button {
                        model.retryWeatherCheck()
                    } label: {
                        Label("Try again", systemImage: "arrow.clockwise")
                            .scaledFont(size: 12, weight: .bold)
                            .goldenPadding(.horizontal, 12)
                            .goldenFrame(maxWidth: .infinity, minHeight: 30)
                            .background(Theme.fill(0.06))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("GO unlocks when the weather check is done")
                } else {
                    HStack(spacing: GoldenLive.gap(6)) {
                        ProgressView().controlSize(.small)
                        Text(
                            route.scoringProgress > 0
                                ? "Checking weather… \(Int((route.scoringProgress * 100).rounded()))%"
                                : "Checking weather…"
                        )
                        .scaledFont(.caption, weight: .semibold)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                    }
                    .goldenPadding(.horizontal, 12)
                    .goldenFrame(maxWidth: .infinity, minHeight: 30)
                    .background(Theme.fill(0.06))
                    .clipShape(Capsule())
                }
            } else {
                Button {
                    model.select(route: route)
                    stage.backToRoutes()
                } label: {
                    Text("GO")
                        .scaledFont(size: 12, weight: .heavy)
                        .goldenPadding(.horizontal, 12)
                        .goldenFrame(maxWidth: .infinity, minHeight: 30)
                        .background(Theme.cta)
                        .foregroundStyle(Theme.onCTA)
                        .clipShape(Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Go")
            }
        }
    }
}
