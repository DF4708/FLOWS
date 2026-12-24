// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import AVFoundation
import CoreLocation
import FlowsBridge
import Foundation

#if os(iOS)
    import MediaPlayer
    import UIKit
#endif

/// Trucker radio: play highway-relevant broadcasts through the app.
///
/// Phone hardware has no VHF/CB receiver, so live listening rides INTERNET
/// RELAYS of those frequencies (NOAA Weather Radio relays, highway advisory
/// relays). Channels are user-configurable: drop a `trucker_radio.json`
/// (array of {"name", "detail", "url"}) into the app's Application Support
/// directory — or use the bundled defaults. Streams that are offline fail
/// soft with a status message, never a hang.
///
/// The frequency GUIDE below is reference for the cab's actual radio: which
/// CB channels and NOAA WX frequencies matter on a haul.
@MainActor
final class TruckerRadio: ObservableObject {
    struct Channel: Codable, Identifiable, Equatable {
        var name: String
        var detail: String
        /// Stream URL (internet relay). Empty = reference-only entry.
        var url: String
        /// Transmitter city coordinates (bundled list) — drive the
        /// nearest-by-GPS auto-tune. nil on scraped entries until merged.
        var latitude: Double?
        var longitude: Double?

        var id: String { name }
        /// ATS blocks cleartext, so an http relay URL (user-supplied lists
        /// sometimes carry them) would fail silently — the relay hosts all
        /// serve the same stream over TLS, so upgrade the scheme here.
        var streamURL: URL? {
            guard !url.isEmpty else { return nil }
            let secured =
                url.hasPrefix("http://")
                ? "https://" + url.dropFirst("http://".count)
                : url
            return URL(string: secured)
        }
    }

    /// Reference card: what to tune on the physical radio.
    static let frequencyGuide: [(String, String)] = [
        ("CB 19 (27.185 MHz)", "Highway channel — traffic, hazards, E/W convention"),
        ("CB 17 (27.165 MHz)", "N/S highway channel (West Coast convention)"),
        ("CB 9 (27.065 MHz)", "Emergency + motorist assistance (monitored)"),
        ("NOAA WX 162.400–162.550 MHz", "Weather Radio — 7 channels, all-hazards alerts"),
        ("Highway Advisory 530/1610 kHz AM", "State DOT advisories near construction/incidents"),
    ]

    /// Two-or-three plain words on WHY you'd tune a channel — the radio
    /// card's car-radio line stays one breath instead of a paragraph.
    static func shortPurpose(_ channel: String) -> String {
        // flows_core::recents_and_rides::radio_purpose; the words are the UI's.
        switch flows_rides_radio_purpose(channel) {
        case 0: return "traffic"
        case 1: return "west-coast traffic"
        case 2: return "emergency help"
        case 3: return "weather alerts"
        default: return "road work alerts"
        }
    }

    /// The AM/FM dial position for channels a NORMAL car radio can tune —
    /// nil for CB and weather-band channels, which need their own sets.
    /// Outside trucker mode the radio card lists only these.
    static func carBandLabel(_ channel: String) -> String? {
        flows_rides_radio_is_car_band(channel) ? "AM 530 or 1610 kHz" : nil
    }

    @Published private(set) var channels: [Channel] {
        didSet { stationCache = nil }
    }
    /// `tunableStations`, built once per station list: it was rebuilt
    /// on every GPS fix, about 67 bridge calls each, for positions that
    /// change only when the list does.
    private var stationCache: [RadioTuning.Station]?
    @Published private(set) var playingChannelID: String?
    @Published private(set) var status: String?
    /// A weather station the driver chose by hand over the nearest one (the
    /// radio card's picker). Auto-tune leaves it on the air; stopping or
    /// tuning anything else lets go of it.
    private(set) var pinnedChannelID: String?
    /// The weather relay FLOWS itself tuned to watch for alerts, if any; it
    /// follows the drive even when the sound is not the relay (V5). Nothing
    /// tunes one for FLOWS yet, so only the playing-weather rule applies.
    var monitoringWeatherID: String?

    /// The last channel play() tuned (any kind — NOAA relay or AM/FM),
    /// persisted so the lock-screen play button and Siri have a target
    /// after a stop or relaunch.
    private(set) var lastPlayed: Channel?
    private static let lastPlayedKey = "flows.radio.lastPlayed"

    /// "Erase everything FLOWS has learned": the tuner follows the nearest
    /// transmitter, so the last station says where the driver last was.
    func eraseLastPlayed() {
        lastPlayed = nil
        UserDefaults.standard.removeObject(forKey: Self.lastPlayedKey)
    }

    // MARK: station queue (radio as a music service)

    /// A genre/search result set the driver moves through like a
    /// playlist: "play rock" fills this, next/previous walk it.
    @Published private(set) var queue: [Channel] = []
    @Published private(set) var queueIndex = 0
    /// True while the stream is paused (radio's "mute" — the connection
    /// is dropped to save data; resuming re-tunes LIVE, since a live
    /// broadcast has no "where you left off").
    @Published private(set) var isPaused = false
    /// What the queue was built from ("rock") — names the genre in
    /// announcements and drives the offline handoff's like-for-like pick.
    @Published private(set) var queueLabel = ""

    /// Wrap-around step through a queue — pure so the walk is pinned.
    /// Returns 0 for an empty queue (nothing to play).
    nonisolated static func advance(index: Int, count: Int, by step: Int) -> Int {
        Int(flows_rides_radio_advance(Int64(index), Int64(count), Int64(step)))
    }

    /// Start a genre/search result set: play the first station and keep
    /// the rest queued for next/previous.
    func playQueue(_ channels: [Channel], label: String, startAt: Int = 0) {
        guard !channels.isEmpty else { return }
        let start = max(0, min(startAt, channels.count - 1))
        play(channels[start], clearQueue: false)
        queue = channels
        queueLabel = label
        queueIndex = start
    }

    /// Next station of the same genre (wraps). Returns what it tuned.
    @discardableResult
    func nextStation() -> Channel? { step(by: 1) }

    @discardableResult
    func previousStation() -> Channel? { step(by: -1) }

    private func step(by delta: Int) -> Channel? {
        guard !queue.isEmpty else { return nil }
        queueIndex = Self.advance(index: queueIndex, count: queue.count, by: delta)
        let channel = queue[queueIndex]
        play(channel, clearQueue: false)
        return channel
    }

    /// The transport pause: silence the station and drop the stream
    /// (a paused live stream would otherwise keep burning cellular
    /// data). Resuming re-tunes to LIVE.
    func pauseOrResume() {
        if isPaused {
            // The genre or search queue stays: resuming wiped it, and the
            // next skip started "stations near you" instead of rock.
            if let channel = lastPlayed { play(channel, clearQueue: false) }
            return
        }
        guard playingChannelID != nil else {
            // Nothing playing: resume the last station instead.
            if let channel = lastPlayed { play(channel) }
            return
        }
        player?.pause()
        isPaused = true
        status = "Paused — press play to go back on air."
        handBackSession()
    }

    private var player: AVPlayer?

    /// Under a spoken line (VoiceAnnouncer.duckOwnAudio): the station plays
    /// at a quarter volume, then comes back.
    private var ducked = false
    func duck(_ on: Bool) {
        ducked = on
        player?.volume = on ? 0.25 : 1
    }

    /// The radio went quiet: the audio session goes back, so the driver's
    /// own music isn't left ducked under a session nothing is using (a line
    /// spoken while the radio played set a ducking one, and the radio
    /// counted as FLOWS's own sound so it was never handed back).
    private func handBackSession() {
        #if os(iOS)
            VoiceAnnouncer.shared.releaseSessionWhenQuiet()
        #endif
    }

    /// A phone call, Siri or another app took the audio: the station is
    /// paused as far as FLOWS knows too — it kept "playing", so "play in
    /// FLOWS" answered "Playing." to silence, the session was never handed
    /// back, and the next auto-retune brought the radio back on its own —
    /// and comes back when the interruption says it may.
    private var interruptionObserver: NSObjectProtocol?
    private var pausedByInterruption = false
    private func observeInterruptions() {
        #if os(iOS)
            interruptionObserver = NotificationCenter.default.addObserver(
                forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
            ) { [weak self] note in
                let info = note.userInfo
                let type = (info?[AVAudioSessionInterruptionTypeKey] as? UInt)
                    .flatMap(AVAudioSession.InterruptionType.init(rawValue:))
                let options =
                    (info?[AVAudioSessionInterruptionOptionKey] as? UInt)
                    .map(AVAudioSession.InterruptionOptions.init(rawValue:)) ?? []
                Task { @MainActor in
                    guard let self else { return }
                    switch type {
                    case .began?:
                        guard self.playingChannelID != nil, !self.isPaused else { return }
                        self.player?.pause()
                        self.isPaused = true
                        self.pausedByInterruption = true
                        self.status = "Paused — press play to go back on air."
                    case .ended?:
                        guard self.pausedByInterruption else { return }
                        self.pausedByInterruption = false
                        if options.contains(.shouldResume), self.isPaused { self.pauseOrResume() }
                    default:
                        break
                    }
                }
            }
        #endif
    }

    /// Run just before a station starts — the one place the other players
    /// are told to stop (AppModel wires it to MusicController.pauseForRadio).
    var onWillPlay: (() -> Void)?

    /// True when channels came from the user's Application Support
    /// trucker_radio.json — that list WINS and the relay scrape must not
    /// replace it (it was silently wiping custom stations every launch).
    private let usingCustomList: Bool

    init() {
        let dir = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first
        usingCustomList =
            dir.map {
                FileManager.default.fileExists(
                    atPath: $0.appendingPathComponent("trucker_radio.json").path)
            } ?? false
        channels = Self.loadChannels()
        if let data = UserDefaults.standard.data(forKey: Self.lastPlayedKey) {
            lastPlayed = try? JSONDecoder().decode(Channel.self, from: data)
        }
        configureRemoteCommands()
        observeInterruptions()
        // Relay hosts rotate stations — refresh the live list once per
        // launch and prune entries that stopped streaming.
        Task { await refreshStations() }
    }

    /// Lock-screen / steering-wheel transport for the radio (iOS): play
    /// resumes the last channel, pause and stop end it. Without these the
    /// background-audio session shows a dead now-playing card.
    private func configureRemoteCommands() {
        #if os(iOS)
            let center = MPRemoteCommandCenter.shared()
            center.playCommand.addTarget { @Sendable [weak self] _ in
                Task { @MainActor in
                    if let self, self.playingChannelID == nil, let last = self.lastPlayed {
                        self.play(last)
                    }
                }
                return .success
            }
            center.pauseCommand.addTarget { @Sendable [weak self] _ in
                Task { @MainActor in self?.stop() }
                return .success
            }
            center.stopCommand.addTarget { @Sendable [weak self] _ in
                Task { @MainActor in self?.stop() }
                return .success
            }
            center.togglePlayPauseCommand.addTarget { @Sendable [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    if self.playingChannelID != nil {
                        self.stop()
                    } else if let last = self.lastPlayed {
                        self.play(last)
                    }
                }
                return .success
            }
        #endif
    }

    /// The lock-screen card: station name + live-stream flag (no scrubber).
    private func updateNowPlaying(_ channel: Channel?) {
        #if os(iOS)
            guard let channel else {
                MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
                return
            }
            MPNowPlayingInfoCenter.default().nowPlayingInfo = [
                MPMediaItemPropertyTitle: channel.name,
                MPMediaItemPropertyArtist: channel.detail,
                MPNowPlayingInfoPropertyIsLiveStream: true,
            ]
        #endif
    }

    /// Re-scrape the weatherusa relay directory (the bundled list rots —
    /// stations move hosts); keeps the bundle as fallback.
    func refreshStations() async {
        guard let url = URL(string: "https://www.weatherusa.net/radio"),
            let (data, resp) = try? await ThrottledNet.fetch(url),
            (resp as? HTTPURLResponse)?.statusCode == 200,
            let html = String(data: data, encoding: .utf8),
            // A user's own list wins: the scrape must not replace it.
            !usingCustomList,
            let refreshed = Self.relayChannels(fromDirectory: html, bundled: Self.loadChannels())
        else { return }
        channels = refreshed
    }

    /// The NOAA relays the weatherusa directory page lists, each carrying the
    /// bundled transmitter's coordinates when a bundled station has the same
    /// callsign (so nearest-by-GPS keeps working after a refresh); nil when
    /// the page lists fewer than ten, which is a page that did not parse
    /// rather than a directory that shrank. Pure, so a frozen oracle can pin
    /// it without building a TruckerRadio (whose init reads the user's files).
    nonisolated static func relayChannels(
        fromDirectory html: String,
        bundled: [Channel]
    ) -> [Channel]? {
        // flows_core::recents_and_rides::relay_spans: 1, then per relay the
        // link's and the label's byte ranges in the page and the bundled
        // station whose coordinates it carries (-1 for none); 0 for a page
        // that did not parse.
        let names = RustTextColumn(bundled.map(\.name))
        let located: [UInt8] =
            bundled.isEmpty
            ? [0]
            : bundled.map { $0.latitude != nil && $0.longitude != nil ? 1 : 0 }
        let answer = names.with { joined, lengths, _ in
            located.lent { l in
                Array(flows_rides_relay_channels(html, joined, lengths, l, Int64(bundled.count)))
            }
        }
        guard answer.first == 1, answer.count % 5 == 1 else { return nil }
        let bytes = Array(html.utf8)
        func text(_ a: Int64, _ b: Int64) -> String {
            String(decoding: bytes[Int(a)..<Int(b)], as: UTF8.self)
        }
        return stride(from: 1, to: answer.count, by: 5).map { i in
            var c = Channel(
                name: "NOAA WX " + text(answer[i + 2], answer[i + 3]),
                detail: "NOAA Weather Radio relay (weatherusa.net)",
                url: text(answer[i], answer[i + 1]))
            let k = Int(answer[i + 4])
            if k >= 0 {
                c.latitude = bundled[k].latitude
                c.longitude = bundled[k].longitude
            }
            return c
        }
    }

    private static func loadChannels() -> [Channel] {
        // User-supplied list wins (Application Support/trucker_radio.json).
        if let dir = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first {
            let custom = dir.appendingPathComponent("trucker_radio.json")
            if let data = try? Data(contentsOf: custom),
                let parsed = try? JSONDecoder().decode([Channel].self, from: data),
                !parsed.isEmpty
            {
                return parsed
            }
        }
        // Bundled defaults: the weatherusa.net public NOAA Weather Radio
        // relays (67 stations, verified streaming audio/mpeg at build time).
        if let url = Bundle.main.url(forResource: "nwr_stations", withExtension: "json"),
            let data = try? Data(contentsOf: url),
            let parsed = try? JSONDecoder().decode([Channel].self, from: data),
            !parsed.isEmpty
        {
            return parsed
        }
        return [
            Channel(
                name: "NOAA Weather Radio",
                detail: "Add your area's relay stream URL (trucker_radio.json)",
                url: "")
        ]
    }

    private var statusObservation: NSKeyValueObservation?
    /// The stall and failure observers, kept where deinit (which runs off the
    /// actor) can remove them (`ObserverSlots`, in the islands).
    private let observers = ObserverSlots()

    /// Tear the relay down with the object: an emergency radio that goes
    /// away mid-broadcast otherwise leaves an AVPlayer running with nothing
    /// left to stop it, and its observers registered for the process's life.
    deinit {
        player?.pause()
        statusObservation?.invalidate()
        observers.removeAll()
    }

    /// Fired when the stream actually runs dry (AVFoundation's stall
    /// notification) — the offline handoff listens, so it can act the
    /// moment the audio really stops instead of waiting out a timer.
    var onStall: (() -> Void)?

    /// Seconds of audio already loaded ahead of the play head — a real
    /// measurement of how long this station can survive a dead link.
    /// nil when nothing is playing or the range isn't known yet.
    var bufferedSecondsAhead: Double? {
        guard let item = player?.currentItem,
            let range = item.loadedTimeRanges.first?.timeRangeValue
        else { return nil }
        let loadedEnd = CMTimeGetSeconds(range.start + range.duration)
        let position = CMTimeGetSeconds(item.currentTime())
        guard loadedEnd.isFinite, position.isFinite else { return nil }
        return max(loadedEnd - position, 0)
    }

    /// Tune a station. `clearQueue` defaults true so a one-off pick (a
    /// NOAA relay, a tapped row) ends the previous genre run; the queue
    /// walkers pass false to stay inside their own list. `pinned` marks a
    /// hand pick auto-tune must leave alone; resuming that same station
    /// keeps the mark.
    func play(_ channel: Channel, clearQueue: Bool = true, pinned: Bool = false) {
        if clearQueue {
            queue = []
            queueIndex = 0
            queueLabel = ""
        }
        guard let url = channel.streamURL else {
            status =
                "\(channel.name): no stream configured — see the frequency guide "
                + "for the cab radio, or add a relay URL in trucker_radio.json."
            return
        }
        // One source at a time (owner, 2026-10-01): Apple Music or Spotify
        // pauses before the station comes on.
        onWillPlay?()
        let keepPin = pinned || channel.id == pinnedChannelID
        stop()
        pinnedChannelID = keepPin ? channel.id : nil
        #if os(iOS)
            // Without an active playback session iOS keeps AVPlayer SILENT —
            // the "no stream works" failure mode. (.playback + the audio
            // background mode also keep the stream alive at screen lock.)
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try? AVAudioSession.sharedInstance().setActive(true)
        #endif
        status = "Tuning \(channel.name)…"
        playingChannelID = channel.id
        isPaused = false
        lastPlayed = channel
        if let data = try? JSONEncoder().encode(channel) {
            UserDefaults.standard.set(data, forKey: Self.lastPlayedKey)
        }
        updateNowPlaying(channel)
        // NO preflight: a ranged GET on an infinite stream never completes,
        // which read as "no station works". Play immediately; the item's
        // status KVO reports dead relays within seconds.
        let item = AVPlayerItem(url: url)
        let p = AVPlayer(playerItem: item)
        p.automaticallyWaitsToMinimizeStalling = true
        p.volume = ducked ? 0.25 : 1
        statusObservation = item.observe(\.status) { @Sendable [weak self] item, _ in
            Task { @MainActor in
                // A station tuned since owns the status line and the
                // playing mark; this report is about the one it replaced.
                guard let self, self.player?.currentItem === item else { return }
                switch item.status {
                case .readyToPlay: self.status = "Playing \(channel.name)"
                case .failed:
                    // Raw AVFoundation error text is jargon — the driver
                    // only needs to know the station can't be reached. The
                    // journal keeps the detail for a post-trip look, but not
                    // the station: the tuner follows the nearest transmitter,
                    // so its names in a plaintext log would trace the drive.
                    FlowsDiag.log(
                        .fail, "radio",
                        "stream failed (current station) — "
                            + "\(item.error?.localizedDescription ?? "no detail")")
                    self.status = "Station is offline right now."
                    self.playingChannelID = nil
                default: break
                }
            }
        }
        p.play()
        player = p
        observers.set(
            "stall",
            NotificationCenter.default.addObserver(
                forName: .AVPlayerItemPlaybackStalled, object: item, queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    FlowsDiag.logThrottled(
                        key: "radio.stall", interval: 60, .warn,
                        "radio", "stream stalled (current station)")
                    self?.onStall?()
                }
            })
        observers.set(
            "failure",
            NotificationCenter.default.addObserver(
                forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.player?.currentItem === item else { return }
                    self.status = "Station cut out. Press play to try again."
                    self.playingChannelID = nil
                }
            })
    }

    /// State code parsed from the relay name ("AL-Mobile: KEC61" → "AL").
    nonisolated static func stateCode(of channel: Channel) -> String? {
        let code = flows_rides_radio_state_code(channel.name).text
        return code.isEmpty ? nil : code
    }

    /// Nearest-by-state station: same state first, else first available.
    func nearestChannel(stateCode: String?) -> Channel? {
        if let code = stateCode,
            let match = channels.first(where: { Self.stateCode(of: $0) == code })
        {
            return match
        }
        return channels.first
    }

    /// Where a transmitter is, for the nearest-station math. Its own listed
    /// coordinates when it has them; the middle of its state otherwise.
    ///
    /// The fallback matters: the relay directory is re-scraped every launch
    /// and stations that weren't in the bundle come back with no
    /// coordinates. Skipping those made them INVISIBLE to auto-tune, so a
    /// driver could sit inside a station's coverage while the app stayed on
    /// a listed one two states away. A state centre is coarse, but it is on
    /// the right side of the country.
    nonisolated static func position(of channel: Channel)
        -> (coordinate: CLLocationCoordinate2D, isExact: Bool)?
    {
        // flows_core::recents_and_rides::radio_position, with the state
        // boxes of flows_core::hazard_feeds.
        let p = flows_rides_radio_position(
            channel.name,
            channel.latitude ?? 0, channel.latitude != nil,
            channel.longitude ?? 0, channel.longitude != nil)
        return p.has ? (CLLocationCoordinate2D(latitude: p.lat, longitude: p.lon), p.exact) : nil
    }

    /// Every channel the tuner can rank, as RadioTuning sees them.
    var tunableStations: [RadioTuning.Station] {
        if let stationCache { return stationCache }
        let built = channels.compactMap { ch -> RadioTuning.Station? in
            guard let p = Self.position(of: ch) else { return nil }
            return RadioTuning.Station(
                id: ch.id, coordinate: p.coordinate,
                isExact: p.isExact)
        }
        stationCache = built
        return built
    }

    /// Nearest transmitter by straight-line distance to the GPS position —
    /// the default station, and what auto-switching follows as you drive.
    /// Returns (channel, meters); nil when no channel can be placed at all.
    func nearestChannel(to c: CLLocationCoordinate2D) -> (channel: Channel, meters: Double)? {
        guard let best = RadioTuning.nearest(to: c, in: tunableStations),
            let channel = channels.first(where: { $0.id == best.station.id })
        else { return nil }
        return (channel: channel, meters: best.meters)
    }

    /// The weather relays closest to the GPS position, nearest first, with
    /// how far each is (owner, 2026-11-14: a play button for each one near
    /// the driver).
    func nearestChannels(
        to c: CLLocationCoordinate2D, count: Int
    ) -> [(channel: Channel, meters: Double)] {
        tunableStations
            .map { (id: $0.id, meters: POIRanking.meters($0.coordinate, c)) }
            .sorted { $0.meters < $1.meters }
            .prefix(count)
            .compactMap { near in
                channels.first { $0.id == near.id }.map { (channel: $0, meters: near.meters) }
            }
    }

    /// True when the id names a weather relay from the station list — not an
    /// AM/FM stream (never in the list) and not a cab channel that a custom
    /// trucker_radio.json streams under its guide name.
    func isWeatherStation(_ id: String?) -> Bool {
        guard let id else { return false }
        return channels.contains { $0.id == id }
            && !Self.frequencyGuide.contains { $0.0 == id }
    }

    /// True while auto-tune may move what is on the air (RadioTuning.mayFollow).
    var followsTheDrive: Bool {
        RadioTuning.mayFollow(
            playingID: playingChannelID,
            isWeatherStation: isWeatherStation(playingChannelID),
            isPaused: isPaused, pinnedID: pinnedChannelID,
            monitoringWeatherID: monitoringWeatherID)
    }

    /// The station the tuner should move to for this position, or nil to
    /// stay where it is (nothing playing, paused, picked by hand, already
    /// closest, or the next one isn't meaningfully closer).
    func retuneTarget(for position: CLLocationCoordinate2D) -> Channel? {
        // Auto-tune follows NOAA TRANSMITTERS, and only those. An AM/FM
        // station plays through this same player but is not in `channels`,
        // so it used to read as "playing something unplaceable" — and
        // RadioTuning treats unplaceable as yielding to any located station.
        // The result was that a driver listening to music had it swapped for
        // weather radio on the next GPS fix, every fix, forever.
        guard followsTheDrive, let playingChannelID,
            let playing = channels.first(where: { $0.id == playingChannelID })
        else { return nil }
        let coordinate = Self.position(of: playing)?.coordinate
        guard
            let id = RadioTuning.retarget(
                playingID: playingChannelID,
                playingCoordinate: coordinate,
                position: position,
                stations: tunableStations)
        else { return nil }
        return channels.first { $0.id == id }
    }

    /// A streamable channel for a cab-radio guide entry, when one exists: the
    /// user can supply relay URLs in trucker_radio.json using the guide line's
    /// exact name (e.g. "CB 19 (27.185 MHz)"). CB and Highway Advisory have no
    /// licensed public internet relays, so these are nil out of the box.
    func cabStream(for guideName: String) -> Channel? {
        channels.first { $0.name == guideName && $0.streamURL != nil }
    }

    func stop() {
        player?.pause()
        player = nil
        statusObservation = nil
        observers.removeAll()
        playingChannelID = nil
        status = nil
        isPaused = false
        pausedByInterruption = false
        pinnedChannelID = nil
        updateNowPlaying(nil)
        // (A station started right after this keeps the session: the hand-
        // back waits a beat and leaves FLOWS's own sound alone.)
        handBackSession()
    }
}
