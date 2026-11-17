// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import Foundation

/// One federal campground or visitor center from the Recreation Information
/// Database (RIDB, ridb.recreation.gov). The data is offered as it is; FLOWS
/// is not endorsed by the US Government.
struct FederalRecreationPlace: Sendable, Equatable {
    let name: String
    let latitude: Double
    let longitude: Double
    /// A campground; false is a visitor center.
    let isCampground: Bool
    /// A campsite here lists showers (campgrounds only).
    let showers: Bool
}

/// The table `federal_recreation.tsv`, read once from the bundle. A missing
/// or damaged file gives no rows and is logged; the map still answers.
/// Built by rust/flows-train/src/bin/recreation-table.rs.
enum FederalRecreation {
    static let places: [FederalRecreationPlace] = load()

    /// The rows inside a box (degrees).
    static func within(
        minLatitude: Double, maxLatitude: Double, minLongitude: Double, maxLongitude: Double
    ) -> [FederalRecreationPlace] {
        places.filter {
            $0.latitude >= minLatitude && $0.latitude <= maxLatitude
                && $0.longitude >= minLongitude && $0.longitude <= maxLongitude
        }
    }

    private static func load() -> [FederalRecreationPlace] {
        guard let url = Bundle.main.url(forResource: "federal_recreation", withExtension: "tsv"),
            let text = try? String(contentsOf: url, encoding: .utf8)
        else {
            FlowsDiag.log(.warn, "e1", "federal recreation table unavailable")
            return []
        }
        return parse(text)
    }

    /// The table's lines as rows; a line that does not read is skipped.
    static func parse(_ text: String) -> [FederalRecreationPlace] {
        var rows: [FederalRecreationPlace] = []
        for line in text.split(separator: "\n") where !line.hasPrefix("#") {
            let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard f.count >= 5, f[0] == "C" || f[0] == "V", !f[4].isEmpty,
                let lat = Double(f[2]), let lon = Double(f[3]),
                lat.isFinite, lon.isFinite, abs(lat) <= 90, abs(lon) <= 180
            else { continue }
            let camp = f[0] == "C"
            rows.append(
                FederalRecreationPlace(
                    name: f[4], latitude: lat, longitude: lon, isCampground: camp,
                    showers: camp && f[1] == "1"))
        }
        return rows
    }
}
