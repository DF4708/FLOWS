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

    /// A test launch can start silent (`-flows.walkthrough.muted YES`, owner
    /// 2026-11-15); the mute button still turns the radio on.
    @Published private(set) var isMuted: Bool = {
        #if DEBUG
            UserDefaults.standard.bool(forKey: "flows.walkthrough.muted")
        #else
            false
        #endif
    }()
    @Published private(set) var current: WalkthroughStation?
    /// True only while sound is really coming out of the station (not while
    /// it is still loading, stalled or stopped). The drawn radio moves on this.
    @Published private(set) var isPlaying = false
    private var player: AVPlayer?
    private var watch: NSKeyValueObservation?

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
        watch = p.observe(\.timeControlStatus, options: [.initial, .new]) { [weak self] player, _ in
            let playing = player.timeControlStatus == .playing
            Task { @MainActor in self?.isPlaying = playing }
        }
        p.play()
        player = p
        current = station
    }

    func stop() {
        fade?.cancel()
        fade = nil
        watch?.invalidate()
        watch = nil
        isPlaying = false
        player?.pause()
        player = nil
        current = nil
    }

    private var fade: Task<Void, Never>?

    /// The walkthrough ended: the music gets quieter over `seconds`, then
    /// stops (owner, 2026-11-14). A new `start` or a `stop` ends the fade.
    func fadeOut(seconds: Double = 2) {
        guard let fading = player, fade == nil else { return }
        let from = fading.volume
        fade = Task { [weak self] in
            let steps = 20
            for step in 1...steps {
                try? await Task.sleep(for: .milliseconds(Int(seconds * 1000) / steps))
                if Task.isCancelled { return }
                fading.volume = from * Float(steps - step) / Float(steps)
            }
            guard let self, self.player === fading else { return }
            self.fade = nil
            self.stop()
        }
    }

    func setMuted(_ muted: Bool) {
        isMuted = muted
        player?.isMuted = muted
    }
}
