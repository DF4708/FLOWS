// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import MapKit
import SwiftUI

/// Where the tank runs low (P9): a line across the road at each point, yellow
/// or red, with a fuel pump to the right of it. Line and pump are edged in
/// white at night and black by day. The line's length follows the zoom, so it
/// reads the same from a whole-trip view as from a street view. The layer
/// lives in the map's layers, so it stays up while driving.
struct FuelLinesLayer: MapContent {
    let points: [FuelPoint]
    /// How far the camera is from the ground, in meters (0 when not known).
    var cameraDistance: Double = 0

    /// Half the line's length, and how far the pump sits from the road.
    static func halfMeters(cameraDistance: Double) -> Double {
        max(220, cameraDistance * 0.012)
    }
    static func pumpMeters(cameraDistance: Double) -> Double {
        max(420, cameraDistance * 0.03)
    }

    var body: some MapContent {
        let half = Self.halfMeters(cameraDistance: cameraDistance)
        let pump = Self.pumpMeters(cameraDistance: cameraDistance)
        ForEach(Array(points.enumerated()), id: \.offset) { _, point in
            let colour: Color = point.colour == .red ? .red : .yellow
            let night = DaylightClock.isNight(at: point.coordinate)
            let edge: Color = night ? .white : .black
            let line = [Self.offset(point, meters: -half), Self.offset(point, meters: half)]
            MapPolyline(coordinates: line)
                .stroke(edge, style: StrokeStyle(lineWidth: 9, lineCap: .round))
            MapPolyline(coordinates: line)
                .stroke(colour, style: StrokeStyle(lineWidth: 5, lineCap: .round))
            Annotation("", coordinate: Self.offset(point, meters: pump)) {
                Image(systemName: "fuelpump.fill")
                    .goldenFont(size: 13, weight: .bold)
                    .foregroundStyle(point.colour == .red ? Color.white : Color.black)
                    .goldenFrame(width: 28, height: 28)
                    .background(colour)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(edge, lineWidth: 2))
                    .accessibilityLabel(
                        point.colour == .red ? "Fuel is very low here" : "Fuel is getting low here")
            }
        }
    }

    /// The line across the road: the road's bearing turned a quarter turn.
    static func crossLine(_ point: FuelPoint, cameraDistance: Double = 0) -> [CLLocationCoordinate2D] {
        let half = halfMeters(cameraDistance: cameraDistance)
        return [offset(point, meters: -half), offset(point, meters: half)]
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
