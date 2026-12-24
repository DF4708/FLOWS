// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import CoreLocation
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

#if os(iOS)
    import MessageUI
#endif

/// Turns the chosen road into what is printed and shared (P4).
enum PlanSharing {
    /// The route the printer menu acts on: the highlighted one, else none.
    @MainActor
    static func chosen(_ model: AppModel) -> PlannedRoute? {
        guard let id = model.highlightedRouteID else { return nil }
        return model.routeChoices.first { $0.id == id }
    }

    @MainActor
    static func sheet(_ route: PlannedRoute, model: AppModel) -> TripPlanSheet {
        // Every stop added to the trip, in road order with its own mile and
        // its own picture, then where the trip ends.
        var stops = model.plannedStops.sorted { $0.milesAlong < $1.milesAlong }.map {
            TripPlanSheet.Stop(
                name: BrandMark.displayName($0.name), miles: max(0, $0.milesAlong),
                symbol: $0.symbol)
        }
        stops.append(
            .init(
                name: route.destinationName, miles: route.distanceMeters / 1609.344,
                symbol: "flag.checkered"))
        return TripPlanSheet(
            routeName: "\(route.sourceName) to \(route.destinationName)",
            dateText: Date().formatted(date: .complete, time: .omitted),
            distanceText: TripReadouts.plannerMilesText(route.distanceMeters),
            timeText: TripReadouts.clockText(seconds: route.eta, days: false),
            stops: stops, steps: route.printableSteps)
    }

    /// The share link for the road: where it starts and ends and the one
    /// number that picks it from the list.
    @MainActor
    static func link(_ route: PlannedRoute, model: AppModel) -> URL? {
        let line = route.fullPolyline
        guard line.pointCount >= 2 else { return nil }
        let coordinates = line.coordinateList
        guard let first = coordinates.first, let last = coordinates.last else { return nil }
        var plan = SharedPlan(
            start: .init(
                latitude: first.latitude, longitude: first.longitude, name: route.sourceName),
            end: .init(
                latitude: last.latitude, longitude: last.longitude, name: route.destinationName))
        plan.avoidHighways = model.routeFilters.contains(.noHighways)
        plan.routeIndex = model.routeChoices.firstIndex { $0.id == route.id }
        return TripShareLink.encode(plan)
    }
}

/// A PDF a person can save.
struct PDFFileDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.pdf] }
    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// The printer button (P4): Print directions, Email plan, Save PDF and
/// Share link. It waits, greyed, until a route is chosen.
struct PrinterMenuButton: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.golden) private var golden
    @State private var exporting = false
    @State private var exportDocument = PDFFileDocument(data: Data())
    @State private var mailData: Data?
    @State private var notice: String?

    var body: some View {
        let route = PlanSharing.chosen(model)
        Menu {
            Button {
                if let route { print(route) }
            } label: {
                Label("Print directions", systemImage: "printer")
            }
            Button {
                if let route { email(route) }
            } label: {
                Label("Email plan", systemImage: "envelope")
            }
            Button {
                if let route {
                    exportDocument = PDFFileDocument(data: pdf(route))
                    exporting = true
                }
            } label: {
                Label("Save PDF", systemImage: "square.and.arrow.down")
            }
            if let route, let url = PlanSharing.link(route, model: model) {
                ShareLink(item: url) {
                    Label("Share link", systemImage: "link")
                }
            } else {
                Button {
                } label: {
                    Label("Share link", systemImage: "link")
                }
                .disabled(true)
            }
        } label: {
            Image(systemName: "printer.fill")
                .font(.system(size: golden.iconSmall * 0.46, weight: .semibold))
                .frame(width: golden.iconSmall, height: golden.iconSmall)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .opacity(route == nil ? 0.35 : 1)
        .disabled(route == nil)
        .accessibilityLabel("Print or share the plan")
        .fileExporter(
            isPresented: $exporting, document: exportDocument, contentType: .pdf,
            defaultFilename: "FLOWS trip"
        ) { _ in }
        #if os(iOS)
            .sheet(
                isPresented: Binding(get: { mailData != nil }, set: { if !$0 { mailData = nil } })
            ) {
                if let mailData { MailSheet(pdf: mailData) }
            }
        #endif
        .alert(
            notice ?? "", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })
        ) {
            Button("OK", role: .cancel) {}
        }
    }

    private func pdf(_ route: PlannedRoute) -> Data {
        TripPDF.makeData(PlanSharing.sheet(route, model: model))
    }

    // MARK: - Print

    private func print(_ route: PlannedRoute) {
        let data = pdf(route)
        #if os(iOS)
            let controller = UIPrintInteractionController.shared
            let info = UIPrintInfo(dictionary: nil)
            info.outputType = .general
            info.jobName = "FLOWS trip"
            controller.printInfo = info
            controller.printingItem = data
            controller.present(animated: true)
        #else
            guard let document = PDFDocument(data: data),
                let operation = document.printOperation(
                    for: NSPrintInfo.shared, scalingMode: .pageScaleToFit, autoRotate: true)
            else { return }
            operation.run()
        #endif
    }

    // MARK: - Email

    private func email(_ route: PlannedRoute) {
        let data = pdf(route)
        #if os(iOS)
            if MFMailComposeViewController.canSendMail() {
                mailData = data
            } else {
                notice = "No mail set up on this device"
            }
        #else
            guard let service = NSSharingService(named: .composeEmail) else {
                notice = "No mail set up on this device"
                return
            }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("FLOWS trip.pdf")
            do {
                try data.write(to: url)
            } catch {
                notice = "The plan could not be saved to send."
                return
            }
            service.subject = "My FLOWS trip"
            service.perform(withItems: [url])
        #endif
    }
}

#if os(iOS)
    /// The mail window with the plan attached.
    struct MailSheet: UIViewControllerRepresentable {
        let pdf: Data
        @Environment(\.dismiss) private var dismiss

        func makeUIViewController(context: Context) -> MFMailComposeViewController {
            let controller = MFMailComposeViewController()
            controller.setSubject("My FLOWS trip")
            controller.addAttachmentData(pdf, mimeType: "application/pdf", fileName: "FLOWS trip.pdf")
            controller.mailComposeDelegate = context.coordinator
            return controller
        }

        func updateUIViewController(_ controller: MFMailComposeViewController, context: Context) {}

        func makeCoordinator() -> Coordinator { Coordinator(dismiss: { dismiss() }) }

        final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
            let dismiss: () -> Void
            init(dismiss: @escaping () -> Void) { self.dismiss = dismiss }
            func mailComposeController(
                _ controller: MFMailComposeViewController,
                didFinishWith result: MFMailComposeResult, error: Error?
            ) {
                dismiss()
            }
        }
    }
#endif
