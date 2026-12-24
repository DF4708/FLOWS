// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import SwiftUI

/// The pop-up band (D1 to D4, P9): one short notice at a time in the
/// registry's pop-up slot. A crash check-in always wins the slot. The
/// seconds are counted here, on a monotonic clock deadline, and the host
/// calls `dismissPrompt` when they run out. It never speaks.
struct PopupHost: View {
    @EnvironmentObject private var model: AppModel

    /// Which notice owns the band, and the text that tells a replacement
    /// from the same notice (so a new one restarts the count).
    struct Current: Hashable {
        let kind: PopupKind
        let text: String
    }

    var body: some View {
        WindowBox(slot: .popup, probe: true) {
            PopupBand()
        }
        .task(id: Self.current(model)) {
            guard let current = Self.current(model), let seconds = Self.seconds(current.kind, model)
            else { return }
            let deadline = ContinuousClock.now.advanced(by: .seconds(seconds))
            do {
                try await Task.sleep(until: deadline, clock: .continuous)
            } catch {
                return
            }
            model.dismissPrompt(current.kind.promptKind)
        }
    }

    /// Crash first, then the notices in the order they matter. The rest wait
    /// their turn behind it.
    static func current(_ model: AppModel) -> Current? {
        if model.crash.state != .idle { return nil }
        if let run = model.deliveryRun, run.atDock {
            return Current(kind: .deliveryArrival, text: "arrival \(run.id) \(run.index)")
        }
        if let prompt = model.fuelPrompt {
            return Current(kind: .fuel, text: "fuel \(prompt.lineIndex ?? -1)")
        }
        if model.chargePrompt { return Current(kind: .charge, text: "charge") }
        if let p = model.shortFuelPrompt { return Current(kind: .shortFuel, text: p.text) }
        if let p = model.trafficAheadPrompt { return Current(kind: .trafficAhead, text: p.text) }
        if let text = model.tooLongPrompt { return Current(kind: .tooLong, text: text) }
        // A refused link is told at once, drive or not, behind the drive's own
        // notices: it has no timeout and must not hold them back.
        if let why = model.deliveryRefusal {
            return Current(kind: .deliveryRefusal, text: why)
        }
        // A delivery offered during a drive waits for the drive to end.
        if let run = model.deliveryRun, !run.accepted, model.mode != .navigating {
            return Current(kind: .deliveryOffer, text: "delivery \(run.id)")
        }
        return nil
    }

    /// How long the notice stays; nil for the charge question, which waits
    /// for an answer.
    static func seconds(_ kind: PopupKind, _ model: AppModel) -> Double? {
        switch kind {
        case .fuel: model.fuelPrompt?.visibleSeconds ?? FuelPrompt().visibleSeconds
        case .charge, .deliveryArrival, .deliveryRefusal, .deliveryOffer: nil
        case .shortFuel: model.shortFuelPrompt?.visibleSeconds
        case .trafficAhead: model.trafficAheadPrompt?.visibleSeconds
        case .tooLong: 5
        }
    }
}

enum PopupKind: Hashable {
    case fuel, charge, shortFuel, trafficAhead, tooLong, deliveryArrival, deliveryRefusal, deliveryOffer

    var promptKind: PromptKind {
        switch self {
        case .fuel: .fuel
        case .charge: .charge
        case .shortFuel: .shortFuel
        case .trafficAhead: .trafficAhead
        case .tooLong: .tooLong
        case .deliveryArrival: .deliveryArrival
        case .deliveryRefusal: .deliveryRefusal
        case .deliveryOffer: .deliveryOffer
        }
    }
}

/// What the slot draws: the crash card, or the one current notice.
struct PopupBand: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.golden) private var golden
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var breathing = false

    var body: some View {
        if model.crash.state != .idle {
            CrashCheckInCard()
        } else if let current = PopupHost.current(model) {
            notice(current.kind)
                .padding(golden.padCard)
                .frame(maxWidth: .infinity)
                .background(Theme.cardBackgroundSolid)
                .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
                .overlay(edge(current.kind))
                .shadow(color: Theme.cardShadow, radius: 18, y: 6)
                .accessibilityElement(children: .contain)
        }
    }

    // MARK: - Notices

    @ViewBuilder
    private func notice(_ kind: PopupKind) -> some View {
        switch kind {
        case .fuel: fuelQuestion
        case .charge: chargeQuestion
        case .shortFuel: textLine(model.shortFuelPrompt?.text ?? "", .shortFuel)
        case .trafficAhead: textLine(model.trafficAheadPrompt?.text ?? "", .trafficAhead)
        case .tooLong: textLine(model.tooLongPrompt ?? "", .tooLong)
        case .deliveryArrival: arrivalQuestion
        case .deliveryRefusal: deliveryRefused
        case .deliveryOffer: deliveryOffer
        }
    }

    /// Text only, with a small close mark as big as the words.
    private func textLine(_ text: String, _ kind: PopupKind) -> some View {
        HStack(alignment: .center, spacing: GoldenLive.gap(8)) {
            Text(text)
                .scaledFont(size: 15, weight: .bold)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                model.dismissPrompt(kind.promptKind)
            } label: {
                CloseGlyph(tint: .primary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
        }
    }

    // MARK: - D1 fuel

    private static let fuelChoices: [(percent: Int, colour: Color)] = [
        (10, Theme.riskRed),
        (33, Theme.riskYellow),
        (50, Color(red: 0.62, green: 0.80, blue: 0.20)),
        (75, Theme.riskGreen),
        (100, Color(red: 0.13, green: 0.62, blue: 0.30)),
    ]

    private var fuelQuestion: some View {
        VStack(alignment: .leading, spacing: GoldenLive.gap(8)) {
            Text("What's your new fuel level?")
                .scaledFont(size: 15, weight: .bold)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: GoldenLive.gap(8)) {
                ForEach(Self.fuelChoices, id: \.percent) { choice in
                    Button {
                        model.answerFuelPrompt(percent: choice.percent)
                    } label: {
                        VStack(spacing: 2) {
                            Image(systemName: "fuelpump.fill")
                                .scaledFont(size: 20, weight: .bold)
                            Text(choice.percent == 100 ? "Full" : "\(choice.percent)%")
                                .scaledFont(size: 15, weight: .heavy)
                        }
                        .foregroundStyle(.black.opacity(0.85))
                        .goldenFrame(maxWidth: .infinity, minHeight: Theme.tapMinimum + 8)
                        .background(choice.colour)
                        .clipShape(RoundedRectangle(cornerRadius: GoldenLive.gap(10), style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(choice.percent == 100 ? "Tank full" : "Tank \(choice.percent) percent")
                }
            }
        }
    }

    // MARK: - D2 charge

    private var chargeQuestion: some View {
        VStack(alignment: .leading, spacing: GoldenLive.gap(8)) {
            Label("Did you charge?", systemImage: "bolt.car.fill")
                .scaledFont(size: 15, weight: .bold)
            HStack(spacing: GoldenLive.gap(8)) {
                answer("No", primary: false) { model.answerChargePrompt(charged: false) }
                answer("Yes", primary: true) { model.answerChargePrompt(charged: true) }
            }
        }
    }

    // MARK: - Delivery

    private var deliveryOffer: some View {
        VStack(alignment: .leading, spacing: GoldenLive.gap(8)) {
            Text("New delivery, accept?")
                .scaledFont(size: 15, weight: .bold)
            // The names come from the link: shown as they are, never read
            // as markdown.
            Text(verbatim: model.deliveryRun?.offerLine ?? "")
                .scaledFont(size: 15, weight: .semibold)
                .lineLimit(1)
                .truncationMode(.tail)
            HStack(spacing: GoldenLive.gap(8)) {
                answer("Not now", primary: false) { model.dismissPrompt(.deliveryOffer) }
                answer("Yes", primary: true) { model.acceptDelivery() }
            }
        }
    }

    private var deliveryRefused: some View {
        VStack(alignment: .leading, spacing: GoldenLive.gap(8)) {
            Text(verbatim: model.deliveryRefusal ?? "")
                .scaledFont(size: 15, weight: .bold)
                .fixedSize(horizontal: false, vertical: true)
            answer("OK", primary: true) { model.dismissPrompt(.deliveryRefusal) }
        }
    }

    private var arrivalQuestion: some View {
        VStack(alignment: .leading, spacing: GoldenLive.gap(8)) {
            Text("Send notification of arrival for unloaders?")
                .scaledFont(size: 15, weight: .bold)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: GoldenLive.gap(8)) {
                answer("Not now", primary: false) { model.dismissPrompt(.deliveryArrival) }
                answer("Send", primary: true) { model.sendDeliveryArrival() }
            }
        }
    }

    private func answer(_ title: String, primary: Bool, action: @escaping () -> Void)
        -> some View
    {
        Button(action: action) {
            Text(title)
                .scaledFont(size: 15, weight: .heavy)
                .goldenFrame(maxWidth: .infinity, minHeight: Theme.tapMinimum)
                .background(primary ? Theme.cta : Theme.fill(0.08))
                .foregroundStyle(primary ? Theme.onCTA : Color.primary)
                .clipShape(Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Edge

    /// A coloured edge: it breathes for the notices that warn, and holds
    /// steady with Reduce Motion on.
    @ViewBuilder
    private func edge(_ kind: PopupKind) -> some View {
        let colour = Self.edgeColour(kind)
        RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
            .stroke(colour, lineWidth: 3)
            .opacity(reduceMotion ? 1 : (breathing ? 1 : 0.35))
            .allowsHitTesting(false)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) {
                    breathing = true
                }
            }
    }

    private static func edgeColour(_ kind: PopupKind) -> Color {
        switch kind {
        case .fuel, .shortFuel, .tooLong, .deliveryRefusal: Theme.riskYellow
        case .charge, .deliveryArrival, .deliveryOffer: Theme.riskGreen
        case .trafficAhead: Theme.riskRed
        }
    }
}
