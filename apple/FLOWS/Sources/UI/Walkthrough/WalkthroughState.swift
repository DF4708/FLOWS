// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import Foundation

/// Which music the traveler picked in the walkthrough. "none" is an answer
/// too: it means "I will not use music here".
enum WalkthroughMusic: String, Equatable, Sendable {
    case radio, appleMusic, spotify, none
}

/// A favourite place typed in the walkthrough (Home, Office, Secret hideout).
struct WalkthroughPlace: Equatable, Sendable {
    var name: String
    /// A `FavoriteAddress.Symbol` raw value.
    var symbolRaw: String
    var latitude: Double
    var longitude: Double
}

/// What the walkthrough has heard so far. A value type: Back never clears
/// it, and every later step keeps its answer. The walkthrough hands it to
/// the app once, at Finish.
struct WalkthroughDraft: Equatable, Sendable {
    /// `nil` until the traveler answers.
    var terms: Bool?
    var truckerMode = false
    var voiceTurnByTurn = true
    var music: WalkthroughMusic?
    /// Settings switches by their preference key. Every one starts Yes.
    var switches: [String: Bool] = [:]
    var make = ""
    var model = ""
    var fuelType = ""
    var vehicleShapeRaw: String?
    var vehicleColourRaw: String?
    var limits: [String: Double] = [:]
    var tireSensorBluetooth = false
    var vehicleZoom = false
    /// By trip-needs id.
    var tripNeeds: [String: Double] = [:]
    var emergencyContact = ""
    var textScale = 1.0
    var favourites: [WalkthroughPlace] = []
    /// 3D terrain and Police and fire calls start on; the screen light follows
    /// the sun (`nil`), else always light (`false`) or always dark (`true`).
    var show3D = true
    var policeFire = true
    var screenLight: Bool?
}

/// The pages of the walkthrough, in order.
enum WalkthroughPage: Int, CaseIterable, Sendable {
    case welcome, settings, vehicle, personal

    /// How many steps the page has. Welcome and settings are one step each;
    /// the vehicle page asks eight questions one at a time and the personal
    /// page four.
    var stepCount: Int {
        switch self {
        case .welcome, .settings: 1
        case .vehicle: 8
        case .personal: 4
        }
    }
}

/// The eight vehicle questions, in the order they are asked.
enum VehicleStep: Int, CaseIterable, Sendable {
    case makeAndModel, fuel, icon, limits, tireSensor, zoom, smartcar, tripNeeds
}

/// The four personal questions, in the order they are asked.
enum PersonalStep: Int, CaseIterable, Sendable {
    case contact, textSize, places, keys
}

/// The walkthrough's pure state machine: where the traveler is, and what
/// they have answered. No view code, so it can be tested alone.
struct WalkthroughState: Equatable, Sendable {
    /// What a press of Forward did.
    enum Outcome: Equatable, Sendable {
        case moved
        /// The last step was passed: the app should apply the draft.
        case finished
        /// A required answer is missing.
        case blocked
    }

    private(set) var page: WalkthroughPage = .welcome
    private(set) var step = 0
    var draft = WalkthroughDraft()

    init(draft: WalkthroughDraft = WalkthroughDraft()) {
        self.draft = draft
    }

    /// The step's position from the very first step, for a progress dot row.
    var position: Int {
        WalkthroughPage.allCases.prefix(page.rawValue).reduce(0) { $0 + $1.stepCount } + step
    }

    static var totalSteps: Int {
        WalkthroughPage.allCases.reduce(0) { $0 + $1.stepCount }
    }

    var isFirstStep: Bool { page == .welcome && step == 0 }

    var isLastStep: Bool { page == .personal && step == page.stepCount - 1 }

    var vehicleStep: VehicleStep? {
        page == .vehicle ? VehicleStep(rawValue: step) : nil
    }

    var personalStep: PersonalStep? {
        page == .personal ? PersonalStep(rawValue: step) : nil
    }

    /// Forward is allowed when the current step's required answers exist.
    /// The settings page needs the terms answered Yes and a music answer
    /// (the other switches start Yes). Every vehicle and personal question
    /// can be skipped, so they always advance.
    var canAdvance: Bool {
        switch page {
        case .welcome, .vehicle, .personal: true
        case .settings: draft.terms == true && draft.music != nil
        }
    }

    /// Forward: the next step, the next page, or Finish.
    mutating func forward() -> Outcome {
        guard canAdvance else { return .blocked }
        if step + 1 < page.stepCount {
            step += 1
            return .moved
        }
        guard let next = WalkthroughPage(rawValue: page.rawValue + 1) else {
            return .finished
        }
        page = next
        step = 0
        return .moved
    }

    /// Back: the previous step. At the first step of a page it goes to the
    /// last step of the page before. It never clears an answer. Returns
    /// `false` on the very first step, where there is nothing behind.
    @discardableResult
    mutating func back() -> Bool {
        if step > 0 {
            step -= 1
            return true
        }
        guard let previous = WalkthroughPage(rawValue: page.rawValue - 1) else {
            return false
        }
        page = previous
        step = previous.stepCount - 1
        return true
    }
}
