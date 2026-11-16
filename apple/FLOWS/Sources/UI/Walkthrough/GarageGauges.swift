// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import Foundation

/// The garage's height and steepest-road figures and their green, yellow and
/// red stretches. The sliders and the garage picture (the hanging bar and the
/// jacks) both read them here, so they always agree.
@MainActor
struct GarageGauges {
    typealias Mark = WalkthroughMarkSlider.Mark

    let draft: WalkthroughDraft
    let model: AppModel

    /// The top of the height slider, in feet.
    static let heightTop = 16.0

    private var spec: VehicleSpec? {
        draft.make.isEmpty || draft.model.isEmpty
            ? nil : VehicleSpecs.spec(make: draft.make, model: draft.model)
    }

    var boxLength: Double {
        draft.limits["box"]
            ?? (model.boxTruckLengthFeet > 0 ? model.boxTruckLengthFeet : WalkthroughVehiclePage.usualBoxFeet)
    }

    /// The height FLOWS knows for the pick, and whether the maker gave it:
    /// a box truck's box size, else the model's own height, else the usual
    /// height of that kind of vehicle. Nil when there is no figure.
    var knownHeight: (feet: Double, maker: Bool)? {
        let shape = draft.shownShape
        if shape == .box {
            return (TowingLimits.boxTruckSize(lengthFeet: boxLength)?.clearanceFeet ?? 11, false)
        }
        if let spec { return (spec.heightFeet, true) }
        let usual: (make: String, model: String)? =
            switch shape {
            case .car: ("Generic", "Sedan")
            case .suv: ("Generic", "SUV")
            case .pickup: ("Generic", "Pickup truck")
            case .van: ("Generic", "Cargo van")
            case .bus: ("Generic", "Bus")
            case .semi: ("Freightliner", "Cascadia (semi)")
            case .box, .motorcycle: nil
            }
        return usual.flatMap { VehicleSpecs.spec(make: $0.make, model: $0.model) }.map { ($0.heightFeet, false) }
    }

    /// The height the pick itself gives: a box size or a picked model.
    var makerHeight: Double? {
        draft.shownShape == .box || spec != nil ? knownHeight?.feet : nil
    }

    /// The height the slider shows.
    var height: Double {
        draft.limits["height"] ?? makerHeight ?? model.vehicleHeightFeet
    }

    /// Under the maker's height is red (a bridge FLOWS calls safe would hit),
    /// within half a foot above it is yellow, the rest is green.
    var heightMarks: [Mark] {
        (knownHeight?.feet).map {
            [
                .init(value: ($0 * 4).rounded(.up) / 4 - 0.25, tone: .red),
                .init(value: min(($0 * 4).rounded(.up) / 4 + 0.5, Self.heightTop), tone: .yellow),
                .init(value: Self.heightTop, tone: .green),
            ]
        } ?? []
    }

    var heightTone: Mark.Tone? { WalkthroughMarkSlider.tone(of: height, marks: heightMarks) }

    /// The steepest road the maker's figures advise, in degrees.
    var advisedGrade: Double {
        FilterLimits.vehicleDefaultMaxGradeDegrees(
            publishedMaxGradePercent: spec?.publishedMaxGradePercent,
            gvwrLbs: spec?.gvwrLbs ?? model.towingRatings.gvwrLbs,
            towCapacityLbs: spec?.towCapacityLbs ?? model.towingRatings.towCapacityLbs,
            heightFeet: height,
            towing: (draft.limits["trailer"] ?? 0) > 0, trailerWeightLbs: 0)
    }

    /// The steepest road the slider shows, in degrees.
    var grade: Double { draft.limits["grade"] ?? advisedGrade }

    /// Up to nine tenths of the maker's advice is green, up to the advice is
    /// yellow, past it is red.
    var gradeMarks: [Mark] {
        let advised = advisedGrade
        return [
            .init(value: (advised * 0.9 * 2).rounded(.down) / 2, tone: .green),
            .init(value: (advised * 2).rounded(.down) / 2, tone: .yellow),
            .init(value: WalkthroughVehiclePage.steepestDegrees, tone: .red),
        ]
    }

    var gradeTone: Mark.Tone? { WalkthroughMarkSlider.tone(of: grade, marks: gradeMarks) }
}
