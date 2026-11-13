// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import SwiftUI

#if os(macOS)
    import AppKit
#else
    import UIKit
#endif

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
                    WalkthroughOptionLabel(title: option.title, on: on)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

/// The app's own icon, or nothing when the system gives none (no blank slot).
private struct WalkthroughAppIcon: View {
    var body: some View {
        if let icon = Self.icon {
            icon
                .resizable()
                .scaledToFit()
                .frame(width: 72, height: 72)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .accessibilityHidden(true)
        }
    }

    private static var icon: Image? {
        #if os(macOS)
            return Image(nsImage: NSApplication.shared.applicationIconImage)
        #else
            guard
                let icons = Bundle.main.infoDictionary?["CFBundleIcons"] as? [String: Any],
                let primary = icons["CFBundlePrimaryIcon"] as? [String: Any],
                let files = primary["CFBundleIconFiles"] as? [String],
                let name = files.last, let image = UIImage(named: name)
            else { return nil }
            return Image(uiImage: image)
        #endif
    }
}

/// Page 1: the name, what the letters say, and one line about the purpose.
struct WalkthroughWelcomePage: View {
    var body: some View {
        VStack(spacing: 10) {
            WalkthroughAppIcon()
            Text("FLOWS").walkthroughTitleFont()
            Text("Forecasted Live Operational Weather System")
                .scaledFont(.caption, weight: .semibold)
                .multilineTextAlignment(.center)
            Text(
                "FLOWS plans your trip, watches the weather and the road "
                    + "ahead, and tells you early when something is wrong."
            )
            .walkthroughBodyFont()
            .multilineTextAlignment(.center)
            .foregroundStyle(.primary)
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
                    .walkthroughBodyFont()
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

/// One question and its answer buttons on a single line: the question on the
/// left, the options at the end. `note` is the small link in parentheses
/// that follows the question.
struct WalkthroughRow<Value: Hashable>: View {
    let question: String
    var linkTitle: String?
    var linkAction: () -> Void = {}
    let options: [(value: Value, title: String)]
    @Binding var selection: Value?

    var body: some View {
        HStack(spacing: 8) {
            Text(question).walkthroughOptionFont().lineLimit(1).minimumScaleFactor(0.8)
            if let linkTitle {
                Button(action: linkAction) {
                    Text("(\(linkTitle))")
                        .walkthroughBodyFont()
                        .underline()
                        .foregroundStyle(.blue)
                        .lineLimit(1)
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 4)
            ForEach(options.indices, id: \.self) { index in
                let option = options[index]
                let on = selection == option.value
                Button {
                    selection = option.value
                } label: {
                    WalkthroughOptionLabel(title: option.title, on: on)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

/// Page 2: the terms, the kind of driving, spoken turns, music and the
/// switches. Every yes-or-no question is one line.
struct WalkthroughSettingsPage: View {
    @Binding var draft: WalkthroughDraft
    @ObservedObject private var setup = LinkSetup.shared
    @State private var showTerms = false
    /// The services whose connect box is open (both can be).
    @State private var boxes: Set<LinkService> = []

    private static let yesNo: [(value: Bool, title: String)] = [(true, "Yes"), (false, "No")]

    /// Short words so a question never wraps; the full words are in Settings.
    private static let shortTitles: [String: String] = [
        "flows.notifyImminent": "Storm alerts just ahead",
        "flows.notifyEscalation": "Warn if the route gets riskier",
        "flows.voiceAlerts": "Speak alerts out loud",
        "flows.notifyFuel": "Fuel reminders",
        "flows.crashDetection": "Ask if I'm OK after a crash",
        "flows.radioAutoSwitch": "Weather radio follows me as I listen",
    ]

    private var termsChoice: Binding<Bool?> {
        Binding(get: { draft.terms }, set: { draft.terms = $0 })
    }

    private var drivingChoice: Binding<Bool?> {
        Binding(get: { draft.truckerMode }, set: { draft.truckerMode = $0 ?? false })
    }

    private var voiceChoice: Binding<Bool?> {
        Binding(get: { draft.voiceTurnByTurn }, set: { draft.voiceTurnByTurn = $0 ?? true })
    }

    /// Music: nil until answered, No is `.none`, Yes is any service (Radio
    /// until Spotify or Apple Music is picked).
    private var musicYesNo: Binding<Bool?> {
        Binding(
            get: {
                switch draft.music {
                case nil: nil
                case .none?: false
                default: true
                }
            },
            set: { yes in
                if yes == true {
                    if draft.music == nil || draft.music == WalkthroughMusic.none {
                        draft.music = .radio
                    }
                } else {
                    draft.music = WalkthroughMusic.none
                }
            })
    }

    private var screenLightChoice: Binding<Int?> {
        Binding(
            get: { draft.screenLight == nil ? 0 : (draft.screenLight == true ? 2 : 1) },
            set: { draft.screenLight = $0 == 1 ? false : ($0 == 2 ? true : nil) })
    }

    private let screenLightOptions: [(value: Int, title: String)] = [
        (0, "Follow the sun"), (1, "Light"), (2, "Dark"),
    ]

    private func switchChoice(_ key: String) -> Binding<Bool?> {
        Binding(
            get: { draft.switches[key] ?? true }, set: { draft.switches[key] = $0 ?? true })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Your settings").walkthroughTitleFont()
            WalkthroughRow(
                question: "Agree to the terms", linkTitle: "read them",
                linkAction: { showTerms = true }, options: Self.yesNo, selection: termsChoice)
            if draft.terms == false {
                Text("FLOWS needs a Yes here to start.")
                    .walkthroughBodyFont()
                    .foregroundStyle(.red)
            }
            WalkthroughRow(
                question: "How do you travel?",
                options: [(false, "Road trip"), (true, "Trucker")], selection: drivingChoice)
            WalkthroughRow(
                question: "Speak the turns", options: Self.yesNo, selection: voiceChoice)
            WalkthroughRow(
                question: "Music", options: Self.yesNo, selection: musicYesNo)
            if draft.music != nil, draft.music != WalkthroughMusic.none {
                HStack(spacing: 8) {
                    musicButton(.spotify, "Spotify")
                    musicButton(.appleMusic, "Apple")
                }
                ForEach([LinkService.spotify, .appleMusic], id: \.self) { service in
                    if boxes.contains(service) { connectBox(service) }
                }
            }
            ForEach(SettingsSwitchRow.all) { row in
                WalkthroughRow(
                    question: Self.shortTitles[row.key] ?? row.title(draft.truckerMode),
                    options: Self.yesNo, selection: switchChoice(row.key))
            }
            WalkthroughRow(
                question: "3D terrain", options: Self.yesNo,
                selection: Binding(get: { draft.show3D }, set: { draft.show3D = $0 ?? true }))
            WalkthroughRow(
                question: "Police and fire calls", options: Self.yesNo,
                selection: Binding(get: { draft.policeFire }, set: { draft.policeFire = $0 ?? true }))
            Text("Screen light").walkthroughOptionFont()
            WalkthroughChoice(
                options: screenLightOptions,
                selection: screenLightChoice)
        }
        .sheet(isPresented: $showTerms) { WalkthroughTermsView() }
    }

    /// A press connects that service and checks it; green only once the check
    /// passed. Each service is its own button, so both can be green.
    private func musicButton(_ choice: WalkthroughMusic, _ title: String) -> some View {
        let service: LinkService = choice == .spotify ? .spotify : .appleMusic
        var connected = false
        if case .pass? = setup.results[service] { connected = true }
        return Button {
            connect(choice, service)
        } label: {
            HStack(spacing: 6) {
                if connected { Image(systemName: "checkmark.circle.fill") }
                Text(title)
            }
            .walkthroughOptionFont()
            .foregroundStyle(connected ? Color.white : Color.primary)
            .frame(maxWidth: .infinity, minHeight: Theme.tapMinimum)
            .background(
                connected ? Theme.riskGreen : Color.primary.opacity(0.14),
                in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .onChange(of: connected) { _, now in
            if now { draft.music = choice }
        }
    }

    /// Apple Music: the real MusicKit check runs at once. Spotify needs its
    /// token, so its box opens and the check runs from there.
    private func connect(_ choice: WalkthroughMusic, _ service: LinkService) {
        boxes.insert(service)
        guard choice == .appleMusic else { return }
        Task { _ = await setup.test(service, values: [:]) }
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
                    .walkthroughOptionFont()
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
