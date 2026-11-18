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

/// How much each ZIP's season score moved from year to year over the last
/// five years of records (owner, 2026-11-17). Only the spread is shipped,
/// not the years. The file is mapped, never copied; the reading is Rust's.
enum YearSpread {
    /// One byte stands in for a missing table: an empty buffer must never
    /// cross, and Rust finds that one byte does not read.
    static let table: Data = {
        if let url = Bundle.main.url(forResource: "history_spread", withExtension: "bin"),
            let data = try? Data(contentsOf: url, options: .alwaysMapped), !data.isEmpty
        {
            return data
        }
        FlowsDiag.log(.warn, "risk", "five-year spread table unavailable; the season's own spread is used")
        return Data([0])
    }()

    /// The year-to-year spread, 0...0.5; nil when the table keeps no such
    /// ZIP or family.
    static func sigma(zip: String, family: String, week: Int) -> Double? {
        guard !zip.isEmpty, !family.isEmpty else { return nil }
        let s = table.lentBytes { flows_risk_year_sigma($0, zip, family, Int64(week)) }
        return s >= 0 ? s : nil
    }
}

/// How much a place's risk score moves around, as the card shows it.
///
/// It starts from the last five years of records (`YearSpread`); each day's
/// reading this device takes of the place (`RiskRecords`) is one more
/// example for its season. The math is Rust's (flows-core, risk_spread.rs
/// and records.rs).
enum RiskSpread {
    /// The records' spread for this season, 0...0.5; nil without the ZIP.
    static func seasonal(weekly: [Double], week: Int) -> Double? {
        guard !weekly.isEmpty else { return nil }
        return weekly.lent { flows_risk_seasonal_sigma($0, Int64(week)) }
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

/// The records file on this device: two lookup tables per ZIP (owner,
/// 2026-11-17).
///
/// Table one is the history, summed: a count, a mean and a scatter for each
/// ZIP, season and hazard family, started from the last five years so one
/// new day cannot swing it. Table two is the last thirty days, a slot a day;
/// the day that turns thirty-one drops off into table one. The file is made
/// once at its full size and never grows: only numbers change.
///
/// Rust owns the file and the math (flows-core, records.rs); each read or
/// write touches a few bytes at an offset worked out from the ZIP's row.
/// The numbers are weather by ZIP, not the person: "Erase everything FLOWS
/// has learned" leaves them (owner, 2026-11-17).
final class RiskRecords: Sendable {
    static let shared = RiskRecords()

    /// Nil when the file could not be made: the five years alone answer.
    private let file: RustShared<FlowsRecords>?
    private let seed: Data

    /// `seed` is the five-year table the file starts from; tests pass a
    /// small one.
    init(directory: URL? = nil, seed: Data = YearSpread.table) {
        let dir =
            directory
            ?? (try? FileManager.default.url(
                for: .applicationSupportDirectory, in: .userDomainMask,
                appropriateFor: nil, create: true))
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        self.seed = seed.isEmpty ? Data([0]) : seed
        let path = dir.appendingPathComponent("flows_records.bin").path
        let opened = self.seed.lentBytes { flows_records_open(path, $0) }
        file = opened.map { RustShared($0) }
        if opened == nil {
            FlowsDiag.log(.warn, "risk", "records file unavailable; the five-year spread is used as it is")
        }
        // The store this file replaced kept readings by the hour in a sealed
        // list. It is not read any more; take it off the device.
        let old = dir.appendingPathComponent("flows_risk_spread.json")
        if FileManager.default.fileExists(atPath: old.path) {
            SecureBehaviorStore.persistQueue.async { SecureBehaviorStore.shred(old) }
        }
    }

    /// Whole days since 1970 on the world clock, so the count never steps
    /// back when the driver crosses a time zone.
    static func day(_ now: Date) -> Int {
        Int((now.timeIntervalSince1970 / 86_400).rounded(.down))
    }

    /// Files one reading of a family's score (0...1) for a ZIP under today.
    /// The day keeps its highest reading. False when it was not kept: a ZIP
    /// or family the records do not hold, a score that is not one, a clock
    /// set back.
    @discardableResult
    func note(zip: String, family: String, score: Double, now: Date = Date()) -> Bool {
        guard let file, !zip.isEmpty, !family.isEmpty, score.isFinite else { return false }
        return seed.lentBytes { file.handle.note($0, zip, family, Int64(Self.day(now)), score) }
    }

    /// The spread of a family's score for a ZIP in this season, 0...0.5:
    /// the five years, the days folded in since, and the last thirty days.
    /// Nil when the records hold no such ZIP or family.
    func sigma(zip: String, family: String, now: Date = Date()) -> Double? {
        guard let file, !zip.isEmpty, !family.isEmpty else { return nil }
        let s = seed.lentBytes { file.handle.sigma($0, zip, family, Int64(Self.day(now))) }
        return s >= 0 ? s : nil
    }

    /// How many day readings the file has taken.
    var readings: Int {
        guard let file else { return 0 }
        return max(0, Int(file.handle.readings()))
    }
}
