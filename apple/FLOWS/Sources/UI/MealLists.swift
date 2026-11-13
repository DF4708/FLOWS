// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import MapKit
import SwiftUI

/// Food on the road (P10): three centred, underlined headings. With Meal
/// timing on, each food stop sits under the meal whose stretch of road it is
/// on. With it off, one list of all the food shows under the headings.
struct MealListsView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var stage: PlannerStageModel
    let route: PlannedRoute

    @State private var list: PlaceList?
    @State private var refresh = 0

    private static let meals: [(meal: Meal, title: String)] = [
        (.breakfast, "Breakfast"), (.lunch, "Lunch"), (.dinner, "Dinner"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if stage.ovals.contains(where: \.usesDeviceClock) {
                Text("Times use this phone's clock.")
                    .scaledFont(.caption2).foregroundStyle(.secondary)
            }
            ForEach(Self.meals, id: \.meal) { entry in
                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.title)
                        .scaledFont(.caption, weight: .bold)
                        .underline()
                        .frame(maxWidth: .infinity, alignment: .center)
                    section(entry.meal)
                }
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.fill(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .task(id: "\(route.id)|\(refresh)") {
            list = nil
            list = await PlacesAlongRoute.list(
                .food, route: route, refresh: refresh > 0, spread: false)
        }
    }

    @ViewBuilder
    private func section(_ meal: Meal) -> some View {
        switch list {
        case nil:
            ProgressView().controlSize(.small).frame(maxWidth: .infinity)
        case .ready(let places)?:
            let rows = Self.rows(places, meal: meal, ovals: stage.ovals)
            if rows.isEmpty {
                Text("Nothing on the road at that time.")
                    .scaledFont(.caption2).foregroundStyle(.secondary)
            } else {
                ForEach(rows) { place in row(place) }
            }
        case .empty(let why)?:
            Text("\(why).").scaledFont(.caption2).foregroundStyle(.secondary)
        case .failed(let why)?:
            HStack {
                Text(why).scaledFont(.caption2).foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Button("Refresh") { refresh += 1 }
                    .scaledFont(.caption, weight: .bold)
                    .buttonStyle(.plain)
                    .foregroundStyle(.blue)
            }
        }
    }

    /// Which stops belong under a meal: those inside its stretch of road.
    static func rows(_ places: [AlongPlace], meal: Meal, ovals: [MealOval]) -> [AlongPlace] {
        guard let oval = ovals.first(where: { $0.meal == meal }) else { return [] }
        return places.filter { $0.milesAlong >= oval.fromMile && $0.milesAlong <= oval.toMile }
    }

    private func row(_ place: AlongPlace) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(place.name).scaledFont(size: 13, weight: .semibold).lineLimit(1)
                Text(
                    "\(place.milesAlong.fixed(0)) mi along, \(place.milesFromRoute.fixed(1)) mi off the road"
                )
                .scaledFont(.caption2).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Button("Add") {
                let item = MKMapItem(placemark: MKPlacemark(coordinate: place.coordinate))
                item.name = place.name
                Task { stage.stopNotice = await model.addToTrip(item) }
            }
            .scaledFont(size: 12, weight: .heavy)
            .buttonStyle(.plain)
            .padding(.horizontal, 12)
            .frame(minHeight: 30)
            .background(Theme.cta)
            .foregroundStyle(Theme.onCTA)
            .clipShape(Capsule())
        }
    }
}

/// The black ovals on the road where each meal falls (P10).
struct MealOvalsLayer: MapContent {
    let ovals: [MealOval]

    var body: some MapContent {
        ForEach(Array(ovals.enumerated()), id: \.offset) { _, oval in
            MapPolygon(coordinates: Self.outline(oval))
                .foregroundStyle(Color.black.opacity(0.25))
                .stroke(Color.black, lineWidth: 2)
        }
    }

    /// An ellipse, long side along the road, as map points.
    static func outline(_ oval: MealOval) -> [CLLocationCoordinate2D] {
        let steps = 48
        let a = oval.lengthMeters / 2
        let b = oval.widthMeters / 2
        let bearing = oval.bearingDegrees * .pi / 180
        let metersPerDegree = 111_320.0
        let cosLat = max(0.05, cos(oval.centre.latitude * .pi / 180))
        return (0..<steps).map { i in
            let t = Double(i) / Double(steps) * 2 * .pi
            let along = a * cos(t)
            let across = b * sin(t)
            // North and east parts of the point, the road facing `bearing`.
            let north = along * cos(bearing) - across * sin(bearing)
            let east = along * sin(bearing) + across * cos(bearing)
            return CLLocationCoordinate2D(
                latitude: oval.centre.latitude + north / metersPerDegree,
                longitude: oval.centre.longitude + east / (metersPerDegree * cosLat))
        }
    }
}
