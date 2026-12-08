//
//  ChatSwiftUICoordinator+AttachmentSharing.swift
//  MobileMessaging
//
//  Copyright (c) 2016-2026 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

import Foundation
import UIKit
import LiveChatUI

extension ChatSwiftUICoordinator {
    /// As the legacy `AttachmentPreviewController`, the attachment is downloaded as a file first, so the share sheet offers the file and not its URL.
    func share(_ url: URL) {
        guard !url.isFileURL else {
            presentShareSheet(for: url)
            return
        }
        Task { [weak self] in
            guard let self else { return }
            do {
                let request = URLRequest(url: url)
                let (tempURL, response): (URL, URLResponse)
                if let attachmentDownloader = self.attachmentDownloader {
                    (tempURL, response) = try await attachmentDownloader(request)
                } else {
                    (tempURL, response) = try await self.attachmentURLSession.download(for: request)
                }
                guard let httpResponse = response as? HTTPURLResponse,
                      (200..<300).contains(httpResponse.statusCode) else {
                    try? FileManager.default.removeItem(at: tempURL)
                    throw URLError(.badServerResponse)
                }
                let destinationURL = URL.chatAttachmentDestinationUrl(sourceUrl: tempURL, suggestedFileName: response.suggestedFilename)
                let fm = FileManager.default
                if fm.fileExists(atPath: destinationURL.path) {
                    try fm.removeItem(at: destinationURL)
                }
                try fm.moveItem(at: tempURL, to: destinationURL)
                self.presentShareSheet(for: destinationURL)
            } catch {
                self.logError("attachment download for sharing failed: \(error)")
                self.showBanner(self.texts.errors.defaultError)
            }
        }
    }

    private func presentShareSheet(for fileURL: URL) {
        // Presented over the top most controller, which is the attachment preview sheet
        var presenter = UIApplication.shared.mmkeyWindow?.rootViewController
        while let presented = presenter?.presentedViewController, !presented.isBeingDismissed {
            presenter = presented
        }
        guard let presenter else {
            logError("No view controller to present the attachment share sheet from")
            return
        }
        let activity = UIActivityViewController(activityItems: [fileURL], applicationActivities: nil)
        activity.completionWithItemsHandler = { [weak self] _, completed, _, error in
            self?.logInfo("attachment sharing completed: \(completed) error: \(String(describing: error))")
        }
        if let popover = activity.popoverPresentationController { // required on iPad
            popover.sourceView = presenter.view
            popover.sourceRect = CGRect(x: presenter.view.bounds.maxX - 44, y: presenter.view.safeAreaInsets.top, width: 44, height: 44)
            popover.permittedArrowDirections = .up
        }
        presenter.present(activity, animated: true)
    }
}
