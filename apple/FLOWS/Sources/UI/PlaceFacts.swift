// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import MapKit
import SwiftUI

#if os(iOS)
    import CallKit
    import UIKit
#else
    import AppKit
#endif

/// "Open (closes 9:00 PM)" or "Closed (opens 6:00 AM)" (owner, 2026-11-14):
/// only the first word is green or red; the brackets stay in plain colour.
struct OpenStatusText: View {
    let status: OpenStatus

    var body: some View {
        let lead = Text(status.lead)
            .foregroundStyle(status.isOpen ? Theme.riskGreen : Theme.riskRed)
            .fontWeight(.semibold)
        Group {
            if let bracket = status.bracket() {
                Text("\(lead) \(Text(bracket).foregroundStyle(.primary))")
            } else {
                lead
            }
        }
        .accessibilityLabel(status.words())
    }
}

/// A place's phone number in blue; a press calls it (owner, 2026-11-14).
struct PhoneLink: View {
    @EnvironmentObject private var model: AppModel
    let number: String
    let placeName: String

    var body: some View {
        if PhoneNumber.callURL(number) != nil {
            Button {
                model.call(number, name: placeName)
            } label: {
                Text(PhoneNumber.display(number))
                    .foregroundStyle(.blue)
                    .underline()
                    .lineLimit(1)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Call \(placeName), \(number)")
            .help("Call this number")
        }
    }
}

/// Only a plain web page is offered: a link of another kind could open
/// another app.
enum PlaceWeb {
    static func page(_ url: URL?) -> URL? {
        guard let url, let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
            url.host != nil
        else { return nil }
        return url
    }
}

/// A place's web page in blue; a press opens it.
struct WebsiteLink: View {
    let url: URL
    let placeName: String

    var body: some View {
        Link(destination: url) {
            Text("Website")
                .foregroundStyle(.blue)
                .underline()
                .lineLimit(1)
        }
        .accessibilityLabel("Open the website of \(placeName)")
        .help("Open the website")
    }
}

/// The open line and the phone number of one place, side by side; each
/// shows only when it is known.
struct PlaceFactsRow: View {
    let status: OpenStatus?
    let phone: String?
    let placeName: String
    /// The place's own web page, above the number (owner, 2026-11-16).
    var website: URL? = nil
    /// One under the other always: a phone's list row keeps its button
    /// beside the words when the hours arrive (the button jumped under).
    var stacked = false

    var body: some View {
        if status != nil || phone != nil || website != nil {
            if stacked || website != nil {
                VStack(alignment: .leading, spacing: 1) { parts }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: GoldenLive.gap(8)) { parts }
                    VStack(alignment: .leading, spacing: 1) { parts }
                }
            }
        }
    }

    @ViewBuilder private var parts: some View {
        if let status { OpenStatusText(status: status) }
        if let website { WebsiteLink(url: website, placeName: placeName) }
        if let phone { PhoneLink(number: phone, placeName: placeName) }
    }
}

/// The same row for a place whose hours and number are not on hand yet (a
/// Trip Options row, a place tapped on the map): asked once when the row
/// shows. Hours need a Google Places or Yelp key; the number can also come
/// from the map itself.
struct PlaceFactsLookup: View {
    let name: String
    let coordinate: CLLocationCoordinate2D
    var knownPhone: String? = nil
    /// A place tapped on the map carries no number: the map is asked for
    /// the place of that name at that spot.
    var asksMap = false
    /// The place's own clock, when the map gave one: a trip can cross a time
    /// zone, and "Open until 9" must be nine there.
    var secondsFromGMT: Int? = nil
    /// Keeps one line of room before the facts are known, so the buttons
    /// under a map place's box do not move under the finger when the
    /// number arrives.
    var holdsLine = false
    /// Told whether the place is open once the row knows, so a list can
    /// put a closed place under the open ones.
    var learned: (@MainActor (Bool) -> Void)? = nil

    @State private var status: OpenStatus?
    @State private var phone: String?
    @State private var website: URL?

    private var key: String {
        "\(name)|\(coordinate.latitude.fixed(5))|\(coordinate.longitude.fixed(5))"
    }

    var body: some View {
        // The stack is always there: the row inside draws nothing until a
        // fact is known, and a task hung on nothing never starts (a tapped
        // map place never got its number).
        ZStack(alignment: .topLeading) {
            if holdsLine { Text(" ").hidden().accessibilityHidden(true) }
            VStack(alignment: .leading, spacing: 0) {
                PlaceFactsRow(status: status, phone: knownPhone ?? phone, placeName: name, website: website)
            }
        }
        .task(id: key) {
            status = nil
            phone = nil
            website = nil
            // A place tapped on the map carries no clock: ask for the zone
            // at that spot once, so its hours are read on its own time.
            var zone = secondsFromGMT
            if zone == nil, asksMap {
                let marks = try? await CLGeocoder().reverseGeocodeLocation(
                    CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude))
                zone = marks?.first?.timeZone?.secondsFromGMT()
                if Task.isCancelled { return }
            }
            let info = await RatingsProvider.info(
                name: name, latitude: coordinate.latitude, longitude: coordinate.longitude,
                secondsFromGMT: zone)
            if Task.isCancelled { return }
            status =
                info?.status
                ?? info?.isOpenNow.map { OpenStatus(isOpen: $0, until: .unknown) }
            phone = info?.phone
            if let open = status?.isOpen { learned?(open) }
            if asksMap, !name.isEmpty {
                let request = MKLocalSearch.Request()
                request.naturalLanguageQuery = name
                request.region = MKCoordinateRegion(
                    center: coordinate, latitudinalMeters: 400, longitudinalMeters: 400)
                request.resultTypes = .pointOfInterest
                let here = CLLocation(
                    latitude: coordinate.latitude, longitude: coordinate.longitude)
                let found = try? await MKLocalSearch(request: request).start()
                // Only the place under the tap: a namesake down the road
                // has another number.
                let own = found?.mapItems.first {
                    let c = $0.placemark.coordinate
                    return CLLocation(latitude: c.latitude, longitude: c.longitude)
                        .distance(from: here) <= 150
                }
                if Task.isCancelled { return }
                if phone == nil, knownPhone == nil, let own = own?.phoneNumber, !own.isEmpty { phone = own }
                website = PlaceWeb.page(own?.url)
                // The name search can miss a place the map itself shows
                // ("East Town Kitchen + Bar"): ask for the places at the
                // spot and take the one of that name.
                if (phone == nil && knownPhone == nil) || website == nil {
                    let near = MKLocalPointsOfInterestRequest(center: coordinate, radius: 150)
                    let around = try? await MKLocalSearch(request: near).start()
                    let wanted = name.lowercased()
                    let same = around?.mapItems.first {
                        ($0.name ?? "").lowercased() == wanted
                    }
                    if Task.isCancelled { return }
                    if phone == nil, knownPhone == nil, let same = same?.phoneNumber, !same.isEmpty { phone = same }
                    if website == nil { website = PlaceWeb.page(same?.url) }
                }
            }
        }
    }
}

// MARK: - Calling

/// The call FLOWS just placed, shown in the small window on the left wall.
struct ActiveCall: Equatable, Sendable {
    var name: String
    var number: String
    var started: Date
    var connected = false
}

extension AppModel {
    /// Hands the number to the phone, which places the call, and puts the
    /// call window up while driving. FLOWS cannot answer, mute or end a
    /// phone call itself: iOS gives those to its own call screen only.
    func call(_ shown: String, name: String) {
        guard let url = PhoneNumber.callURL(shown) else { return }
        #if os(iOS)
            UIApplication.shared.open(url)
            CallWatch.shared.start(self)
        #else
            NSWorkspace.shared.open(url)
        #endif
        let call = ActiveCall(name: name, number: shown, started: Date())
        activeCall = call
        #if !os(iOS)
            // The Mac hears nothing back about the call: the note leaves by
            // itself.
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(20))
                if self?.activeCall == call { self?.activeCall = nil }
            }
        #endif
    }
}

#if os(iOS)
    /// Listens for the phone's own call to connect and to end, so the call
    /// window can say which and leave when the call does.
    @MainActor
    final class CallWatch: NSObject, CXCallObserverDelegate {
        static let shared = CallWatch()
        private let observer = CXCallObserver()
        private weak var model: AppModel?

        func start(_ model: AppModel) {
            self.model = model
            observer.setDelegate(self, queue: .main)
        }

        nonisolated func callObserver(_ callObserver: CXCallObserver, callChanged call: CXCall) {
            let ended = call.hasEnded
            let connected = call.hasConnected
            Task { @MainActor in
                guard let model = self.model, model.activeCall != nil else { return }
                if ended {
                    model.activeCall = nil
                } else if connected {
                    model.activeCall?.connected = true
                }
            }
        }
    }
#endif

/// The call window: who is being called and how long, with an X. A strip at
/// the top centre under the directions, like every pop-up (owner,
/// 2026-11-16), in the same words size and with the same X as the others.
struct CallCard: View {
    @EnvironmentObject private var model: AppModel
    let call: ActiveCall

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: GoldenLive.gap(8)) {
            Image(systemName: call.connected ? "phone.fill" : "phone.arrow.up.right.fill")
                .scaledFont(size: 15, weight: .bold)
                .foregroundStyle(Theme.riskGreen)
            VStack(alignment: .leading, spacing: 2) {
                Text((call.connected ? "On a call: " : "Calling ") + call.name)
                    .scaledFont(size: 15, weight: .bold)
                    .lineLimit(2)
                HStack(spacing: GoldenLive.gap(8)) {
                    Text(PhoneNumber.display(call.number))
                        .lineLimit(1)
                    if call.connected {
                        Text(call.started, style: .timer)
                            .monospacedDigit()
                    }
                }
                .scaledFont(size: 15)
                .foregroundStyle(.secondary)
                #if os(iOS)
                    Text("Mute or hang up on the phone's call screen.")
                        .scaledFont(size: 15)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                #endif
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                model.activeCall = nil
            } label: {
                CloseGlyph(tint: .primary)
            }
            .buttonStyle(.plain)
            .help("Close this window")
            .accessibilityLabel("Close the call window")
        }
        .goldenPadding(.horizontal, 12)
        .goldenPadding(.vertical, 8)
        .background(Theme.cardBackgroundSolid)
        .clipShape(RoundedRectangle(cornerRadius: GoldenLive.gap(16), style: .continuous))
        .shadow(color: Theme.cardShadow, radius: 8, y: 3)
        .accessibilityElement(children: .contain)
    }
}
