// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import PDFKit
import SwiftUI

/// What a printed trip plan says (P4): the road's name, the day, the totals,
/// the stops and the steps in MapKit's own words.
struct TripPlanSheet: Equatable {
    var title = "FLOWS trip plan"
    var routeName: String
    var dateText: String
    var distanceText: String
    var timeText: String
    /// Every stop in road order; the last one is where the trip ends.
    var stops: [Stop]
    var steps: [PrintStep]

    struct Stop: Equatable {
        let name: String
        let miles: Double
        var symbol = "mappin"
    }

    /// The stops the first page lists: all of a short trip, and of a long
    /// one the first ones and the end, so the steps still start on page one.
    var shownStops: [Stop] {
        guard stops.count > TripPDF.stopsListed, let last = stops.last else { return stops }
        return Array(stops.prefix(TripPDF.stopsListed - 1)) + [last]
    }
}

enum TripPDF {
    /// Letter in the US, Canada and Mexico, A4 everywhere else.
    static func pageSize(region: String?) -> CGSize {
        switch region {
        case "US", "CA", "MX": CGSize(width: 612, height: 792)
        default: CGSize(width: 595, height: 842)
        }
    }

    static let margin: CGFloat = 54
    static let stepsPerPageLimit = 40
    static let footerHeight: CGFloat = 24
    static let stopRowHeight: CGFloat = 18
    static let stopsListed = 12

    /// How tall the first page's top is: the name band, the road, the day,
    /// the three boxes, a row per listed stop and the column names.
    static func headerHeight(stops: Int) -> CGFloat {
        let rows = min(stops, stopsListed) + (stops > stopsListed ? 1 : 0)
        return 190 + CGFloat(rows) * stopRowHeight
    }

    /// How tall one step is: a line of 11 pt text is about 14 pt, and about
    /// 70 letters fit on a line at this width.
    static func stepHeight(_ step: PrintStep, width: CGFloat) -> CGFloat {
        let perLine = max(20, Int(width / 6.4) - 10)
        let lines = max(1, (step.text.count + perLine - 1) / perLine)
        return CGFloat(lines) * 14 + 6
    }

    /// Cuts the steps into pages by height: the first page has the header,
    /// no page holds more than 40 steps, and every page holds at least one.
    static func paginate(
        stepHeights: [CGFloat], pageHeight: CGFloat, firstPageReserve: CGFloat
    ) -> [Range<Int>] {
        guard !stepHeights.isEmpty else { return [0..<0] }
        let usable = pageHeight - margin * 2 - footerHeight
        var pages: [Range<Int>] = []
        var start = 0
        var room = usable - firstPageReserve
        var index = 0
        while index < stepHeights.count {
            let h = stepHeights[index]
            let full = index - start >= stepsPerPageLimit
            if (h > room || full) && index > start {
                pages.append(start..<index)
                start = index
                room = usable
            }
            room -= h
            index += 1
        }
        pages.append(start..<stepHeights.count)
        return pages
    }

    /// The sheet's pages as one PDF.
    @MainActor
    static func makeData(_ sheet: TripPlanSheet, region: String? = Locale.current.region?.identifier) -> Data {
        let size = pageSize(region: region)
        let width = size.width - margin * 2
        let heights = sheet.steps.map { stepHeight($0, width: width) }
        let pages = paginate(
            stepHeights: heights, pageHeight: size.height,
            firstPageReserve: headerHeight(stops: sheet.stops.count))
        let views = pages.enumerated().map { number, range in
            TripPDFPage(
                sheet: sheet, range: range, number: number + 1, count: pages.count, size: size)
        }
        return render(views, size: size)
    }

    #if os(iOS)
        @MainActor
        private static func render(_ views: [TripPDFPage], size: CGSize) -> Data {
            let renderer = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: size))
            return renderer.pdfData { context in
                for view in views {
                    context.beginPage()
                    let image = ImageRenderer(content: view)
                    image.proposedSize = ProposedViewSize(size)
                    image.render { _, draw in
                        let cg = context.cgContext
                        cg.saveGState()
                        // SwiftUI draws from the top; the PDF page starts at the bottom.
                        cg.translateBy(x: 0, y: size.height)
                        cg.scaleBy(x: 1, y: -1)
                        draw(cg)
                        cg.restoreGState()
                    }
                }
            }
        }
    #else
        @MainActor
        private static func render(_ views: [TripPDFPage], size: CGSize) -> Data {
            let document = PDFDocument()
            for view in views {
                let host = NSHostingView(rootView: view)
                host.frame = NSRect(origin: .zero, size: size)
                let data = host.dataWithPDF(inside: host.bounds)
                if let page = PDFDocument(data: data)?.page(at: 0) {
                    document.insert(page, at: document.pageCount)
                }
            }
            return document.dataRepresentation() ?? Data()
        }
    #endif
}

/// One printed page (owner, 2026-11-16: a better looking sheet). Ink on
/// white with one dark blue, so it prints the same on any printer: a name
/// band, the trip in three boxes, the stops on a line, then the steps in
/// pale and white bands with the miles down the right edge.
struct TripPDFPage: View {
    let sheet: TripPlanSheet
    let range: Range<Int>
    let number: Int
    let count: Int
    let size: CGSize

    private static let ink = Color(red: 0.07, green: 0.10, blue: 0.16)
    private static let blue = Color(red: 0.08, green: 0.25, blue: 0.47)
    private static let soft = Color(red: 0.42, green: 0.46, blue: 0.52)
    private static let band = Color(red: 0.95, green: 0.96, blue: 0.98)
    private static let line = Color(red: 0.82, green: 0.85, blue: 0.89)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if number == 1 { header }
            ForEach(Array(range), id: \.self) { index in
                let step = sheet.steps[index]
                HStack(alignment: .top, spacing: 8) {
                    Text("\(index + 1)")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Self.blue)
                        .frame(width: 24, height: 14, alignment: .trailing)
                    Text(step.text)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(Self.milesText(step.miles))
                        .fontWeight(.semibold)
                        .monospacedDigit()
                        .frame(width: 56, alignment: .trailing)
                }
                .font(.system(size: 11))
                .padding(.vertical, 3)
                .padding(.trailing, 6)
                .background(index.isMultiple(of: 2) ? Self.band : Color.white)
            }
            Spacer(minLength: 0)
            footer
        }
        .foregroundStyle(Self.ink)
        .padding(TripPDF.margin)
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .background(Color.white)
        .environment(\.colorScheme, .light)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("FLOWS").font(.system(size: 20, weight: .heavy)).kerning(2)
                Spacer()
                Text("Trip plan").font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(Self.blue)

            Text(sheet.routeName)
                .font(.system(size: 16, weight: .bold))
                .lineLimit(2)
                .frame(maxWidth: .infinity, minHeight: 40, maxHeight: 40, alignment: .bottomLeading)
            Text(sheet.dateText)
                .font(.system(size: 10))
                .foregroundStyle(Self.soft)
                .frame(height: 16, alignment: .bottomLeading)

            HStack(spacing: 8) {
                fact("Distance", sheet.distanceText)
                fact("Drive time", sheet.timeText)
                fact("Stops", "\(max(0, sheet.stops.count - 1))")
            }
            .frame(height: 44)
            .padding(.top, 10)

            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(sheet.shownStops.enumerated()), id: \.offset) { index, stop in
                    HStack(spacing: 8) {
                        Image(systemName: stop.symbol)
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(Self.blue)
                            .frame(width: 24, alignment: .center)
                        Text(stop.name)
                            .fontWeight(index == sheet.shownStops.count - 1 ? .bold : .regular)
                            .lineLimit(1)
                        Spacer()
                        Text(Self.milesText(stop.miles)).fontWeight(.semibold).monospacedDigit()
                    }
                    .font(.system(size: 11))
                    .padding(.trailing, 6)
                    .frame(height: TripPDF.stopRowHeight)
                }
                if sheet.stops.count > sheet.shownStops.count {
                    Text("and \(sheet.stops.count - sheet.shownStops.count) more stops")
                        .font(.system(size: 10))
                        .foregroundStyle(Self.soft)
                        .padding(.leading, 32)
                        .frame(height: TripPDF.stopRowHeight)
                }
            }
            .padding(.top, 10)

            HStack(spacing: 8) {
                // "Step" does not fit the number column and broke in two.
                Text("#").frame(width: 24, alignment: .trailing)
                Text("What to do").frame(maxWidth: .infinity, alignment: .leading)
                Text("Miles").frame(width: 56, alignment: .trailing)
            }
            .font(.system(size: 9, weight: .bold))
            .textCase(.uppercase)
            .foregroundStyle(Self.soft)
            .padding(.trailing, 6)
            .frame(height: 22, alignment: .bottom)
            Rectangle().fill(Self.blue).frame(height: 1.5).padding(.top, 3)
        }
        .frame(height: TripPDF.headerHeight(stops: sheet.stops.count), alignment: .topLeading)
    }

    private func fact(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 8, weight: .bold))
                .textCase(.uppercase)
                .foregroundStyle(Self.soft)
            Text(value).font(.system(size: 15, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6)
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Self.band)
        .overlay(alignment: .leading) { Rectangle().fill(Self.blue).frame(width: 2.5) }
    }

    private var footer: some View {
        VStack(spacing: 5) {
            Rectangle().fill(Self.line).frame(height: 0.75)
            HStack {
                Text(sheet.routeName).lineLimit(1)
                Spacer()
                Text("Page \(number) of \(count)").monospacedDigit()
            }
            .font(.system(size: 9))
            .foregroundStyle(Self.soft)
        }
        .frame(height: TripPDF.footerHeight, alignment: .bottom)
    }

    private static func milesText(_ miles: Double) -> String {
        miles < 0.1 ? "0 mi" : "\(miles.fixed(1)) mi"
    }
}
