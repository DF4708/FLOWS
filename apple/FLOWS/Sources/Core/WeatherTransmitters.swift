// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import CoreLocation
import Foundation

/// NOAA Weather Radio transmitters and their dial numbers (owner, 2026-11-14,
/// D7: "the local station to tune by hand, by GPS position").
///
/// The table is NOAA's own public list, one row per transmitter
/// (Resources/nwr_transmitters.tsv, built by scripts/fetch_nwr_transmitters.sh).
/// Only about 67 transmitters are relayed over the internet, so for most
/// places the station that speaks for where the driver IS can only be heard
/// on a weather-band radio. This says which number to tune.
enum WeatherTransmitters {
    struct Transmitter: Equatable, Sendable {
        var callSign: String
        /// The dial number as NOAA prints it, for example "162.550".
        var megahertz: String
        var coordinate: CLLocationCoordinate2D
        var state: String
        var site: String

        static func == (a: Transmitter, b: Transmitter) -> Bool { a.callSign == b.callSign }
    }

    /// NOAA gives about 40 miles as a transmitter's usual reach on level
    /// ground (weather.gov/nwr). Past this a row says it may be too far.
    static let usualReachMeters = 40 * 1609.344

    static let all: [Transmitter] = load()

    /// The transmitters to show at a position: up to `count` within the usual
    /// reach, nearest first. When none is that near, the single nearest one,
    /// so the driver still has a number to try.
    static func near(
        _ here: CLLocationCoordinate2D, count: Int = 2
    ) -> [(transmitter: Transmitter, meters: Double)] {
        // Ranked by row number, so the table rows themselves are copied only
        // for the few that are shown: the radio card asks on every draw.
        let table = all
        let meters = table.map { POIRanking.meters($0.coordinate, here) }
        let order = meters.indices
            .filter { meters[$0].isFinite }
            .sorted { meters[$0] != meters[$1] ? meters[$0] < meters[$1] : $0 < $1 }
        let inReach = order.prefix { meters[$0] <= usualReachMeters }.prefix(count)
        let shown = inReach.isEmpty ? Array(order.prefix(1)) : Array(inReach)
        return shown.map { (transmitter: table[$0], meters: meters[$0]) }
    }

    /// One table row, or nil when it cannot be tuned or placed. A bad row is
    /// left out, never guessed.
    static func parse(_ line: Substring) -> Transmitter? {
        let cells = line.split(separator: "\t", omittingEmptySubsequences: false)
        guard cells.count >= 7, !cells[0].isEmpty,
            cells[1].hasPrefix("162."), let mhz = Double(cells[1]), (162.4...162.55).contains(mhz),
            let lat = Double(cells[2]), let lon = Double(cells[3]),
            (-90...90).contains(lat), (-180...180).contains(lon), lat != 0 || lon != 0
        else { return nil }
        return Transmitter(
            callSign: String(cells[0]), megahertz: String(cells[1]),
            coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon),
            state: String(cells[5]), site: String(cells[6]))
    }

    private static func load() -> [Transmitter] {
        guard let url = Bundle.main.url(forResource: "nwr_transmitters", withExtension: "tsv"),
            let text = try? String(contentsOf: url, encoding: .utf8)
        else { return [] }
        return text.split(separator: "\n").compactMap(parse)
    }
}
