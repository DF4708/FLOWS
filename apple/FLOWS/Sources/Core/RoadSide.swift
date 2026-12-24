// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import Foundation

/// Which side of a divided road a federal rest area serves, read from its
/// route text ("I-94W", "I-10 EB", "I-39S/I-90/I-94") against the way the
/// route heads there. Pure rules, no map and no clock.
enum RoadSide {
    enum Verdict: Equatable, Sendable {
        /// The rest area serves the way the driver is going (or the text names no way).
        case same
        /// It serves the other way only; the driver cannot reach it.
        case opposite
        /// The text and the road do not line up well enough to say.
        case unclear
    }

    /// The text of a row that may be the far side of the road.
    static let unclearNote = "May be the other side of the road"

    /// Within this cosine (60 degrees) of a named way counts as that way.
    static let agree = 0.5

    /// The ways a route text names: "N", "S", "E" and "W". "I-94E" names E,
    /// "I-10 EB" names E, "I-39S/I-90/I-94" names S (the others name none).
    static func ways(_ route: String) -> Set<Character> {
        var out = Set<Character>()
        for part in route.uppercased().split(whereSeparator: { $0 == "/" || $0 == "," || $0 == ";" }) {
            let token = part.filter { !$0.isWhitespace }
            // The first digits are the road number; what follows is the way.
            let tail = token.drop(while: { !$0.isNumber }).drop(while: { $0.isNumber })
            switch String(tail) {
            case "N", "NB", "NORTH", "NORTHBOUND": out.insert("N")
            case "S", "SB", "SOUTH", "SOUTHBOUND": out.insert("S")
            case "E", "EB", "EAST", "EASTBOUND": out.insert("E")
            case "W", "WB", "WEST", "WESTBOUND": out.insert("W")
            default: break
            }
        }
        return out
    }

    /// `bearing` is the route's heading in degrees clockwise from north
    /// where the rest area lies.
    static func classify(route: String, bearing: Double) -> Verdict {
        let named = ways(route)
        guard !named.isEmpty else { return .same }
        guard bearing.isFinite else { return .unclear }
        let radians = bearing * .pi / 180
        let east = sin(radians)
        let north = cos(radians)
        let dots = named.map { way -> Double in
            switch way {
            case "E": return east
            case "W": return -east
            case "N": return north
            default: return -north
            }
        }
        if dots.contains(where: { $0 >= agree }) { return .same }
        if dots.allSatisfy({ $0 <= -agree }) { return .opposite }
        return .unclear
    }
}

/// Where a stop added on the way falls among the stops already added.
enum StopOrder {
    /// The index to insert a stop `miles` along the road into stops already
    /// listed at `existing` miles (ascending). A stop at the same mile goes
    /// after the one already there, so the order the driver added them in holds.
    static func insertIndex(existing: [Double], miles: Double) -> Int {
        guard miles.isFinite else { return existing.count }
        var at = 0
        for m in existing {
            if m.isFinite && m > miles { break }
            at += 1
        }
        return at
    }
}
