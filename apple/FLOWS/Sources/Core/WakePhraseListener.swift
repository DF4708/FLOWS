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

#if os(iOS)
    import Speech
    import UIKit
#endif

/// Where the "Hey Flows" listener is. The numbers are the Rust machine's
/// (rust/flows-core/src/wake_phrase.rs).
enum WakeState: Int64, Sendable {
    case off = 0
    case idle = 1
    case listening = 2
    case matched = 3
    case cooldown = 4
    case suspended = 5
}

private enum WakeEvent: Int64 {
    case foreground = 0
    case background = 1
    case denied = 2
    case segmentEnd = 3
    case transcript = 4
    case matched = 5
    case micTaken = 6
    case restart = 7
    case cooldownEnd = 8
    case micFree = 9
    case unsupported = 10
    case handled = 11
}

/// Who may use the microphone. The wake listener only ever listens while no
/// other part of FLOWS (a yes/no ask, the in-app mic, the crash check-in) has
/// it, and gives it up the moment one asks.
@MainActor
final class MicArbiter {
    static let shared = MicArbiter()
    private init() {}

    /// The wake listener's own hold.
    private(set) var wakeHolds = false

    /// Another part of the app has the microphone, or is about to.
    var otherHolds: Bool {
        #if os(iOS)
            return VoiceReply.shared.isListening || VoiceAnnouncer.shared.checkInHoldsSession()
        #else
            return VoiceAnnouncer.shared.checkInHoldsSession()
        #endif
    }

    /// The wake listener asks for the microphone. false when it is taken.
    func claimForWake() -> Bool {
        guard !otherHolds else { return false }
        wakeHolds = true
        return true
    }

    func releaseFromWake() { wakeHolds = false }
}

/// "Hey Flows, play ...". Listens on the device only, in 55-second segments,
/// only while FLOWS is open. The phrase match and the state rules live in
/// Rust; this class owns the microphone and the recogniser.
@MainActor
final class WakePhraseListener: ObservableObject {
    static let shared = WakePhraseListener()

    @Published private(set) var state: WakeState = .off

    /// Called with what was said after "Hey Flows" (may be empty).
    var onWake: (@MainActor (String) -> Void)?

    private var wanted = false
    private var segment = 0
    private var tickTask: Task<Void, Never>?

    #if os(iOS)
        private var engine: AVAudioEngine?
        private var request: SFSpeechAudioBufferRecognitionRequest?
        private var task: SFSpeechRecognitionTask?
        private var heard = ""
        private var matchedEnd = -1
        private var lastChange = Date()
        private var observers: [NSObjectProtocol] = []
        private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    #endif

    private static let segmentSeconds = 55.0
    private static let cooldownSeconds = 2.0
    private static let gatherQuietSeconds = 1.5
    private static let gatherMaxSeconds = 6.0
    nonisolated private static let fillers: Set<String> = ["ok", "okay", "so", "um", "uh", "please"]

    private init() {}

    // MARK: - Switch

    /// The setting: on starts listening while FLOWS is open; off stops.
    func setActive(_ on: Bool) {
        guard on != wanted else { return }
        wanted = on
        #if os(iOS)
            if on {
                watchForeground()
                SFSpeechRecognizer.requestAuthorization { @Sendable [weak self] auth in
                    Task { @MainActor in
                        guard let self, self.wanted else { return }
                        guard auth == .authorized else {
                            self.send(.denied)
                            return
                        }
                        if UIApplication.shared.applicationState == .active { self.send(.foreground) }
                    }
                }
            } else {
                send(.background)
                for o in observers { NotificationCenter.default.removeObserver(o) }
                observers = []
            }
        #else
            // Not offered here: the listener reports that it cannot run.
            if on { state = .suspended } else { state = .off }
        #endif
    }

    // MARK: - Machine

    private func send(_ event: WakeEvent) {
        let next = WakeState(rawValue: flows_wake_next(state.rawValue, event.rawValue)) ?? .suspended
        let before = state
        state = next
        guard next != before || event == .restart || event == .micFree else { return }
        enter(next, from: before)
    }

    private func enter(_ s: WakeState, from: WakeState) {
        switch s {
        case .off:
            stopListening()
            tickTask?.cancel()
        case .idle:
            stopListening()
            scheduleTick(after: 0.3) { [weak self] in self?.restartIfPossible() }
        case .listening:
            #if os(iOS)
                if !startSegment() { send(.unsupported) }
            #endif
        case .matched:
            #if os(iOS)
                gatherThenDeliver()
            #endif
        case .cooldown:
            scheduleTick(after: Self.cooldownSeconds) { [weak self] in self?.send(.cooldownEnd) }
        case .suspended:
            stopListening()
            scheduleTick(after: 1.0) { [weak self] in self?.pollForFreeMic() }
        }
    }

    private func scheduleTick(after seconds: Double, _ body: @escaping @MainActor () -> Void) {
        tickTask?.cancel()
        tickTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            body()
        }
    }

    private func restartIfPossible() {
        guard state == .idle else { return }
        if MicArbiter.shared.otherHolds {
            send(.micTaken)
        } else {
            send(.restart)
        }
    }

    private func pollForFreeMic() {
        guard state == .suspended else { return }
        if MicArbiter.shared.otherHolds {
            scheduleTick(after: 1.0) { [weak self] in self?.pollForFreeMic() }
        } else {
            send(.micFree)
        }
    }

    /// Another listen is starting: give the microphone up now.
    func yieldMic() {
        guard state != .off, state != .suspended else { return }
        send(.micTaken)
    }

    // MARK: - Words

    /// What came after "Hey Flows": the rest of the text with leading filler words dropped.
    nonisolated static func command(in text: String, after scalarOffset: Int) -> String {
        let scalars = Array(text.unicodeScalars)
        guard scalarOffset >= 0, scalarOffset <= scalars.count else { return "" }
        var rest = String(String.UnicodeScalarView(scalars[scalarOffset...]))
        rest = rest.trimmingCharacters(in: CharacterSet(charactersIn: " ,.:;!?").union(.whitespacesAndNewlines))
        var words = rest.split(separator: " ").map(String.init)
        while let first = words.first,
            fillers.contains(first.lowercased().trimmingCharacters(in: .punctuationCharacters))
        {
            words.removeFirst()
        }
        return words.joined(separator: " ")
    }

    #if os(iOS)
        // MARK: - Recogniser

        private func watchForeground() {
            guard observers.isEmpty else { return }
            let center = NotificationCenter.default
            observers.append(
                center.addObserver(
                    forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
                ) { [weak self] _ in
                    Task { @MainActor in
                        guard let self, self.wanted else { return }
                        self.send(.foreground)
                    }
                })
            observers.append(
                center.addObserver(
                    forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
                ) { [weak self] _ in
                    Task { @MainActor in self?.send(.background) }
                })
        }

        /// Open the microphone for one segment. false: this device cannot do
        /// it on its own (no on-device recogniser, no record-capable input).
        private func startSegment() -> Bool {
            guard let recognizer, recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else {
                return false
            }
            guard MicArbiter.shared.claimForWake() else {
                DispatchQueue.main.async { [weak self] in self?.send(.micTaken) }
                return true
            }
            stopEngineOnly()
            segment += 1
            let mine = segment
            heard = ""
            matchedEnd = -1
            try? AVAudioSession.sharedInstance().setCategory(
                .playAndRecord, mode: .default,
                options: [.mixWithOthers, .defaultToSpeaker, .allowBluetoothHFP])
            try? AVAudioSession.sharedInstance().setActive(true)
            let engine = AVAudioEngine()
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            request.requiresOnDeviceRecognition = true
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else {
                MicArbiter.shared.releaseFromWake()
                return false
            }
            let feed = SpeechAudioFeed(request)
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { @Sendable buffer, _ in
                feed.append(buffer)
            }
            engine.prepare()
            do { try engine.start() } catch {
                input.removeTap(onBus: 0)
                MicArbiter.shared.releaseFromWake()
                return false
            }
            self.engine = engine
            self.request = request
            task = recognizer.recognitionTask(with: request) { @Sendable [weak self] result, error in
                let text = result?.bestTranscription.formattedString
                let ended = error != nil || (result?.isFinal ?? false)
                Task { @MainActor in
                    guard let self, self.segment == mine else { return }
                    if let text { self.heardText(text) }
                    if ended, self.state == .listening { self.send(.segmentEnd) }
                }
            }
            scheduleTick(after: Self.segmentSeconds) { [weak self] in
                guard let self, self.segment == mine, self.state == .listening else { return }
                self.send(.segmentEnd)
            }
            return true
        }

        private func heardText(_ text: String) {
            if text != heard {
                heard = text
                lastChange = Date()
            }
            guard state == .listening else { return }
            let end = Int(flows_wake_match(text))
            if end >= 0 {
                matchedEnd = end
                send(.matched)
            } else {
                send(.transcript)
            }
        }

        /// After the phrase, the rest of the sentence is still arriving: wait
        /// until the words hold still, then deliver them.
        private func gatherThenDeliver() {
            let mine = segment
            let started = Date()
            tickTask?.cancel()
            tickTask = Task { @MainActor [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(300))
                    guard let self, self.segment == mine, self.state == .matched else { return }
                    let quiet = Date().timeIntervalSince(self.lastChange)
                    if quiet >= Self.gatherQuietSeconds
                        || Date().timeIntervalSince(started) >= Self.gatherMaxSeconds
                    {
                        break
                    }
                }
                guard let self, !Task.isCancelled, self.segment == mine, self.state == .matched else { return }
                // The match offset can move as the recogniser revises words: ask again.
                let end = Int(flows_wake_match(self.heard))
                let said = Self.command(in: self.heard, after: end >= 0 ? end : self.matchedEnd)
                self.stopListening()
                self.onWake?(said)
                self.send(.handled)
            }
        }

        private func stopEngineOnly() {
            if let engine {
                engine.inputNode.removeTap(onBus: 0)
                engine.stop()
            }
            engine = nil
            request?.endAudio()
            request = nil
            task?.cancel()
            task = nil
        }
    #endif

    private func stopListening() {
        #if os(iOS)
            segment += 1
            stopEngineOnly()
            if MicArbiter.shared.wakeHolds {
                MicArbiter.shared.releaseFromWake()
                VoiceAnnouncer.shared.releaseSessionWhenQuiet()
            }
        #endif
    }
}
