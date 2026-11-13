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
