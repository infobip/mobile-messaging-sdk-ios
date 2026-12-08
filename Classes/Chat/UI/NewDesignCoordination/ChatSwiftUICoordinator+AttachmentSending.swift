//
//  ChatSwiftUICoordinator+AttachmentSending.swift
//  MobileMessaging
//
//  Copyright (c) 2016-2026 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

import Foundation
import SwiftUI
import LiveChatUI

extension ChatSwiftUICoordinator {
    func stageAttachment(_ attachment: LCUIChatAttachment) {
        guard constraints.isAttachmentUploadEnabled else {
            let stagedAttachment = composerAttachment
            composerAttachment = nil
            stagedAttachment?.discard()
            if stagedAttachment != attachment { attachment.discard() }
            showBanner(texts.errors.defaultError)
            return
        }
        composerAttachment?.discard()
        composerAttachment = attachment
    }

    func sendAttachment(caption: String, attachment: LCUIChatAttachment) {
        guard constraints.isAttachmentUploadEnabled else {
            let stagedAttachment = composerAttachment
            composerAttachment = nil
            stagedAttachment?.discard()
            if stagedAttachment != attachment { attachment.discard() }
            if !caption.isEmpty {
                composerText = caption
                textDidChange(caption)
            }
            showBanner(texts.errors.defaultError)
            return
        }
        didSubmit(caption)
        if composerAttachment == attachment { composerAttachment = nil }
        composerText = ""
        // An existing thread is pinned by its ID. A new thread has none until its first message creates it,
        // so the send is pinned to the screen instead: it only goes out while that thread is still the one shown.
        let threadId = isMultithreadWidget ? activeThreadId : nil
        let threadContext = threadContextGeneration
        isAttachmentSending = true
        // The file stays staged until the attachment message has been encoded and sent.
        Task { [weak self] in
            guard let self else { attachment.discard(); return }
            var submissionSucceeded = false
            var keepFileForRetry = false
            var createdThreadId: String?
            defer {
                let restoreThreadId = threadId ?? createdThreadId
                // A new thread the user has left cannot be told apart from the one now on screen, so nothing is
                // restored there. Leaving an unsent new thread discards its composer content the same way.
                let isOrphaned = self.isMultithreadWidget && restoreThreadId == nil
                    && self.threadContextGeneration != threadContext
                if isOrphaned { keepFileForRetry = false }
                if !keepFileForRetry { attachment.discard() }
                if !submissionSucceeded && !isOrphaned {
                    self.restoreFailedSubmission(
                        caption: caption,
                        attachment: keepFileForRetry ? attachment : nil,
                        threadId: restoreThreadId)
                }
                self.isAttachmentSending = false
            }
            guard !self.isMultithreadWidget || threadId != nil || self.isCreatingNewThread else {
                keepFileForRetry = true
                self.showBanner(self.texts.errors.defaultError)
                return
            }
            guard attachment.byteCount <= self.constraints.maximumAttachmentByteCount else {
                MMInAppChatService.sharedInstance?.delegate?.attachmentSizeExceeded?(UInt(clamping: self.constraints.maximumAttachmentByteCount))
                self.showBanner(self.texts.attachments.maximumAllowedSizeError)
                return
            }
            let data = await Self.readStagedFile(attachment)
            guard let data else {
                self.logError("Could not read staged attachment at \(attachment.fileURL.lastPathComponent)")
                self.showBanner(self.texts.attachments.uploadError)
                return
            }
            do {
                try await self.upload(
                    fileName: attachment.fileName, data: data,
                    mimeType: attachment.contentType.preferredMIMEType, caption: caption, threadId: threadId,
                    isThreadContextCurrent: { [weak self] in
                        guard let self else { return false }
                        return !self.isMultithreadWidget || self.threadContextGeneration == threadContext
                    })
                submissionSucceeded = true
            } catch AttachmentSendFailure.threadContextChanged {
                self.logWarn("Attachment not sent: the new thread it was meant for is no longer shown")
                self.showBanner(self.texts.attachments.uploadError)
            } catch AttachmentSendFailure.attachment(let error) {
                keepFileForRetry = true
                self.handle(error, message: self.texts.attachments.uploadError)
            } catch AttachmentSendFailure.text(let error, let threadId) {
                createdThreadId = threadId
                self.handle(error)
            } catch {
                self.handle(error)
            }
        }
    }

    func handleAttachmentPickingError(_ error: LCUIChatAttachmentError) {
        logError("Attachment picking failed: \(error)")
        showBanner(error.message(using: texts.attachments))
    }

    private nonisolated static func readStagedFile(_ attachment: LCUIChatAttachment) async -> Data? {
        await Task.detached(priority: .userInitiated) {
            try? attachment.loadData()
        }.value
    }

    private func upload(
        fileName: String?, data: Data, mimeType: String?, caption: String, threadId: String?,
        isThreadContextCurrent: @escaping @MainActor () -> Bool
    ) async throws {
        // An attachment can be tens of megabytes of string work, so it must not run on the main actor.
        let payload = await Task.detached(priority: .userInitiated) {
            MMLivechatBasicPayload(fileName: fileName, data: data, threadId: threadId, mimeType: mimeType)
        }.value
        let sender: @MainActor (MMLivechatBasicPayload) async throws -> String? = attachmentMessageSender ?? { [webViewHandler] message in
            try await webViewHandler.sendMessage(message)?.id
        }
        try await Self.sendAttachmentThenText(
            payload, text: caption, isThreadContextCurrent: isThreadContextCurrent, send: sender)
    }

    enum AttachmentSendFailure: Error {
        case threadContextChanged, /// Nothing was sent: the attachment had no thread ID, and the new thread it was meant for is no longer shown.
            attachment(Error),
            text(Error, threadId: String?) /// The attachment was sent to `threadId`, but its caption was not.
    }

    /// Sends the attachment, then the text, to the same thread.
    ///
    /// With a thread ID, both messages carry it. Without one in a multithread chat, the attachment is what creates the
    /// thread, so the text is sent to the ID the widget reports for it. A message without an ID goes to whichever thread
    /// is active at that moment, so one is only sent while `isThreadContextCurrent` says the user has not moved elsewhere.
    static func sendAttachmentThenText(
        _ attachmentPayload: MMLivechatBasicPayload,
        text: String,
        isThreadContextCurrent: @MainActor () -> Bool = { true },
        send: @MainActor (MMLivechatBasicPayload) async throws -> String?
    ) async throws {
        guard attachmentPayload.threadId != nil || isThreadContextCurrent() else {
            throw AttachmentSendFailure.threadContextChanged
        }
        let reportedThreadId: String?
        do {
            reportedThreadId = try await send(attachmentPayload)
        } catch {
            throw AttachmentSendFailure.attachment(error)
        }
        let threadId = attachmentPayload.threadId ?? reportedThreadId
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        guard threadId != nil || isThreadContextCurrent() else {
            throw AttachmentSendFailure.text(
                MMChatLocalError.apiRequestFailure(.send, "the thread of the attachment is no longer shown", nil).foundationError,
                threadId: nil)
        }
        do {
            var textPayload = text.livechatBasicPayload
            textPayload.threadId = threadId
            _ = try await send(textPayload)
        } catch {
            throw AttachmentSendFailure.text(error, threadId: threadId)
        }
    }
}
