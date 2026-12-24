// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import SwiftUI

/// The vehicle page's eight questions, one at a time. The caller cross-fades
/// between steps; this view draws only the current one.
struct WalkthroughVehiclePage: View {
    @EnvironmentObject private var model: AppModel
    let step: VehicleStep
    @Binding var draft: WalkthroughDraft
    @AppStorage(BoxSizeWords.metricKey) private var boxMetric = false

    var body: some View {
        VStack(alignment: .leading, spacing: GoldenLive.gap(12)) {
            switch step {
            case .makeAndModel: makeAndModel
            case .fuel: fuel
            case .icon: icon
            case .height: height
            case .steepness: steepness
            case .tireSensor: tireSensor
            case .zoom: zoom
            case .smartcar: smartcar
            case .tripNeeds: tripNeeds
            }
        }
    }

    private var spec: VehicleSpec? {
        draft.make.isEmpty || draft.model.isEmpty
            ? nil : VehicleSpecs.spec(make: draft.make, model: draft.model)
    }

    private func title(_ text: String, _ help: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: GoldenLive.gap(4)) {
            Text(text).walkthroughTitleFont()
            if let help {
                Text(help).walkthroughBodyFont().foregroundStyle(Color.primary.opacity(0.8))
            }
        }
    }

    // MARK: - Make and model

    private var makeAndModel: some View {
        let models = draft.make.isEmpty ? [] : VehicleSpecs.models(make: draft.make)
        return VStack(alignment: .leading, spacing: GoldenLive.gap(12)) {
            title("What do you drive?", "You can skip this and add it later in Settings.")
            WalkthroughMenuPicker(
                placeholder: "Pick a make",
                selection: Binding(
                    get: { draft.make },
                    set: {
                        draft.make = $0
                        draft.model = ""
                    }),
                options: VehicleSpecs.makes)
            if !models.isEmpty {
                WalkthroughMenuPicker(
                    placeholder: "Pick a model",
                    selection: Binding(
                        get: { draft.model },
                        set: { name in
                            draft.model = name
                            if let found = VehicleSpecs.spec(make: draft.make, model: name) {
                                draft.fuelType = found.fuelType.rawValue
                            }
                        }),
                    options: models.map(\.model))
            }
        }
    }

    // MARK: - Fuel

    private var fuel: some View {
        VStack(alignment: .leading, spacing: GoldenLive.gap(12)) {
            title("What does it burn?")
            WalkthroughChoice(
                options: FuelType.allCases.map { (value: $0.rawValue, title: $0.rawValue) },
                selection: Binding(
                    get: { draft.fuelType.isEmpty ? nil : draft.fuelType },
                    set: { draft.fuelType = $0 ?? "" }))
            if let spec, draft.fuelType == spec.fuelType.rawValue {
                Text(
                    "Your \(spec.model) holds about \(spec.tankUnits.fixed(0)) "
                        + (spec.fuelType == .electric ? "kWh." : "gallons.")
                )
                .walkthroughBodyFont()
                .foregroundStyle(Color.primary.opacity(0.8))
            }
        }
    }

    // MARK: - Icon and colour

    private var icon: some View {
        let shape = draft.shownShape
        return VStack(alignment: .leading, spacing: GoldenLive.gap(8)) {
            title("Pick your picture", "This is how you look on the map.")
            HStack(spacing: GoldenLive.gap(10)) {
                ChosenVehicleMapIcon(shape: shape, colorName: draft.vehicleColourRaw)
                    .goldenFrame(width: 40, height: Theme.tapMinimum)
                Menu {
                    ForEach(VehicleShape.allCases) { option in
                        Button(option.title) { draft.vehicleShapeRaw = option.rawValue }
                    }
                } label: {
                    HStack {
                        Text(shape.title).walkthroughOptionFont()
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down").walkthroughOptionFont()
                    }
                    .foregroundStyle(Color.primary)
                    .goldenPadding(.horizontal, 12)
                    .goldenFrame(maxWidth: .infinity, minHeight: Theme.tapMinimum)
                    .background(Color.primary.opacity(0.14), in: RoundedRectangle(cornerRadius: GoldenLive.gap(10)))
                }
                .buttonStyle(.plain)
            }
            Text("Pick a color").walkthroughOptionFont()
            HStack(spacing: GoldenLive.gap(8)) {
                ForEach(AppModel.vehicleColorChoices, id: \.self) { name in
                    let on = draft.vehicleColourRaw == name
                    Button {
                        draft.vehicleColourRaw = name
                    } label: {
                        Circle()
                            .fill(ContentView.markerColor(name))
                            .goldenFrame(width: 28, height: 28)
                            .overlay(Circle().stroke(on ? Theme.cta : Color.gray.opacity(0.4), lineWidth: on ? 3 : 1))
                            .goldenFrame(minWidth: 32, minHeight: 32)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(name)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
    }

    // MARK: - Height

    /// The box length a box truck starts at: the most rented size, which
    /// stands 11 ft tall (owner, 2026-11-14: most box trucks need 11 ft).
    static let usualBoxFeet = 15.0

    private var gauges: GarageGauges { GarageGauges(draft: draft, model: model) }
    private var boxLength: Double { gauges.boxLength }
    private var knownHeight: (feet: Double, maker: Bool)? { gauges.knownHeight }
    private var makerHeight: Double? { gauges.makerHeight }

    private func tint(_ tone: WalkthroughMarkSlider.Mark.Tone?) -> Color {
        switch tone {
        case .green?: Theme.riskGreen
        case .yellow?: Theme.riskYellow
        case .red?: Theme.riskRed
        case nil: Color.primary
        }
    }

    private var height: some View {
        let boxTruck = draft.shownShape == .box
        let known = knownHeight
        let height = gauges.height
        let trailer = draft.limits["trailer"] ?? model.trailerHeightFeet
        let top = GarageGauges.heightTop
        let marks = gauges.heightMarks
        return VStack(alignment: .leading, spacing: GoldenLive.gap(8)) {
            title("How tall is it?", "FLOWS keeps you off roads that are too low.")
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                if boxTruck {
                    GridRow {
                        Text(BoxSizeWords.label(feet: boxLength, metric: boxMetric)).walkthroughOptionFont()
                        BoxSizeSlider(
                            lengthFeet: Binding(
                                get: { boxLength },
                                set: {
                                    draft.limits["box"] = $0
                                    // The size's own height replaces an older pick.
                                    draft.limits["height"] = nil
                                }))
                    }
                }
                GridRow {
                    Text("Height: " + FilterLimits.feetAndInches(feet: height))
                        .walkthroughOptionFont()
                        .foregroundStyle(tint(WalkthroughMarkSlider.tone(of: height, marks: marks)))
                    WalkthroughMarkSlider(
                        value: Binding(get: { height }, set: { draft.limits["height"] = $0 }),
                        range: VehicleSpecs.heightSliderFloorFeet...top, step: 0.25, marks: marks,
                        label: "Height")
                }
                GridRow {
                    Text(TrailerHeightWords.label(feet: trailer))
                        .walkthroughOptionFont()
                    Slider(
                        value: Binding(get: { trailer }, set: { draft.limits["trailer"] = $0 }),
                        in: 0...14, step: 0.25)
                }
            }
            if let known {
                Text(
                    known.maker
                        ? "Red is lower than the maker says it stands. Yellow is a close fit."
                        : "Red is lower than this kind of vehicle most often stands. Yellow is a close fit."
                )
                .walkthroughBodyFont()
                .foregroundStyle(Color.primary.opacity(0.8))
            }
        }
    }

    // MARK: - Steepest road

    /// The steepest public street in the USA: Canton Avenue in Pittsburgh,
    /// a 37 percent grade, which is 20.3 degrees.
    static let steepestDegrees = 20.5

    private var steepness: some View {
        let grade = gauges.grade
        let marks = gauges.gradeMarks
        return VStack(alignment: .leading, spacing: GoldenLive.gap(8)) {
            title("How steep a road is OK?", "FLOWS keeps you off roads that are steeper.")
            Text(
                "Steepest road: \(grade.fixed(1))° (\(FilterLimits.degreesToPercent(grade).fixed(0))%)"
            )
            .walkthroughOptionFont()
            .foregroundStyle(tint(WalkthroughMarkSlider.tone(of: grade, marks: marks)))
            WalkthroughMarkSlider(
                value: Binding(get: { grade }, set: { draft.limits["grade"] = $0 }),
                range: 2...Self.steepestDegrees, step: 0.5, marks: marks, label: "Steepest road")
            Text("Green is under what the maker advises for this vehicle. Red is over it.")
                .walkthroughBodyFont()
                .foregroundStyle(Color.primary.opacity(0.8))
        }
    }

    // MARK: - Tire sensor, zoom

    private var tireSensor: some View {
        VStack(alignment: .leading, spacing: GoldenLive.gap(12)) {
            title(
                "Do you have a tire sensor or a car plug-in?",
                "FLOWS listens for them with Bluetooth. Say No and it stays off.")
            WalkthroughSwitch(
                isOn: Binding(
                    get: { draft.tireSensorBluetooth },
                    set: { draft.tireSensorBluetooth = $0 ?? false }),
                label: "Tire sensor or car plug-in")
        }
    }

    private var zoom: some View {
        VStack(alignment: .leading, spacing: GoldenLive.gap(12)) {
            title(
                "Zoom the map yourself?",
                "No means FLOWS zooms for you: close in town, far out on the highway.")
            WalkthroughSwitch(
                isOn: Binding(
                    get: { draft.vehicleZoom },
                    set: { draft.vehicleZoom = $0 ?? false }),
                label: "Zoom the map yourself")
        }
    }

    // MARK: - Smartcar, trip needs

    private var smartcar: some View {
        VStack(alignment: .leading, spacing: GoldenLive.gap(12)) {
            Text("Connect your car").walkthroughTitleFont()
            Text(
                "A connected car tells FLOWS its real fuel and battery, through [Smartcar](https://smartcar.com). You can skip this."
            )
            .walkthroughBodyFont()
            .tint(Theme.cta)
            SmartcarConnectCard()
        }
    }

    private var tripNeeds: some View {
        VStack(alignment: .leading, spacing: GoldenLive.gap(12)) {
            title("How often do you stop?", "FLOWS uses these to plan rest and food on long trips.")
            ForEach(TripNeedsDefaults.all, id: \.id) { need in
                let value = draft.tripNeeds[need.id] ?? need.value
                // Green up to what safety agencies advise, yellow up to the
                // legal limit, red past it. A need with no official number
                // draws a plain slider.
                let marks: [WalkthroughMarkSlider.Mark] =
                    if let advised = need.advised, let limit = need.limit {
                        [
                            .init(value: advised, tone: .green), .init(value: limit, tone: .yellow),
                            .init(value: need.max, tone: .red),
                        ]
                    } else {
                        []
                    }
                Text("\(need.label) \(Int(value)) \(need.unit)")
                    .walkthroughOptionFont()
                    .foregroundStyle(tint(WalkthroughMarkSlider.tone(of: value, marks: marks)))
                WalkthroughMarkSlider(
                    value: Binding(get: { value }, set: { draft.tripNeeds[need.id] = $0 }),
                    range: need.min...need.max, step: 5, marks: marks, label: need.label)
            }
            Text(
                "Green is a break about every two hours, as safety agencies advise. Red is longer than the law lets a paid driver go."
            )
            .walkthroughBodyFont()
            .foregroundStyle(Color.primary.opacity(0.8))
        }
    }
}

extension WalkthroughDraft {
    /// The picture the garage and the map draw: the traveler's own pick under
    /// "Pick your picture", else what the make and model say (owner,
    /// 2026-11-14).
    var shownShape: VehicleShape {
        if let raw = vehicleShapeRaw, let picked = VehicleShape(rawValue: raw) { return picked }
        let spec = make.isEmpty || model.isEmpty ? nil : VehicleSpecs.spec(make: make, model: model)
        return VehicleShape.matching(
            make: make, model: model, gvwrLbs: spec?.gvwrLbs, isTrucker: truckerMode)
    }
}
