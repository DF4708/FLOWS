// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import FlowsBridge
import Foundation

#if os(iOS)
    import UIKit
#elseif os(macOS)
    import AppKit
#endif

/// A service FLOWS can be linked to (S1).
enum LinkService: Hashable, Sendable {
    case spotify
    case appleMusic
    case smartcar
    /// A key for extra info: "googlePlaces.key", "yelp.key", "tomtom.key".
    case other(String)
}

/// One box the driver fills in.
struct LinkField: Equatable, Sendable {
    let key: String
    let label: String
    let whereToGetURL: URL
    let isSecret: Bool
}

struct LinkStep: Equatable, Sendable {
    let text: String
    /// A page to open for this step, if any.
    let url: URL?
}

enum LinkResult: Equatable, Sendable {
    case pass
    case fail(String)
    case waiting(String)
}

enum BoxState: Equatable, Sendable { case grey, green, red }

/// Guided set-up and testing for the links. Values are kept only in the
/// Keychain (SecureStore), and only after a test passed; they are never
/// written to a log. The box colour rule is in rust/flows-core/src/link_setup.rs.
@MainActor
final class LinkSetup: ObservableObject {
    static let shared = LinkSetup()

    @Published private(set) var results: [LinkService: LinkResult] = [:]
    /// Values typed since each field's last test.
    private var edited: Set<String> = []

    private init() {}

    // MARK: - Steps and boxes

    /// The boxes of the service (none for Apple Music).
    static func fields(_ s: LinkService) -> [LinkField] {
        switch s {
        case .spotify:
            return [
                LinkField(
                    key: "spotify.clientID", label: "Spotify Client ID",
                    whereToGetURL: URL(string: "https://developer.spotify.com/dashboard")!,
                    isSecret: true)
            ]
        case .appleMusic:
            return []
        case .smartcar:
            return [
                LinkField(
                    key: "smartcar.id", label: "Smartcar Client ID",
                    whereToGetURL: URL(string: "https://dashboard.smartcar.com/")!,
                    isSecret: true),
                LinkField(
                    key: "smartcar.secret", label: "Smartcar Client Secret",
                    whereToGetURL: URL(string: "https://dashboard.smartcar.com/")!,
                    isSecret: true),
            ]
        case .other(let key):
            guard let info = otherKeys[key] else { return [] }
            return [
                LinkField(
                    key: key, label: info.label, whereToGetURL: info.url, isSecret: true)
            ]
        }
    }

    private static let otherKeys: [String: (label: String, url: URL)] = [
        "googlePlaces.key": (
            "Google Places key", URL(string: "https://console.cloud.google.com/")!
        ),
        "yelp.key": (
            "Yelp key", URL(string: "https://business.yelp.com/data/products/places-api/")!
        ),
        "tomtom.key": ("TomTom key", URL(string: "https://developer.tomtom.com/")!),
    ]

    /// Every key-for-extra-info service.
    static let otherServices: [LinkService] = [
        .other("googlePlaces.key"), .other("yelp.key"), .other("tomtom.key"),
    ]

    /// The key services with nothing stored on this device yet.
    static func missingOtherServices() -> [LinkService] {
        otherServices.filter {
            guard case .other(let key) = $0 else { return false }
            return (SecureStore.get(key) ?? "").isEmpty
        }
    }

    static func steps(_ s: LinkService) -> [LinkStep] {
        func u(_ t: String) -> URL? { URL(string: t) }
        switch s {
        case .spotify:
            return [
                LinkStep(
                    text: "Open the Spotify dashboard and make an app.",
                    url: u("https://developer.spotify.com/dashboard")),
                LinkStep(text: "Add this web address as a redirect: flows://spotify", url: nil),
                LinkStep(text: "Paste the Client ID here. The Client Secret is not needed.", url: nil),
                LinkStep(
                    text: "Tap Test, then sign in to Spotify. The box turns green when Spotify answers.",
                    url: nil),
            ]
        case .appleMusic:
            return [
                LinkStep(text: "Tap Test.", url: nil),
                LinkStep(text: "Say yes when FLOWS asks to use Apple Music.", url: nil),
            ]
        case .smartcar:
            return [
                LinkStep(
                    text: "Open the Smartcar dashboard and make an app.", url: u("https://dashboard.smartcar.com/")),
                LinkStep(text: "Add this web address as a redirect: flows://smartcar", url: nil),
                LinkStep(text: "Paste the Client ID and the Client Secret here.", url: nil),
                LinkStep(
                    text: "Tap Test, then sign in to your car's account. The box turns green when the car answers.",
                    url: nil),
            ]
        case .other(let key):
            guard let info = otherKeys[key] else { return [] }
            return [
                LinkStep(text: "Open the \(info.label) page.", url: info.url),
                LinkStep(text: "Make an account and get a key.", url: nil),
                LinkStep(text: "Paste the key here.", url: nil),
                LinkStep(text: "Tap Test. The box turns green when it works.", url: nil),
            ]
        }
    }

    /// The driver changed a box: it goes grey until tested again.
    func noteEdited(_ f: LinkField) {
        edited.insert(f.key)
    }

    func boxState(_ f: LinkField) -> BoxState {
        let service = Self.service(for: f.key)
        let test: Int64
        switch results[service] {
        case .pass?: test = 1
        case .fail?: test = 2
        default: test = 0
        }
        switch flows_link_box_state(test, edited.contains(f.key)) {
        case 1: return .green
        case 2: return .red
        default: return .grey
        }
    }

    private static func service(for key: String) -> LinkService {
        switch key {
        case "spotify.clientID": return .spotify
        case "smartcar.id", "smartcar.secret": return .smartcar
        default: return .other(key)
        }
    }

    // MARK: - Testing

    /// Test the values. A pass stores them in the Keychain; a fail keeps
    /// nothing. `values` is keyed by field key.
    func test(_ s: LinkService, values: [String: String]) async -> LinkResult {
        // A key copied out of a message often comes with its quote marks.
        let wrapping = CharacterSet.whitespacesAndNewlines.union(
            CharacterSet(charactersIn: "\"'\u{201C}\u{201D}\u{2018}\u{2019}()"))
        let trimmed = values.mapValues { $0.trimmingCharacters(in: wrapping) }
        let result: LinkResult
        switch s {
        case .spotify:
            result = testSpotify(trimmed["spotify.clientID"] ?? "")
        case .appleMusic:
            #if os(macOS)
                // A Mac plays through the Music app, not MusicKit: the check
                // is whether FLOWS may send that app commands.
                result =
                    MusicController.shared.appleMusicReachable()
                    ? .pass
                    : .fail(
                        "FLOWS could not reach the Music app. Check System Settings, then Privacy & Security, then Automation."
                    )
            #else
                result =
                    await MusicKitCatalog.probe()
                    ? .pass
                    : .fail("Apple Music did not say yes. Check Settings, then Privacy, then Media & Apple Music.")
            #endif
        case .smartcar:
            result = testSmartcar(
                id: trimmed["smartcar.id"] ?? "", secret: trimmed["smartcar.secret"] ?? "")
        case .other(let key):
            result = await testOther(key, value: trimmed[key] ?? "")
        }
        results[s] = result
        for f in Self.fields(s) { edited.remove(f.key) }
        return result
    }

    /// The Client ID opens Spotify's own sign-in page; the box turns green
    /// when Spotify sends the driver back (owner, 2026-11-14: the box took
    /// only a one-hour token and refused the Client ID). The Client Secret
    /// is never asked for and never kept.
    private func testSpotify(_ id: String) -> LinkResult {
        guard !id.isEmpty else { return .fail("Paste the Client ID first.") }
        guard SpotifyWebAPI.looksLikeClientID(id) else {
            return .fail(
                "That is not a Client ID. It is 32 letters and numbers, on your Spotify app's page.")
        }
        let remote = SpotifyRemote.shared
        guard let url = remote.signInURL(clientID: id) else {
            return .fail("The Spotify page could not be made. Try again.")
        }
        remote.onSignIn = { [weak self] why in
            self?.results[.spotify] = why.map { .fail($0) } ?? .pass
        }
        #if os(iOS)
            UIApplication.shared.open(url)
        #elseif os(macOS)
            NSWorkspace.shared.open(url)
        #endif
        return .waiting("Sign in to Spotify in the page that opens, then come back.")
    }

    private func testSmartcar(id: String, secret: String) -> LinkResult {
        guard !id.isEmpty, !secret.isEmpty else {
            return .fail("Paste the Client ID and the Client Secret first.")
        }
        guard let car = AppModel.shared?.smartcar else {
            return .fail("The car link is not ready. Try again in a moment.")
        }
        car.clientID = id
        car.clientSecret = secret
        if car.connected { return .pass }
        return .waiting("Sign in to your car's account in the page that opens, then come back.")
    }

    /// Smartcar answered the sign-in: the box turns green.
    func smartcarConnected() {
        results[.smartcar] = .pass
        for f in Self.fields(.smartcar) { edited.remove(f.key) }
    }

    private func testOther(_ key: String, value: String) async -> LinkResult {
        guard !value.isEmpty else { return .fail("Paste the key first.") }
        guard let request = Self.otherRequest(key, value: value) else {
            return .fail("That service is not known.")
        }
        guard let (_, resp) = try? await ThrottledNet.fetch(request),
            let code = (resp as? HTTPURLResponse)?.statusCode
        else { return .fail("The service did not answer. Check your connection and try again.") }
        guard code == 200 else {
            // The number tells which: 401 or 403 is a wrong or switched-off
            // key, 429 is too many asks.
            return .fail(
                "The service did not accept that key (answer \(code)). Check it and paste it again.")
        }
        // The app's own property stores it in the Keychain.
        switch key {
        case "googlePlaces.key": AppModel.shared?.googlePlacesAPIKey = value
        case "yelp.key": AppModel.shared?.yelpAPIKey = value
        case "tomtom.key": AppModel.shared?.tomtomAPIKey = value
        default: SecureStore.set(value, for: key)
        }
        return .pass
    }

    private static func otherRequest(_ key: String, value: String) -> URLRequest? {
        switch key {
        case "tomtom.key":
            var c = URLComponents(string: "https://api.tomtom.com/search/2/search/coffee.json")
            c?.queryItems = [
                URLQueryItem(name: "key", value: value), URLQueryItem(name: "limit", value: "1"),
            ]
            return c?.url.map { URLRequest(url: $0, timeoutInterval: 10) }
        case "yelp.key":
            var c = URLComponents(string: "https://api.yelp.com/v3/businesses/search")
            c?.queryItems = [
                URLQueryItem(name: "location", value: "Chicago"),
                URLQueryItem(name: "limit", value: "1"),
            ]
            guard let url = c?.url else { return nil }
            var r = URLRequest(url: url, timeoutInterval: 10)
            r.setValue("Bearer \(value)", forHTTPHeaderField: "Authorization")
            return r
        case "googlePlaces.key":
            // The same service the app reads places from (Places API, New).
            // The older Places service refuses a key made for the new one,
            // which is why a good key used to fail here.
            guard let url = URL(string: "https://places.googleapis.com/v1/places:searchText")
            else { return nil }
            var r = URLRequest(url: url, timeoutInterval: 10)
            r.httpMethod = "POST"
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.setValue(value, forHTTPHeaderField: "X-Goog-Api-Key")
            r.setValue("places.id", forHTTPHeaderField: "X-Goog-FieldMask")
            r.httpBody = Data(#"{"textQuery":"coffee","pageSize":1}"#.utf8)
            return r
        default:
            return nil
        }
    }
}
