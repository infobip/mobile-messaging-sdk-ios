//
//  ChatAttachmentPreviewHandler.swift
//  MobileMessaging
//
//  Copyright (c) 2016-2026 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

import Foundation
import LiveChatUI
import UniformTypeIdentifiers

@MainActor
final class ChatAttachmentPreviewHandler {
    enum PreviewState: Equatable {
        case loading(requestID: UUID, fileName: String?)
        case ready(requestID: UUID, attachment: LCUIChatPreviewAttachment)
        case failed(requestID: UUID, fileName: String?, isConnectivityIssue: Bool)

        var requestID: UUID {
            switch self {
            case .loading(let requestID, _), .ready(let requestID, _), .failed(let requestID, _, _):
                return requestID
            }
        }
    }

    typealias AttachmentDownloader = @Sendable (URLRequest) async throws -> (URL, URLResponse)
    typealias StateChangeHandler = @MainActor (PreviewState?) -> Void
    typealias ErrorHandler = @MainActor (String) -> Void

    private let session: URLSession
    private let attachmentDownloader: AttachmentDownloader?
    private let onStateChange: StateChangeHandler
    private let onError: ErrorHandler
    private var previewTask: Task<Void, Never>?
    private var previewRequestID: UUID?
    private var stagedPreviewDirectories: [URL] = []
    private(set) var state: PreviewState?

    init(
        session: URLSession,
        attachmentDownloader: AttachmentDownloader?,
        onStateChange: @escaping StateChangeHandler,
        onError: @escaping ErrorHandler
    ) {
        self.session = session
        self.attachmentDownloader = attachmentDownloader
        self.onStateChange = onStateChange
        self.onError = onError
    }

    deinit {
        previewTask?.cancel()
        stagedPreviewDirectories.forEach { try? FileManager.default.removeItem(at: $0) }
    }

    func didOpenPreview(forAttachment attachment: ChatWebAttachment) {
        previewTask?.cancel()
        previewTask = nil
        removeStagedPreviewDirectories()
        let requestID = UUID()
        previewRequestID = requestID

        guard let scheme = attachment.url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            onError("attachment preview rejected: unsupported URL scheme")
            setState(.failed(requestID: requestID, fileName: attachment.fileName, isConnectivityIssue: false))
            return
        }

        // Images and videos are streamed by LiveChatUI from their remote URL, and it shows its own error if they cannot be rendered. Only documents need a local file, for QuickLook
        guard attachment.type == .document else {
            setState(.ready(
                requestID: requestID,
                attachment: LCUIChatPreviewAttachment(
                    fileName: attachment.fileName,
                    kind: LCUIChatAttachmentKind(attachment.type),
                    sourceURL: attachment.url,
                    originalURL: attachment.url)))
            return
        }

        setState(.loading(requestID: requestID, fileName: attachment.fileName))
        let request = URLRequest(url: attachment.url)
        let downloader = attachmentDownloader
        let session = session
        previewTask = Task { [weak self] in
            do {
                let (temporaryURL, response): (URL, URLResponse)
                if let downloader {
                    (temporaryURL, response) = try await downloader(request)
                } else {
                    (temporaryURL, response) = try await session.download(for: request)
                }

                guard let self else {
                    try? FileManager.default.removeItem(at: temporaryURL)
                    return
                }
                guard !Task.isCancelled, self.previewRequestID == requestID else {
                    try? FileManager.default.removeItem(at: temporaryURL)
                    return
                }
                guard let httpResponse = response as? HTTPURLResponse,
                      (200..<300).contains(httpResponse.statusCode) else {
                    try? FileManager.default.removeItem(at: temporaryURL)
                    throw URLError(.badServerResponse)
                }

                let fileExtension = self.previewFileExtension(
                    for: attachment,
                    response: response,
                    downloadedFileURL: temporaryURL)
                let fileName = self.previewFileName(for: attachment, response: response, fileExtension: fileExtension)
                let stagingDirectory = Self.previewsFolderURL
                    .appendingPathComponent(UUID().uuidString, isDirectory: true)
                let destinationURL = stagingDirectory.appendingPathComponent(fileName, isDirectory: false)
                do {
                    try FileManager.default.createDirectory(
                        at: stagingDirectory,
                        withIntermediateDirectories: true,
                        attributes: nil)
                    try FileManager.default.moveItem(at: temporaryURL, to: destinationURL)
                } catch {
                    try? FileManager.default.removeItem(at: temporaryURL)
                    try? FileManager.default.removeItem(at: stagingDirectory)
                    throw error
                }

                guard !Task.isCancelled, self.previewRequestID == requestID else {
                    try? FileManager.default.removeItem(at: stagingDirectory)
                    return
                }
                self.stagedPreviewDirectories.append(stagingDirectory)
                self.setState(.ready(
                    requestID: requestID,
                    attachment: LCUIChatPreviewAttachment(
                        fileName: fileName,
                        kind: .document,
                        sourceURL: destinationURL,
                        originalURL: attachment.url)))
                self.previewTask = nil
            } catch {
                guard let self, self.previewRequestID == requestID, !Task.isCancelled else { return }
                self.previewTask = nil
                self.onError("attachment download for preview failed: \(error)")
                self.setState(.failed(
                    requestID: requestID,
                    fileName: attachment.fileName,
                    isConnectivityIssue: Self.isConnectivityError(error)))
            }
        }
    }

    func dismissPreview() {
        previewTask?.cancel()
        previewTask = nil
        previewRequestID = nil
        setState(nil)
        removeStagedPreviewDirectories()
    }

    /// Kept apart from the shared chat attachments folder, which `MMInAppChatService.cleanCache` deletes as a whole: that must never remove a document while it is being previewed. Each preview removes its own copy once it is dismissed.
    static var previewsFolderURL: URL {
        URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("com.mobile-messaging.in-app-chat-previews", isDirectory: true)
    }

    static func isConnectivityError(_ error: Error) -> Bool {
        guard let urlError = error as? URLError else { return false }
        switch urlError.code {
        case .notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost,
             .cannotConnectToHost, .dnsLookupFailed, .internationalRoamingOff, .dataNotAllowed:
            return true
        default:
            return false
        }
    }

    private func setState(_ state: PreviewState?) {
        self.state = state
        onStateChange(state)
    }

    private func previewFileExtension(
        for attachment: ChatWebAttachment,
        response: URLResponse,
        downloadedFileURL: URL
    ) -> String {
        if isPDF(at: downloadedFileURL) {
            return "pdf"
        }

        for fileName in [response.suggestedFilename, attachment.fileName, attachment.url.lastPathComponent].compactMap({ $0 }) {
            let fileExtension = URL(fileURLWithPath: fileName).pathExtension
            if let safeExtension = safePreviewFileExtension(fileExtension) {
                return safeExtension
            }
        }

        if let mimeType = response.mimeType?.lowercased(),
           mimeType != "application/octet-stream",
           mimeType != "binary/octet-stream",
           let mimeExtension = UTType(mimeType: mimeType)?.preferredFilenameExtension,
           let safeExtension = safePreviewFileExtension(mimeExtension) {
            return safeExtension
        }
        return "data"
    }

    private func previewFileName(
        for attachment: ChatWebAttachment,
        response: URLResponse,
        fileExtension: String
    ) -> String {
        for candidate in [attachment.fileName, response.suggestedFilename, attachment.url.lastPathComponent].compactMap({ $0 }) {
            let lastPathComponent = URL(fileURLWithPath: candidate).lastPathComponent
            let baseName = URL(fileURLWithPath: lastPathComponent).deletingPathExtension().lastPathComponent
            let safeBaseName = String(baseName.prefix(80).filter {
                $0.isLetter || $0.isNumber || " ._-".contains($0)
            }).trimmingCharacters(in: .whitespacesAndNewlines)
            if !safeBaseName.isEmpty {
                return "\(safeBaseName).\(fileExtension)"
            }
        }
        return "attachment.\(fileExtension)"
    }

    private func isPDF(at url: URL) -> Bool {
        guard let file = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? file.close() }
        guard let signature = try? file.read(upToCount: 5) else { return false }
        return signature == Data("%PDF-".utf8)
    }

    private func safePreviewFileExtension(_ fileExtension: String) -> String? {
        let safeExtension = String(fileExtension.prefix(16).filter { $0.isLetter || $0.isNumber }).lowercased()
        return safeExtension.isEmpty ? nil : safeExtension
    }

    private func removeStagedPreviewDirectories() {
        stagedPreviewDirectories.forEach { try? FileManager.default.removeItem(at: $0) }
        stagedPreviewDirectories.removeAll()
    }
}

private extension LCUIChatAttachmentKind {
    init(_ type: ChatAttachmentType) {
        switch type {
        case .image: self = .image
        case .video: self = .video
        case .document: self = .document
        }
    }
}
