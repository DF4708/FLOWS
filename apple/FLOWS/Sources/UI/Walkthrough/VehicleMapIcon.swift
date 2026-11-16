// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import SwiftUI

/// The round marker the map draws for the traveler: a white glyph in a
/// coloured disc. The map, the Settings row (beside the shape picker) and the
/// walkthrough's vehicle page all draw this one view, so the owner sees the
/// same icon in all three places (O6).
struct VehicleMapIcon: View {
    let symbol: String
    let color: Color
    /// The marker turns to the course on a free camera.
    var rotation: Angle = .zero

    var body: some View {
        // A fixed glyph: the disc is a fixed size, so a glyph that grew with
        // the text-size setting was cut off by the circle at large sizes.
        Image(systemName: symbol)
            .goldenFont(size: 15, weight: .bold)
            .foregroundStyle(.white)
            .goldenFrame(width: 32, height: 32)
            .background(color.gradient)
            .clipShape(Circle())
            .overlay(Circle().stroke(.white, lineWidth: 2.5))
            .shadow(radius: 3)
            .rotationEffect(rotation)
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
            symbol: (shape ?? model.vehicleShape).symbol(.side),
            color: ContentView.markerColor(colorName ?? model.vehicleColorName)
        )
        .accessibilityLabel("Your vehicle on the map")
    }
}
