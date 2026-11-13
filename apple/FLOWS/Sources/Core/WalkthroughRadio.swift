// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import AVFoundation
import FlowsBridge
import Foundation

struct WalkthroughStation: Equatable, Sendable {
    let name: String
    let url: URL
    let region: String
}

/// The one radio station that plays during the first-run walkthrough (E3).
/// The table is Resources/walkthrough_stations.tsv (region, name, url, source, checked); the
/// pick, and the regions that never get a station, are in
/// rust/flows-core/src/walkthrough_radio.rs.
@MainActor
final class WalkthroughRadio: ObservableObject {
    static let shared = WalkthroughRadio()

    @Published private(set) var isMuted = false
    @Published private(set) var current: WalkthroughStation?
    private var player: AVPlayer?

    private static let table: [WalkthroughStation] = {
        guard let url = Bundle.main.url(forResource: "walkthrough_stations", withExtension: "tsv"),
            let text = try? String(contentsOf: url, encoding: .utf8)
        else { return [] }
        return text.split(whereSeparator: \.isNewline).compactMap { line in
            guard !line.hasPrefix("#") else { return nil }
            let c = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard c.count >= 3, let u = URL(string: c[2]), u.scheme == "https" else { return nil }
            return WalkthroughStation(name: c[1], url: u, region: c[0])
        }
    }()

    /// The station for a region code ("US"), or nil when there is none. The
    /// device's own region is used when `region` is nil.
    static func station(region: String?) -> WalkthroughStation? {
        let code = region ?? Locale.current.region?.identifier ?? ""
        guard !code.isEmpty, !table.isEmpty else { return nil }
        let regions = table.map(\.region)
        let joined = regions.joined()
        let lens = regions.map { Int64($0.utf8.count) }
        let found = lens.lent { l in flows_wt_radio_pick(code, joined, l, Int64(regions.count)) }
        guard found >= 0, Int(found) < table.count else { return nil }
        return table[Int(found)]
    }

    func start(_ station: WalkthroughStation) {
        stop()
        #if os(iOS)
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try? AVAudioSession.sharedInstance().setActive(true)
        #endif
        let p = AVPlayer(url: station.url)
        p.isMuted = isMuted
        p.play()
        player = p
        current = station
    }

    func stop() {
        player?.pause()
        player = nil
        current = nil
    }

    func setMuted(_ muted: Bool) {
        isMuted = muted
        player?.isMuted = muted
    }
}
