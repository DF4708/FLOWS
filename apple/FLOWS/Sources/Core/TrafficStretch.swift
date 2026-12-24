// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import CoreLocation
import Foundation

/// The slow part of the road ahead, for the map to colour like a traffic
/// layer. Distances are metres along the active route's line, from its start.
struct TrafficStretch: Equatable, Sendable {
    /// Where the slow part starts and ends on the route line.
    let startMeters: Double
    let endMeters: Double
    /// Speed in the slow part and the road's usual speed there.
    let jamMph: Double
    let typicalMph: Double
}

extension TrafficStretch {
    /// The share of the stretch, from its start, drawn as the slowing-down
    /// lead-in (orange) before the jam proper (red).
    static let leadInShare = 0.15
    /// Under this speed the jam is a standstill (dark red).
    static let standstillMph = 10.0

    enum Band: Equatable, Sendable { case leadIn, jam, standstill }

    /// One coloured piece of the route line.
    struct Piece {
        let coordinates: [CLLocationCoordinate2D]
        let band: Band
    }

    /// The route line's two coloured pieces for this stretch: the lead-in,
    /// then the jam, each cut from `line` by distance along it. Empty when
    /// the stretch has no length on the line.
    func pieces(along line: [CLLocationCoordinate2D]) -> [Piece] {
        guard startMeters.isFinite, endMeters.isFinite, endMeters > startMeters, line.count >= 2
        else { return [] }
        let leadEnd = startMeters + (endMeters - startMeters) * Self.leadInShare
        var out: [Piece] = []
        let lead = Self.clip(line, fromMeters: startMeters, toMeters: leadEnd)
        if lead.count >= 2 { out.append(Piece(coordinates: lead, band: .leadIn)) }
        let jam = Self.clip(line, fromMeters: leadEnd, toMeters: endMeters)
        if jam.count >= 2 {
            out.append(
                Piece(coordinates: jam, band: jamMph < Self.standstillMph ? .standstill : .jam))
        }
        return out
    }

    /// The part of `line` between two distances along it, from its first
    /// point, with the cut ends placed exactly on the line.
    static func clip(
        _ line: [CLLocationCoordinate2D], fromMeters: Double, toMeters: Double
    ) -> [CLLocationCoordinate2D] {
        guard line.count >= 2, fromMeters.isFinite, toMeters.isFinite, toMeters > fromMeters
        else { return [] }
        var out: [CLLocationCoordinate2D] = []
        var walked = 0.0
        for i in 1..<line.count {
            let a = line[i - 1]
            let b = line[i]
            let length = POIRanking.meters(a, b)
            let next = walked + length
            defer { walked = next }
            guard length > 0, next > fromMeters else { continue }
            if walked >= toMeters { break }
            func at(_ meters: Double) -> CLLocationCoordinate2D {
                let t = min(max((meters - walked) / length, 0), 1)
                return CLLocationCoordinate2D(
                    latitude: a.latitude + (b.latitude - a.latitude) * t,
                    longitude: a.longitude + (b.longitude - a.longitude) * t)
            }
            if out.isEmpty { out.append(at(fromMeters)) }
            if next >= toMeters {
                out.append(at(toMeters))
                break
            }
            out.append(b)
        }
        return out
    }
}
