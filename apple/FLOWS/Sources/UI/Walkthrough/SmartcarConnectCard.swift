// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI

/// The page where a traveler lets Smartcar share their car with FLOWS
/// (owner, 2026-11-14): one link, and the same link as a code to scan. No
/// keys to make and nothing to type.
enum SmartcarConnect {
    static let url = URL(
        string: "https://connect.smartcar.com/oauth/authorize?response_type=none"
            + "&application_id=0a1cd1c6-7054-4f17-ad31-f455be42df18&mode=live&external_id=FLOWS")!

    /// The link as a QR code, one pixel a module.
    static func code() -> CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(url.absoluteString.utf8)
        filter.correctionLevel = "M"
        guard let image = filter.outputImage else { return nil }
        return CIContext().createCGImage(image, from: image.extent)
    }
}

/// The walkthrough's Smartcar step: a button that opens the page and, on a
/// Mac, the code to scan with a phone.
struct SmartcarConnectCard: View {
    @Environment(\.openURL) private var openURL
    @State private var code: CGImage?

    var body: some View {
        HStack(alignment: .center, spacing: GoldenLive.gap(12)) {
            #if os(macOS)
                if let code {
                    Image(code, scale: 1, label: Text("A code to scan with a phone camera"))
                        .interpolation(.none)
                        .resizable()
                        .goldenFrame(width: 92, height: 92)
                        .goldenPadding(6)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: GoldenLive.gap(8)))
                }
            #endif
            VStack(alignment: .leading, spacing: GoldenLive.gap(8)) {
                Button {
                    openURL(SmartcarConnect.url)
                } label: {
                    WalkthroughOptionLabel(title: "Connect my car", systemImage: "car.fill", on: true)
                }
                .buttonStyle(.plain)
                #if os(macOS)
                    Text("Or point a phone camera at the code.")
                        .walkthroughBodyFont()
                        .foregroundStyle(Color.primary.opacity(0.8))
                #endif
            }
        }
        #if os(macOS)
            .task { if code == nil { code = SmartcarConnect.code() } }
        #endif
    }
}
