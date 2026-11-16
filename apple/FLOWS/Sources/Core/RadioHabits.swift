// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import Foundation

/// What the radio card learns from use (owner, 2026-11-14): which radio type
/// is played most, which kinds are picked most, and the driver's own
/// playlists. The card puts the most used first.
///
/// It is behaviour, so it is sealed on this device (SecureBehaviorStore) and
/// "Erase everything FLOWS has learned" clears it.
@MainActor
final class RadioHabits: ObservableObject {
    static let shared = RadioHabits()

    /// The four radio types on the card, in the order a new driver sees.
    enum Band: String, Codable, CaseIterable, Identifiable {
        case amfm, streaming, scanner, emergency
        var id: String { rawValue }
    }

    /// A playlist the driver added with "+ Add".
    struct Playlist: Codable, Equatable, Identifiable {
        /// The service it plays on (MusicProvider.rawValue).
        var provider: String
        /// What the service plays it by: a Spotify link, or the playlist's
        /// own name in Apple Music.
        var key: String
        var name: String
        var uses: Int
        var id: String { provider + "|" + key }
        /// The first ten letters, which is all a button holds.
        var chipTitle: String { String(name.prefix(10)) }
    }

    struct Stored: Codable, Equatable {
        var bandUses: [String: Int] = [:]
        /// A count that only goes up, so "used last" needs no clock.
        var bandLast: [String: Int] = [:]
        var tick = 0
        var stationKinds: [String: Int] = [:]
        var streamKinds: [String: Int] = [:]
        var playlists: [Playlist] = []
    }

    /// The most playlists kept; the least used goes first.
    static let maxPlaylists = 24

    @Published private(set) var stored: Stored
    private let url: URL

    init(directory: URL? = nil) {
        let dir =
            directory
            ?? (try? FileManager.default.url(
                for: .applicationSupportDirectory, in: .userDomainMask,
                appropriateFor: nil, create: true))
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        url = dir.appendingPathComponent("flows_radio_habits.json")
        stored = SecureBehaviorStore.load(Stored.self, from: url) ?? Stored()
    }

    private func save() { SecureBehaviorStore.save(stored, to: url) }

    // MARK: counting

    func used(_ band: Band) {
        stored.tick += 1
        stored.bandUses[band.rawValue, default: 0] += 1
        stored.bandLast[band.rawValue] = stored.tick
        save()
    }

    func usedStationKind(_ kind: String) {
        stored.stationKinds[kind, default: 0] += 1
        used(.amfm)
    }

    func usedStreamKind(_ kind: String) {
        stored.streamKinds[kind, default: 0] += 1
        used(.streaming)
    }

    func usedPlaylist(id: String) {
        guard let i = stored.playlists.firstIndex(where: { $0.id == id }) else { return }
        stored.playlists[i].uses += 1
        used(.streaming)
    }

    /// Keep a playlist the driver started in the streaming app. One already
    /// kept is not added twice.
    func addPlaylist(provider: String, key: String, name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, !name.isEmpty else { return }
        let new = Playlist(provider: provider, key: key, name: name, uses: 0)
        guard !stored.playlists.contains(where: { $0.id == new.id }) else { return }
        stored.playlists.append(new)
        if stored.playlists.count > Self.maxPlaylists,
            let least = stored.playlists.dropLast().enumerated().min(by: { $0.element.uses < $1.element.uses })
        {
            stored.playlists.remove(at: least.offset)
        }
        save()
    }

    func erase() {
        stored = Stored()
        SecureBehaviorStore.shred(url)
    }

    // MARK: order (pure)

    /// The radio types, most used first; equal counts keep the one used
    /// last ahead, then the starting order.
    nonisolated static func bandOrder(
        uses: [String: Int], last: [String: Int]
    ) -> [Band] {
        Band.allCases.enumerated().sorted { a, b in
            let ua = uses[a.element.rawValue] ?? 0
            let ub = uses[b.element.rawValue] ?? 0
            if ua != ub { return ua > ub }
            let la = last[a.element.rawValue] ?? 0
            let lb = last[b.element.rawValue] ?? 0
            if la != lb { return la > lb }
            return a.offset < b.offset
        }.map(\.element)
    }

    /// Buttons in a row: most picked on the left; equal counts go A to Z.
    nonisolated static func chipOrder<T>(
        _ items: [T], title: (T) -> String, uses: (T) -> Int
    ) -> [T] {
        items.sorted { a, b in
            let ua = uses(a)
            let ub = uses(b)
            if ua != ub { return ua > ub }
            return title(a).localizedCaseInsensitiveCompare(title(b)) == .orderedAscending
        }
    }

    var bandOrder: [Band] { Self.bandOrder(uses: stored.bandUses, last: stored.bandLast) }
}

/// The weather radio that turns itself on (owner, 2026-11-14): while the
/// driver is inside a red area under a weather alert, the Emergency radio
/// weather station comes on by itself. Once for each alert, so a driver who
/// turns it off is not overruled a minute later.
enum ForcedWeatherRadio {
    /// One check point of the live watch window.
    struct Mark {
        /// How far the check point is from the vehicle.
        let meters: Double
        let band: RiskBand
        /// The weather alert covering it, if any.
        let alertID: String?
    }

    /// A check point this close counts as where the driver is.
    static let hereMeters = 8_000.0

    /// The alert to turn the weather radio on for, or nil: the check point
    /// nearest the vehicle is close by, red, under a weather alert, and that
    /// alert has not turned the radio on before.
    static func alertToPlay(marks: [Mark], alreadyPlayed: Set<String>) -> String? {
        guard let here = marks.min(by: { $0.meters < $1.meters }),
            here.meters <= hereMeters, here.band == .red,
            let alert = here.alertID, !alert.isEmpty, !alreadyPlayed.contains(alert)
        else { return nil }
        return alert
    }
}
