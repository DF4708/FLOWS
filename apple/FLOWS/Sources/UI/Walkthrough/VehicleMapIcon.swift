// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import SwiftUI

/// The marker the map draws for the traveler: the driver's own vehicle in
/// its colour, or a white glyph in a coloured disc for a walker or a ride.
/// The map, the Settings row (beside the shape picker) and the
/// walkthrough's vehicle page all draw this one view, so the owner sees the
/// same icon in all three places (O6).
struct VehicleMapIcon: View {
    let symbol: String
    let color: Color
    /// The marker turns to the course on a free camera.
    var rotation: Angle = .zero
    /// On a live drive the driver's own vehicle is drawn as the vehicle
    /// alone, with no circle round it (owner, 2026-11-16). Every other
    /// screen, a walker and a train keep the
    /// round marker.
    var puck = true
    /// Draw the art the other way round, left to right.
    var mirrored = false

    var body: some View {
        if puck {
            discMarker
                .background(color.gradient)
                .clipShape(Circle())
                .overlay(Circle().stroke(.white, lineWidth: 2.5))
                .shadow(radius: 3)
                .rotationEffect(rotation)
        } else if VehicleArt.isCustom(symbol) {
            // Hand-drawn art carries its own white edge. A change of view
            // fades from one drawing to the next.
            VehicleArtCanvas(
                name: symbol, tint: color,
                lean: VehicleArt.isUpright(symbol) ? rotation.degrees : 0
            )
            .id(symbol)
            .transition(.opacity)
            .goldenFrame(width: 40, height: 40)
            .shadow(color: .black.opacity(0.45), radius: 2.5, y: 1)
            .scaleEffect(x: mirrored ? -1 : 1, y: 1)
            .rotationEffect(rotation)
            .animation(.easeInOut(duration: 0.3), value: symbol)
            .animation(.easeInOut(duration: 0.3), value: rotation)
        } else {
            // The vehicle in its own colour with a white edge, so it reads
            // on a dark road, a pale field and the route line alike.
            ZStack {
                ForEach(0..<8, id: \.self) { step in
                    let angle = Double(step) * .pi / 4
                    glyph.foregroundStyle(.white)
                        .offset(x: cos(angle) * 1.6, y: sin(angle) * 1.6)
                }
                glyph.foregroundStyle(color.gradient)
            }
            .goldenFrame(width: 40, height: 40)
            .shadow(color: .black.opacity(0.45), radius: 2.5, y: 1)
            .scaleEffect(x: mirrored ? -1 : 1, y: 1)
            .rotationEffect(rotation)
            .animation(.easeInOut(duration: 0.3), value: symbol)
            .animation(.easeInOut(duration: 0.3), value: rotation)
        }
    }

    /// The glyph inside the round marker: a fixed size, since a glyph that
    /// grew with the text-size setting was cut off by the circle at large
    /// sizes.
    @ViewBuilder private var discMarker: some View {
        if VehicleArt.isCustom(symbol) {
            VehicleArtCanvas(name: symbol, tint: .white, outline: false, mono: true)
                .goldenFrame(width: 32, height: 32)
        } else {
            Image(systemName: symbol)
                .goldenFont(size: 15, weight: .bold)
                .foregroundStyle(.white)
                .goldenFrame(width: 32, height: 32)
        }
    }

    private var glyph: some View {
        Image(systemName: symbol)
            .goldenFont(size: 27, weight: .bold)
            .contentTransition(.symbolEffect(.replace))
    }
}

/// The driver's own marker as chosen in Settings: it re-reads the shape and
/// the colour from the model, so it changes the moment either is changed.
struct ChosenVehicleMapIcon: View {
    @EnvironmentObject private var model: AppModel
    /// A shape and colour to show instead of the saved ones (the walkthrough
    /// shows its draft before it is saved).
    var shape: VehicleShape?
    var colorName: String?

    var body: some View {
        VehicleMapIcon(
            symbol: (shape ?? model.vehicleShape).artName(.side),
            color: ContentView.markerColor(colorName ?? model.vehicleColorName)
        )
        .accessibilityLabel("Your vehicle on the map")
    }
}
