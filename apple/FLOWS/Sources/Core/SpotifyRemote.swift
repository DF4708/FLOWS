// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import CryptoKit
import Foundation

/// Pure request/response shapes for Spotify's Web API player endpoints —
/// split from the controller so FLOWSTests can pin them without a network.
enum SpotifyWebAPI {
    struct Call: Equatable {
        let method: String
        let path: String
    }

    static let apiBase = "https://api.spotify.com"

    static let playerState = Call(method: "GET", path: "/v1/me/player")
    static let next = Call(method: "POST", path: "/v1/me/player/next")
    static let previous = Call(method: "POST", path: "/v1/me/player/previous")

    /// The transport toggle: pause while playing, play while paused.
    static func playPauseCall(isPlaying: Bool) -> Call {
        Call(
            method: "PUT",
            path: isPlaying ? "/v1/me/player/pause" : "/v1/me/player/play")
    }

    static func shuffleCall(on: Bool) -> Call {
        Call(method: "PUT", path: "/v1/me/player/shuffle?state=\(on)")
    }

    /// Loop-all maps to Spotify's "context" repeat; anything else turns
    /// repeat off (FLOWS's play-order cycle has no single-track loop).
    static func repeatCall(all: Bool) -> Call {
        Call(method: "PUT", path: "/v1/me/player/repeat?state=\(all ? "context" : "off")")
    }

    static func urlRequest(
        for call: Call, token: String,
        body: Data? = nil
    ) -> URLRequest? {
        guard let url = URL(string: apiBase + call.path) else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = call.method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return request
    }

    /// Catalog search, playlists only — a genre/mood ask ("classic
    /// country") lands on a playable CONTEXT, which is what the play
    /// endpoint takes.
    static func searchCall(query: String) -> Call {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=+?")
        let q = query.addingPercentEncoding(withAllowedCharacters: allowed) ?? query
        // Five, so a null in first place (see parsePlaylistContext) is passed over.
        return Call(method: "GET", path: "/v1/search?q=\(q)&type=playlist&limit=5")
    }

    /// Search payload → the first playlist's (uri, name), nil when the
    /// catalog had nothing playable for the ask.
    static func parsePlaylistContext(_ data: Data) -> (uri: String, name: String)? {
        // Items one at a time: Spotify answers `null` in place of playlists
        // it no longer serves, and one null failed the whole `[[String:
        // Any]]` cast — the ask fell back to opening a search.
        guard
            let json = try? JSONSerialization.jsonObject(with: data)
                as? [String: Any],
            let items = (json["playlists"] as? [String: Any])?["items"] as? [Any],
            let first = items.lazy.compactMap({ $0 as? [String: Any] })
                .first(where: { ($0["uri"] as? String)?.isEmpty == false }),
            let uri = first["uri"] as? String
        else { return nil }
        return (uri: uri, name: first["name"] as? String ?? "Spotify")
    }

    /// Catalog search for a kind's playlists, ten of them: the run a genre
    /// button plays through (owner, 2026-11-14).
    static func playlistRunCall(query: String) -> Call {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=+?")
        let q = query.addingPercentEncoding(withAllowedCharacters: allowed) ?? query
        return Call(method: "GET", path: "/v1/search?q=\(q)&type=playlist&limit=10")
    }

    struct PlaylistHit: Equatable {
        let uri: String
        let name: String
    }

    /// Search payload → the playlists to play in turn. Spotify's own lists
    /// (the ones it keeps fresh) go first, each group in the order Spotify
    /// ranked it.
    static func parsePlaylistRun(_ data: Data) -> [PlaylistHit] {
        guard
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let items = (json["playlists"] as? [String: Any])?["items"] as? [Any]
        else { return [] }
        var own: [PlaylistHit] = []
        var others: [PlaylistHit] = []
        for case let item as [String: Any] in items {
            guard let uri = item["uri"] as? String, !uri.isEmpty else { continue }
            let hit = PlaylistHit(uri: uri, name: item["name"] as? String ?? "Spotify")
            if ((item["owner"] as? [String: Any])?["id"] as? String) == "spotify" {
                own.append(hit)
            } else {
                others.append(hit)
            }
        }
        return own + others
    }

    /// GET /v1/me/player payload → the playlist link it plays from, if it
    /// plays from a playlist.
    static func parseContextPlaylist(_ data: Data) -> String? {
        guard
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let context = json["context"] as? [String: Any],
            (context["type"] as? String) == "playlist",
            let uri = context["uri"] as? String, uri.hasPrefix("spotify:playlist:")
        else { return nil }
        return uri
    }

    /// Whether the player has run out: stopped at the very start of a song.
    /// A pause in the middle of a song is the driver's, not the end.
    static func parseRanOut(_ data: Data) -> Bool {
        guard
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let isPlaying = json["is_playing"] as? Bool
        else { return false }
        return !isPlaying && (json["progress_ms"] as? Int ?? 0) < 1500
    }

    static func playlistNameCall(uri: String) -> Call? {
        let id = uri.dropFirst("spotify:playlist:".count)
        guard uri.hasPrefix("spotify:playlist:"), !id.isEmpty,
            id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) })
        else { return nil }
        return Call(method: "GET", path: "/v1/playlists/\(id)?fields=name")
    }

    struct PlayerState: Equatable {
        let isPlaying: Bool
        let track: String
        let shuffle: Bool
        let repeatOn: Bool
    }

    /// GET /v1/me/player payload → the four fields the mini player shows.
    static func parsePlayerState(_ data: Data) -> PlayerState? {
        guard
            let json = try? JSONSerialization.jsonObject(with: data)
                as? [String: Any],
            let isPlaying = json["is_playing"] as? Bool
        else { return nil }
        let item = json["item"] as? [String: Any]
        return PlayerState(
            isPlaying: isPlaying,
            track: item?["name"] as? String ?? "",
            shuffle: json["shuffle_state"] as? Bool ?? false,
            repeatOn: (json["repeat_state"] as? String).map { $0 != "off" } ?? false)
    }

    /// Spotify's shuffle/repeat pair → the mini player's play-order cycle.
    static func order(shuffle: Bool, repeatOn: Bool) -> MusicController.PlayOrder {
        if shuffle { return .shuffle }
        return repeatOn ? .loop : .ordered
    }

    /// HTTP status → what the driver should DO, in plain words (nil = fine).
    /// Raw API errors are jargon; each case here names the one fix.
    static func plainWords(status: Int) -> String? {
        switch status {
        case 200...299: return nil
        case 401: return "Spotify sign-in ran out. Connect Spotify again in Settings."
        case 403: return "Spotify says no — remote control needs Spotify Premium."
        case 404: return "No Spotify player is on. Open Spotify and play one song first."
        case 429: return "Spotify is busy. Wait a moment and try again."
        default: return "Spotify didn't answer. Try again."
        }
    }
}

/// Signing in to Spotify (owner, 2026-11-14: the box refused a Client ID).
/// The app holds only the Client ID. Spotify's own page asks the driver, and
/// a one-time code check (PKCE) stands in for the Client Secret, which a
/// phone app must never carry.
extension SpotifyWebAPI {
    /// The return address the driver adds to their Spotify app.
    static let redirectURI = "flows://spotify"
    /// Read and steer the player, and read the driver's own playlists.
    static let scopes =
        "user-read-playback-state user-modify-playback-state "
        + "user-read-currently-playing playlist-read-private"

    struct Grant: Equatable {
        let access: String
        let refresh: String?
        let expiresIn: Double
    }

    /// A Spotify Client ID is 32 letters and digits. A pasted token or
    /// secret of another shape is turned away before any page opens.
    static func looksLikeClientID(_ text: String) -> Bool {
        text.utf8.count == 32
            && text.utf8.allSatisfy {
                (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0)
            }
    }

    private static let plainCharacters = Array(
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    /// A fresh one-time secret for one sign-in, from the system's own
    /// random source.
    static func newVerifier() -> String {
        var source = SystemRandomNumberGenerator()
        return String((0..<64).map { _ in plainCharacters.randomElement(using: &source) ?? "A" })
    }

    /// What Spotify is shown of the one-time secret: its SHA-256, in
    /// web-safe base 64 with no padding.
    static func challenge(verifier: String) -> String {
        Data(SHA256.hash(data: Data(verifier.utf8))).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func formEncoded(_ text: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }

    private static func form(_ pairs: [(String, String)]) -> String {
        pairs.map { "\($0.0)=\(formEncoded($0.1))" }.joined(separator: "&")
    }

    /// Spotify's sign-in page for this Client ID.
    static func authorizeURL(clientID: String, challenge: String, state: String) -> URL? {
        URL(
            string: "https://accounts.spotify.com/authorize?"
                + form([
                    ("client_id", clientID), ("response_type", "code"),
                    ("redirect_uri", redirectURI), ("code_challenge_method", "S256"),
                    ("code_challenge", challenge), ("scope", scopes), ("state", state),
                ]))
    }

    /// One ask of Spotify's token service.
    static func tokenRequest(_ pairs: [(String, String)]) -> URLRequest? {
        guard let url = URL(string: "https://accounts.spotify.com/api/token") else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(form(pairs).utf8)
        return request
    }

    static func parseGrant(_ data: Data) -> Grant? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let access = json["access_token"] as? String, !access.isEmpty
        else { return nil }
        let refresh = (json["refresh_token"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        return Grant(
            access: access, refresh: refresh,
            expiresIn: (json["expires_in"] as? NSNumber)?.doubleValue ?? 3600)
    }
}

/// OPTIONAL in-app Spotify transport — the Yelp/TomTom pattern: a key the
/// user supplies in Settings lights the feature up; without it the mini
/// player keeps the honest "Open Spotify" button.
///
/// True in-app Spotify control on iOS needs Spotify's own iOS SDK plus a
/// registered client key — a dependency this repo doesn't take. The Web API
/// covers play/pause/skip/shuffle against the user's ACTIVE Spotify device
/// (phone, car, speaker) using the user's own access token. The token is a
/// credential, so it lives in the Keychain (SecureStore), never UserDefaults.
/// macOS doesn't need any of this — Spotify.app is scripted directly over
/// Apple Events (MusicController's macOS branch, unchanged).
@MainActor
final class SpotifyRemote: ObservableObject {
    static let shared = SpotifyRemote()

    /// True when a token is present — gates the transport buttons.
    @Published private(set) var linked: Bool
    @Published private(set) var isPlaying = false
    @Published private(set) var trackName = ""
    @Published private(set) var playOrder: MusicController.PlayOrder = .ordered
    /// Plain-words line for the music menu ("open Spotify first", "token
    /// expired") — nil when everything works.
    @Published private(set) var status: String?

    private var token: String

    static let keychainKey = "spotify.token"

    /// The driver's Spotify app (its Client ID) and the long-lived pass
    /// Spotify gave at sign-in. Both are kept in the Keychain. The pass buys
    /// a fresh token each hour, so nothing is pasted again.
    static let clientKey = "spotify.clientID"
    static let refreshKey = "spotify.refresh"
    private var clientID: String
    private var refreshToken: String

    /// One sign-in under way: the Client ID it was started with, its
    /// one-time secret and the mark that ties Spotify's answer to this ask.
    private var pending: (clientID: String, verifier: String, state: String)?
    /// Told how a sign-in ended: nil when it worked, else why not.
    var onSignIn: ((String?) -> Void)?
    private var renewal: Task<Void, Never>?
    private var renewing = false

    private init() {
        token = SecureStore.get(Self.keychainKey) ?? ""
        linked = !token.isEmpty
        clientID = SecureStore.get(Self.clientKey) ?? ""
        refreshToken = SecureStore.get(Self.refreshKey) ?? ""
        // A token lasts an hour, so the one kept from last time is old.
        if !refreshToken.isEmpty {
            Task { [weak self] in await self?.renew() }
        }
    }

    // MARK: - Sign-in

    /// Spotify's sign-in page for this Client ID. Each ask gets a fresh
    /// one-time secret; an older ask's answer no longer fits.
    func signInURL(clientID id: String) -> URL? {
        let verifier = SpotifyWebAPI.newVerifier()
        let state = UUID().uuidString
        guard
            let url = SpotifyWebAPI.authorizeURL(
                clientID: id, challenge: SpotifyWebAPI.challenge(verifier: verifier), state: state)
        else { return nil }
        pending = (id, verifier, state)
        return url
    }

    /// Spotify sent the driver back (flows://spotify?code=...&state=...).
    /// An answer that does not carry this ask's own mark is turned away
    /// before its code is touched.
    func handleCallback(url: URL) async {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        func item(_ name: String) -> String? { items?.first(where: { $0.name == name })?.value }
        guard let ask = pending, item("state") == ask.state else {
            pending = nil
            onSignIn?("That sign-in did not match this app. Tap Test to try again.")
            return
        }
        pending = nil
        guard let code = item("code") else {
            onSignIn?("Spotify sign-in was stopped. Tap Test to try again.")
            return
        }
        let outcome = await grant(
            [
                ("grant_type", "authorization_code"), ("code", code),
                ("redirect_uri", SpotifyWebAPI.redirectURI), ("client_id", ask.clientID),
                ("code_verifier", ask.verifier),
            ])
        switch outcome {
        case .ok:
            clientID = ask.clientID
            SecureStore.set(clientID, for: Self.clientKey)
            onSignIn?(nil)
        case .rejected:
            onSignIn?(
                "Spotify said no. Check the Client ID, and that flows://spotify "
                    + "is a redirect address in your Spotify app.")
        case .unreachable:
            onSignIn?("Spotify did not answer. Check your connection and try again.")
        }
    }

    private enum GrantOutcome { case ok, rejected, unreachable }

    /// One ask of the token service. Only Spotify itself saying no (400 or
    /// 401) counts as a refusal; no answer or a server error says nothing
    /// about the sign-in.
    private func grant(_ pairs: [(String, String)]) async -> GrantOutcome {
        guard let request = SpotifyWebAPI.tokenRequest(pairs),
            let (data, resp) = try? await ThrottledNet.fetch(request),
            let code = (resp as? HTTPURLResponse)?.statusCode
        else { return .unreachable }
        guard code == 200, let got = SpotifyWebAPI.parseGrant(data) else {
            return code == 400 || code == 401 ? .rejected : .unreachable
        }
        if let fresh = got.refresh {
            refreshToken = fresh
            SecureStore.set(fresh, for: Self.refreshKey)
        }
        setToken(got.access)
        scheduleRenewal(after: got.expiresIn)
        return .ok
    }

    /// Buy the next token five minutes before this one ends.
    private func scheduleRenewal(after seconds: Double) {
        renewal?.cancel()
        let wait = min(max(seconds - 300, 60), 86_400)
        renewal = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            guard !Task.isCancelled else { return }
            await self?.renew()
        }
    }

    /// A fresh token from the long-lived pass. False when there is no pass,
    /// or Spotify ended it, or Spotify could not be reached.
    @discardableResult
    private func renew() async -> Bool {
        guard !renewing, !refreshToken.isEmpty, !clientID.isEmpty else { return false }
        renewing = true
        defer { renewing = false }
        let outcome = await grant(
            [
                ("grant_type", "refresh_token"), ("refresh_token", refreshToken),
                ("client_id", clientID),
            ])
        switch outcome {
        case .ok:
            return true
        case .rejected:
            // Spotify ended the sign-in: the pass is no good any more.
            refreshToken = ""
            SecureStore.set(nil, for: Self.refreshKey)
            status = SpotifyWebAPI.plainWords(status: 401)
            return false
        case .unreachable:
            scheduleRenewal(after: 360)
            return false
        }
    }

    /// From Settings (AppModel persists via SecureStore on its side too —
    /// this keeps the in-memory copy and the linked flag current).
    func setToken(_ newToken: String) {
        token = newToken.trimmingCharacters(in: .whitespacesAndNewlines)
        SecureStore.set(token, for: Self.keychainKey)
        linked = !token.isEmpty
        status = nil
        if !linked {
            // The token was cleared by hand: that ends the sign-in too, or
            // the next launch would buy a fresh token and link again.
            renewal?.cancel()
            refreshToken = ""
            SecureStore.set(nil, for: Self.refreshKey)
        }
        if linked { refresh(afterSeconds: 0) }
    }

    // MARK: - Transport (called by MusicController when Spotify is active)

    func playPause() {
        // Optimistic flip so the button answers instantly; the follow-up
        // state read corrects it if the command didn't land.
        let call = SpotifyWebAPI.playPauseCall(isPlaying: isPlaying)
        isPlaying.toggle()
        send(call)
        refresh(afterSeconds: 0.8)
    }

    /// Resume whatever Spotify last had queued (the music menu's row).
    func resume() {
        isPlaying = true
        send(SpotifyWebAPI.playPauseCall(isPlaying: false))
        refresh(afterSeconds: 0.8)
    }

    func skip() {
        send(SpotifyWebAPI.next)
        refresh(afterSeconds: 0.8)
    }

    func back() {
        send(SpotifyWebAPI.previous)
        refresh(afterSeconds: 0.8)
    }

    func setOrder(_ order: MusicController.PlayOrder) {
        playOrder = order
        send(SpotifyWebAPI.shuffleCall(on: order == .shuffle))
        send(SpotifyWebAPI.repeatCall(all: order == .loop))
    }

    /// Voice search-and-play ("play classic country in FLOWS"): find the
    /// best playlist for the ask and start it on the user's active device.
    /// Returns false — with a plain-words status — when the search missed
    /// or playback couldn't start, so the caller can fall back honestly.
    func playSearch(_ query: String) async -> Bool {
        endRun()  // the driver asked for something else
        guard linked,
            let searchRequest = SpotifyWebAPI.urlRequest(
                for: SpotifyWebAPI.searchCall(query: query), token: token),
            let (data, resp) = try? await ThrottledNet.fetch(searchRequest),
            (resp as? HTTPURLResponse)?.statusCode == 200,
            let hit = SpotifyWebAPI.parsePlaylistContext(data)
        else {
            status = "Couldn't find that on Spotify."
            return false
        }
        let body = try? JSONSerialization.data(
            withJSONObject: ["context_uri": hit.uri])
        guard
            let playRequest = SpotifyWebAPI.urlRequest(
                for: SpotifyWebAPI.playPauseCall(isPlaying: false),
                token: token, body: body),
            let (_, playResp) = try? await ThrottledNet.fetch(playRequest),
            let code = (playResp as? HTTPURLResponse)?.statusCode,
            SpotifyWebAPI.plainWords(status: code) == nil
        else {
            status =
                "Open Spotify and play one song first — "
                + "then the buttons here take over."
            return false
        }
        isPlaying = true
        trackName = hit.name
        status = nil
        refresh(afterSeconds: 0.8)
        return true
    }

    // MARK: - Start first, switch after (owner, 2026-11-14)

    /// Ask Spotify to play and say whether it really is. Nothing else in
    /// FLOWS changes until this says yes.
    func resumeAndConfirm() async -> Bool {
        guard linked,
            let request = SpotifyWebAPI.urlRequest(
                for: SpotifyWebAPI.playPauseCall(isPlaying: false), token: token)
        else { return false }
        _ = try? await ThrottledNet.fetch(request)
        for _ in 0..<4 {
            try? await Task.sleep(nanoseconds: 800_000_000)
            await fetchState()
            if isPlaying { return true }
        }
        return false
    }

    // MARK: - A kind's playlists, one after another

    /// The playlists a genre button is playing through, and which one.
    private var run: [SpotifyWebAPI.PlaylistHit] = []
    private var runIndex = 0
    private var runWatch: Task<Void, Never>?

    /// Play the kind's kept-fresh playlists in turn: the first, then the
    /// second when it runs out, and back to the first after the last.
    func playTopPlaylists(_ query: String) async -> Bool {
        guard linked,
            let request = SpotifyWebAPI.urlRequest(
                for: SpotifyWebAPI.playlistRunCall(query: query), token: token),
            let (data, resp) = try? await ThrottledNet.fetch(request),
            (resp as? HTTPURLResponse)?.statusCode == 200
        else {
            status = "Couldn't find that on Spotify."
            return false
        }
        let hits = SpotifyWebAPI.parsePlaylistRun(data)
        guard let first = hits.first, await playContext(uri: first.uri, name: first.name) else {
            if hits.isEmpty { status = "Couldn't find that on Spotify." }
            return false
        }
        run = hits
        runIndex = 0
        watchRun()
        return true
    }

    /// Play one playlist by its link.
    func playContext(uri: String, name: String) async -> Bool {
        endRun()
        let body = try? JSONSerialization.data(withJSONObject: ["context_uri": uri])
        guard linked,
            let request = SpotifyWebAPI.urlRequest(
                for: SpotifyWebAPI.playPauseCall(isPlaying: false), token: token, body: body),
            let (_, resp) = try? await ThrottledNet.fetch(request),
            let code = (resp as? HTTPURLResponse)?.statusCode,
            SpotifyWebAPI.plainWords(status: code) == nil
        else {
            status =
                "Open Spotify and play one song first — "
                + "then the buttons here take over."
            return false
        }
        isPlaying = true
        trackName = name
        status = nil
        refresh(afterSeconds: 0.8)
        return true
    }

    private func endRun() {
        runWatch?.cancel()
        runWatch = nil
        run = []
    }

    /// Looks every 20 seconds while a run plays; when the playlist has run
    /// out, the next one starts.
    private func watchRun() {
        runWatch?.cancel()
        runWatch = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 20_000_000_000)
                guard let self, !Task.isCancelled, self.linked, self.run.count > 1,
                    self.runIndex < self.run.count,
                    let request = SpotifyWebAPI.urlRequest(
                        for: SpotifyWebAPI.playerState, token: self.token),
                    let (data, resp) = try? await ThrottledNet.fetch(request),
                    (resp as? HTTPURLResponse)?.statusCode == 200
                else { continue }
                // Something else is on the air now: the run is over.
                if let on = SpotifyWebAPI.parseContextPlaylist(data),
                    on != self.run[self.runIndex].uri
                {
                    self.run = []
                    return
                }
                guard SpotifyWebAPI.parseRanOut(data) else { continue }
                let kept = self.run
                let next = (self.runIndex + 1) % kept.count
                guard await self.playContext(uri: kept[next].uri, name: kept[next].name) else { return }
                self.run = kept
                self.runIndex = next
                self.watchRun()
                return
            }
        }
    }

    /// The playlist Spotify is playing right now, with its name.
    func playlistOnAir() async -> (key: String, name: String)? {
        guard linked,
            let request = SpotifyWebAPI.urlRequest(for: SpotifyWebAPI.playerState, token: token),
            let (data, resp) = try? await ThrottledNet.fetch(request),
            (resp as? HTTPURLResponse)?.statusCode == 200,
            let uri = SpotifyWebAPI.parseContextPlaylist(data),
            let nameCall = SpotifyWebAPI.playlistNameCall(uri: uri),
            let nameRequest = SpotifyWebAPI.urlRequest(for: nameCall, token: token),
            let (nameData, nameResp) = try? await ThrottledNet.fetch(nameRequest),
            (nameResp as? HTTPURLResponse)?.statusCode == 200,
            let json = try? JSONSerialization.jsonObject(with: nameData) as? [String: Any],
            let name = json["name"] as? String, !name.isEmpty
        else { return nil }
        return (uri, name)
    }

    // MARK: - Wire

    private func send(_ call: SpotifyWebAPI.Call, retried: Bool = false) {
        guard linked,
            let request = SpotifyWebAPI.urlRequest(for: call, token: token)
        else { return }
        Task { [weak self] in
            guard let (_, resp) = try? await ThrottledNet.fetch(request),
                let code = (resp as? HTTPURLResponse)?.statusCode
            else {
                await MainActor.run { self?.status = "Spotify didn't answer. Try again." }
                return
            }
            // An hour-old token: buy a fresh one and send the command again.
            if code == 401, !retried, await self?.renew() == true {
                await MainActor.run { self?.send(call, retried: true) }
                return
            }
            await MainActor.run { self?.status = SpotifyWebAPI.plainWords(status: code) }
        }
    }

    /// When the player state was last READ from Spotify. `isPlaying` is
    /// otherwise only what FLOWS's own commands left it: false at launch,
    /// and wrong when the music was started in Spotify's own app.
    private(set) var stateReadAt: Date?

    /// Read the state now unless it was read within `maxAge` seconds — for
    /// a caller that is about to decide on `isPlaying` (Siri's play/pause).
    func refreshStateIfStale(maxAge: TimeInterval = 20) async {
        if let at = stateReadAt, Date().timeIntervalSince(at) < maxAge { return }
        await fetchState()
    }

    /// Read the real player state a beat after a command (Spotify's player
    /// state settles server-side after the command returns — the same
    /// lesson as the macOS refreshSoon).
    private func refresh(afterSeconds delay: Double) {
        guard linked else { return }
        Task { [weak self] in
            if delay > 0 {
                try? await Task.sleep(nanoseconds: UInt64(min(delay, 60) * 1_000_000_000))
            }
            await self?.fetchState()
        }
    }

    private func fetchState(retried: Bool = false) async {
        guard linked,
            let request = SpotifyWebAPI.urlRequest(
                for: SpotifyWebAPI.playerState,
                token: token),
            let (data, resp) = try? await ThrottledNet.fetch(request),
            let code = (resp as? HTTPURLResponse)?.statusCode
        else { return }
        if code == 200, let state = SpotifyWebAPI.parsePlayerState(data) {
            isPlaying = state.isPlaying
            trackName = state.track
            playOrder = SpotifyWebAPI.order(
                shuffle: state.shuffle,
                repeatOn: state.repeatOn)
            status = nil
            stateReadAt = Date()
        } else if code == 204 {
            // 204 = token fine, but no Spotify device is active.
            isPlaying = false
            status =
                "Open Spotify and play one song first — "
                + "then the buttons here take over."
            stateReadAt = Date()
        } else if code == 401, !retried, await renew() {
            await fetchState(retried: true)
        } else {
            status = SpotifyWebAPI.plainWords(status: code)
        }
    }
}
