// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import FlowsBridge
import Foundation
import os

/// The 20-year climatology, kept after launch so a risk card can ask how
/// much a ZIP's score moves through the season (owner, 2026-11-17: the card
/// shows "47% | σ2%"). The table is built once in Rust and only read after
/// that, which is what `RustShared` promises.
final class ClimateYear: Sendable {
    private let shared: RustShared<FlowsHarmonicTable>
    let families: [String]

    init(_ table: HarmonicClimatology) {
        shared = RustShared(table.handle)
        families = table.families
    }

    /// The ZIP's score for one hazard family in each of the 52 weeks; nil
    /// when the table has no such ZIP or family.
    func weekly(zip: String, family: String) -> [Double]? {
        guard !zip.isEmpty, let fi = families.firstIndex(of: family) else { return nil }
        let zi = shared.handle.zip_index(zip)
        guard zi >= 0 else { return nil }
        let scores = (0..<52).map { week -> Double in
            let t = flows_climate_week_trig(Int64(week))
            return shared.handle.score_row(Int64(zi), Int64(fi), t.cos_t, t.sin_t, t.cos_2t, t.sin_2t)
        }
        return scores.contains(where: \.isNaN) ? nil : scores
    }
}

/// How much a place's risk score moves around, as the card shows it.
///
/// The default is the records: the standard deviation of the ZIP's weekly
/// climatology scores over the weeks around now. Each reading this device
/// takes of the place (`RiskSpreadMemory`) is one more example for its
/// season and time of day. The math is Rust's (flows-core, risk_spread.rs).
enum RiskSpread {
    /// The records' spread for this season, 0...0.5; nil without the ZIP.
    static func seasonal(weekly: [Double], week: Int) -> Double? {
        guard !weekly.isEmpty else { return nil }
        return weekly.lent { flows_risk_seasonal_sigma($0, Int64(week)) }
    }

    /// The records' spread blended with the readings in a bucket's sums.
    static func blended(sigma0: Double, stat: [Double]) -> Double {
        guard !stat.isEmpty else { return sigma0 }
        return stat.lent { flows_risk_blended_sigma(sigma0, $0) }
    }

    /// The bucket a reading at this week and hour is filed under (0...15).
    static func bucket(week: Int, hour: Int) -> Int {
        Int(flows_risk_spread_bucket(Int64(week), Int64(hour)))
    }

    /// The records' family that stands in for a hazard they do not keep by
    /// name (rain borrows the rain-driven flood family); nil for none.
    static func standInFamily(kindName: String) -> String? {
        guard !kindName.isEmpty else { return nil }
        let family = flows_risk_stand_in_family(kindName).text
        return family == "-" || family.isEmpty ? nil : family
    }

    /// The badge on the risk card: "47% | σ2%", or "47%" when the spread is
    /// not known. A spread that rounds to nothing shows as "σ<1%": it is
    /// small, not absent.
    static func badge(score: Double, sigma: Double?) -> String {
        let percent = "\((score * 100).fixed(0))%"
        guard let sigma, sigma.isFinite else { return percent }
        let points = (sigma * 100).rounded()
        return points < 1 ? "\(percent) | σ<1%" : "\(percent) | σ\(points.fixed(0))%"
    }

    /// The badge as a screen reader says it: no bar and no Greek letter.
    static func spoken(score: Double, sigma: Double?) -> String {
        let percent = "Risk \((score * 100).fixed(0)) percent"
        guard let sigma, sigma.isFinite else { return percent }
        let points = max(1, (sigma * 100).rounded())
        return "\(percent), usually within \(points.fixed(0)) \(points == 1 ? "point" : "points") of that"
    }
}

/// The readings this device has taken of each ZIP's risk, by hazard family,
/// season and part of the day: a count, a sum and a sum of squares each.
///
/// Which ZIPs a device read says where it has been and looked, so this is a
/// behaviour store: sealed by `SecureBehaviorStore`, and erased by "Erase
/// everything FLOWS has learned" (AppModel.eraseEverythingLearned).
final class RiskSpreadMemory: Sendable {
    static let shared = RiskSpreadMemory()

    private struct Stat: Codable, Equatable, Sendable {
        var sums: [Double]
        /// The hour (since 1970) of the last reading: one an hour counts.
        var hour: Int
    }
    private struct Stored: Codable, Equatable, Sendable {
        var stats: [String: Stat] = [:]
    }

    /// The most buckets kept; the ones read longest ago go first.
    static let maxBuckets = 4_000

    private let stored: OSAllocatedUnfairLock<Stored>
    private let url: URL

    init(directory: URL? = nil) {
        let dir =
            directory
            ?? (try? FileManager.default.url(
                for: .applicationSupportDirectory, in: .userDomainMask,
                appropriateFor: nil, create: true))
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        url = dir.appendingPathComponent("flows_risk_spread.json")
        stored = OSAllocatedUnfairLock(
            initialState: SecureBehaviorStore.load(Stored.self, from: url) ?? Stored())
    }

    private static func key(zip: String, family: String, bucket: Int) -> String {
        "\(zip)|\(family)|\(bucket)"
    }

    /// The sums for a ZIP, family and bucket: `[count, sum, sum of squares]`.
    func sums(zip: String, family: String, bucket: Int) -> [Double] {
        stored.withLock { $0.stats[Self.key(zip: zip, family: family, bucket: bucket)]?.sums }
            ?? [0, 0, 0]
    }

    /// How many buckets hold readings.
    var bucketCount: Int { stored.withLock { $0.stats.count } }

    /// One reading of a ZIP's score (0...1). At most one an hour counts for
    /// a bucket, so a map left open does not count the same weather again
    /// and again.
    func record(zip: String, family: String, bucket: Int, score: Double, now: Date = Date()) {
        guard !zip.isEmpty, !family.isEmpty, score.isFinite, (0...1).contains(score) else { return }
        let hour = Int(now.timeIntervalSince1970 / 3_600)
        let key = Self.key(zip: zip, family: family, bucket: bucket)
        let changed: Stored? = stored.withLock { stored in
            let old = stored.stats[key]
            if let old, old.hour == hour { return nil }
            let before = old?.sums ?? [0, 0, 0]
            let sums = Array(before.lent { flows_risk_spread_learn($0, score) })
            stored.stats[key] = Stat(sums: sums, hour: hour)
            if stored.stats.count > Self.maxBuckets {
                let keep = stored.stats.sorted { $0.value.hour > $1.value.hour }
                    .prefix(Self.maxBuckets * 3 / 4)
                stored.stats = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) })
            }
            return stored
        }
        guard let snapshot = changed else { return }
        let url = self.url
        SecureBehaviorStore.persistQueue.async { SecureBehaviorStore.save(snapshot, to: url) }
    }

    /// "Erase everything FLOWS has learned".
    func erase() {
        stored.withLock { $0 = Stored() }
        // On the save queue, so a save already waiting cannot put the file
        // back after the erase.
        let url = self.url
        SecureBehaviorStore.persistQueue.sync { SecureBehaviorStore.shred(url) }
    }
}
