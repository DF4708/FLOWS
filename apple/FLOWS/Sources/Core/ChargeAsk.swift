// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import FlowsBridge
import Foundation

/// "Did you charge?" (D2). An electric car that sat at Home for a long time
/// and whose charge FLOWS cannot read is asked once per departure. The rules
/// are in rust/flows-core/src/charge_ask.rs.
enum ChargeAsk {
    /// Meters around Home that count as "at Home".
    static let homeRadiusMeters = 150.0

    static func shouldAsk(
        isElectric: Bool, chargeReadable: Bool, homeDwellSeconds: Double, alreadyAsked: Bool
    ) -> Bool {
        flows_charge_should_ask(isElectric, chargeReadable, homeDwellSeconds, alreadyAsked)
    }

    /// Seconds at Home; 0 unless the car arrived at Home and is there now.
    static func dwell(arrivedHomeAt: Date?, now: Date, atHomeNow: Bool) -> Double {
        flows_charge_dwell(
            arrivedHomeAt?.timeIntervalSince1970 ?? .nan, now.timeIntervalSince1970, atHomeNow)
    }

    /// The charge level after a "Yes": at least 80 percent, never lower than
    /// what was already believed. `current` is nil when nothing is known.
    static func levelAfterYes(current: Double?) -> Double {
        flows_charge_level_after_yes(current ?? .nan)
    }
}

/// When the car came to rest at Home, and whether this departure was asked.
/// Sealed on disk with the other behaviour stores; erased with them.
@MainActor
final class ChargeAskStore {
    static let shared = ChargeAskStore()

    private struct Saved: Codable {
        var arrivedHomeAt: Double?
        var askedForArrival: Double?
        /// Where the stay is when it is not Home, and whether a business or
        /// point of interest was found there (nil: not known yet).
        var stayLat: Double?
        var stayLon: Double?
        var stayHasPOI: Bool?
    }

    private let url: URL
    private var saved = Saved()

    init(directory: URL? = nil) {
        let dir =
            directory
            ?? (try? FileManager.default.url(
                for: .applicationSupportDirectory, in: .userDomainMask,
                appropriateFor: nil, create: true))
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        url = dir.appendingPathComponent("flows_charge_ask.json")
        if let back = SecureBehaviorStore.load(Saved.self, from: url) { saved = back }
    }

    var arrivedHomeAt: Date? {
        saved.arrivedHomeAt.map { Date(timeIntervalSince1970: $0) }
    }

    /// The car came to rest at Home. A second call for the same stay keeps
    /// the first time.
    func arrivedHome(at date: Date) {
        guard saved.arrivedHomeAt == nil else { return }
        saved.arrivedHomeAt = date.timeIntervalSince1970
        saved.askedForArrival = nil
        persist()
    }

    /// The car came to rest somewhere that is not Home. Whether a business or
    /// point of interest is there is filled in by `setStayHasPOI`; until then
    /// the stay counts (failing toward asking is fine).
    func arrivedElsewhere(at date: Date, latitude: Double, longitude: Double) {
        guard saved.arrivedHomeAt == nil else { return }
        saved.arrivedHomeAt = date.timeIntervalSince1970
        saved.askedForArrival = nil
        saved.stayLat = latitude
        saved.stayLon = longitude
        saved.stayHasPOI = nil
        persist()
    }

    func setStayHasPOI(_ has: Bool) {
        guard saved.stayLat != nil else { return }
        saved.stayHasPOI = has
        persist()
    }

    /// The stay place when it is not Home.
    var stayCoordinate: (latitude: Double, longitude: Double)? {
        guard let la = saved.stayLat, let lo = saved.stayLon else { return nil }
        return (la, lo)
    }

    /// A Home stay always counts; another place counts when no business or
    /// point of interest was found at it (or that is not known).
    var stayCounts: Bool { saved.stayLat == nil || saved.stayHasPOI != true }

    /// The car left Home; the next stay starts fresh.
    func leftHome() {
        guard saved.arrivedHomeAt != nil else { return }
        saved = Saved()
        persist()
    }

    /// Whether this stay has been asked about already.
    var asked: Bool {
        saved.askedForArrival != nil && saved.askedForArrival == saved.arrivedHomeAt
    }

    func markAsked() {
        saved.askedForArrival = saved.arrivedHomeAt
        persist()
    }

    /// "Erase everything FLOWS has learned".
    func erase() {
        saved = Saved()
        SecureBehaviorStore.shred(url)
    }

    private func persist() {
        SecureBehaviorStore.save(saved, to: url)
    }
}
