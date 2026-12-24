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
    /// The address as typed. A place no lookup matched keeps these words
    /// and a zero point.
    var address: String?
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
    var emergencyPhone = ""
    var emergencyAddress = ""
    var textScale = 1.0
    var favourites: [WalkthroughPlace] = []
    /// 3D terrain and Police and fire calls start on; the screen light follows
    /// the sun (`nil`), else always light (`false`) or always dark (`true`).
    var show3D = true
    var policeFire = true
    var screenLight: Bool?
    /// The last question (owner, 2026-11-14): show the tutorial after Finish.
    var takeTutorial = false
}

/// The pages of the walkthrough, in order (owner, 2026-11-14): a moving
/// page about FLOWS first, then the coast drive with the first three
/// questions, the beach with the settings, the garage and the bedroom.
enum WalkthroughPage: Int, CaseIterable, Sendable {
    case welcome, coast, settings, vehicle, personal
}

/// The vehicle questions, in the order they are asked. Height and the
/// steepest road are two questions.
enum VehicleStep: Int, CaseIterable, Sendable {
    case makeAndModel, fuel, icon, height, steepness, tireSensor, zoom, smartcar, tripNeeds
}

/// The personal questions, in the order they are asked. The state can leave
/// the keys question out; "Take a tutorial?" is always the last question.
enum PersonalStep: Int, CaseIterable, Sendable {
    case contact, textSize, places, keys, tutorial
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

    /// How many switch rows the settings page has after the music question,
    /// and how many of them fit the question window at once. The screen
    /// sets both; the rows are then asked in sets that fit, so the window
    /// never scrolls.
    private(set) var settingsRowCount = 9
    private(set) var rowsPerSet = 5

    /// Whether the keys question is asked at all. A key already stored on
    /// this device has nothing to ask (owner, 2026-11-14), so with every key
    /// stored the bedroom goes from the favourite places to the tutorial question.
    private(set) var asksKeys = true

    /// The screen says whether any key is still missing.
    mutating func ask(keys: Bool) {
        asksKeys = keys
        if page == .personal { step = min(step, stepCount(.personal) - 1) }
    }

    /// The settings rows fall in this many sets.
    var settingsSets: Int {
        max(1, (settingsRowCount + rowsPerSet - 1) / rowsPerSet)
    }

    /// The screen measured again: keep the traveler on a set that exists.
    mutating func fit(settingsRows: Int, perSet: Int) {
        settingsRowCount = max(1, settingsRows)
        rowsPerSet = max(1, perSet)
        if page == .settings { step = min(step, stepCount(.settings) - 1) }
    }

    /// How many steps a page has. The welcome and coast pages are one step
    /// each; the settings page asks about music first and then its rows in
    /// sets; the garage and the bedroom ask one question at a time.
    func stepCount(_ page: WalkthroughPage) -> Int {
        switch page {
        case .welcome, .coast: 1
        case .settings: 1 + settingsSets
        case .vehicle: VehicleStep.allCases.count
        case .personal: PersonalStep.allCases.count - (asksKeys ? 0 : 1)
        }
    }

    /// The settings rows (by index) on show at this step: none on the music
    /// step, then even sets.
    var settingsRows: Range<Int> {
        guard page == .settings, step >= 1 else { return 0..<0 }
        let set = step - 1
        let sets = settingsSets
        return (set * settingsRowCount / sets)..<((set + 1) * settingsRowCount / sets)
    }

    init(draft: WalkthroughDraft = WalkthroughDraft()) {
        self.draft = draft
    }

    /// The step's position from the very first step, for a progress dot row.
    var position: Int {
        WalkthroughPage.allCases.prefix(page.rawValue).reduce(0) { $0 + stepCount($1) } + step
    }

    var totalSteps: Int {
        WalkthroughPage.allCases.reduce(0) { $0 + stepCount($1) }
    }

    var isFirstStep: Bool { page == .welcome && step == 0 }

    var isLastStep: Bool { page == .personal && step == stepCount(page) - 1 }

    var vehicleStep: VehicleStep? {
        page == .vehicle ? VehicleStep(rawValue: step) : nil
    }

    var personalStep: PersonalStep? {
        guard page == .personal else { return nil }
        // With the keys question left out, the steps after it move up one.
        let skip = !asksKeys && step >= PersonalStep.keys.rawValue
        return PersonalStep(rawValue: step + (skip ? 1 : 0))
    }

    /// What this step still needs before Next, in plain words; empty when
    /// nothing is missing. The terms need a Yes and the music question needs
    /// an answer; every other question has a starting answer or can be
    /// skipped.
    var missing: [String] {
        switch page {
        case .coast:
            switch draft.terms {
            case true?: return []
            case false?: return ["FLOWS needs a Yes to the terms to start."]
            case nil: return ["Please answer the terms question."]
            }
        case .settings where step == 0:
            return draft.music == nil ? ["Please answer the music question."] : []
        case .welcome, .settings, .vehicle, .personal:
            return []
        }
    }

    /// Forward is allowed when nothing is missing on this step.
    var canAdvance: Bool { missing.isEmpty }

    /// Forward: the next step, the next page, or Finish.
    mutating func forward() -> Outcome {
        guard canAdvance else { return .blocked }
        if step + 1 < stepCount(page) {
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
        step = stepCount(previous) - 1
        return true
    }
}
