// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import FlowsBridge
import Foundation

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
                    key: "spotify.token", label: "Spotify token",
                    whereToGetURL: URL(string: "https://developer.spotify.com/documentation/web-api")!,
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

    static func steps(_ s: LinkService) -> [LinkStep] {
        func u(_ t: String) -> URL? { URL(string: t) }
        switch s {
        case .spotify:
            return [
                LinkStep(
                    text: "Open the Spotify developer page.",
                    url: u("https://developer.spotify.com/documentation/web-api")),
                LinkStep(text: "Make an app and get a token that can control the player.", url: nil),
                LinkStep(text: "Paste the token here.", url: nil),
                LinkStep(text: "Tap Test. The box turns green when it works.", url: nil),
            ]
        case .appleMusic:
            return [
                LinkStep(text: "Tap Test.", url: nil),
                LinkStep(text: "Say yes when your phone asks to use Apple Music.", url: nil),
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
        case "spotify.token": return .spotify
        case "smartcar.id", "smartcar.secret": return .smartcar
        default: return .other(key)
        }
    }

    // MARK: - Testing

    /// Test the values. A pass stores them in the Keychain; a fail keeps
    /// nothing. `values` is keyed by field key.
    func test(_ s: LinkService, values: [String: String]) async -> LinkResult {
        let trimmed = values.mapValues { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let result: LinkResult
        switch s {
        case .spotify:
            result = await testSpotify(trimmed["spotify.token"] ?? "")
        case .appleMusic:
            result =
                await MusicKitCatalog.probe()
                ? .pass : .fail("Apple Music did not say yes. Check Settings, then Privacy, then Media & Apple Music.")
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

    private func testSpotify(_ token: String) async -> LinkResult {
        guard !token.isEmpty else { return .fail("Paste the token first.") }
        switch await SpotifyRemote.probe(token: token) {
        case .some(true):
            SpotifyRemote.shared.setToken(token)
            AppModel.shared?.spotifyWebToken = token
            return .pass
        case .some(false):
            return .fail("Spotify did not accept that token. Make a new one and paste it again.")
        case .none:
            return .fail("Spotify did not answer. Check your connection and try again.")
        }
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
        guard let (data, resp) = try? await ThrottledNet.fetch(request),
            let code = (resp as? HTTPURLResponse)?.statusCode
        else { return .fail("The service did not answer. Check your connection and try again.") }
        let accepted: Bool
        if key == "googlePlaces.key" {
            // Google answers 200 with a status word in the body.
            let body = String(data: data, encoding: .utf8) ?? ""
            accepted = code == 200 && !body.contains("REQUEST_DENIED") && !body.contains("INVALID_REQUEST")
        } else {
            accepted = code == 200
        }
        guard accepted else {
            return .fail("The service did not accept that key. Check it and paste it again.")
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
            var c = URLComponents(string: "https://maps.googleapis.com/maps/api/place/autocomplete/json")
            c?.queryItems = [
                URLQueryItem(name: "input", value: "coffee"), URLQueryItem(name: "key", value: value),
            ]
            return c?.url.map { URLRequest(url: $0, timeoutInterval: 10) }
        default:
            return nil
        }
    }
}

extension SpotifyRemote {
    /// Ask Spotify whether `token` works. true = accepted (200, or 204 when
    /// no player is open), false = refused, nil = no answer.
    nonisolated static func probe(token: String) async -> Bool? {
        guard let request = SpotifyWebAPI.urlRequest(for: SpotifyWebAPI.playerState, token: token),
            let (_, resp) = try? await ThrottledNet.fetch(request),
            let code = (resp as? HTTPURLResponse)?.statusCode
        else { return nil }
        if code == 200 || code == 204 { return true }
        if code == 401 || code == 403 { return false }
        return nil
    }
}
