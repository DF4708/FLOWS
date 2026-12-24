// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import Foundation

/// The rest clock's counters that outlive a relaunch (D4): miles since the
/// last break, when the day's window opened, and time on the road. Sealed on
/// disk with the other behaviour stores; erased with them.
@MainActor
final class DriveClockStore {
    static let shared = DriveClockStore()

    private struct Saved: Codable {
        var windowOpenedAt: Double?
        var lastFixAt: Double?
        var milesSinceBreak: Double = 0
        var onRoadSeconds: Double = 0
    }

    private let url: URL
    private var saved = Saved()
    private var lastWrite = Date.distantPast

    init(directory: URL? = nil) {
        let dir =
            directory
            ?? (try? FileManager.default.url(
                for: .applicationSupportDirectory, in: .userDomainMask,
                appropriateFor: nil, create: true))
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        url = dir.appendingPathComponent("flows_drive_clock.json")
        if let back = SecureBehaviorStore.load(Saved.self, from: url) { saved = back }
    }

    var milesSinceBreak: Double { saved.milesSinceBreak }
    var onRoadSeconds: Double { saved.onRoadSeconds }

    /// Seconds since the day's window opened (0 before any driving).
    func windowAge(now: Date) -> Double {
        saved.windowOpenedAt.map { max(0, now.timeIntervalSince1970 - $0) } ?? 0
    }

    /// One fix. `moving` is true while the car rolls; `breakTaken` and
    /// `offDuty` say a long enough stop just ended (30 minutes, ten hours).
    func record(
        now: Date, meters: Double, moving: Bool, breakTaken: Bool, offDuty: Bool
    ) {
        let t = now.timeIntervalSince1970
        let dt = saved.lastFixAt.map { min(max(t - $0, 0), 30) } ?? 0
        // A long silence is a rest of its own.
        let gap = saved.lastFixAt.map { t - $0 } ?? 0
        if gap >= 30 * 60 || breakTaken { saved.milesSinceBreak = 0 }
        if gap >= 10 * 3600 || offDuty {
            saved.windowOpenedAt = nil
            saved.onRoadSeconds = 0
        }
        saved.lastFixAt = t
        if moving {
            if saved.windowOpenedAt == nil { saved.windowOpenedAt = t }
            saved.onRoadSeconds += dt
            saved.milesSinceBreak += max(meters, 0) / 1609.344
        }
        if now.timeIntervalSince(lastWrite) >= 60 {
            lastWrite = now
            persist()
        }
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
