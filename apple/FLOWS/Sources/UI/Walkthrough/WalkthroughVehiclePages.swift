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

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch step {
            case .makeAndModel: makeAndModel
            case .fuel: fuel
            case .icon: icon
            case .limits: limits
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
        VStack(alignment: .leading, spacing: 4) {
            Text(text).walkthroughTitleFont()
            if let help {
                Text(help).walkthroughBodyFont().foregroundStyle(Color.primary.opacity(0.8))
            }
        }
    }

    private var yesNo: [(value: Bool, title: String)] { [(true, "Yes"), (false, "No")] }

    // MARK: - Make and model

    private var makeAndModel: some View {
        let models = draft.make.isEmpty ? [] : VehicleSpecs.models(make: draft.make)
        return VStack(alignment: .leading, spacing: 12) {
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
        VStack(alignment: .leading, spacing: 12) {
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
        let shape = VehicleShape(rawValue: draft.vehicleShapeRaw ?? "") ?? .car
        return VStack(alignment: .leading, spacing: 8) {
            title("Pick your picture", "This is how you look on the map.")
            HStack(spacing: 10) {
                ChosenVehicleMapIcon(shape: shape, colorName: draft.vehicleColourRaw)
                    .frame(width: 40, height: Theme.tapMinimum)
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
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, minHeight: Theme.tapMinimum)
                    .background(Color.primary.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
            }
            Text("Pick a color").walkthroughOptionFont()
            HStack(spacing: 8) {
                ForEach(AppModel.vehicleColorChoices, id: \.self) { name in
                    let on = draft.vehicleColourRaw == name
                    Button {
                        draft.vehicleColourRaw = name
                    } label: {
                        Circle()
                            .fill(ContentView.markerColor(name))
                            .frame(width: 28, height: 28)
                            .overlay(Circle().stroke(on ? Theme.cta : Color.gray.opacity(0.4), lineWidth: on ? 3 : 1))
                            .frame(minWidth: 32, minHeight: 32)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(name)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
    }

    // MARK: - Limits

    private var limits: some View {
        let height = draft.limits["height"] ?? spec?.heightFeet ?? model.vehicleHeightFeet
        let grade = draft.limits["grade"] ?? model.maxGradeDegrees
        return VStack(alignment: .leading, spacing: 12) {
            title("How tall, and how steep?", "FLOWS keeps you off roads that are too low or too steep.")
            Text("Height: " + FilterLimits.feetAndInches(feet: height))
                .walkthroughOptionFont()
            Slider(
                value: Binding(get: { height }, set: { draft.limits["height"] = $0 }),
                in: VehicleSpecs.heightSliderFloorFeet...16, step: 0.25)
            Text("Steepest road: \(grade.fixed(1)) degrees")
                .walkthroughOptionFont()
            Slider(
                value: Binding(get: { grade }, set: { draft.limits["grade"] = $0 }),
                in: 2...15, step: 0.5)
        }
    }

    // MARK: - Tire sensor, zoom

    private var tireSensor: some View {
        VStack(alignment: .leading, spacing: 12) {
            title(
                "Do you have a tire sensor or a car plug-in?",
                "FLOWS listens for them with Bluetooth. Say No and it stays off.")
            WalkthroughChoice(
                options: yesNo,
                selection: Binding(
                    get: { draft.tireSensorBluetooth },
                    set: { draft.tireSensorBluetooth = $0 ?? false }))
        }
    }

    private var zoom: some View {
        VStack(alignment: .leading, spacing: 12) {
            title(
                "Zoom the map yourself?",
                "No means FLOWS zooms for you: close in town, far out on the highway.")
            WalkthroughChoice(
                options: yesNo,
                selection: Binding(
                    get: { draft.vehicleZoom },
                    set: { draft.vehicleZoom = $0 ?? false }))
        }
    }

    // MARK: - Smartcar, trip needs

    private var smartcar: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Connect your car").walkthroughTitleFont()
            Text(
                "A connected car tells FLOWS its real fuel and battery, through [Smartcar](https://smartcar.com). You can skip this."
            )
            .walkthroughBodyFont()
            .tint(Theme.cta)
            LinkSetupView(service: .smartcar, title: "Connect with Smartcar", walkthroughLook: true)
        }
    }

    private var tripNeeds: some View {
        VStack(alignment: .leading, spacing: 12) {
            title("How often do you stop?", "FLOWS uses these to plan rest and food on long trips.")
            ForEach(TripNeedsDefaults.all, id: \.id) { need in
                let value = draft.tripNeeds[need.id] ?? need.value
                Text("\(need.label) \(Int(value)) \(need.unit)")
                    .walkthroughOptionFont()
                Slider(
                    value: Binding(get: { value }, set: { draft.tripNeeds[need.id] = $0 }),
                    in: need.min...need.max, step: 5)
            }
        }
    }
}
