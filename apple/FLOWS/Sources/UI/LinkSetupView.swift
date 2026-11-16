// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import SwiftUI

/// Guided set-up for one service (S1): numbered plain steps, a box for each
/// thing to paste (hidden for secrets), a Test button and a result box that
/// is grey before the test, green when it works and red with the reason when
/// it does not. What is typed goes only to `LinkSetup.test`, and the boxes
/// are emptied once Test has run.
struct LinkSetupView: View {
    let service: LinkService
    let title: String
    /// On the walkthrough's Connect your car and Keys for extra info pages:
    /// the walkthrough's own fonts and the shape of its option buttons.
    var walkthroughLook = false
    @ObservedObject private var setup = LinkSetup.shared
    @State private var values: [String: String] = [:]
    @State private var testing = false

    private var fields: [LinkField] { LinkSetup.fields(service) }

    var body: some View {
        VStack(alignment: .leading, spacing: GoldenLive.gap(10)) {
            if walkthroughLook {
                Text(title).walkthroughOptionFont()
            } else {
                Text(title).scaledFont(size: 15, weight: .bold)
            }
            ForEach(Array(LinkSetup.steps(service).enumerated()), id: \.offset) { index, step in
                HStack(alignment: .top, spacing: GoldenLive.gap(8)) {
                    if walkthroughLook {
                        Text("\(index + 1).").scaledFont(.callout, weight: .semibold)
                    } else {
                        Text("\(index + 1).").scaledFont(.caption, weight: .bold)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        if walkthroughLook {
                            if let url = step.url {
                                Link(step.text, destination: url)
                                    .scaledFont(.callout, weight: .semibold)
                                    .underline()
                            } else {
                                Text(step.text).scaledFont(.callout)
                            }
                        } else {
                            Text(step.text).scaledFont(.caption)
                            if let url = step.url {
                                Link("Open the page", destination: url)
                                    .scaledFont(.caption, weight: .bold)
                            }
                        }
                    }
                }
            }
            ForEach(fields, id: \.key) { field in
                fieldRow(field)
            }
            HStack(spacing: GoldenLive.gap(10)) {
                if walkthroughLook {
                    let enabled = !testing && readyToTest
                    Button {
                        test()
                    } label: {
                        Text(testing ? "Testing..." : "Test")
                            .walkthroughOptionFont()
                            .foregroundStyle(enabled ? Theme.onCTA : Color.secondary)
                            .goldenPadding(.horizontal, 16)
                            .goldenFrame(minHeight: Theme.tapMinimum)
                            .background(
                                enabled ? Theme.cta : Color.gray.opacity(0.18),
                                in: RoundedRectangle(cornerRadius: GoldenLive.gap(10))
                            )
                            .contentShape(RoundedRectangle(cornerRadius: GoldenLive.gap(10)))
                    }
                    .buttonStyle(.plain)
                    .disabled(!enabled)
                } else {
                    Button {
                        test()
                    } label: {
                        Text(testing ? "Testing..." : "Test")
                            .scaledFont(size: 14, weight: .bold)
                            .goldenPadding(.horizontal, 16)
                            .goldenFrame(minHeight: Theme.tapMinimum)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.cta)
                    .disabled(testing || !readyToTest)
                }
                resultBox
            }
        }
    }

    private var readyToTest: Bool {
        fields.allSatisfy { !(values[$0.key] ?? "").isEmpty }
    }

    private func fieldRow(_ field: LinkField) -> some View {
        let state = setup.boxState(field)
        let binding = Binding<String>(
            get: { values[field.key] ?? "" },
            set: {
                values[field.key] = $0
                setup.noteEdited(field)
            })
        return VStack(alignment: .leading, spacing: GoldenLive.gap(4)) {
            HStack {
                if walkthroughLook, field.label == title {
                    // The box title and the step link already say this once.
                    EmptyView()
                } else if walkthroughLook {
                    Text(field.label).walkthroughOptionFont()
                    Spacer(minLength: 4)
                    Link("Where to get it", destination: field.whereToGetURL)
                        .scaledFont(.callout, weight: .semibold)
                } else {
                    Text(field.label).scaledFont(.caption, weight: .semibold)
                    Spacer(minLength: 4)
                    Link("Where to get it", destination: field.whereToGetURL)
                        .scaledFont(.caption2, weight: .bold)
                }
            }
            Group {
                if field.isSecret {
                    SecureField(field.label, text: binding)
                } else {
                    TextField(field.label, text: binding)
                }
            }
            .textFieldStyle(.roundedBorder)
            .autocorrectionDisabled()
            .overlay(
                RoundedRectangle(cornerRadius: GoldenLive.gap(6))
                    .stroke(Self.boxColor(state), lineWidth: 2))
        }
    }

    private static func boxColor(_ state: BoxState) -> Color {
        switch state {
        case .grey: return .gray.opacity(0.4)
        case .green: return Theme.riskGreen
        case .red: return .red
        }
    }

    private var resultBox: some View {
        let text: String
        let color: Color
        switch setup.results[service] {
        case .pass?:
            text = "Connected"
            color = Theme.riskGreen
        case .fail(let why)?:
            text = why
            color = .red
        case .waiting(let why)?:
            text = why.isEmpty ? "Waiting for sign in" : why
            color = .orange
        case nil:
            text = "Not tested yet"
            color = .gray
        }
        return Text(text)
            .scaledFont(walkthroughLook ? .callout : .caption, weight: .semibold)
            .foregroundStyle(color)
            .goldenPadding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: GoldenLive.gap(8)))
    }

    private func test() {
        testing = true
        let typed = values
        values = [:]
        Task {
            _ = await setup.test(service, values: typed)
            testing = false
        }
    }
}
