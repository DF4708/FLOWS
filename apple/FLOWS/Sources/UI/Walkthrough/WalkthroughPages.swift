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
        HStack(spacing: GoldenLive.gap(8)) {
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
struct WalkthroughAppIcon: View {
    var size: CGFloat = 72

    var body: some View {
        if let icon = Self.icon {
            icon
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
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

/// The terms in plain words, from a link on the settings page.
struct WalkthroughTermsView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: GoldenLive.gap(12)) {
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
                    .goldenFrame(maxWidth: .infinity, minHeight: Theme.tapMinimum)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.cta)
        }
        .goldenPadding(20)
    }
}

/// The coast drive's three questions (owner, 2026-11-14): the terms, the
/// kind of travel and spoken turns, each on one line.
struct WalkthroughCoastPage: View {
    @Binding var draft: WalkthroughDraft
    @State private var showTerms = false

    var body: some View {
        VStack(alignment: .leading, spacing: WalkthroughQuestionRow<EmptyView>.gap) {
            Text("Before we roll").walkthroughTitleFont()
            WalkthroughQuestionRow(
                icon: "doc.text", question: "Are our terms OK with you?",
                linkTitle: "read them", linkAction: { showTerms = true }
            ) {
                WalkthroughSwitch(isOn: $draft.terms, label: "Are our terms OK with you?")
            }
            if draft.terms == false {
                Text("FLOWS needs a Yes here to start.")
                    .walkthroughBodyFont()
                    .foregroundStyle(.red)
            }
            WalkthroughQuestionRow(icon: "steeringwheel", question: "How do you travel?") {
                WalkthroughSlideChoice(
                    options: [
                        WalkthroughOption(value: false, title: "Road trip", icon: "car.fill"),
                        WalkthroughOption(value: true, title: "Trucker", icon: "truck.box.fill"),
                    ],
                    selection: Binding(
                        get: { draft.truckerMode }, set: { draft.truckerMode = $0 ?? false }))
            }
            WalkthroughQuestionRow(
                icon: "arrow.triangle.turn.up.right.diamond",
                question: "Should FLOWS read each turn out loud?"
            ) {
                WalkthroughSwitch(
                    isOn: Binding(
                        get: { draft.voiceTurnByTurn }, set: { draft.voiceTurnByTurn = $0 ?? true }),
                    label: "Should FLOWS read each turn out loud?")
            }
        }
        .sheet(isPresented: $showTerms) { WalkthroughTermsView() }
    }
}

/// The beach page: music first, then the switches in sets that fit the
/// question window (`rows`), so it never scrolls. Every question is one line
/// with a sliding switch.
struct WalkthroughSettingsPage: View {
    @Binding var draft: WalkthroughDraft
    /// The switch rows on show; empty on the music step.
    let rows: Range<Int>
    @ObservedObject private var setup = LinkSetup.shared
    /// The services whose connect box is open (both can be).
    @State private var boxes: Set<LinkService> = []

    /// How many switch rows there are after the music question.
    static var rowCount: Int { SettingsSwitchRow.all.count + 3 }

    /// Short words so a question never wraps; the full words are in Settings.
    private static let shortTitles: [String: String] = [
        "flows.notifyImminent": "Storm alerts just ahead",
        "flows.notifyEscalation": "Warn if the route gets riskier",
        "flows.voiceAlerts": "Speak alerts out loud",
        "flows.notifyFuel": "Fuel reminders",
        "flows.crashDetection": "Ask if I'm OK after a crash",
        "flows.radioAutoSwitch": "Weather radio follows me as I listen",
    ]

    private static let icons: [String: String] = [
        "flows.notifyImminent": "cloud.bolt.rain",
        "flows.notifyEscalation": "exclamationmark.triangle",
        "flows.voiceAlerts": "speaker.wave.2",
        "flows.notifyFuel": "fuelpump",
        "flows.crashDetection": "staroflife",
        "flows.radioAutoSwitch": "antenna.radiowaves.left.and.right",
    ]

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

    private func switchChoice(_ key: String) -> Binding<Bool?> {
        Binding(
            get: { draft.switches[key] ?? true }, set: { draft.switches[key] = $0 ?? true })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: WalkthroughQuestionRow<EmptyView>.gap) {
            Text("Your settings").walkthroughTitleFont()
            if rows.isEmpty {
                music
            } else {
                ForEach(Array(rows), id: \.self) { index in
                    row(index)
                }
            }
        }
    }

    @ViewBuilder private var music: some View {
        WalkthroughQuestionRow(icon: "music.note", question: "Want music on your trips?") {
            WalkthroughSwitch(isOn: musicYesNo, label: "Want music on your trips?")
        }
        if draft.music != nil, draft.music != WalkthroughMusic.none {
            HStack(spacing: GoldenLive.gap(8)) {
                musicButton(.spotify, "Spotify")
                musicButton(.appleMusic, "Apple Music")
            }
            ForEach([LinkService.spotify, .appleMusic], id: \.self) { service in
                if boxes.contains(service) { connectBox(service) }
            }
        }
    }

    @ViewBuilder private func row(_ index: Int) -> some View {
        let switches = SettingsSwitchRow.all
        if index < switches.count {
            let item = switches[index]
            let words = Self.shortTitles[item.key] ?? item.title(draft.truckerMode)
            WalkthroughQuestionRow(
                icon: Self.icons[item.key] ?? "switch.2", question: words
            ) {
                WalkthroughSwitch(isOn: switchChoice(item.key), label: words)
            }
        } else if index == switches.count {
            WalkthroughQuestionRow(icon: "mountain.2", question: "Show hills in 3D") {
                WalkthroughSwitch(
                    isOn: Binding(get: { draft.show3D }, set: { draft.show3D = $0 ?? true }),
                    label: "Show hills in 3D")
            }
        } else if index == switches.count + 1 {
            WalkthroughQuestionRow(icon: "light.beacon.max", question: "Police and fire calls") {
                WalkthroughSwitch(
                    isOn: Binding(
                        get: { draft.policeFire }, set: { draft.policeFire = $0 ?? true }),
                    label: "Police and fire calls")
            }
        } else {
            WalkthroughQuestionRow(icon: "circle.lefthalf.filled", question: "Screen light") {
                // The long word where it fits, the short one on a narrow phone.
                ViewThatFits(in: .horizontal) {
                    screenLight(sun: "Follow the sun")
                    screenLight(sun: "Sun")
                }
            }
        }
    }

    private func screenLight(sun: String) -> some View {
        WalkthroughSlideChoice(
            options: [
                WalkthroughOption(value: 0, title: sun, icon: "sun.horizon"),
                WalkthroughOption(value: 1, title: "Light", icon: "sun.max"),
                WalkthroughOption(value: 2, title: "Dark", icon: "moon.stars"),
            ],
            selection: screenLightChoice)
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
            HStack(spacing: GoldenLive.gap(6)) {
                Image(systemName: connected ? "checkmark.circle.fill" : "link")
                Text(title)
            }
            .walkthroughOptionFont()
            .foregroundStyle(connected ? Color.white : Color.primary)
            .goldenFrame(maxWidth: .infinity, minHeight: Theme.tapMinimum)
            .background(
                connected ? Theme.riskGreen : Color.primary.opacity(0.14),
                in: RoundedRectangle(cornerRadius: GoldenLive.gap(10)))
        }
        .buttonStyle(.plain)
        .onChange(of: connected) { _, now in
            if now { draft.music = choice }
        }
    }

    /// Apple Music: the real MusicKit check runs at once. Spotify needs its
    /// sign-in, so its box opens and the check runs from there.
    private func connect(_ choice: WalkthroughMusic, _ service: LinkService) {
        boxes.insert(service)
        guard choice == .appleMusic else { return }
        Task { _ = await setup.test(service, values: [:]) }
    }

    private func connectBox(_ service: LinkService) -> some View {
        let name = service == .spotify ? "Spotify" : "Apple Music"
        var connected = false
        if case .pass? = setup.results[service] { connected = true }
        return VStack(alignment: .leading, spacing: GoldenLive.gap(6)) {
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
        .goldenPadding(10)
        .background(
            (connected ? Theme.riskGreen : Color.gray).opacity(0.12),
            in: RoundedRectangle(cornerRadius: GoldenLive.gap(10)))
    }
}
