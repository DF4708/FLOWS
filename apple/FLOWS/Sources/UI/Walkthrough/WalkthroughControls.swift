// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import SwiftUI

/// Back (bottom left), Next or Finish (bottom right) and the mute speaker
/// (top right), laid over the walkthrough picture.
struct WalkthroughControls: View {
    let isFirst: Bool
    let isLast: Bool
    let canAdvance: Bool
    let radioAvailable: Bool
    let muted: Bool
    let onBack: () -> Void
    let onForward: () -> Void
    let onMute: () -> Void

    var body: some View {
        VStack {
            HStack {
                Spacer()
                if radioAvailable {
                    Button(action: onMute) {
                        Image(systemName: muted ? "speaker.slash" : "speaker.wave.2")
                            .scaledFont(size: 13, weight: .semibold)
                            .frame(width: 32, height: 32)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(muted ? "Turn the radio on" : "Mute the radio")
                }
            }
            Spacer()
            HStack {
                if !isFirst {
                    Button(action: onBack) {
                        Label("Back", systemImage: "chevron.left")
                            .scaledFont(size: 15, weight: .bold)
                            .padding(.horizontal, 16)
                            .frame(minHeight: Theme.tapMinimum)
                            .background(.ultraThinMaterial, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                Button(action: onForward) {
                    HStack(spacing: 6) {
                        Text(isLast ? "Finish" : "Next")
                        Image(systemName: isLast ? "checkmark" : "chevron.right")
                    }
                    .scaledFont(size: 15, weight: .bold)
                    .foregroundStyle(canAdvance ? Theme.onCTA : Color.white)
                    .padding(.horizontal, 18)
                    .frame(minHeight: Theme.tapMinimum)
                    .background(canAdvance ? Theme.cta : Color.gray, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(!canAdvance)
            }
        }
        .padding(16)
    }
}

// MARK: - One look for every option

extension View {
    /// The one font every walkthrough question, option, slider label and
    /// switch label shares.
    func walkthroughOptionFont() -> some View {
        scaledFont(.callout, weight: .semibold)
    }

    /// The one size of every walkthrough body line (help text, notes, errors);
    /// the option font above is the same size in a heavier weight.
    func walkthroughBodyFont() -> some View {
        scaledFont(.callout)
    }

    /// The one size of every walkthrough title, on every page.
    func walkthroughTitleFont() -> some View {
        scaledFont(size: 18, weight: .bold)
    }
}

/// The one face of every option button: the same font, weight, height,
/// padding, corner and colours. Picked is Theme.cta with Theme.onCTA text.
struct WalkthroughOptionLabel: View {
    let title: String
    var systemImage: String?
    var on = false
    /// A pop-up menu shows a chevron at its right end.
    var chevron = false

    var body: some View {
        HStack(spacing: 6) {
            if let systemImage { Image(systemName: systemImage) }
            Text(title).lineLimit(2).multilineTextAlignment(.center)
            if chevron {
                Spacer(minLength: 4)
                Image(systemName: "chevron.up.chevron.down")
            }
        }
        .walkthroughOptionFont()
        .foregroundStyle(on ? Theme.onCTA : Color.primary)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: Theme.tapMinimum)
        .background(
            on ? Theme.cta : Color.primary.opacity(0.14),
            in: RoundedRectangle(cornerRadius: 10)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.primary.opacity(on ? 0 : 0.3), lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 10))
    }
}

/// A pick-one menu drawn with the option face.
struct WalkthroughMenuPicker: View {
    let placeholder: String
    @Binding var selection: String
    let options: [String]

    var body: some View {
        Menu {
            Button(placeholder) { selection = "" }
            ForEach(options, id: \.self) { name in
                Button(name) { selection = name }
            }
        } label: {
            WalkthroughOptionLabel(
                title: selection.isEmpty ? placeholder : selection, on: !selection.isEmpty,
                chevron: true)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
    }
}
