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
    var totalsText: String
    var stops: [Stop]
    var steps: [PrintStep]

    struct Stop: Equatable {
        let name: String
        let miles: Double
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
    static let headerHeight: CGFloat = 150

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
        stepHeights: [CGFloat], pageHeight: CGFloat, firstPageReserve: CGFloat = headerHeight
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
        let pages = paginate(stepHeights: heights, pageHeight: size.height)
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

/// One printed page.
struct TripPDFPage: View {
    let sheet: TripPlanSheet
    let range: Range<Int>
    let number: Int
    let count: Int
    let size: CGSize

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if number == 1 { header }
            ForEach(Array(range), id: \.self) { index in
                let step = sheet.steps[index]
                HStack(alignment: .top, spacing: 8) {
                    Text("\(index + 1).")
                        .frame(width: 28, alignment: .trailing)
                    Text(step.text)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(Self.milesText(step.miles))
                        .fontWeight(.bold)
                        .frame(width: 56, alignment: .trailing)
                }
                .font(.system(size: 11))
                .padding(.vertical, 3)
            }
            Spacer(minLength: 0)
            Text("Page \(number) of \(count)")
                .font(.system(size: 9))
                .frame(maxWidth: .infinity, alignment: .center)
        }
        .foregroundStyle(.black)
        .padding(TripPDF.margin)
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .background(Color.white)
        .environment(\.colorScheme, .light)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(sheet.title).font(.system(size: 22, weight: .bold))
            Text(sheet.routeName).font(.system(size: 13, weight: .semibold))
            Text(sheet.dateText).font(.system(size: 11))
            Text(sheet.totalsText).font(.system(size: 11))
            ForEach(Array(sheet.stops.enumerated()), id: \.offset) { _, stop in
                HStack {
                    Text(stop.name)
                    Spacer()
                    Text(Self.milesText(stop.miles)).fontWeight(.bold)
                }
                .font(.system(size: 11))
            }
            Spacer().frame(height: 8)
        }
        .frame(height: TripPDF.headerHeight, alignment: .topLeading)
    }

    private static func milesText(_ miles: Double) -> String {
        miles < 0.1 ? "0 mi" : "\(miles.fixed(1)) mi"
    }
}
