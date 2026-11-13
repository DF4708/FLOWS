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
    import UIKit
#elseif os(macOS)
    import AppKit
#endif

/// One of the six voices FLOWS offers (V4). The pick is a slot, never a
/// system identifier: a slot with no voice installed speaks with the next
/// one in its chain and switches back when the voice is added (V6).
struct VoiceEntry: Equatable, Identifiable, Sendable {
    let slot: Int
    let name: String
    /// "South Africa", "Ireland" ...
    let region: String
    /// The voice itself is on this device.
    let installed: Bool
    var id: Int { slot }
}

enum VoicePlatform: Sendable { case iPhone, mac }

/// The list of voices, kept current as voices come and go. Rules (which
/// voice serves a slot) are in rust/flows-core/src/voice_rules.rs.
@MainActor
final class VoiceChoices: ObservableObject {
    static let shared = VoiceChoices()

    /// Slot order matches the Rust roster.
    private static let roster: [(name: String, language: String, region: String)] = [
        ("Tessa", "en-ZA", "South Africa"),
        ("Moira", "en-IE", "Ireland"),
        ("Karen", "en-AU", "Australia"),
        ("Samantha", "en-US", "United States"),
        ("Daniel", "en-GB", "United Kingdom"),
        ("Rishi", "en-IN", "India"),
    ]
    static let defaultFemaleSlotValue = 0
    static let defaultMaleSlotValue = 4

    @Published private(set) var entries: [VoiceEntry]

    private var installed: [VoiceChoice] = []
    private var observers: [NSObjectProtocol] = []

    var defaultFemaleSlot: Int { Self.defaultFemaleSlotValue }
    var defaultMaleSlot: Int { Self.defaultMaleSlotValue }

    private init() {
        entries = Self.roster.enumerated().map {
            VoiceEntry(slot: $0.offset, name: $0.element.name, region: $0.element.region, installed: false)
        }
        let center = NotificationCenter.default
        observers.append(
            center.addObserver(
                forName: VoiceAnnouncer.voicesChanged, object: nil, queue: .main
            ) { [weak self] _ in
                Task { @MainActor in self?.refresh() }
            })
        #if os(iOS)
            let foreground = UIApplication.didBecomeActiveNotification
        #else
            let foreground = NSApplication.didBecomeActiveNotification
        #endif
        observers.append(
            center.addObserver(forName: foreground, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refresh() }
            })
        refresh()
    }

    /// All six voices, with whether each is on this device.
    func list() -> [VoiceEntry] { entries }

    /// Look at the device's voices again and republish the list.
    func refresh() {
        Task {
            let found = await Task.detached(priority: .utility) { VoiceAnnouncer.installedVoices() }.value
            installed = found
            entries = Self.roster.enumerated().map { slot, r in
                let exact =
                    Self.index(of: found, want: slot).map {
                        found[$0].name.lowercased() == r.name.lowercased()
                    } ?? false
                return VoiceEntry(slot: slot, name: r.name, region: r.region, installed: exact)
            }
            NotificationCenter.default.post(name: .flowsVoiceListChanged, object: nil)
        }
    }

    /// The system identifier of the voice that serves `slot` now, or nil
    /// when none of the six is installed (the system's own voice speaks).
    func pick(slot: Int) -> String? {
        Self.index(of: installed, want: slot).map { installed[$0].id }
    }

    /// The slot actually speaking when `slot` is picked; nil when none.
    func slotInUse(for slot: Int) -> Int? {
        guard !installed.isEmpty else { return nil }
        let names = RustTextColumn(installed.map(\.name))
        let langs = RustTextColumn(installed.map(\.language))
        let used = names.with { n, nl, _ in
            langs.with { l, ll, _ in
                flows_voice_slot_in_use(n, nl, l, ll, Int64(installed.count), Int64(slot))
            }
        }
        return used >= 0 ? Int(used) : nil
    }

    private static func index(of voices: [VoiceChoice], want: Int) -> Int? {
        guard !voices.isEmpty else { return nil }
        let names = RustTextColumn(voices.map(\.name))
        let langs = RustTextColumn(voices.map(\.language))
        let quality = voices.map { Double($0.quality.rawValue + 1) }
        let found = names.with { n, nl, _ in
            langs.with { l, ll, _ in
                quality.lent { q in
                    flows_voice_pick(n, nl, l, ll, q, Int64(voices.count), Int64(want))
                }
            }
        }
        return found >= 0 ? Int(found) : nil
    }

    /// Plain steps to add a voice on this device.
    func installSteps(platform: VoicePlatform) -> [String] {
        switch platform {
        case .iPhone:
            return [
                "Open the Settings app.",
                "Tap Accessibility, then Spoken Content, then Voices.",
                "Tap English, then the voice you want, then tap the download button.",
                "Come back to FLOWS. It starts using the voice by itself.",
            ]
        case .mac:
            return [
                "Open System Settings.",
                "Click Accessibility, then Read & Speak.",
                "Next to System voice, click the little i (Show Detail). A voice box opens.",
                "In the box, open the Voice list and click the download button beside the voice you want.",
                "Come back to FLOWS. It starts using the voice by itself.",
            ]
        }
    }
}

extension Notification.Name {
    /// Posted after the list of voices was read again.
    static let flowsVoiceListChanged = Notification.Name("flows.voiceListChanged")
}
