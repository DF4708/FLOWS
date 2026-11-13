// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import SwiftUI

/// A row of buttons where exactly one is chosen (or none yet).
struct WalkthroughChoice<Value: Hashable>: View {
    let options: [(value: Value, title: String)]
    @Binding var selection: Value?

    var body: some View {
        HStack(spacing: 8) {
            ForEach(options.indices, id: \.self) { index in
                let option = options[index]
                let on = selection == option.value
                Button {
                    selection = option.value
                } label: {
                    Text(option.title)
                        .scaledFont(size: 14, weight: .bold)
                        .foregroundStyle(on ? Theme.onCTA : Color.primary)
                        .frame(maxWidth: .infinity, minHeight: Theme.tapMinimum)
                        .background(
                            on ? Theme.cta : Color.gray.opacity(0.18),
                            in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

/// Page 1: the name, what the letters say, and one line about the purpose.
struct WalkthroughWelcomePage: View {
    var body: some View {
        VStack(spacing: 10) {
            Image("AppIcon")
                .resizable()
                .scaledToFit()
                .frame(width: 72, height: 72)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .accessibilityHidden(true)
            Text("FLOWS").scaledFont(size: 28, weight: .heavy)
            Text("Forecasted Live Operational Weather System")
                .scaledFont(.callout, weight: .semibold)
                .multilineTextAlignment(.center)
            Text(
                "FLOWS plans your trip, watches the weather and the road "
                    + "ahead, and tells you early when something is wrong."
            )
            .scaledFont(.callout)
            .multilineTextAlignment(.center)
            .foregroundStyle(.secondary)
        }
    }
}

/// The terms in plain words, from a link on the settings page.
struct WalkthroughTermsView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView {
                Text(Onboarding.termsText)
                    .scaledFont(.callout)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button {
                dismiss()
            } label: {
                Text("Close")
                    .scaledFont(size: 15, weight: .bold)
                    .frame(maxWidth: .infinity, minHeight: Theme.tapMinimum)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.cta)
        }
        .padding(20)
    }
}

/// Page 2: the terms, the kind of driving, spoken turns, music and the
/// notification switches. The same switch list Settings shows.
struct WalkthroughSettingsPage: View {
    @Binding var draft: WalkthroughDraft
    @ObservedObject private var setup = LinkSetup.shared
    @State private var showTerms = false
    @State private var connecting: LinkService?

    private var termsChoice: Binding<Bool?> {
        Binding(get: { draft.terms }, set: { draft.terms = $0 })
    }

    private var drivingChoice: Binding<Bool?> {
        Binding(get: { draft.truckerMode }, set: { draft.truckerMode = $0 ?? false })
    }

    private var voiceChoice: Binding<Bool?> {
        Binding(get: { draft.voiceTurnByTurn }, set: { draft.voiceTurnByTurn = $0 ?? true })
    }

    private var musicChoice: Binding<WalkthroughMusic?> {
        Binding(
            get: { draft.music },
            set: {
                draft.music = $0
                switch $0 {
                case .appleMusic?: connecting = .appleMusic
                case .spotify?: connecting = .spotify
                default: connecting = nil
                }
            })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Your settings").scaledFont(size: 18, weight: .bold)
            question("Do you agree to the terms?")
            WalkthroughChoice(
                options: [(true, "Yes"), (false, "No")], selection: termsChoice)
            Button("Read the terms") { showTerms = true }
                .buttonStyle(.plain)
                .foregroundStyle(.blue)
                .scaledFont(.caption, weight: .bold)
            if draft.terms == false {
                Text("FLOWS needs a Yes here to start.")
                    .scaledFont(.caption)
                    .foregroundStyle(.red)
            }
            question("How do you travel?")
            WalkthroughChoice(
                options: [(false, "Road trip"), (true, "Trucker")], selection: drivingChoice)
            question("Speak the turns out loud?")
            WalkthroughChoice(
                options: [(true, "Yes"), (false, "No")], selection: voiceChoice)
            question("Which music do you want?")
            WalkthroughChoice(
                options: [
                    (WalkthroughMusic.radio, "Radio"), (.appleMusic, "Apple Music"),
                    (.spotify, "Spotify"), (.none, "None"),
                ],
                selection: musicChoice)
            if let service = connecting {
                connectBox(service)
            }
            question("Warnings and checks")
            SettingsSwitchList(trucker: draft.truckerMode) { row in
                Binding(
                    get: { draft.switches[row.key] ?? true },
                    set: { draft.switches[row.key] = $0 })
            }
        }
        .sheet(isPresented: $showTerms) { WalkthroughTermsView() }
    }

    private func question(_ text: String) -> some View {
        Text(text).scaledFont(.callout, weight: .semibold)
    }

    private func connectBox(_ service: LinkService) -> some View {
        let name = service == .spotify ? "Spotify" : "Apple Music"
        var connected = false
        if case .pass? = setup.results[service] { connected = true }
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: connected ? "checkmark.circle.fill" : "link")
                    .foregroundStyle(connected ? Theme.riskGreen : Color.secondary)
                Text(connected ? "\(name) is connected" : "Connect \(name) now, or later in Settings")
                    .scaledFont(.caption, weight: .semibold)
            }
            if !connected {
                LinkSetupView(service: service, title: "Connect \(name)")
            }
        }
        .padding(10)
        .background(
            (connected ? Theme.riskGreen : Color.gray).opacity(0.12),
            in: RoundedRectangle(cornerRadius: 10))
    }
}
