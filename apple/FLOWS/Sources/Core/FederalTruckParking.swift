// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import Foundation

/// One public rest area or welcome center from the federal Truck Stop Parking
/// survey (US DOT, public domain; compiled 2019).
struct FederalStop: Sendable, Equatable {
    let name: String
    let route: String
    let milePost: String
    let town: String
    let latitude: Double
    let longitude: Double
    /// Truck spaces counted in the survey; 0 when it counted none.
    let spaces: Int

    /// "I-10 EB, mile 65.8, 27 truck spaces", leaving out what the row lacks.
    var detail: String {
        var parts: [String] = []
        if !route.isEmpty { parts.append(route) }
        if !milePost.isEmpty { parts.append("mile \(milePost)") }
        if spaces > 0 { parts.append(spaces == 1 ? "1 truck space" : "\(spaces) truck spaces") }
        return parts.joined(separator: ", ")
    }
}

/// The table `truck_stop_parking.tsv`, read once from the bundle. A missing
/// or damaged file gives no rows and is logged; the other sources still answer.
enum FederalTruckParking {
    static let stops: [FederalStop] = load()

    /// The rows inside a box (degrees).
    static func within(
        minLatitude: Double, maxLatitude: Double, minLongitude: Double, maxLongitude: Double
    ) -> [FederalStop] {
        stops.filter {
            $0.latitude >= minLatitude && $0.latitude <= maxLatitude
                && $0.longitude >= minLongitude && $0.longitude <= maxLongitude
        }
    }

    private static func load() -> [FederalStop] {
        guard let url = Bundle.main.url(forResource: "truck_stop_parking", withExtension: "tsv"),
            let text = try? String(contentsOf: url, encoding: .utf8)
        else {
            FlowsDiag.log(.warn, "e1", "federal truck parking table unavailable")
            return []
        }
        var rows: [FederalStop] = []
        for line in text.split(separator: "\n") where !line.hasPrefix("#") {
            let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard f.count >= 8, !f[1].isEmpty, let lat = Double(f[5]), let lon = Double(f[6]),
                lat.isFinite, lon.isFinite, abs(lat) <= 90, abs(lon) <= 180
            else { continue }
            rows.append(
                FederalStop(
                    name: f[1], route: f[2], milePost: f[3], town: f[4],
                    latitude: lat, longitude: lon, spaces: max(0, Int(f[7]) ?? 0)))
        }
        return rows
    }
}
