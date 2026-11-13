// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import MapKit
import SwiftUI

/// Where the tank runs low (P9): a short line across the road at each point,
/// yellow or red, with a fuel pump to the right of it. The pump is edged in
/// white at night and black by day. The layer lives in the map's layers, so
/// it stays up while driving.
struct FuelLinesLayer: MapContent {
    let points: [FuelPoint]

    /// Half the line's length, and how far the pump sits from the road.
    private static let halfMeters = 220.0
    private static let pumpMeters = 420.0

    var body: some MapContent {
        ForEach(Array(points.enumerated()), id: \.offset) { _, point in
            let colour: Color = point.colour == .red ? .red : .yellow
            MapPolyline(coordinates: Self.crossLine(point))
                .stroke(colour, style: StrokeStyle(lineWidth: 5, lineCap: .round))
            Annotation("", coordinate: Self.offset(point, meters: Self.pumpMeters)) {
                let night = DaylightClock.isNight(at: point.coordinate)
                Image(systemName: "fuelpump.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(colour)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(night ? Color.white : Color.black, lineWidth: 2))
                    .accessibilityLabel(
                        point.colour == .red ? "Fuel is very low here" : "Fuel is getting low here")
            }
        }
    }

    /// The line across the road: the road's bearing turned a quarter turn.
    static func crossLine(_ point: FuelPoint) -> [CLLocationCoordinate2D] {
        [offset(point, meters: -halfMeters), offset(point, meters: halfMeters)]
    }

    /// A point `meters` to the right of the road at `point` (left when negative).
    static func offset(_ point: FuelPoint, meters: Double) -> CLLocationCoordinate2D {
        let right = (point.bearingDegrees + 90) * .pi / 180
        let perDegree = 111_320.0
        let cosLat = max(0.05, cos(point.coordinate.latitude * .pi / 180))
        return CLLocationCoordinate2D(
            latitude: point.coordinate.latitude + meters * cos(right) / perDegree,
            longitude: point.coordinate.longitude + meters * sin(right) / (perDegree * cosLat))
    }
}
