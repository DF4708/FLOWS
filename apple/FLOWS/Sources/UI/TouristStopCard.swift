// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import MapKit
import SwiftUI

/// Detail card for a tapped tourist star: what the place is, what it costs
/// to get in, review stars (Google/Yelp ladder — hidden without a key), and
/// today's open hours when a provider has them.
struct TouristStopCard: View {
    @EnvironmentObject private var model: AppModel
    let stop: POIService.RankedPOI
    let onClose: () -> Void
    /// What Add to trip did, said on the card.
    @State private var addedNote: String?

    /// Ratings-ladder result for THIS stop, fetched on appear (nil hides
    /// the stars and hours sections — never invented).
    @State private var info: YelpLink.BusinessInfo?
    /// The Wikipedia words for this stop (nil hides the block).
    @State private var summary: WikiSummary?

    /// NPS posted entry fees, loaded once per launch.
    private static let fees = TouristInfo.FeeTable.loadBundled()

    var body: some View {
        VStack(alignment: .leading, spacing: GoldenLive.gap(8)) {
            HStack(spacing: GoldenLive.gap(10)) {
                Image(systemName: "star.fill")
                    .scaledFont(size: 18, weight: .bold)
                    .foregroundStyle(.white)
                    .goldenFrame(width: 36, height: 36)
                    .background(Theme.riskGreen)
                    .clipShape(Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text(stop.item.name ?? "Stop")
                        .scaledFont(size: 15, weight: .bold)
                        .lineLimit(2)
                    Text(whatItIs)
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(action: onClose) {
                    CloseGlyph()
                }
                .buttonStyle(.plain)
            }
            Text(
                String(
                    "About \((max(stop.aheadMeters, 0) / 1609.344).fixed(0)) mi ahead · about +\((2 * stop.detourMeters / POIRanking.detourSpeedMps / 60).fixed(0)) min off your route"
                )
            )
            .scaledFont(.caption)
            .foregroundStyle(.secondary)

            // Cost on the left, the website on the right.
            HStack(alignment: .top, spacing: GoldenLive.gap(8)) {
                if let fee = TouristInfo.knownFeeNote(name: stop.item.name, table: Self.fees) {
                    VStack(alignment: .leading, spacing: 2) {
                        sectionHeader("Cost to get in")
                        Text(fee).scaledFont(.footnote)
                    }
                }
                Spacer(minLength: 4)
                if let url = stop.item.url { WebsiteButton(url: url) }
            }

            if let stars = info?.rating {
                sectionHeader("Stars")
                StarsAndBucks(
                    stars: stars, costTier: nil, url: info?.url,
                    credit: RatingsProvider.credit(for: info))
            }

            if hoursToday != nil || info?.isOpenNow != nil {
                sectionHeader("Open hours")
                HStack(spacing: GoldenLive.gap(8)) {
                    if let line = hoursToday {
                        Text(line).scaledFont(.footnote)
                    }
                    if let status = info?.status
                        ?? info?.isOpenNow.map({ OpenStatus(isOpen: $0, until: .unknown) })
                    {
                        OpenStatusText(status: status).scaledFont(.caption)
                    }
                }
            }

            if let phone = stop.item.phoneNumber.flatMap({ $0.isEmpty ? nil : $0 }) ?? info?.phone,
                !phone.isEmpty
            {
                sectionHeader("Phone")
                PhoneLink(number: phone, placeName: stop.item.name ?? "this place")
                    .scaledFont(.footnote)
            }

            // What the place is, from Wikipedia. It scrolls inside the card, so
            // the card never grows past its slot.
            if let summary {
                ScrollView {
                    VStack(alignment: .leading, spacing: GoldenLive.gap(4)) {
                        Text(summary.text).scaledFont(.footnote)
                        Text(summary.licenseLine)
                            .scaledFont(size: 10)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .goldenFrame(maxHeight: 140)
            }

            // The point of a tourist stop: make it part of the trip.
            if let addedNote {
                Label(addedNote, systemImage: "checkmark.circle.fill")
                    .scaledFont(.caption, weight: .semibold)
                    .foregroundStyle(Theme.riskGreen)
            } else {
                Button {
                    Task { addedNote = await model.addToTrip(stop.item) }
                } label: {
                    Label("Add to trip", systemImage: "plus.circle.fill")
                        .scaledFont(size: 14, weight: .heavy)
                        .goldenFrame(maxWidth: .infinity, minHeight: Theme.tapMinimum)
                        .background(Theme.cta)
                        .foregroundStyle(Theme.onCTA)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .floatingCard()
        .task(id: stop.id) {
            info = nil
            addedNote = nil
            summary = nil
            let c = stop.item.placemark.coordinate
            let name = stop.item.name ?? ""
            // Both are asked for at once: slow ratings never hold the words back.
            async let words = WikipediaSummary.get(name)
            info = await RatingsProvider.info(
                name: name, latitude: c.latitude, longitude: c.longitude,
                secondsFromGMT: stop.item.timeZone?.secondsFromGMT())
            summary = await words
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .scaledFont(.caption, weight: .heavy)
            .foregroundStyle(Theme.riskGreen)
            .textCase(.uppercase)
    }

    /// "National park · Estes Park, CO" — plain kind plus where it sits.
    private var whatItIs: String {
        let kind = TouristInfo.plainKind(
            name: stop.item.name,
            categoryRaw: stop.item.pointOfInterestCategory?.rawValue)
        let place = [
            stop.item.placemark.locality,
            stop.item.placemark.administrativeArea,
        ]
        .compactMap { $0 }
        .joined(separator: ", ")
        return place.isEmpty ? kind : "\(kind) · \(place)"
    }

    /// Today's line from the provider's Monday-first weekly hours.
    private var hoursToday: String? {
        guard let hours = info?.hours, hours.count == 7 else { return nil }
        // Today where the PLACE is, not where the phone is: a stop two zones
        // away reads another weekday for hours of the evening.
        var calendar = Calendar.current
        if let zone = stop.item.timeZone { calendar.timeZone = zone }
        let weekday = calendar.component(.weekday, from: Date())
        return hours[TouristInfo.mondayFirstIndex(weekday: weekday)]
    }
}

/// The website button (P8): a computer symbol with "Website" under it.
struct WebsiteButton: View {
    let url: URL

    var body: some View {
        Link(destination: url) {
            VStack(spacing: 1) {
                Image(systemName: "desktopcomputer")
                    .scaledFont(size: 20, weight: .semibold)
                Text("Website").scaledFont(size: 10, weight: .semibold)
            }
            .foregroundStyle(Theme.riskGreen)
            .goldenFrame(minWidth: Theme.tapMinimum, minHeight: Theme.tapMinimum)
        }
        .accessibilityLabel("Open their website")
    }
}
