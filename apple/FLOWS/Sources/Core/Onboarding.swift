// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import Foundation

/// The music service picked in the walkthrough.
enum MusicChoice: String, Codable, Sendable {
    case radio, appleMusic, spotify
}

/// A favourite place typed in the walkthrough ("Home", "Office", ...).
struct FavouritePlace: Codable, Equatable, Sendable {
    var name: String
    /// A `FavoriteAddress.Symbol` raw value.
    var symbolRaw: String
    var latitude: Double
    var longitude: Double
    /// The address as typed; a place no lookup matched has only this.
    var address: String?
}

/// Everything the first-run walkthrough asks. No key or secret goes in here:
/// those go only through `LinkSetup.test`.
struct OnboardingAnswers: Codable, Sendable {
    var termsAccepted = false
    var truckerMode = false
    var voiceTurnByTurn = true
    var music: MusicChoice?
    /// Settings switches by their preference key.
    var switches: [String: Bool] = [:]
    var make = ""
    var model = ""
    var fuelType = ""
    var vehicleShapeRaw: String?
    var vehicleColourRaw: String?
    var limits: [String: Double] = [:]
    var tireSensorBluetooth = false
    var vehicleZoom = false
    /// By `TripNeedsDefaults` id.
    var tripNeeds: [String: Double] = [:]
    var emergencyContact = ""
    var textScale = 1.0
    var favourites: [FavouritePlace] = []
}

typealias WalkthroughAnswers = OnboardingAnswers

/// One trip-needs slider's starting point.
struct TripNeedDefault: Equatable, Sendable {
    let id: String
    let label: String
    let value: Double
    let unit: String
    let min: Double
    let max: Double
    /// Official break figures, in the slider's unit: at or under `advised`
    /// is what safety agencies advise, past `limit` is over a legal driving
    /// limit. `nil` where no official source gives a number.
    var advised: Double? = nil
    var limit: Double? = nil
}

/// The starting values of the trip-needs sliders. Settings uses the same
/// numbers, so the walkthrough and Settings always agree.
enum TripNeedsDefaults {
    static let restMinutes = 120.0
    static let foodMinutes = 210.0

    /// A break about every two hours is the advice of the drowsy-driving tip
    /// sheet in the CDC and NIOSH collection (Washington L&I, 2020), of state
    /// driver manuals, and of the UK Highway Code (rule 91).
    static let restAdvisedMinutes = 120.0
    /// EU law (Regulation 561/2006, article 7) stops a professional driver
    /// after four and a half hours at the wheel. US truck law (49 CFR 395.3)
    /// allows eight, which no rest slider should offer.
    static let restLimitMinutes = 270.0
    static let restMaxMinutes = 300.0

    /// Food has no line: no agency gives an interval. FMCSA only says not to
    /// skip meals or eat at odd times.
    static let all: [TripNeedDefault] = [
        TripNeedDefault(
            id: "rest", label: "Rest every", value: restMinutes, unit: "minutes", min: 60,
            max: restMaxMinutes,
            advised: restAdvisedMinutes, limit: restLimitMinutes),
        TripNeedDefault(id: "food", label: "Food every", value: foodMinutes, unit: "minutes", min: 90, max: 360),
    ]
}

/// The first-run walkthrough's memory. Whether it was seen, and the terms
/// answer, are settings, not learned behaviour: "erase" leaves them (the
/// terms record must survive it).
enum Onboarding {
    private static let seenKey = "flows.onboarding.seen"
    private static let termsKey = "flows.onboarding.termsAcceptedAt"
    private static let answersFile = "flows_onboarding.json"

    static var seen: Bool { UserDefaults.standard.bool(forKey: seenKey) }

    static func markSeen() { UserDefaults.standard.set(true, forKey: seenKey) }

    /// Redo: the walkthrough shows again. Saved answers stay, so it starts
    /// from them.
    static func reset() { UserDefaults.standard.set(false, forKey: seenKey) }

    /// When the terms were accepted, if they were.
    static var termsAcceptedAt: Date? {
        (UserDefaults.standard.object(forKey: termsKey) as? Double).map {
            Date(timeIntervalSince1970: $0)
        }
    }

    /// The answers saved by the last walkthrough (without the personal
    /// ones, which live in their own stores), or empty answers.
    static var saved: OnboardingAnswers {
        SecureBehaviorStore.load(OnboardingAnswers.self, from: answersURL) ?? OnboardingAnswers()
    }

    private static var answersURL: URL {
        let dir =
            (try? FileManager.default.url(
                for: .applicationSupportDirectory, in: .userDomainMask,
                appropriateFor: nil, create: true))
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return dir.appendingPathComponent(answersFile)
    }

    /// Store the answers and write each one that duplicates a Settings
    /// value to that Settings value. The terms date is stamped once.
    @MainActor
    static func apply(_ answers: OnboardingAnswers) {
        if answers.termsAccepted, termsAcceptedAt == nil {
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: termsKey)
        }
        // The emergency contact and the favourites are kept in their own
        // stores, not in the copy of the answers.
        var kept = answers
        kept.emergencyContact = ""
        kept.favourites = []
        SecureBehaviorStore.save(kept, to: answersURL)

        for (key, on) in answers.switches {
            UserDefaults.standard.set(on, forKey: key)
        }
        guard let model = AppModel.shared else { return }
        // The model reads these keys once, at launch: set each matching
        // property too, so the screens change at once. A key the model does
        // not own stays in the preferences only.
        for (key, on) in answers.switches {
            switch key {
            case "flows.notifyImminent": model.notifyImminent = on
            case "flows.notifyEscalation": model.notifyEscalation = on
            case "flows.notifyTraffic": model.notifyTraffic = on
            case "flows.notifyFuel": model.notifyFuel = on
            case "flows.radioAutoSwitch": model.radioAutoSwitch = on
            case "flows.refuelCheckIns": model.refuelCheckInsEnabled = on
            case "flows.mealTimingOn": model.mealTimingOn = on
            case "flows.tripNeedsEnabled": model.tripNeedsEnabled = on
            default: break
            }
        }
        model.truckerUI = answers.truckerMode
        model.speakTurns = answers.voiceTurnByTurn
        if let music = answers.music {
            switch music {
            case .radio: model.musicProvider = .radio
            case .appleMusic: model.musicProvider = .appleMusic
            case .spotify: model.musicProvider = .spotify
            }
        }
        if let rest = answers.tripNeeds["rest"] { model.tripRestMinutes = rest }
        if let food = answers.tripNeeds["food"] { model.tripFoodMinutes = food }
        let contact = answers.emergencyContact.trimmingCharacters(in: .whitespacesAndNewlines)
        if !contact.isEmpty { model.emergencyContactName = contact }
        for place in answers.favourites {
            let symbol = FavoriteAddress.Symbol(rawValue: place.symbolRaw) ?? .other
            model.favorites.add(
                FavoriteAddress(
                    name: place.name, symbol: symbol,
                    latitude: place.latitude, longitude: place.longitude, address: place.address))
        }
    }

    /// The terms, in plain words.
    static let termsText =
        """
        FLOWS helps you plan and drive a trip. It is a helper, not a boss. You are the driver, \
        and you decide what is safe.

        Look at the road, not the screen. Do not use FLOWS in a way that takes your eyes off the road.

        FLOWS can be wrong. Roads change, and so do the weather and the traffic. Gas, food, \
        parking and rest stops can be closed or full. Check before you count on them.

        Your trips, places and habits stay on your phone. FLOWS does not sell them. \
        You can erase what FLOWS has learned at any time in Settings.

        FLOWS asks before it uses your location, your microphone or the other things on your phone. \
        You can say no and still use most of FLOWS.

        Who owns FLOWS. FLOWS belongs to David B. Foster. Its code, pictures, sounds and words are \
        protected by United States copyright law (Title 17 of the U.S. Code). The name FLOWS and \
        its logo are protected by United States trademark law (the Lanham Act, Title 15 of the \
        U.S. Code). Inventions in FLOWS are protected by United States patent law (Title 35 of \
        the U.S. Code) wherever a patent is applied for or granted.

        What you may do. You may use FLOWS for your own trips. You may not copy it, sell it, \
        change it, take it apart to see how it works, or use its name or logo as your own, \
        unless David B. Foster says yes in writing. Every right not given to you here stays \
        with the owner.

        Map data, alerts and brand names that come from others belong to their owners.

        These terms follow the laws of the United States of America. \
        If you keep using FLOWS, you are saying yes to these words.
        """
}
