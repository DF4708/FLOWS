// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import SwiftUI

/// Settings > Voice (V6): the six voices FLOWS offers. A voice that is not
/// on the device is marked, and picking it opens the card that says how to
/// add it. FLOWS speaks with the next voice until it arrives.
struct VoicePickerBlock: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var voices = VoiceChoices.shared
    @State private var helpSlot: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: GoldenLive.gap(8)) {
            HStack(spacing: GoldenLive.gap(8)) {
                SettingsMenuPicker(
                    name: "Voice",
                    chosen: voices.entries.first { $0.slot == model.voiceSlot }.map(Self.label) ?? "Voice"
                ) {
                    Picker(
                        "Voice",
                        selection: Binding(
                            get: { model.voiceSlot },
                            set: { slot in
                                model.voiceSlot = slot
                                let missing = voices.entries.first { $0.slot == slot }?.installed == false
                                helpSlot = missing ? slot : nil
                            })
                    ) {
                        ForEach(voices.entries) { entry in
                            Text(Self.label(entry)).tag(entry.slot)
                        }
                    }
                }
                .tint(Theme.riskGreen)
                // First call on the row: the name wrapped beside spare room.
                .layoutPriority(1)
                Spacer(minLength: 4)
                Button {
                    model.sayVoiceSample()
                } label: {
                    Label("Hear it", systemImage: "speaker.wave.2.fill")
                        .scaledFont(.caption, weight: .bold)
                        .foregroundStyle(Theme.onCTA)
                        .goldenPadding(.horizontal, 14)
                        .goldenFrame(minHeight: 44)
                        .background(Theme.cta)
                        .clipShape(Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Hear it")
            }
            if let slot = helpSlot, let entry = voices.entries.first(where: { $0.slot == slot }) {
                VoiceHelpCard(entry: entry) { helpSlot = nil }
            }
        }
        // The card closes itself once the voice is on the device, and the
        // voice is picked (ruling 4).
        .onChange(of: voices.entries) { _, _ in
            guard let slot = helpSlot,
                voices.entries.first(where: { $0.slot == slot })?.installed == true
            else { return }
            model.voiceSlot = slot
            helpSlot = nil
        }
    }

    static func label(_ entry: VoiceEntry) -> String {
        let base = "\(entry.name), \(entry.region)"
        return entry.installed ? base : "\(base) (Not on this device)"
    }
}

/// How to add one voice: the steps for this device and a button to look again.
struct VoiceHelpCard: View {
    let entry: VoiceEntry
    let onClose: () -> Void
    @ObservedObject private var voices = VoiceChoices.shared
    @Environment(\.scenePhase) private var scenePhase

    private var platform: VoicePlatform {
        #if os(macOS)
            .mac
        #else
            .iPhone
        #endif
    }

    var body: some View {
        VStack(alignment: .leading, spacing: GoldenLive.gap(6)) {
            HStack {
                Text("Get the voice \(entry.name)")
                    .scaledFont(.caption, weight: .bold)
                Spacer()
                Button(action: onClose) {
                    CloseGlyph().foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }
            ForEach(Array(voices.installSteps(platform: platform).enumerated()), id: \.offset) {
                index, step in
                Text("\(index + 1). \(step)").scaledFont(.caption2)
            }
            Button("Done, check again") { voices.refresh() }
                .buttonStyle(.plain)
                .scaledFont(.caption, weight: .bold)
                .foregroundStyle(.blue)
        }
        .goldenPadding(8)
        .background(Theme.fill(0.05))
        .clipShape(RoundedRectangle(cornerRadius: GoldenLive.gap(10), style: .continuous))
        // Back from the device's Settings: look again.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { voices.refresh() }
        }
    }
}

/// Settings > Sources (V7): who the words and the name sounds come from.
struct SourcesSection: View {
    @State private var showLicense = false

    var body: some View {
        VStack(alignment: .leading, spacing: GoldenLive.gap(6)) {
            Text("Sources").scaledFont(size: 14, weight: .bold)
            Text(WikipediaSummary.licenseLine)
                .scaledFont(.caption)
                .foregroundStyle(.secondary)
            Text(PronunciationCredit.line)
                .scaledFont(.caption)
                .foregroundStyle(.secondary)
            if let licence = PronunciationCredit.licenseText {
                DisclosureGroup(isExpanded: $showLicense) {
                    Text(licence).scaledFont(.caption2).foregroundStyle(.secondary)
                } label: {
                    Text("Read the licence").scaledFont(.caption, weight: .semibold)
                }
            }
        }
    }
}
