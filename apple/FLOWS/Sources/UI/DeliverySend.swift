// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

#if os(iOS)
    import MessageUI
    import UIKit
#else
    import AppKit
#endif

/// Opens the system's own sheet with the arrival words. Nothing leaves the
/// device until the driver presses send there.
@MainActor
enum DeliverySend {
    static func open(words: String, phone: String?) {
        #if os(iOS)
            // The pop-up that asked is gone by now, so the sheet goes on top
            // of whatever the app is showing.
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
            guard var top = scene?.keyWindow?.rootViewController else { return }
            while let next = top.presentedViewController { top = next }
            if let phone, MFMessageComposeViewController.canSendText() {
                let composer = MFMessageComposeViewController()
                composer.recipients = [phone]
                composer.body = words
                composer.messageComposeDelegate = Closer.shared
                top.present(composer, animated: true)
            } else {
                let sheet = UIActivityViewController(
                    activityItems: [words], applicationActivities: nil)
                // An iPad shows it as a popover, which needs a place to start.
                sheet.popoverPresentationController?.sourceView = top.view
                sheet.popoverPresentationController?.sourceRect = CGRect(
                    x: top.view.bounds.midX, y: top.view.bounds.midY, width: 1, height: 1)
                sheet.popoverPresentationController?.permittedArrowDirections = []
                top.present(sheet, animated: true)
            }
        #else
            guard let view = (NSApp.keyWindow ?? NSApp.mainWindow)?.contentView else { return }
            NSSharingServicePicker(items: [words]).show(
                relativeTo: NSRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1),
                of: view, preferredEdge: .minY)
        #endif
    }

    #if os(iOS)
        @MainActor
        private final class Closer: NSObject, @preconcurrency MFMessageComposeViewControllerDelegate {
            static let shared = Closer()
            func messageComposeViewController(
                _ controller: MFMessageComposeViewController,
                didFinishWith result: MessageComposeResult
            ) {
                controller.dismiss(animated: true)
            }
        }
    #endif
}
