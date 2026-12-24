// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import SwiftUI

/// Shared alert/notification components: the imminent-warning banner (used
/// while planning AND navigating — a red alert matters either way), the
/// analog refuel gauge, the towing card, and the demo gallery that previews
/// every alert with sample data (Settings → Preview alerts).

func alertEntityColor(_ name: String?) -> Color {
    switch name {
    case "red", "maroon": return .red
    case "blue", "dark blue", "light blue": return .blue
    case "green", "dark green", "light green": return .green
    case "black": return .black
    case "white": return .white
    case "silver", "gray", "grey", "dark gray", "light gray": return .gray
    case "yellow", "gold": return .yellow
    case "orange": return .orange
    case "purple": return .purple
    case "brown", "tan", "beige": return .brown
    case "pink": return .pink
    default: return .white.opacity(0.85)
    }
}

/// The imminent hazard / emergency-broadcast banner. RED alerts must be
/// PRESSED to dismiss; AMBER-style descriptions render the generic colored
/// vehicle + brand badge + person silhouette composite.
struct ImminentBannerView: View {
    @Environment(\.golden) private var golden
    let warning: AppModel.ImminentWarning
    let isCompact: Bool
    var onDismiss: () -> Void
    var onShelterDelay: (() -> Void)?
    var onFindRest: (() -> Void)?
    /// During a live drive: the short line that stands in for the long
    /// message ("Tornado warning 6 miles ahead, moving northeast at 35mph,
    /// shelter until 2:15pm."). nil elsewhere, where the long message shows.
    var liveLine: String? = nil
    /// The driver's vehicle, for "Do NOT stay in your truck."
    var vehicle: VehicleShape? = nil

    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Phase of the slow red glow.
    @State private var glow = false

    /// Both of these carry full red weight — a child abduction is as
    /// urgent as a tornado. They differ only in what you DO about it.
    private var isRed: Bool { warning.action.isRed }

    /// Only a hazard you can take cover from gets shelter wording.
    private var offersShelter: Bool { warning.action == .shelter }

    /// What sheltering means for THIS hazard, in the words of the button.
    private var shelterKind: ShelterPolicy.Kind {
        ShelterPolicy.kind(
            forEvent: warning.event,
            severityScore: warning.severityScore)
    }

    private var shelterButtonTitle: String {
        shelterKind == .inVehicle ? "Pull over and wait" : "Find Shelter"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: GoldenLive.gap(8)) {
            HStack(alignment: .top, spacing: GoldenLive.gap(10)) {
                // The icon for the HAZARD TYPE, from the same table the map
                // legend draws from — a flood banner wears the flood wave, a
                // tornado banner the funnel. Severity is already carried by
                // the banner's own red/yellow ground, so the glyph is free to
                // say WHAT rather than repeat how bad.
                Image(systemName: HazardStyle.kind(forEvent: warning.event).symbol)
                    .scaledFont(size: 20)
                // A red alert's words are never cut short: "call 911 — do
                // not approach" lost its last words to a line limit on the
                // map. It grows, and its region scrolls when it must.
                VStack(alignment: .leading, spacing: 2) {
                    Text(warning.event)
                        .scaledFont(size: 15, weight: .heavy)
                        .lineLimit(isRed ? nil : 1)
                    if offersShelter {
                        // The one plain line saying what to actually do, right
                        // under the title: a real building when the wind is the
                        // story (and never the vehicle), an ordinary one for
                        // weather you wait out inside, the vehicle when the
                        // danger is to driving.
                        Text(shelterTopLine)
                            .scaledFont(size: 15, weight: .bold)
                    }
                    if warning.vehicleEntity != nil || warning.personEntity != nil {
                        HStack(spacing: GoldenLive.gap(10)) {
                            if let v = warning.vehicleEntity {
                                HStack(spacing: GoldenLive.gap(5)) {
                                    Image(systemName: v.kind.symbol)
                                        .scaledFont(size: 28)
                                        .foregroundStyle(alertEntityColor(v.colorName))
                                        .shadow(color: .black.opacity(0.45), radius: 1)
                                    if let brand = v.brand {
                                        Text(brand.uppercased())
                                            .scaledFont(size: 11, weight: .heavy)
                                            .goldenPadding(.horizontal, 6)
                                            .goldenPadding(.vertical, 3)
                                            .background(Color.white)
                                            .foregroundStyle(.black)
                                            .clipShape(RoundedRectangle(cornerRadius: GoldenLive.gap(4)))
                                    }
                                }
                            }
                            if let person = warning.personEntity {
                                Image(systemName: person.symbol)
                                    .scaledFont(size: 26)
                                    .foregroundStyle(alertEntityColor(person.colorName))
                                    .shadow(color: .black.opacity(0.45), radius: 1)
                            }
                        }
                        .goldenPadding(.vertical, 2)
                    }
                    if let liveLine {
                        Text(liveLine)
                            .scaledFont(size: 13, weight: .semibold)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text(warning.headline)
                            .scaledFont(size: 15, weight: .semibold)
                            .lineLimit(isRed ? nil : 2)
                        if let detail = warning.detail {
                            Text(detail)
                                .scaledFont(size: 15)
                                .opacity(0.85)
                                .lineLimit(isRed ? nil : 3)
                        }
                    }
                }
                Spacer()
                Button {
                    onDismiss()
                } label: {
                    CloseGlyph(tint: isRed ? .white : .black)
                        .opacity(0.8)
                }
                .buttonStyle(.plain)
            }
            if offersShelter {
                // "Official alert" and the shelter button stand in ONE row,
                // never stacked (owner, 2026-11-19).
                HStack(spacing: GoldenLive.gap(8)) {
                    officialLink
                    Spacer()
                    actions
                }
            } else {
                // One row when everything fits on it whole; otherwise the
                // official link takes a line of its own. Plain buttons:
                // laying the row out twice to measure is safe.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: GoldenLive.gap(8)) {
                        officialLink
                        Spacer()
                        actions
                    }
                    VStack(alignment: .leading, spacing: GoldenLive.gap(8)) {
                        officialLink
                        HStack(spacing: GoldenLive.gap(8)) {
                            actions
                        }
                    }
                }
            }
        }
        .goldenPadding(12)
        .frame(maxWidth: isCompact ? .infinity : golden.cardMax)
        .background((isRed ? Theme.riskRed : Theme.riskYellow).opacity(0.95))
        .foregroundStyle(isRed ? .white : .black)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        .shadow(color: Theme.cardShadow, radius: 14, y: 5)
        // A red alert glows slowly, in and out, until it is dealt with. Scoped
        // to THIS view like the escalation pulse; Reduce Motion holds it still.
        .shadow(
            color: isRed ? Theme.riskRed.opacity(glow ? 0.95 : 0.2) : .clear,
            radius: isRed ? (glow ? 22 : 4) : 0
        )
        .animation(
            reduceMotion || !isRed
                ? nil : .easeInOut(duration: 1.6).repeatForever(autoreverses: true),
            value: glow
        )
        .onAppear { if isRed, !reduceMotion { glow = true } }
        .onDisappear { glow = false }
    }

    /// The bold line under the title: the building the hazard needs and,
    /// where it is a real one, that the vehicle is not shelter.
    private var shelterTopLine: String {
        LiveWarning.topLine(kind: shelterKind, vehicle: vehicle) ?? shelterKind.advice
    }

    /// The issuing source, one tap away — its label always on one line.
    @ViewBuilder
    private var officialLink: some View {
        if let url = warning.sourceURL {
            Button {
                openURL(url)
            } label: {
                Label("Official alert", systemImage: "link")
                    .scaledFont(size: 15, weight: .bold)
            }
            .buttonStyle(.plain)
            .goldenPadding(.horizontal, 12)
            .goldenFrame(minHeight: 34)
            .background(Color.white.opacity(0.25))
            .clipShape(Capsule())
            .fixedSize()
        }
    }

    /// What this warning asks the driver to do, if anything.
    @ViewBuilder
    private var actions: some View {
        switch warning.action {
        case .lookout:
            // Nothing to press: the description above is the whole
            // point, and the official link is already on this row.
            EmptyView()
        case .shelter:
            if let onShelterDelay {
                // Pressing this means "read, and I'm stopping" — it
                // closes the card and starts one timer for as long as
                // the alert is actually in force. It does NOT stack
                // another hour on every press.
                Button(shelterButtonTitle) { onShelterDelay() }
                    .scaledFont(size: 15, weight: .heavy)
                    .buttonStyle(.plain)
                    .goldenPadding(.horizontal, 14)
                    .goldenFrame(minHeight: Theme.tapMinimum)
                    .background(Color.white)
                    .foregroundStyle(Theme.riskRed)
                    .clipShape(Capsule())
                    .fixedSize()
            }
        case .restArea:
            Text("Passes in 1–2 h — wait it out?")
                .scaledFont(size: 15, weight: .semibold)
            if let onFindRest {
                Button("Find rest area") { onFindRest() }
                    .scaledFont(size: 15, weight: .heavy)
                    .buttonStyle(.plain)
                    .goldenPadding(.horizontal, 14)
                    .goldenFrame(minHeight: Theme.tapMinimum)
                    .background(Color.white)
                    .foregroundStyle(.black)
                    .clipShape(Capsule())
                    .fixedSize()
            }
        case .monitor:
            EmptyView()
        }
    }
}

/// The dial itself: E→F arc, ticks, centrally rotating red needle. The
/// filled arc takes its color from the tank level on an exponential curve
/// (FuelWarning.band) — green through the ordinary middle of a tank, yellow
/// only in the last third, red in the final stretch where range is a real
/// planning problem.
struct GaugeDial: View {
    @Binding var fraction: Double
    /// Set while the tank is low enough to demand action — the arc pulses.
    var alarming = false
    /// The big refuel dial labels its quartiles; the small HUD one doesn't.
    var showsQuartileLabels = true
    @State private var alarmPulse = false
    /// Reduce Motion (and photosensitivity) holds the alarm arc steady.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var levelColor: Color {
        switch FuelWarning.band(fraction: fraction) {
        case .green: return Theme.riskGreen
        case .yellow: return Theme.riskYellow
        case .red: return Theme.riskRed
        }
    }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let center = CGPoint(x: w / 2, y: geo.size.height - 10)
            let radius = min(w / 2 - 14, geo.size.height - 24)
            ZStack {
                // Arc E (left) → F (right).
                Circle()
                    .trim(from: 0.5, to: 1.0)
                    .stroke(Theme.fill(0.15), style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    .frame(width: radius * 2, height: radius * 2)
                    .position(center)
                Circle()
                    .trim(from: 0.5, to: 0.5 + fraction / 2)
                    .stroke(
                        levelColor.opacity(alarming && alarmPulse ? 0.25 : 0.75),
                        style: StrokeStyle(lineWidth: 10, lineCap: .round)
                    )
                    .frame(width: radius * 2, height: radius * 2)
                    .position(center)
                // Ticks + labels.
                ForEach(0..<5) { i in
                    let angle = Angle(degrees: 180 + Double(i) * 45)
                    let inner = point(center, radius - 12, angle)
                    let outer = point(center, radius + 2, angle)
                    Path { p in
                        p.move(to: inner)
                        p.addLine(to: outer)
                    }
                    .stroke(Color.secondary, lineWidth: 2)
                    // Quartile percent callouts belong on the big refuel
                    // dial, not the small HUD one — at instrument size they
                    // crowd the needle and read as clutter.
                    if showsQuartileLabels, i > 0, i < 4 {
                        Text("\(i * 25)%")
                            .scaledFont(size: 8, weight: .semibold)
                            .foregroundStyle(.secondary)
                            .position(point(center, radius + 14, angle))
                    }
                }
                Text("E").scaledFont(.caption, weight: .heavy).foregroundStyle(Theme.riskRed)
                    .position(point(center, radius + 16, Angle(degrees: 180)))
                Text("F").scaledFont(.caption, weight: .heavy).foregroundStyle(Theme.riskGreen)
                    .position(point(center, radius + 16, Angle(degrees: 360)))
                // The centrally rotating red needle. The offset puts the
                // needle's base at the bounds center (= the hub), so the
                // rotation must anchor at .center to pivot ON the hub —
                // fraction 0 lies exactly on E, 1 exactly on F. A .bottom
                // anchor pivots half a needle-length below the hub and
                // slides the needle off the dial toward the ends.
                Capsule()
                    .fill(Color.red)
                    .frame(width: 4, height: radius - 6)
                    .offset(y: -(radius - 6) / 2)
                    .rotationEffect(Angle(degrees: -90 + fraction * 180), anchor: .center)
                    .position(center)
                Circle().fill(Color.red).goldenFrame(width: 12, height: 12).position(center)
            }
            .onChange(of: alarming, initial: true) { _, on in
                // Pulse only while the tank actually demands action, and
                // stop cleanly when it doesn't (a forever-animation left
                // running costs a redraw every frame for nothing). Reduce
                // Motion keeps the arc at its full strength instead.
                if on, !reduceMotion {
                    withAnimation(
                        .easeInOut(duration: 0.6)
                            .repeatForever(autoreverses: true)
                    ) {
                        alarmPulse = true
                    }
                } else {
                    withAnimation(.default) { alarmPulse = false }
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0).onChanged { value in
                    let dx = value.location.x - center.x
                    let dy = center.y - value.location.y
                    // A finger drifting BELOW the baseline gets a negative
                    // angle near -pi, which `1 - angle/pi` maps to ~2 — the
                    // needle snapped from Empty to Full (and fed the refuel
                    // learning a reading at the wrong end of the scale).
                    // Clamp to the semicircle by the finger's SIDE instead.
                    let angle =
                        dy >= 0
                        ? atan2(dy, dx)  // 0 = right, π = left
                        : (dx >= 0 ? 0 : .pi)  // below baseline → nearest end
                    let f = 1 - angle / .pi
                    fraction = min(max(f, 0), 1)
                }
            )
        }
    }

    private func point(_ center: CGPoint, _ r: CGFloat, _ angle: Angle) -> CGPoint {
        CGPoint(
            x: center.x + r * cos(angle.radians),
            y: center.y + r * sin(angle.radians))
    }
}

/// Towing card: two horizontal scales (vehicle weight, towed weight) checked
/// live against the manufacturer's GVWR / tow capacity / GCWR — violations
/// show in steady red with what actually goes wrong. The card names those ratings in
/// plain words; the acronyms mean nothing to most drivers.
struct TowingCard: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.golden) private var golden
    @State private var cardWidth: CGFloat = 0

    var body: some View {
        let ratings = model.towingRatings
        let violations = model.towingViolations
        VStack(alignment: .leading, spacing: cardWidth >= 460 ? 6 : 8) {
            HStack {
                Label {
                    Text("Towing")
                } icon: {
                    TowingIcon(size: 14)
                }
                .scaledFont(size: 15, weight: .bold)
                Spacer()
                // Named even with the label hidden: VoiceOver reads it.
                Toggle("Towing", isOn: $model.towingActive)
                    .labelsHidden()
                    .toggleStyle(.switch)
                Button {
                    model.showTowingCard = false
                } label: {
                    CloseGlyph().foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            if model.towingActive {
                // The filters actually on — the driver can switch any off.
                Text(
                    RouteFilter.towingSummary(active: model.routeFilters)
                        + " Fuel prediction switched to the "
                        + "towing pattern (kept separate from your normal pattern)."
                )
                .scaledFont(cardWidth >= 460 ? .caption2 : .caption)
                .foregroundStyle(.secondary)
            }
            // Above the drive bar the card is wide: the two scales sit side
            // by side so it stays near the bar's height. Narrow: stacked.
            let scales = Group {
                weightScale(
                    vehicleLabel, value: $model.towVehicleWeightLbs,
                    range: model.vehicleWeightSliderFloor...model.vehicleWeightSliderTop,
                    most: model.towingVehicleMostLbs)
                weightScale(
                    String("Towing: \(model.towTrailerWeightLbs.fixed(0)) lb"),
                    value: $model.towTrailerWeightLbs, range: 0...model.trailerWeightSliderTop,
                    most: model.towingTrailerMostLbs)
            }
            if cardWidth >= 460 {
                HStack(alignment: .top, spacing: GoldenLive.gap(14)) { scales }
            } else {
                VStack(alignment: .leading, spacing: GoldenLive.gap(6)) { scales }
            }
            // Static ratings, steady red where exceeded. Never flashing
            // (owner, 2026-10-01): dragging a slider across a rating turned
            // the pulse on and off with every step.
            HStack(spacing: GoldenLive.gap(8)) {
                ratingBadge(
                    "Max loaded weight", ratings.gvwrLbs,
                    violated: violations.contains { if case .overGVWR = $0 { return true } else { return false } })
                ratingBadge(
                    "Max towing", ratings.towCapacityLbs,
                    violated: violations.contains {
                        if case .overTowCapacity = $0 { return true } else { return false }
                    })
                ratingBadge(
                    "Max vehicle + trailer", ratings.effectiveGCWR,
                    violated: violations.contains { if case .overGCWR = $0 { return true } else { return false } })
            }
            ForEach(Array(violations.enumerated()), id: \.offset) { _, v in
                VStack(alignment: .leading, spacing: 2) {
                    Text(v.title)
                        .scaledFont(size: 13, weight: .heavy)
                        .foregroundStyle(Theme.riskRed)
                    Text(v.consequences)
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if ratings.estimated {
                Text(
                    "Class-typical ESTIMATES — the manufacturer publishes no "
                        + "ratings for this vehicle. Verify against the door-jamb "
                        + "sticker and owner's manual before towing."
                )
                .scaledFont(.caption)
                .foregroundStyle(.secondary)
            } else if ratings.gvwrLbs == nil {
                Text("No ratings available — add a vehicle for towing checks.")
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .onGeometryChange(for: CGFloat.self) {
            $0.size.width
        } action: {
            if abs(cardWidth - $0) > 0.5 { cardWidth = $0 }
        }
        .floatingCard()
        .frame(maxWidth: golden.cardMax)
    }

    /// The vehicle scale starts at the weight with nothing loaded (the
    /// maker's figure, or a labelled estimate), not a flat 2,000 lb.
    private var vehicleLabel: String {
        let empty = model.vehicleEmptyWeight
        if model.towVehicleWeightLbs > empty.lbs {
            return "Vehicle: \(model.towVehicleWeightLbs.fixed(0)) lb"
        }
        return "Vehicle: \(empty.lbs.fixed(0)) lb empty" + (empty.published ? "" : " (estimate)")
    }

    private func weightScale(
        _ label: String, value: Binding<Double>, range: ClosedRange<Double>, most: Double?
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .scaledFont(.caption, weight: .semibold)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            LimitSlider(value: value, range: range, step: 100, most: most)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func ratingBadge(_ label: String, _ value: Double?, violated: Bool) -> some View {
        // Wide (above the drive bar): name and figure on one line, so the
        // card stays near the bar's height. Narrow: figure under the name.
        let layout =
            cardWidth >= 460
            ? AnyLayout(HStackLayout(spacing: GoldenLive.gap(6))) : AnyLayout(VStackLayout(spacing: 1))
        return layout {
            // Plain names are longer than the acronyms: they wrap onto a
            // second line inside an equal share of the row.
            Text(label).scaledFont(size: 9, weight: .bold).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Text(value.map { String("\($0.fixed(0)) lb") } ?? "—")
                .scaledFont(size: 13, weight: .heavy).monospacedDigit()
                .foregroundStyle(violated ? Theme.riskRed : .primary)
        }
        .frame(maxWidth: .infinity)
        .goldenPadding(.horizontal, 6)
        .goldenPadding(.vertical, 5)
        .background((violated ? Theme.riskRed.opacity(0.12) : Theme.fill(0.05)))
        .clipShape(RoundedRectangle(cornerRadius: GoldenLive.gap(8)))
    }
}

/// A small bridge: a flat deck on an arch, with the road running off both
/// ends. Drawn, because the system symbols have no bridge.
struct BridgeGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let deck = rect.minY + rect.height * 0.38
        p.move(to: CGPoint(x: rect.minX, y: deck))
        p.addLine(to: CGPoint(x: rect.maxX, y: deck))
        let foot = rect.maxY - rect.height * 0.1
        let inset = rect.width * 0.14
        p.move(to: CGPoint(x: rect.minX + inset, y: foot))
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX - inset, y: foot),
            control: CGPoint(x: rect.midX, y: deck - rect.height * 0.28))
        p.move(to: CGPoint(x: rect.minX + inset, y: deck))
        p.addLine(to: CGPoint(x: rect.minX + inset, y: foot))
        p.move(to: CGPoint(x: rect.maxX - inset, y: deck))
        p.addLine(to: CGPoint(x: rect.maxX - inset, y: foot))
        return p
    }
}

/// A slider with an upright red line where the value passes a rating: the
/// most this scale may read, given the other scale. The line moves as the
/// other scale moves.
struct LimitSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    /// Where the line goes; nil draws none.
    let most: Double?

    /// The thumb's centre stops half a thumb short of each end of the track.
    #if os(macOS)
        private static let thumbInset: CGFloat = 10
    #else
        private static let thumbInset: CGFloat = 14
    #endif

    var body: some View {
        Slider(value: $value, in: range, step: step)
            .overlay {
                if let most {
                    GeometryReader { geo in
                        let span = range.upperBound - range.lowerBound
                        let share = span > 0 ? min(max((most - range.lowerBound) / span, 0), 1) : 0
                        let x = Self.thumbInset + share * max(geo.size.width - 2 * Self.thumbInset, 0)
                        Rectangle()
                            .fill(Theme.riskRed)
                            .frame(width: 2.5, height: geo.size.height + 4)
                            .position(x: x, y: geo.size.height / 2)
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
    }
}

/// Preview gallery: every alert/notification with sample data, plus the
/// live red-alert demo trigger (Settings → Preview alerts & notifications).
struct DemoAlertsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    private var sampleAmber: AppModel.ImminentWarning {
        let headline = "AMBER Alert: suspect vehicle is a red Toyota pickup truck"
        let detail =
            "The child is a 7-year-old girl wearing a blue jacket. "
            + "If seen, call 911 — do not approach."
        return AppModel.ImminentWarning(
            alertID: "gallery-amber", event: "Child Abduction Emergency",
            headline: headline, detail: detail,
            sourceURL: URL(string: "https://www.missingkids.org/amber"),
            action: .lookout, etaSeconds: 300,
            vehicleEntity: AlertEntityParser.vehicle(in: headline + " " + detail),
            personEntity: AlertEntityParser.person(in: detail))
    }

    private var sampleStorm: AppModel.ImminentWarning {
        AppModel.ImminentWarning(
            alertID: "gallery-storm", event: "Severe Thunderstorm Warning",
            headline: "Quarter-size hail and 60 mph gusts through 5:30 PM",
            detail: "Radar-indicated severe thunderstorm moving east at 35 mph.",
            sourceURL: URL(string: "https://www.weather.gov"),
            action: .restArea, etaSeconds: 420)
    }

    var body: some View {
        ScrollViewReader { scroller in
            ScrollView {
                VStack(alignment: .leading, spacing: GoldenLive.gap(14)) {
                    HStack {
                        Text("Alert & notification gallery")
                            .scaledFont(size: 17, weight: .bold)
                        Spacer()
                        Button("Done") { dismiss() }
                            .buttonStyle(.plain)
                            .foregroundStyle(.blue)
                    }
                    Text(
                        "Made-up examples — just what each warning looks like "
                            + "on the road."
                    )
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)

                    Text("Red emergency alert (stays until you close it)")
                        .scaledFont(.caption, weight: .bold)
                    ImminentBannerView(
                        warning: sampleAmber, isCompact: true,
                        onDismiss: {}, onShelterDelay: {}, onFindRest: nil)
                    Text("Storm passing soon — offers a rest stop to wait it out")
                        .scaledFont(.caption, weight: .bold)
                    ImminentBannerView(
                        warning: sampleStorm, isCompact: true,
                        onDismiss: {}, onShelterDelay: nil, onFindRest: {})
                    Text("Towing card (your own numbers — look only here)")
                        .id("cards")
                        .scaledFont(.caption, weight: .bold)
                    // Locked: the live card's switch and sliders ARE the towing
                    // settings. Touching the preview turned towing on or off
                    // for real, route filters and all, and it stayed that way.
                    TowingCard()
                        .disabled(true)

                    Button {
                        dismiss()
                        model.showSettings = false
                        let center =
                            model.location.coordinate
                            ?? .init(latitude: 43.0731, longitude: -89.4012)
                        model.demoRedAlert(near: center)
                    } label: {
                        Label(
                            "Show a practice red alert on the map",
                            systemImage: "exclamationmark.octagon.fill"
                        )
                        .scaledFont(size: 14, weight: .heavy)
                        .goldenFrame(maxWidth: .infinity, minHeight: Theme.tapMinimum)
                        .background(Theme.riskRed)
                        .foregroundStyle(.white)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .goldenPadding(20)
            }
            .onAppear {
                if ProcessInfo.processInfo.environment["FLOWS_DEMO_SECTION"] == "cards" {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                        scroller.scrollTo("cards", anchor: .top)
                    }
                }
            }
        }
        // macOS panel sizing only — an iPhone sheet is narrower than 460 pt
        // and the floor pushed the gallery's edge off-screen in portrait.
        #if os(macOS)
            .goldenFrame(minWidth: 460, minHeight: 560)
        #endif
    }
}

/// Review stars (yellow → shimmering gold as the count climbs) and cost "$"
/// (dark → light green with tier). Tier semantics are income-anchored — see
/// RatingsAndCost. Only renders what a public source actually supplied.
struct StarsAndBucks: View {
    let stars: Double?
    let costTier: Int?
    /// GPS-selected cost country (currency label + income anchoring).
    var currency: String = "US$"
    /// The rating's business page. Yelp's terms require their rating to
    /// link to it; tapping the stars opens it.
    var url: URL? = nil
    /// Whoever supplied these stars or $ (`RatingsProvider.credit`); nil
    /// when nothing here came from a provider.
    var credit: String? = nil
    @Environment(\.openURL) private var openURL
    @State private var shimmerPhase: CGFloat = -1

    var body: some View {
        HStack(spacing: GoldenLive.gap(8)) {
            if let stars {
                let c = RatingsAndCost.starColor(stars: stars)
                let starColor = Color(red: c.r, green: c.g, blue: c.b)
                let starRow = HStack(spacing: 1) {
                    ForEach(0..<5) { i in
                        Image(
                            systemName: Double(i) < stars.rounded(.down)
                                ? "star.fill"
                                : (Double(i) < stars ? "star.leadinghalf.filled" : "star")
                        )
                        .scaledFont(size: 11)
                        .foregroundStyle(starColor)
                    }
                    // One line at its own width: squeezed, "4.4" broke into
                    // "4." over "4" (seen in the Hotels list on the phone).
                    Text(String(stars.fixed(1)))
                        .scaledFont(.caption2, weight: .bold)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize()
                        .goldenPadding(.leading, 2)
                }
                starRow
                    // Gold shimmer: intensity rises with the star count. It is
                    // cut to the stars' own shape, so only the stars glint: on a
                    // light card the bare band showed as a white box.
                    .overlay {
                        if stars >= 4 {
                            Color.clear.overlay {
                                LinearGradient(
                                    colors: [.clear, .white.opacity(0.9), .clear],
                                    startPoint: .leading, endPoint: .trailing
                                )
                                .goldenFrame(width: 30)
                                .offset(x: shimmerPhase * 90)
                            }
                            .mask { starRow }
                            .blendMode(.plusLighter)
                            .allowsHitTesting(false)
                            .onAppear {
                                withAnimation(
                                    .linear(duration: 1.6)
                                        .repeatForever(autoreverses: false)
                                ) {
                                    shimmerPhase = 1
                                }
                            }
                        }
                    }
                    .clipped()
                    .onTapGesture { if let url { openURL(url) } }
            }
            if let tier = costTier {
                let c = RatingsAndCost.dollarColor(tier: tier)
                let dollarColor = Color(red: c.r, green: c.g, blue: c.b)
                HStack(spacing: 0) {
                    ForEach(0..<5) { i in
                        Text("$")
                            .scaledFont(size: 11, weight: .heavy)
                            .foregroundStyle(i < tier ? dollarColor : Theme.fill(0.15))
                    }
                    Text(" \(currency)")
                        .scaledFont(size: 8, weight: .semibold)
                        .foregroundStyle(.secondary)
                }
                .help(
                    "$ = affordable on that country's minimum-wage dining "
                        + "budget; $$$$$ = top 1–3% income territory. Anchors "
                        + "switch by GPS: US (USD/BLS), Canada (CAD/StatCan), "
                        + "Mexico (MXN/CONASAMI-ENIGH).")
            }
            // Credit travels with the content. Google's Places terms require
            // their data to be attributed wherever it is shown, and FLOWS
            // shows it over an Apple map — there is no provider chrome to
            // carry it, so it goes here, beside the stars it describes.
            if stars != nil || costTier != nil, let credit {
                Text(credit)
                    .scaledFont(size: 8, weight: .medium)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

#if os(iOS)
    import ContactsUI

    /// The sanctioned iOS path to "pull the emergency contact from the phone":
    /// Medical ID is never app-readable, but the Contacts picker needs no
    /// permission and hands over exactly one chosen card.
    struct ContactPicker: UIViewControllerRepresentable {
        var onAddress: (String) -> Void
        var onPick: (String, String) -> Void

        /// `onAddress` gets the card's first postal address on one line
        /// (empty when the card has none), before `onPick`.
        init(
            onAddress: @escaping (String) -> Void = { _ in },
            onPick: @escaping (String, String) -> Void
        ) {
            self.onAddress = onAddress
            self.onPick = onPick
        }

        func makeUIViewController(context: Context) -> CNContactPickerViewController {
            let picker = CNContactPickerViewController()
            picker.delegate = context.coordinator
            return picker
        }

        func updateUIViewController(_ vc: CNContactPickerViewController, context: Context) {}

        func makeCoordinator() -> Coordinator {
            Coordinator(onAddress: onAddress, onPick: onPick)
        }

        final class Coordinator: NSObject, CNContactPickerDelegate {
            let onAddress: (String) -> Void
            let onPick: (String, String) -> Void
            init(
                onAddress: @escaping (String) -> Void,
                onPick: @escaping (String, String) -> Void
            ) {
                self.onAddress = onAddress
                self.onPick = onPick
            }

            func contactPicker(
                _ picker: CNContactPickerViewController,
                didSelect contact: CNContact
            ) {
                let name = [contact.givenName, contact.familyName]
                    .filter { !$0.isEmpty }.joined(separator: " ")
                let phone = contact.phoneNumbers.first?.value.stringValue ?? ""
                let address =
                    contact.postalAddresses.first.map {
                        CNPostalAddressFormatter.string(from: $0.value, style: .mailingAddress)
                            .split(whereSeparator: \.isNewline).joined(separator: ", ")
                    } ?? ""
                onAddress(address)
                onPick(name, phone)
            }
        }
    }
#endif

/// A park bench, drawn — SF Symbols ships no bench glyph, and the rest-area
/// button deserves the real thing.
struct BenchIcon: View {
    var size: CGFloat = 16

    var body: some View {
        Canvas { ctx, canvasSize in
            let w = canvasSize.width
            let h = canvasSize.height
            var p = Path()
            // Backrest slats.
            p.addRoundedRect(
                in: CGRect(
                    x: w * 0.08, y: h * 0.10,
                    width: w * 0.84, height: h * 0.12),
                cornerSize: CGSize(width: 1, height: 1))
            p.addRoundedRect(
                in: CGRect(
                    x: w * 0.08, y: h * 0.28,
                    width: w * 0.84, height: h * 0.12),
                cornerSize: CGSize(width: 1, height: 1))
            // Seat.
            p.addRoundedRect(
                in: CGRect(
                    x: w * 0.04, y: h * 0.52,
                    width: w * 0.92, height: h * 0.14),
                cornerSize: CGSize(width: 1, height: 1))
            // Legs.
            p.addRect(CGRect(x: w * 0.14, y: h * 0.66, width: w * 0.10, height: h * 0.30))
            p.addRect(CGRect(x: w * 0.76, y: h * 0.66, width: w * 0.10, height: h * 0.30))
            ctx.fill(p, with: .style(.primary))
        }
        .frame(width: size, height: size)
    }
}

/// Zoom back to the vehicle: a car under a magnifying glass.
struct VehicleZoomIcon: View {
    var size: CGFloat = 22
    /// The driver's own vehicle picture (a bus shows a bus), seen side on.
    var symbol: String = "car.fill"

    var body: some View {
        ZStack(alignment: .topTrailing) {
            if VehicleArt.isCustom(symbol) {
                // The hand-drawn truck, as on the map, not the old symbol.
                VehicleArtCanvas(name: symbol, tint: .primary, lean: 0)
                    .frame(width: size * 1.15, height: size * 0.9, alignment: .bottomLeading)
                    .frame(width: size * 1.3, height: size * 1.1, alignment: .bottomLeading)
            } else {
                Image(systemName: symbol)
                    .resizable()
                    .scaledToFit()
                    .fontWeight(.semibold)
                    .frame(width: size * 1.15, height: size * 0.9, alignment: .bottomLeading)
                    .frame(width: size * 1.3, height: size * 1.1, alignment: .bottomLeading)
            }
            Image(systemName: "magnifyingglass")
                .font(.system(size: size * 0.62, weight: .heavy))
                .goldenPadding(1)
                .background(Circle().fill(.background.opacity(0.85)))
                .offset(x: size * 0.12, y: -size * 0.12)
        }
        .accessibilityHidden(true)
    }
}

/// Towing: a pickup pulling an enclosed box trailer on one axle — the kind
/// rented for a move — drawn because SF Symbols ships no trailer.
struct TowingIcon: View {
    var size: CGFloat = 16

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            Image(systemName: "truck.pickup.side.fill")
                .font(.system(size: size, weight: .semibold))
            Canvas { ctx, canvas in
                let w = canvas.width
                let h = canvas.height
                // The tongue, from the truck's hitch to the box.
                var tongue = Path()
                tongue.move(to: CGPoint(x: 0, y: h * 0.72))
                tongue.addLine(to: CGPoint(x: w * 0.22, y: h * 0.72))
                ctx.stroke(tongue, with: .style(.primary), lineWidth: max(h * 0.08, 1))
                // The box, and the wheel under it.
                let box = CGRect(x: w * 0.2, y: h * 0.08, width: w * 0.78, height: h * 0.66)
                ctx.fill(Path(roundedRect: box, cornerRadius: h * 0.08), with: .style(.primary))
                let r = h * 0.17
                ctx.fill(
                    Path(ellipseIn: CGRect(x: w * 0.55 - r, y: h - 2 * r, width: 2 * r, height: 2 * r)),
                    with: .style(.primary))
            }
            .frame(width: size * 0.95, height: size * 0.9)
        }
        .accessibilityHidden(true)
    }
}

/// A U-turn lane's arrow: up its lane, round over the top, and back down
/// on the left (or the right) — drawn, so its side is never in doubt.
struct UTurnArrow: Shape {
    let left: Bool

    func path(in r: CGRect) -> Path {
        var p = Path()
        let w = r.width
        let h = r.height
        let up = left ? r.minX + w * 0.76 : r.minX + w * 0.24
        let down = left ? r.minX + w * 0.24 : r.minX + w * 0.76
        let radius = abs(up - down) / 2
        let crown = r.minY + h * 0.12 + radius
        p.move(to: CGPoint(x: up, y: r.maxY))
        p.addLine(to: CGPoint(x: up, y: crown))
        // Over the top: visually anticlockwise for a left U-turn (SwiftUI's
        // flipped y turns `clockwise: true` into that), clockwise for a right.
        p.addArc(
            center: CGPoint(x: (up + down) / 2, y: crown), radius: radius,
            startAngle: .degrees(left ? 0 : 180), endAngle: .degrees(left ? 180 : 0),
            clockwise: left)
        p.addLine(to: CGPoint(x: down, y: r.maxY - h * 0.1))
        // The arrowhead, pointing back down the road.
        p.move(to: CGPoint(x: down - w * 0.2, y: r.maxY - h * 0.3))
        p.addLine(to: CGPoint(x: down, y: r.maxY - h * 0.08))
        p.addLine(to: CGPoint(x: down + w * 0.2, y: r.maxY - h * 0.3))
        return p
    }
}

/// One lane's arrow in the lane box: the movement its lane serves, green
/// when it is a lane to be in.
struct LaneArrowGlyph: View {
    let arrow: LaneBox.Arrow
    let size: CGFloat
    /// The "start moving over" phase: the lit arrow's green rises and falls
    /// in a slow wave (owner, 2026-11-17). When the phase ends the wave runs
    /// on until it equals the solid green, then holds there.
    var moving = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The wave is running: set when the phase starts, cleared only once the
    /// wave has run on to the solid green.
    @State private var waving = false
    @State private var settleAt: Double?

    var body: some View {
        Group {
            if arrow.lit, !reduceMotion, moving || waving {
                TimelineView(.animation(minimumInterval: 1.0 / 20)) { context in
                    let now = context.date.timeIntervalSinceReferenceDate
                    glyph(
                        lit: Self.green(
                            level: LanePulse.drawnLevel(
                                at: now, moving: moving || settleAt == nil, settleAt: settleAt)))
                }
            } else {
                glyph(lit: Theme.riskGreen)
            }
        }
        .onAppear { if moving { waving = true } }
        .onChange(of: moving) { _, isMoving in
            guard !isMoving else {
                waving = true
                settleAt = nil
                return
            }
            let now = Date().timeIntervalSinceReferenceDate
            let end = LanePulse.settleTime(after: now)
            settleAt = end
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(max(end - now, 0) + 0.05))
                if settleAt == end {
                    settleAt = nil
                    waving = false
                }
            }
        }
    }

    /// The wave's green: the solid green at 0, toward white above it and
    /// toward black below it.
    private static func green(level: Double) -> Color {
        let t = min(max(level, -1), 1)
        let (r, g, b) = (0x2e / 255.0, 0xcc / 255.0, 0x71 / 255.0)
        let toward = t >= 0 ? 1.0 : 0.0
        let share = abs(t) * (t >= 0 ? 0.55 : 0.5)
        return Color(
            red: r + (toward - r) * share, green: g + (toward - g) * share, blue: b + (toward - b) * share)
    }

    private func glyph(lit: Color) -> some View {
        Group {
            if arrow.turn == .reverse {
                UTurnArrow(left: arrow.uTurnLeft)
                    .stroke(
                        style: StrokeStyle(
                            lineWidth: max(size * 0.13, 2),
                            lineCap: .round, lineJoin: .round)
                    )
                    .frame(width: size * 0.75, height: size)
            } else {
                Image(systemName: arrow.turn.symbol)
                    .font(.system(size: size, weight: .bold))
            }
        }
        .foregroundStyle(arrow.lit ? lit : Color.white.opacity(0.32))
    }
}
