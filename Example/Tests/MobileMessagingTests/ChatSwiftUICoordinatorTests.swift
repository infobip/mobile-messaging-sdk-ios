//
//  Example/Tests/MobileMessagingTests/ChatSwiftUICoordinatorTests.swift
//  MobileMessagingExample
//
//  Copyright (c) 2016-2026 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

import XCTest
import SwiftUI
import LiveChatUI
@testable import MobileMessaging
@testable import InAppChat

/// Coordination logic behind the new SwiftUI chat design. The coordinator is driven here through the same
/// `ChatWebViewDelegate` callbacks the widget's web view fires, rather than through a real web view.
@MainActor
class ChatSwiftUICoordinatorTests: MMTestCase {

    private func makeCoordinator(
        callbacks: MMChatSwiftUIViewCallbacks = MMChatSwiftUIViewCallbacks(),
        attachmentDownloader: ChatSwiftUICoordinator.AttachmentDownloader? = nil
    ) -> ChatSwiftUICoordinator {
        MMTestCase.startWithCorrectApplicationCode()
        _ = mobileMessagingInstance.withInAppChat()
        return ChatSwiftUICoordinator(
            callbacks: callbacks,
            attachmentDownloader: attachmentDownloader)
    }

    /// Installs `delegate` as the chat delegate. The service holds it weakly, so the caller keeps it alive.
    /// Every delegate assignment dispatches an `[unowned self]` block onto the main queue, so the service is kept alive
    /// until the main queue has drained, instead of being stopped by `tearDown` while such a block is still queued.
    private func install(_ delegate: MMInAppChatDelegate) {
        let service = MobileMessaging.inAppChat
        service?.delegate = delegate
        addTeardownBlock {
            await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
            withExtendedLifetime(service) {}
        }
    }

    /// The banner duration is in whole seconds, so the shortest one is used to keep the timer tests quick.
    private func shortenBannerDisplayDuration() {
        let original = ChatSwiftUICoordinator.bannerDisplayDuration
        ChatSwiftUICoordinator.bannerDisplayDuration = 1
        addTeardownBlock { @MainActor in ChatSwiftUICoordinator.bannerDisplayDuration = original }
    }

    private func makeWidget(
        multiThread: Bool,
        maxSize: UInt = 5000,
        extensions: [String] = ["pdf"],
        primaryTextColor: String? = nil,
        lightPrimaryColor: String? = nil,
        darkPrimaryColor: String? = nil
    ) -> ChatWidget {
        ChatWidget(
            id: "widget-id",
            title: "Support",
            primaryColor: nil,
            primaryTextColor: primaryTextColor,
            backgroundColor: nil,
            multiThread: multiThread,
            callsEnabled: false,
            themeNames: nil,
            attachments: ChatWidgetAttachmentSettings(
                maxSize: maxSize,
                isEnabled: true,
                allowedExtensions: extensions),
            useNewDesign: true,
            lightPrimaryColor: lightPrimaryColor,
            darkPrimaryColor: darkPrimaryColor,
            defaultUiMode: nil)
    }

    /// `didLoad` hops onto a `Task`, so the published state lands on a later main actor turn.
    private func settle() async {
        for _ in 0..<10 { await Task.yield() }
    }

    private func load(_ coordinator: ChatSwiftUICoordinator, _ widget: ChatWidget) async {
        coordinator.didLoad(widget)
        await settle()
    }

    /// Polls until `condition` holds instead of sleeping for a fixed duration: a machine busy enough to
    /// delay the main actor past a debounce (a coverage-instrumented CI agent running the whole suite,
    /// for one) then makes the test slower rather than failing it.
    private func waitUntil(
        _ description: String,
        timeout: TimeInterval = 10,
        _ condition: () -> Bool,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            guard Date() < deadline else {
                return XCTFail("timed out after \(timeout)s waiting for \(description)", file: file, line: line)
            }
            try? await Task.sleep(nanoseconds: 10 * NSEC_PER_MSEC)
        }
    }

    // MARK: - View state

    func testLayoutDirectionFollowsChatLanguage() {
        let originalLanguage = MMLanguage.sessionLanguage
        addTeardownBlock { MMLanguage.sessionLanguage = originalLanguage }

        MMLanguage.sessionLanguage = .ar
        let coordinator = makeCoordinator()
        XCTAssertEqual(coordinator.layoutDirection, .rightToLeft)

        MMLanguage.sessionLanguage = .en
        coordinator.refreshLocalizedTexts()
        XCTAssertEqual(coordinator.layoutDirection, .leftToRight)

        MMLanguage.sessionLanguage = .ar
        coordinator.refreshLocalizedTexts()
        XCTAssertEqual(coordinator.layoutDirection, .rightToLeft)
    }

    func testRefreshLocalizedTexts_KeepsCustomTextsAndRelocalizesDefaults() {
        let originalLanguage = MMLanguage.sessionLanguage
        addTeardownBlock { MMLanguage.sessionLanguage = originalLanguage }

        MMLanguage.sessionLanguage = .en
        let english = LCUIChatTexts.mmLocalizedDefault
        let customTitle = Text(verbatim: "Custom title")
        let coordinator = makeCoordinator()
        coordinator.apply(LCUIChatSettings(texts: english.withNavigationTitle(customTitle)))

        MMLanguage.sessionLanguage = .de
        let german = LCUIChatTexts.mmLocalizedDefault
        coordinator.refreshLocalizedTexts()

        XCTAssertEqual(coordinator.texts.navigationTitle, customTitle)
        XCTAssertEqual(coordinator.texts.back, german.back)
        XCTAssertEqual(coordinator.texts.close, german.close)
        XCTAssertEqual(coordinator.texts.messageInput, german.messageInput)
        XCTAssertEqual(coordinator.texts.attachments.addAttachment, german.attachments.addAttachment)
        XCTAssertNotEqual(german.messageInput, english.messageInput)
        XCTAssertNotEqual(german.attachments.addAttachment, english.attachments.addAttachment)
    }

    func testViewState_MultithreadWidget_DerivesComposerAndThreadFlagsFromTheState() async {
        let coordinator = makeCoordinator()
        await load(coordinator, makeWidget(multiThread: true))

        coordinator.didChangeView(.threadList)
        XCTAssertFalse(coordinator.isComposerVisible)
        XCTAssertFalse(coordinator.isChattingInMultithread)

        coordinator.didChangeView(.loadingThread)
        XCTAssertTrue(coordinator.isComposerVisible)
        XCTAssertTrue(coordinator.isChattingInMultithread)

        coordinator.didChangeView(.thread)
        XCTAssertTrue(coordinator.isComposerVisible)
        XCTAssertTrue(coordinator.isChattingInMultithread)

        coordinator.didChangeView(.closedThread)
        XCTAssertFalse(coordinator.isComposerVisible) // a closed thread cannot be replied to
        XCTAssertTrue(coordinator.isChattingInMultithread)

        coordinator.didChangeView(.loading)
        XCTAssertFalse(coordinator.isComposerVisible)
        XCTAssertFalse(coordinator.isChattingInMultithread)
    }

    func testViewState_SingleThreadWidget_AlwaysShowsTheComposerAndNeverChatsInMultithread() async {
        let coordinator = makeCoordinator()
        await load(coordinator, makeWidget(multiThread: false))

        for state: MMChatWebViewState in [.loading, .singleThreadMode, .thread, .closedThread, .unknown] {
            coordinator.didChangeView(state)
            XCTAssertTrue(coordinator.isComposerVisible, "unexpected for \(state)")
            XCTAssertFalse(coordinator.isChattingInMultithread, "unexpected for \(state)")
        }
    }

    func testViewState_BeforeTheWidgetIsLoaded_IsIgnored() async {
        let coordinator = makeCoordinator()

        coordinator.didChangeView(.thread)

        XCTAssertFalse(coordinator.isComposerVisible)
        XCTAssertFalse(coordinator.isChattingInMultithread)
    }

    func testDidShowComposeBar_MultithreadWidget_DoesNotOverrideTheDerivedVisibility() async {
        let coordinator = makeCoordinator()
        await load(coordinator, makeWidget(multiThread: true))
        coordinator.didChangeView(.threadList)

        coordinator.didShowComposeBar(true)

        XCTAssertFalse(coordinator.isComposerVisible)
    }

    func testDidShowComposeBar_SingleThreadWidget_AppliesTheRequestedVisibility() async {
        let coordinator = makeCoordinator()
        await load(coordinator, makeWidget(multiThread: false))

        coordinator.didShowComposeBar(false)

        XCTAssertFalse(coordinator.isComposerVisible)
    }

    func testDirectThreadFromListEnablesComposerBeforeNewThreadHasAnID() async {
        let coordinator = makeCoordinator()
        coordinator.activeThreadIDResolver = { _ in nil }
        await load(coordinator, makeWidget(multiThread: true))
        coordinator.didEnableControls(true)

        coordinator.didChangeView(.threadList)
        coordinator.didChangeView(.thread)

        XCTAssertTrue(coordinator.isCreatingNewThread)
        XCTAssertNil(coordinator.activeThreadId)
        XCTAssertTrue(coordinator.isComposerReady)
    }

    func testNewThreadComposerUsesThreadListStateObservedBeforeWidgetLoad() async {
        let coordinator = makeCoordinator()
        coordinator.activeThreadIDResolver = { _ in nil }
        coordinator.webViewHandler.currentViewState = .threadList
        await load(coordinator, makeWidget(multiThread: true))
        coordinator.didEnableControls(true)

        coordinator.didChangeView(.thread)

        XCTAssertTrue(coordinator.isComposerReady)
        XCTAssertTrue(coordinator.isCreatingNewThread)
        XCTAssertNil(coordinator.activeThreadId)
    }

    func testNewThreadComposerRemainsEnabledWhenThreadLookupFails() async {
        var didFailLookup = false
        let coordinator = makeCoordinator()
        coordinator.activeThreadIDResolver = { _ in
            didFailLookup = true
            throw NSError(domain: "thread-lookup", code: 1)
        }
        await load(coordinator, makeWidget(multiThread: true))
        coordinator.didEnableControls(true)

        coordinator.didChangeView(.threadList)
        coordinator.didChangeView(.thread)
        XCTAssertTrue(coordinator.isComposerReady)

        await waitUntil("thread lookup to fail") { didFailLookup }
        await settle()
        XCTAssertTrue(coordinator.isComposerReady)
        XCTAssertTrue(coordinator.isCreatingNewThread)
        XCTAssertNil(coordinator.activeThreadId)
    }

    func testRepeatedThreadEventKeepsNewThreadComposerEnabled() async {
        var resolvedThreadID: String?
        let coordinator = makeCoordinator()
        coordinator.activeThreadIDResolver = { _ in resolvedThreadID }
        await load(coordinator, makeWidget(multiThread: true))
        coordinator.didEnableControls(true)

        coordinator.didChangeView(.threadList)
        coordinator.didChangeView(.thread)
        await waitUntil("new thread composer to become ready") { coordinator.isComposerReady }

        coordinator.didChangeView(.thread)
        XCTAssertTrue(coordinator.isComposerReady)
        await settle()
        XCTAssertTrue(coordinator.isComposerReady)

        resolvedThreadID = "created-thread"
        coordinator.didChangeView(.thread)
        await waitUntil("created thread ID to resolve") { coordinator.activeThreadId == "created-thread" }
        XCTAssertTrue(coordinator.isComposerReady)
        XCTAssertFalse(coordinator.isCreatingNewThread)

        coordinator.didChangeView(.threadList)
        XCTAssertFalse(coordinator.isComposerVisible)
        XCTAssertFalse(coordinator.isCreatingNewThread)
    }

    func testOpeningExistingThreadAllowsComposerWhileResolvingID() async {
        let gate = AsyncGate()
        let coordinator = makeCoordinator()
        coordinator.activeThreadIDResolver = { _ in
            await gate.wait()
            return "existing-thread"
        }
        await load(coordinator, makeWidget(multiThread: true))
        coordinator.didEnableControls(true)

        coordinator.didChangeView(.threadList)
        coordinator.didChangeView(.loadingThread)
        coordinator.didChangeView(.thread)
        XCTAssertFalse(coordinator.isCreatingNewThread)
        XCTAssertNil(coordinator.activeThreadId)
        XCTAssertTrue(coordinator.isComposerReady)

        await gate.open()
        await waitUntil("existing thread ID to resolve") { coordinator.activeThreadId == "existing-thread" }
        XCTAssertTrue(coordinator.isComposerReady)
        XCTAssertFalse(coordinator.isCreatingNewThread)
    }

    func testSendDuringThreadIDResolutionIsAccepted() async {
        let gate = AsyncGate()
        let coordinator = makeCoordinator()
        coordinator.activeThreadIDResolver = { _ in
            await gate.wait()
            return "existing-thread"
        }
        await load(coordinator, makeWidget(multiThread: true))
        coordinator.didEnableControls(true)
        coordinator.didChangeView(.threadList)
        coordinator.didChangeView(.loadingThread)
        coordinator.didChangeView(.thread)

        XCTAssertTrue(coordinator.isComposerReady)
        XCTAssertNil(coordinator.activeThreadId)
        XCTAssertFalse(coordinator.isCreatingNewThread)

        coordinator.send("sent while resolving")

        XCTAssertEqual(coordinator.lastSentDraft, "sent while resolving")
        await gate.open()
        await waitUntil("existing thread ID to resolve") { coordinator.activeThreadId == "existing-thread" }
    }

    // MARK: - Back navigation

    func testHandleBackAction_WhileChattingInMultithread_IsHandledInternally() async {
        let coordinator = makeCoordinator()
        await load(coordinator, makeWidget(multiThread: true))
        coordinator.didChangeView(.thread)

        XCTAssertFalse(coordinator.handleBackAction(), "the coordinator navigates back to the thread list itself")
    }

    func testHandleBackAction_OnTheThreadList_LeavesTheScreenToTheHost() async {
        let coordinator = makeCoordinator()
        await load(coordinator, makeWidget(multiThread: true))
        coordinator.didChangeView(.threadList)

        XCTAssertTrue(coordinator.handleBackAction())
    }

    func testHandleBackAction_SingleThreadWidget_LeavesTheScreenToTheHost() async {
        let coordinator = makeCoordinator()
        await load(coordinator, makeWidget(multiThread: false))
        coordinator.didChangeView(.singleThreadMode)

        XCTAssertTrue(coordinator.handleBackAction())
    }

    // MARK: - Constraints

    func testConstraints_BeforeTheWidgetIsLoaded_UsesTheConfiguredOnes() {
        let coordinator = makeCoordinator()
        coordinator.configuredConstraints = LCUIChatConstraints(
            maximumCharacterCount: 100,
            allowedFileExtensions: ["png"],
            maximumAttachmentByteCount: 999)

        XCTAssertEqual(coordinator.constraints.maximumCharacterCount, 100)
        XCTAssertEqual(coordinator.constraints.maximumAttachmentByteCount, 999)
    }

    func testConstraints_AfterTheWidgetIsLoaded_TakesTheWidgetAttachmentPolicy() async {
        let coordinator = makeCoordinator()
        coordinator.configuredConstraints = LCUIChatConstraints(
            maximumCharacterCount: 100,
            allowedFileExtensions: ["png"],
            maximumAttachmentByteCount: 999)

        await load(coordinator, makeWidget(multiThread: false, maxSize: 4242, extensions: ["pdf"]))

        // The widget owns the attachment policy, the integrator keeps the text ones
        XCTAssertEqual(coordinator.constraints.maximumAttachmentByteCount, 4242)
        XCTAssertEqual(coordinator.constraints.maximumCharacterCount, 100)
        XCTAssertTrue(coordinator.constraints.isAttachmentUploadEnabled)
    }

    func testApplySettings_PushesThemeTextsAndConstraints() {
        let coordinator = makeCoordinator()
        let settings = LCUIChatSettings(
            theme: LCUIChatTheme(layout: .init(prefersLiquidGlass: false)),
            constraints: LCUIChatConstraints(maximumCharacterCount: 77))

        coordinator.apply(settings)

        XCTAssertEqual(coordinator.configuredConstraints.maximumCharacterCount, 77)
        XCTAssertFalse(coordinator.theme.layout.prefersLiquidGlass)
    }

    func testWidgetColorsFillDefaultThemeAndSurviveSettingsReapplication() async {
        let coordinator = makeCoordinator()
        let widget = makeWidget(
            multiThread: false,
            lightPrimaryColor: "#123456",
            darkPrimaryColor: "#ABCDEF")

        await load(coordinator, widget)
        let lightColor = Color(UIColor(hexString: "#123456"))
        let darkColor = Color(UIColor(hexString: "#ABCDEF"))
        XCTAssertEqual(coordinator.theme.lightPrimaryColor, lightColor)
        XCTAssertEqual(coordinator.theme.darkPrimaryColor, darkColor)

        coordinator.apply(.mmDefault)
        XCTAssertEqual(coordinator.theme.lightPrimaryColor, lightColor)
        XCTAssertEqual(coordinator.theme.darkPrimaryColor, darkColor)
    }

    func testUserLightColorWinsOverWidgetColorInBothCallOrders() async {
        let coordinator = makeCoordinator()
        let settings = LCUIChatSettings(theme: LCUIChatTheme(lightPrimaryColor: .red))
        let widget = makeWidget(
            multiThread: false,
            lightPrimaryColor: "#123456",
            darkPrimaryColor: "#ABCDEF")

        coordinator.apply(settings)
        await load(coordinator, widget)
        XCTAssertEqual(coordinator.theme.lightPrimaryColor, .red)
        XCTAssertEqual(coordinator.theme.darkPrimaryColor, Color(UIColor(hexString: "#ABCDEF")))

        coordinator.apply(settings)
        XCTAssertEqual(coordinator.theme.lightPrimaryColor, .red)
        XCTAssertEqual(coordinator.theme.darkPrimaryColor, Color(UIColor(hexString: "#ABCDEF")))

        coordinator.apply(.mmDefault)
        XCTAssertEqual(coordinator.theme.lightPrimaryColor, Color(UIColor(hexString: "#123456")))
    }

    func testUserDarkColorWinsOverWidgetColorInBothCallOrders() async {
        let coordinator = makeCoordinator()
        let settings = LCUIChatSettings(theme: LCUIChatTheme(darkPrimaryColor: .orange))
        let widget = makeWidget(
            multiThread: false,
            lightPrimaryColor: "#123456",
            darkPrimaryColor: "#ABCDEF")

        coordinator.apply(settings)
        await load(coordinator, widget)
        XCTAssertEqual(coordinator.theme.lightPrimaryColor, Color(UIColor(hexString: "#123456")))
        XCTAssertEqual(coordinator.theme.darkPrimaryColor, .orange)

        coordinator.apply(settings)
        XCTAssertEqual(coordinator.theme.lightPrimaryColor, Color(UIColor(hexString: "#123456")))
        XCTAssertEqual(coordinator.theme.darkPrimaryColor, .orange)
    }

    func testSetUIMode_UpdatesNativeThemeBeforeAndAfterApply() async throws {
        let coordinator = makeCoordinator()
        let service = try XCTUnwrap(MobileMessaging.inAppChat)
        let originalMode = service.uiMode
        addTeardownBlock { @MainActor in service.setUIMode(originalMode) }

        service.setUIMode(.dark)
        coordinator.apply(LCUIChatSettings())
        XCTAssertEqual(coordinator.theme.currentColorMode, .dark)

        await load(coordinator, makeWidget(
            multiThread: false,
            lightPrimaryColor: "#123456",
            darkPrimaryColor: "#ABCDEF"))
        XCTAssertEqual(coordinator.theme.currentColorMode, .dark)
        XCTAssertEqual(coordinator.navigationTitleColor, LCUIChatTheme.Colors.dark.secondary)

        service.setUIMode(.light)
        await waitUntil("native chat theme to update") {
            coordinator.theme.currentColorMode == .light
        }
        XCTAssertEqual(coordinator.navigationTitleColor, LCUIChatTheme.Colors.light.secondary)
    }

    // MARK: - Drafts and staged attachments

    func testAttachmentMessageCompletesBeforeTextMessageStarts() async throws {
        let payload = MMLivechatBasicPayload(fileName: "invoice.pdf", data: Data("file".utf8), threadId: "thread-A")
        let gate = AsyncGate()
        var messages: [MMLivechatBasicPayload] = []
        let task = Task {
            try await ChatSwiftUICoordinator.sendAttachmentThenText(payload, text: "Please review") { message in
                messages.append(message)
                if messages.count == 1 { await gate.wait() }
                return nil
            }
        }

        await waitUntil("attachment send to start") { messages.count == 1 }
        XCTAssertNil(messages.first?.text)
        XCTAssertNotNil(messages.first?.attachment)
        XCTAssertEqual(messages.first?.threadId, "thread-A")

        await gate.open()
        try await task.value
        XCTAssertEqual(messages.count, 2)
        XCTAssertEqual(messages.last?.text, "Please review")
        XCTAssertNil(messages.last?.attachment)
        XCTAssertEqual(messages.last?.threadId, "thread-A")
    }

    func testAttachmentAndCaptionStayInOriginalThreadAfterNavigation() async throws {
        var resolvedThreadID = "A"
        let coordinator = makeCoordinator()
        coordinator.activeThreadIDResolver = { _ in resolvedThreadID }
        await load(coordinator, makeWidget(multiThread: true))
        coordinator.didChangeView(.thread)
        await waitUntil("thread A to resolve") { coordinator.activeThreadId == "A" }

        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        try Data("file".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let attachment = LCUIChatAttachment(
            fileName: "invoice.pdf", fileURL: url, byteCount: 4, contentType: .pdf, kind: .document)
        let gate = AsyncGate()
        var messages: [MMLivechatBasicPayload] = []
        coordinator.attachmentMessageSender = { message in
            messages.append(message)
            if messages.count == 1 { await gate.wait() }
            return nil
        }

        coordinator.stageAttachment(attachment)
        coordinator.composerText = "Please review"
        coordinator.sendAttachment(caption: "Please review", attachment: attachment)
        await waitUntil("attachment send to start") { messages.count == 1 }
        XCTAssertTrue(coordinator.isAttachmentSending)

        resolvedThreadID = "B"
        coordinator.didChangeView(.loadingThread)
        coordinator.didChangeView(.thread)
        await waitUntil("thread B to resolve") { coordinator.activeThreadId == "B" }

        await gate.open()
        await waitUntil("caption send to finish") { messages.count == 2 && !coordinator.isAttachmentSending }
        XCTAssertEqual(messages.map(\.threadId), ["A", "A"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testSingleModeThreadComposerAndAttachmentDoNotRequireThreadID() async throws {
        let coordinator = makeCoordinator()
        await load(coordinator, makeWidget(multiThread: false))
        coordinator.didEnableControls(true)
        coordinator.didChangeView(.singleThreadMode)

        XCTAssertTrue(coordinator.isComposerVisible)
        XCTAssertTrue(coordinator.isComposerReady)
        XCTAssertNil(coordinator.activeThreadId)

        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        try Data("file".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let attachment = LCUIChatAttachment(
            fileName: "invoice.pdf", fileURL: url, byteCount: 4, contentType: .pdf, kind: .document)
        var messages: [MMLivechatBasicPayload] = []
        coordinator.attachmentMessageSender = { messages.append($0); return nil }

        coordinator.stageAttachment(attachment)
        coordinator.sendAttachment(caption: "Please review", attachment: attachment)
        await waitUntil("single-thread attachment and caption to send") {
            messages.count == 2 && !coordinator.isAttachmentSending
        }
        XCTAssertEqual(messages.map(\.threadId), [nil, nil])
        XCTAssertTrue(coordinator.isComposerReady)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testExistingThreadAttachmentWaitsForIDWhileComposerRemainsEnabled() async throws {
        let gate = AsyncGate()
        let coordinator = makeCoordinator()
        coordinator.activeThreadIDResolver = { _ in
            await gate.wait()
            return "existing-thread"
        }
        await load(coordinator, makeWidget(multiThread: true))
        coordinator.didEnableControls(true)
        coordinator.didChangeView(.threadList)
        coordinator.didChangeView(.loadingThread)
        coordinator.didChangeView(.thread)

        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        try Data("file".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let attachment = LCUIChatAttachment(
            fileName: "invoice.pdf", fileURL: url, byteCount: 4, contentType: .pdf, kind: .document)
        var messages: [MMLivechatBasicPayload] = []
        coordinator.attachmentMessageSender = { messages.append($0); return nil }

        coordinator.stageAttachment(attachment)
        coordinator.sendAttachment(caption: "Please review", attachment: attachment)
        await waitUntil("attachment to be restored while resolving thread ID") {
            !coordinator.isAttachmentSending && coordinator.composerAttachment == attachment
        }
        XCTAssertTrue(coordinator.isComposerReady)
        XCTAssertTrue(messages.isEmpty)
        XCTAssertEqual(coordinator.composerText, "Please review")

        await gate.open()
        await waitUntil("existing thread ID to resolve") { coordinator.activeThreadId == "existing-thread" }
        coordinator.sendAttachment(caption: coordinator.composerText, attachment: attachment)
        await waitUntil("attachment and caption to send") {
            messages.count == 2 && !coordinator.isAttachmentSending
        }
        XCTAssertEqual(messages.map(\.threadId), ["existing-thread", "existing-thread"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testNewThreadCanSendStagedAttachmentBeforeItHasAnID() async throws {
        let coordinator = makeCoordinator()
        coordinator.activeThreadIDResolver = { _ in nil }
        await load(coordinator, makeWidget(multiThread: true))
        coordinator.didEnableControls(true)
        coordinator.didChangeView(.threadList)
        coordinator.didChangeView(.thread)
        await waitUntil("new thread composer to become ready") { coordinator.isComposerReady }

        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        try Data("file".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let attachment = LCUIChatAttachment(
            fileName: "invoice.pdf", fileURL: url, byteCount: 4, contentType: .pdf, kind: .document)
        var messages: [MMLivechatBasicPayload] = []
        coordinator.attachmentMessageSender = { messages.append($0); return nil }

        coordinator.stageAttachment(attachment)
        coordinator.sendAttachment(caption: "Please review", attachment: attachment)

        await waitUntil("new thread attachment and caption to send") {
            messages.count == 2 && !coordinator.isAttachmentSending
        }
        XCTAssertNil(messages.first?.threadId)
        XCTAssertNil(messages.last?.threadId)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    /// A new multithread thread, with a staged PDF and the closure that stands in for the widget.
    private func makeNewThreadSubmission(
        resolvedThreadID: @escaping @MainActor () -> String? = { nil }
    ) async throws -> (ChatSwiftUICoordinator, LCUIChatAttachment, URL) {
        let coordinator = makeCoordinator()
        coordinator.activeThreadIDResolver = { _ in resolvedThreadID() }
        await load(coordinator, makeWidget(multiThread: true))
        coordinator.didEnableControls(true)
        coordinator.didChangeView(.threadList)
        coordinator.didChangeView(.thread)
        await waitUntil("new thread composer to become ready") { coordinator.isComposerReady }

        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        try Data("file".utf8).write(to: url)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        let attachment = LCUIChatAttachment(
            fileName: "invoice.pdf", fileURL: url, byteCount: 4, contentType: .pdf, kind: .document)
        return (coordinator, attachment, url)
    }

    func testNewThreadCaptionIsSentToThreadCreatedByAttachment() async throws {
        let (coordinator, attachment, url) = try await makeNewThreadSubmission()
        var messages: [MMLivechatBasicPayload] = []
        coordinator.attachmentMessageSender = { message in
            messages.append(message)
            return message.attachment != nil ? "created-thread" : nil
        }

        coordinator.stageAttachment(attachment)
        coordinator.sendAttachment(caption: "Please review", attachment: attachment)

        await waitUntil("new thread attachment and caption to send") {
            messages.count == 2 && !coordinator.isAttachmentSending
        }
        XCTAssertEqual(messages.map(\.threadId), [nil, "created-thread"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testNewThreadCaptionFollowsCreatedThreadAfterUserLeavesIt() async throws {
        let (coordinator, attachment, url) = try await makeNewThreadSubmission()
        let gate = AsyncGate()
        var messages: [MMLivechatBasicPayload] = []
        coordinator.attachmentMessageSender = { message in
            messages.append(message)
            guard message.attachment != nil else { return nil }
            await gate.wait()
            return "created-thread"
        }

        coordinator.stageAttachment(attachment)
        coordinator.sendAttachment(caption: "Please review", attachment: attachment)
        await waitUntil("attachment send to start") { messages.count == 1 }
        coordinator.didChangeView(.threadList)

        await gate.open()
        await waitUntil("caption send to finish") { messages.count == 2 && !coordinator.isAttachmentSending }
        XCTAssertEqual(messages.map(\.threadId), [nil, "created-thread"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testNewThreadCaptionIsNotSentToAnotherThreadWhenCreatedIDIsUnknown() async throws {
        var resolvedThreadID: String?
        let (coordinator, attachment, url) = try await makeNewThreadSubmission(resolvedThreadID: { resolvedThreadID })
        let gate = AsyncGate()
        var messages: [MMLivechatBasicPayload] = []
        coordinator.attachmentMessageSender = { message in
            messages.append(message)
            if messages.count == 1 { await gate.wait() }
            return nil
        }

        coordinator.stageAttachment(attachment)
        coordinator.sendAttachment(caption: "Please review", attachment: attachment)
        await waitUntil("attachment send to start") { messages.count == 1 }
        resolvedThreadID = "other-thread"
        coordinator.didChangeView(.threadList)
        coordinator.didChangeView(.loadingThread)
        coordinator.didChangeView(.thread)
        await waitUntil("other thread to resolve") { coordinator.activeThreadId == "other-thread" }

        await gate.open()
        await waitUntil("submission to finish") { !coordinator.isAttachmentSending }
        XCTAssertEqual(messages.count, 1, "The caption must not go to whichever thread is now active")
        XCTAssertEqual(coordinator.composerText, "", "The caption must not be restored into another thread")
        XCTAssertNil(coordinator.composerAttachment)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testAttachmentWithoutThreadIDIsNotSentOnceNewThreadIsLeft() async {
        let payload = MMLivechatBasicPayload(fileName: "invoice.pdf", data: Data("file".utf8))
        var messages: [MMLivechatBasicPayload] = []

        do {
            try await ChatSwiftUICoordinator.sendAttachmentThenText(
                payload, text: "Please review", isThreadContextCurrent: { false }
            ) { message in
                messages.append(message)
                return nil
            }
            XCTFail("Expected the send to be refused")
        } catch ChatSwiftUICoordinator.AttachmentSendFailure.threadContextChanged {
            XCTAssertTrue(messages.isEmpty)
        } catch {
            XCTFail("Unexpected send error: \(error)")
        }
    }

    func testAttachmentWithThreadIDIgnoresThreadContext() async throws {
        let payload = MMLivechatBasicPayload(fileName: "invoice.pdf", data: Data("file".utf8), threadId: "thread-A")
        var messages: [MMLivechatBasicPayload] = []

        try await ChatSwiftUICoordinator.sendAttachmentThenText(
            payload, text: "Please review", isThreadContextCurrent: { false }
        ) { message in
            messages.append(message)
            return "thread-A"
        }
        XCTAssertEqual(messages.map(\.threadId), ["thread-A", "thread-A"])
    }

    func testFailedAttachmentRestoresCaptionAndFileForRetry() async throws {
        let coordinator = makeCoordinator()
        await load(coordinator, makeWidget(multiThread: false))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        try Data("file".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let attachment = LCUIChatAttachment(
            fileName: "invoice.pdf", fileURL: url, byteCount: 4, contentType: .pdf, kind: .document)
        coordinator.attachmentMessageSender = { _ in throw NSError(domain: "upload-test", code: 1) }

        coordinator.stageAttachment(attachment)
        coordinator.composerText = "Please review"
        coordinator.sendAttachment(caption: "Please review", attachment: attachment)

        await waitUntil("failed submission to restore") {
            !coordinator.isAttachmentSending && coordinator.composerAttachment == attachment
        }
        XCTAssertEqual(coordinator.composerText, "Please review")
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))

        var retriedMessages: [MMLivechatBasicPayload] = []
        coordinator.attachmentMessageSender = { retriedMessages.append($0); return nil }
        coordinator.sendAttachment(caption: coordinator.composerText, attachment: attachment)
        await waitUntil("retry to finish") { retriedMessages.count == 2 && !coordinator.isAttachmentSending }
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testFailedCaptionRestoresTextWithoutResendingAttachment() async throws {
        let coordinator = makeCoordinator()
        await load(coordinator, makeWidget(multiThread: false))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        try Data("file".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let attachment = LCUIChatAttachment(
            fileName: "invoice.pdf", fileURL: url, byteCount: 4, contentType: .pdf, kind: .document)
        var sentCount = 0
        coordinator.attachmentMessageSender = { _ in
            sentCount += 1
            if sentCount == 2 { throw NSError(domain: "caption-test", code: 1) }
            return nil
        }

        coordinator.stageAttachment(attachment)
        coordinator.sendAttachment(caption: "Please review", attachment: attachment)

        await waitUntil("failed caption to restore") {
            sentCount == 2 && !coordinator.isAttachmentSending
        }
        XCTAssertEqual(coordinator.composerText, "Please review")
        XCTAssertNil(coordinator.composerAttachment)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testUploadFailureAfterLeavingChatDiscardsStagedFile() async throws {
        let coordinator = makeCoordinator()
        await load(coordinator, makeWidget(multiThread: false))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        try Data("file".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let attachment = LCUIChatAttachment(
            fileName: "invoice.pdf", fileURL: url, byteCount: 4, contentType: .pdf, kind: .document)
        let gate = AsyncGate()
        coordinator.attachmentMessageSender = { _ in
            await gate.wait()
            throw NSError(domain: "upload-test", code: 1)
        }

        coordinator.stageAttachment(attachment)
        coordinator.sendAttachment(caption: "Please review", attachment: attachment)
        coordinator.onDisappear()
        await gate.open()
        await waitUntil("late upload failure to finish") { !coordinator.isAttachmentSending }

        XCTAssertNil(coordinator.composerAttachment)
        XCTAssertEqual(coordinator.composerText, "Please review")
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testFailedUploadAfterNavigationRestoresDraftInOriginalThread() async throws {
        var resolvedThreadID = "A"
        let coordinator = makeCoordinator()
        coordinator.activeThreadIDResolver = { _ in resolvedThreadID }
        await load(coordinator, makeWidget(multiThread: true))
        coordinator.didChangeView(.thread)
        await waitUntil("thread A to resolve") { coordinator.activeThreadId == "A" }

        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        try Data("file".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let attachment = LCUIChatAttachment(
            fileName: "invoice.pdf", fileURL: url, byteCount: 4, contentType: .pdf, kind: .document)
        let gate = AsyncGate()
        coordinator.attachmentMessageSender = { _ in
            await gate.wait()
            throw NSError(domain: "upload-test", code: 1)
        }

        coordinator.stageAttachment(attachment)
        coordinator.sendAttachment(caption: "Please review", attachment: attachment)
        resolvedThreadID = "B"
        coordinator.didChangeView(.loadingThread)
        coordinator.didChangeView(.thread)
        await waitUntil("thread B to resolve") { coordinator.activeThreadId == "B" }

        await gate.open()
        await waitUntil("failed upload to finish") { !coordinator.isAttachmentSending }
        XCTAssertNil(coordinator.composerAttachment)
        XCTAssertEqual(coordinator.composerText, "")
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))

        resolvedThreadID = "A"
        coordinator.didChangeView(.loadingThread)
        coordinator.didChangeView(.thread)
        await waitUntil("failed draft to restore in thread A") { coordinator.composerAttachment == attachment }
        XCTAssertEqual(coordinator.composerText, "Please review")
        coordinator.onDisappear()
    }

    func testFailedAttachmentDoesNotSendTextMessage() async {
        let payload = MMLivechatBasicPayload(fileName: "invoice.pdf", data: Data("file".utf8))
        var messages: [MMLivechatBasicPayload] = []

        do {
            try await ChatSwiftUICoordinator.sendAttachmentThenText(payload, text: "Please review") { message in
                messages.append(message)
                throw NSError(domain: "attachment-test", code: 1)
            }
            XCTFail("Expected the attachment send to fail")
        } catch ChatSwiftUICoordinator.AttachmentSendFailure.attachment {
            XCTAssertEqual(messages.count, 1)
            XCTAssertNotNil(messages.first?.attachment)
        } catch {
            XCTFail("Unexpected send error: \(error)")
        }
    }

    func testPickedAttachmentWaitsForSendAndReplacedFileIsDiscarded() throws {
        let coordinator = makeCoordinator()
        let firstURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        let secondURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        try Data("first".utf8).write(to: firstURL)
        try Data("second".utf8).write(to: secondURL)
        defer {
            try? FileManager.default.removeItem(at: firstURL)
            try? FileManager.default.removeItem(at: secondURL)
        }
        let first = LCUIChatAttachment(
            fileName: "first.pdf", fileURL: firstURL, byteCount: 5, contentType: .pdf, kind: .document)
        let second = LCUIChatAttachment(
            fileName: "second.pdf", fileURL: secondURL, byteCount: 6, contentType: .pdf, kind: .document)

        coordinator.stageAttachment(first)
        XCTAssertEqual(coordinator.composerAttachment, first)
        XCTAssertTrue(FileManager.default.fileExists(atPath: firstURL.path))

        coordinator.stageAttachment(second)
        XCTAssertEqual(coordinator.composerAttachment, second)
        XCTAssertFalse(FileManager.default.fileExists(atPath: firstURL.path))

        coordinator.onDisappear()
        XCTAssertNil(coordinator.composerAttachment)
        XCTAssertFalse(FileManager.default.fileExists(atPath: secondURL.path))
    }

    func testSwitchingThreadsDiscardsPendingAttachment() async throws {
        let coordinator = makeCoordinator()
        await load(coordinator, makeWidget(multiThread: true))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        try Data("file".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let attachment = LCUIChatAttachment(
            fileName: "invoice.pdf", fileURL: url, byteCount: 4, contentType: .pdf, kind: .document)

        coordinator.stageAttachment(attachment)
        coordinator.didChangeView(.loadingThread)

        XCTAssertNil(coordinator.composerAttachment)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testRepeatedResolvedThreadEventKeepsStagedAttachment() async throws {
        let coordinator = makeCoordinator()
        coordinator.activeThreadIDResolver = { _ in "thread-A" }
        await load(coordinator, makeWidget(multiThread: true))
        coordinator.didChangeView(.thread)
        await waitUntil("thread A to resolve") { coordinator.activeThreadId == "thread-A" }

        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        try Data("file".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let attachment = LCUIChatAttachment(
            fileName: "invoice.pdf", fileURL: url, byteCount: 4, contentType: .pdf, kind: .document)
        coordinator.stageAttachment(attachment)

        coordinator.didChangeView(.thread)
        await settle()

        XCTAssertEqual(coordinator.activeThreadId, "thread-A")
        XCTAssertEqual(coordinator.composerAttachment, attachment)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        coordinator.onDisappear()
    }

    func testDirectThreadSwitchDiscardsPreviousThreadsAttachment() async throws {
        var resolvedThreadID = "thread-A"
        let coordinator = makeCoordinator()
        coordinator.activeThreadIDResolver = { _ in resolvedThreadID }
        await load(coordinator, makeWidget(multiThread: true))
        coordinator.didChangeView(.thread)
        await waitUntil("thread A to resolve") { coordinator.activeThreadId == "thread-A" }

        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        try Data("file".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let attachment = LCUIChatAttachment(
            fileName: "invoice.pdf", fileURL: url, byteCount: 4, contentType: .pdf, kind: .document)
        coordinator.stageAttachment(attachment)

        resolvedThreadID = "thread-B"
        coordinator.didChangeView(.thread)
        await waitUntil("thread B to resolve") { coordinator.activeThreadId == "thread-B" }

        XCTAssertNil(coordinator.composerAttachment)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testFailedThreadSwitchRetainsPreviousThreadsAttachmentForReopen() async throws {
        var lookupCount = 0
        let coordinator = makeCoordinator()
        coordinator.activeThreadIDResolver = { _ in
            lookupCount += 1
            if lookupCount == 2 { throw NSError(domain: "thread-lookup", code: 2) }
            return "thread-A"
        }
        await load(coordinator, makeWidget(multiThread: true))
        coordinator.didChangeView(.thread)
        await waitUntil("thread A to resolve") { coordinator.activeThreadId == "thread-A" }

        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        try Data("file".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let attachment = LCUIChatAttachment(
            fileName: "invoice.pdf", fileURL: url, byteCount: 4, contentType: .pdf, kind: .document)
        coordinator.stageAttachment(attachment)

        coordinator.didChangeView(.thread)
        await waitUntil("thread lookup to fail") { lookupCount == 2 && coordinator.bannerMessage != nil }

        XCTAssertNil(coordinator.composerAttachment)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))

        coordinator.didChangeView(.thread)
        await waitUntil("thread A to reopen with its attachment") {
            coordinator.activeThreadId == "thread-A" && coordinator.composerAttachment == attachment
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
    }

    func testDirectThreadSwitchKeepsAttachmentPickedDuringLookup() async throws {
        let gate = AsyncGate()
        var resolvedThreadID = "thread-A"
        let coordinator = makeCoordinator()
        coordinator.activeThreadIDResolver = { _ in
            if resolvedThreadID == "thread-B" { await gate.wait() }
            return resolvedThreadID
        }
        await load(coordinator, makeWidget(multiThread: true))
        coordinator.didChangeView(.thread)
        await waitUntil("thread A to resolve") { coordinator.activeThreadId == "thread-A" }

        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        try Data("file".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let attachment = LCUIChatAttachment(
            fileName: "invoice.pdf", fileURL: url, byteCount: 4, contentType: .pdf, kind: .document)

        resolvedThreadID = "thread-B"
        coordinator.didChangeView(.thread)
        coordinator.stageAttachment(attachment)
        await gate.open()
        await waitUntil("thread B to resolve") { coordinator.activeThreadId == "thread-B" }

        XCTAssertEqual(coordinator.composerAttachment, attachment)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        coordinator.onDisappear()
    }

    // MARK: - Drafts

    func testDraftsFollowTheirThreadAcrossDirectThreadSwitches() async {
        var resolvedThreadID = "A"
        let coordinator = makeCoordinator()
        coordinator.activeThreadIDResolver = { _ in resolvedThreadID }
        await load(coordinator, makeWidget(multiThread: true))
        coordinator.didChangeView(.thread)
        await waitUntil("thread A to resolve") { coordinator.activeThreadId == "A" }

        coordinator.composerText = "draft for A"
        coordinator.textDidChange("draft for A")
        resolvedThreadID = "B"
        coordinator.didChangeView(.loadingThread)
        XCTAssertEqual(coordinator.composerText, "")
        XCTAssertNil(coordinator.pendingDraft)
        coordinator.didChangeView(.thread)
        await waitUntil("thread B to resolve") { coordinator.activeThreadId == "B" }
        XCTAssertEqual(coordinator.composerText, "")

        coordinator.composerText = "draft for B"
        resolvedThreadID = "A"
        coordinator.didChangeView(.thread)
        await waitUntil("thread A to resolve again") { coordinator.activeThreadId == "A" }
        XCTAssertEqual(coordinator.composerText, "draft for A")

        resolvedThreadID = "B"
        coordinator.didChangeView(.loadingThread)
        coordinator.didChangeView(.thread)
        await waitUntil("thread B to resolve again") { coordinator.activeThreadId == "B" }
        XCTAssertEqual(coordinator.composerText, "draft for B")
    }

    func testLateThreadResolutionCannotRestoreADraftIntoAnotherThread() async {
        let gate = AsyncGate()
        let staleResolverReturned = expectation(description: "the canceled thread lookup returned")
        var requestCount = 0
        let coordinator = makeCoordinator()
        coordinator.activeThreadIDResolver = { _ in
            requestCount += 1
            if requestCount == 2 {
                await gate.wait()
                staleResolverReturned.fulfill()
                return "A"
            }
            return requestCount == 1 ? "A" : "B"
        }
        await load(coordinator, makeWidget(multiThread: true))
        coordinator.didChangeView(.thread)
        await waitUntil("thread A to resolve") { coordinator.activeThreadId == "A" }
        coordinator.composerText = "draft for A"

        coordinator.didChangeView(.loadingThread)
        coordinator.didChangeView(.thread)
        await waitUntil("the second resolution to start") { requestCount == 2 }
        coordinator.didChangeView(.loadingThread)
        coordinator.didChangeView(.thread)
        await waitUntil("thread B to resolve") { coordinator.activeThreadId == "B" }
        await gate.open()
        await fulfillment(of: [staleResolverReturned], timeout: 5)
        await settle()

        XCTAssertEqual(coordinator.activeThreadId, "B")
        XCTAssertEqual(coordinator.composerText, "")
    }

    func testTextDidChange_ConsecutiveKeystrokes_AreCollapsedIntoOnePendingDraft() {
        let coordinator = makeCoordinator()

        coordinator.textDidChange("a")
        coordinator.textDidChange("ab")
        coordinator.textDidChange("abc")

        XCTAssertEqual(coordinator.pendingDraft, "abc")
        XCTAssertEqual(coordinator.lastSentDraft, "", "nothing is sent until the debounce elapses or a flush happens")
    }

    func testFlushDraft_SendsThePendingTextOnce() {
        let coordinator = makeCoordinator()
        coordinator.textDidChange("abc")

        coordinator.flushDraft()

        XCTAssertNil(coordinator.pendingDraft)
        XCTAssertEqual(coordinator.lastSentDraft, "abc")

        coordinator.flushDraft() // a second flush with nothing pending must not resend
        XCTAssertNil(coordinator.pendingDraft)
        XCTAssertEqual(coordinator.lastSentDraft, "abc")
    }

    func testFlushDraft_UnchangedText_IsNotResent() {
        let coordinator = makeCoordinator()
        coordinator.textDidChange("abc")
        coordinator.flushDraft()

        coordinator.textDidChange("abc")
        coordinator.flushDraft()

        XCTAssertNil(coordinator.pendingDraft)
        XCTAssertEqual(coordinator.lastSentDraft, "abc")
    }

    func testTextDidChange_ClearingTheComposer_SendsAnEmptyDraft() {
        let coordinator = makeCoordinator()
        coordinator.textDidChange("abc")
        coordinator.flushDraft()

        coordinator.textDidChange("")
        coordinator.flushDraft()

        XCTAssertEqual(coordinator.lastSentDraft, "")
        // The widget rejects empty strings, so the payload substitutes a space to clear the draft
        XCTAssertTrue("".livechatDraftPayload.interfaceValue.contains("'message': \" \""))
    }

    /// The message carries the text, so the debounced draft for it is dropped. `lastSentDraft` keeps that text
    /// rather than being cleared, so the empty composer that follows a send still clears the draft the peer sees.
    func testSend_DropsThePendingDraft_AndStillLetsTheEmptiedComposerClearThePeersDraft() {
        let coordinator = makeCoordinator()
        coordinator.textDidChange("abc")

        coordinator.send("abc")

        XCTAssertNil(coordinator.pendingDraft)
        XCTAssertEqual(coordinator.lastSentDraft, "abc")

        coordinator.textDidChange("")
        coordinator.flushDraft()

        XCTAssertEqual(coordinator.lastSentDraft, "")
    }

    func testTextDidChange_AfterTheDebounceElapses_FlushesOnItsOwn() async {
        let coordinator = makeCoordinator()

        coordinator.textDidChange("abc")

        await waitUntil("the debounced draft to be flushed") { coordinator.pendingDraft == nil }
        XCTAssertEqual(coordinator.lastSentDraft, "abc")
    }

    // MARK: - Banner and preview

    func testShareRejectsFailedHTTPResponseWithoutStagingItsBody() async throws {
        let remoteURL = URL(string: "https://example.com/\(UUID().uuidString).pdf")!
        let temporaryURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data("HTTP error body".utf8).write(to: temporaryURL)
        defer { try? FileManager.default.removeItem(at: temporaryURL) }
        let response = HTTPURLResponse(url: remoteURL, statusCode: 404, httpVersion: nil, headerFields: nil)!
        let destinationURL = URL.chatAttachmentDestinationUrl(sourceUrl: temporaryURL, suggestedFileName: response.suggestedFilename)
        defer { try? FileManager.default.removeItem(at: destinationURL) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: destinationURL.path))
        let coordinator = makeCoordinator(attachmentDownloader: { _ in (temporaryURL, response) })

        coordinator.share(remoteURL)

        await waitUntil("the share error banner") { coordinator.bannerMessage != nil }
        XCTAssertFalse(FileManager.default.fileExists(atPath: temporaryURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: destinationURL.path))
    }

    func testDismissBanner_ClearsTheMessage() {
        let coordinator = makeCoordinator()
        coordinator.handleAttachmentPickingError(.unreadable())
        XCTAssertNotNil(coordinator.bannerMessage)

        coordinator.dismissBanner()

        XCTAssertNil(coordinator.bannerMessage)
    }

    func testReplacingThreadResolutionRetryBannerWithUnrelatedBannerDoesNotRetryLookup() async {
        var lookupCount = 0
        let coordinator = makeCoordinator()
        coordinator.activeThreadIDResolver = { _ in
            lookupCount += 1
            throw NSError(domain: "thread-lookup", code: lookupCount)
        }
        await load(coordinator, makeWidget(multiThread: true))
        coordinator.didEnableControls(true)
        coordinator.didChangeView(.threadList)
        coordinator.didChangeView(.thread)
        await waitUntil("thread lookup retry banner") { coordinator.bannerMessage != nil && lookupCount == 1 }

        coordinator.handle(NSError(domain: "unrelated-banner", code: 2))
        coordinator.handleBannerTapped()
        await settle()

        XCTAssertEqual(lookupCount, 1)
        XCTAssertNil(coordinator.bannerMessage)
    }

    func testThreadResolutionRetryBannerClearsWhenAnotherResolutionStarts() async {
        var lookupCount = 0
        let coordinator = makeCoordinator()
        coordinator.activeThreadIDResolver = { _ in
            lookupCount += 1
            if lookupCount == 1 { throw NSError(domain: "thread-lookup", code: 1) }
            return "thread-B"
        }
        await load(coordinator, makeWidget(multiThread: true))
        coordinator.didEnableControls(true)
        coordinator.didChangeView(.threadList)
        coordinator.didChangeView(.thread)
        await waitUntil("thread lookup retry banner") { lookupCount == 1 && coordinator.bannerMessage != nil }

        coordinator.didChangeView(.thread)
        await waitUntil("thread B to resolve") { coordinator.activeThreadId == "thread-B" }

        XCTAssertNil(coordinator.bannerMessage)
    }

    func testDidOpenPreview_StagesRemoteDocumentLocallyUntilDismissed() async throws {
        let remoteURL = URL(string: "https://example.com/file")!
        let temporaryURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let pdfData = Data("%PDF-1.4 test".utf8)
        try pdfData.write(to: temporaryURL)
        defer { try? FileManager.default.removeItem(at: temporaryURL) }
        let response = HTTPURLResponse(
            url: remoteURL,
            statusCode: 200,
            httpVersion: nil,
            headerFields: ["Content-Type": "application/octet-stream"]
        )!
        var stagedURL: URL?
        defer {
            if let stagedURL { try? FileManager.default.removeItem(at: stagedURL) }
        }
        let coordinator = makeCoordinator(attachmentDownloader: { _ in (temporaryURL, response) })
        let attachment = ChatWebAttachment(url: remoteURL, typeString: "DOCUMENT", fileName: "identifier")!

        coordinator.didOpenPreview(forAttachment: attachment)
        if case .loading = coordinator.previewState {} else { XCTFail("Expected the preview to start loading") }
        await waitUntil("the document to be staged") { coordinator.previewAttachment != nil }

        let preview = try XCTUnwrap(coordinator.previewAttachment)
        stagedURL = preview.sourceURL
        let stagedDirectory = preview.sourceURL.deletingLastPathComponent()
        XCTAssertTrue(preview.sourceURL.isFileURL)
        XCTAssertEqual(preview.sourceURL.pathExtension, "pdf")
        XCTAssertEqual(try Data(contentsOf: preview.sourceURL), pdfData)
        XCTAssertEqual(preview.fileName, "identifier.pdf")
        XCTAssertEqual(preview.originalURL, remoteURL)
        XCTAssertEqual(preview.kind, .document)
        XCTAssertTrue(FileManager.default.fileExists(atPath: stagedDirectory.path))

        coordinator.dismissPreview()
        XCTAssertNil(coordinator.previewAttachment)
        XCTAssertFalse(FileManager.default.fileExists(atPath: stagedDirectory.path))
    }

    func testDidOpenPreview_ReplacingDocumentPreviewCleansItsStagedDirectory() async throws {
        let remoteURL = URL(string: "https://example.com/file.pdf")!
        let temporaryURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data("%PDF-1.4 test".utf8).write(to: temporaryURL)
        defer { try? FileManager.default.removeItem(at: temporaryURL) }
        let response = HTTPURLResponse(url: remoteURL, statusCode: 200, httpVersion: nil, headerFields: nil)!
        let coordinator = makeCoordinator(attachmentDownloader: { _ in (temporaryURL, response) })

        coordinator.didOpenPreview(forAttachment: ChatWebAttachment(url: remoteURL, typeString: "DOCUMENT", fileName: "file.pdf")!)
        await waitUntil("the document to be staged") { coordinator.previewAttachment != nil }
        let stagedDirectory = try XCTUnwrap(coordinator.previewAttachment?.sourceURL.deletingLastPathComponent())
        XCTAssertTrue(FileManager.default.fileExists(atPath: stagedDirectory.path))

        let imageURL = URL(string: "https://example.com/image.jpg")!
        coordinator.didOpenPreview(forAttachment: ChatWebAttachment(url: imageURL, typeString: "IMAGE", fileName: nil)!)

        XCTAssertFalse(FileManager.default.fileExists(atPath: stagedDirectory.path))
        XCTAssertEqual(coordinator.previewAttachment?.sourceURL, imageURL)
    }

    func testDidOpenPreview_LeavesImagesAndVideosOnTheirRemoteURLs() throws {
        let coordinator = makeCoordinator()
        let imageURL = URL(string: "https://example.com/image.jpg")!
        let videoURL = URL(string: "https://example.com/video.mp4")!

        coordinator.didOpenPreview(forAttachment: ChatWebAttachment(url: imageURL, typeString: "IMAGE", fileName: nil)!)
        let imagePreview = try XCTUnwrap(coordinator.previewAttachment)
        XCTAssertEqual(imagePreview.sourceURL, imageURL)
        XCTAssertEqual(imagePreview.originalURL, imageURL)

        coordinator.didOpenPreview(forAttachment: ChatWebAttachment(url: videoURL, typeString: "VIDEO", fileName: nil)!)
        let videoPreview = try XCTUnwrap(coordinator.previewAttachment)
        XCTAssertEqual(videoPreview.sourceURL, videoURL)
        XCTAssertEqual(videoPreview.originalURL, videoURL)
    }

    func testDidOpenPreview_RejectsNonHTTPURLsForEveryPreviewPath() {
        let coordinator = makeCoordinator()
        let attachments = [
            ChatWebAttachment(url: URL(fileURLWithPath: "/tmp/private.pdf"), typeString: "DOCUMENT", fileName: "private.pdf")!,
            ChatWebAttachment(url: URL(fileURLWithPath: "/tmp/private.jpg"), typeString: "IMAGE", fileName: "private.jpg")!,
            ChatWebAttachment(url: URL(string: "ftp://example.com/file.pdf")!, typeString: "DOCUMENT", fileName: "file.pdf")!
        ]

        for attachment in attachments {
            coordinator.didOpenPreview(forAttachment: attachment)
            guard case .failed(_, _, false) = coordinator.previewState else {
                return XCTFail("Expected unsupported URL scheme to fail before previewing")
            }
            XCTAssertNil(coordinator.previewAttachment)
        }
    }

    func testDidOpenPreview_ServerErrorShowsTheGenericErrorWithoutLeavingTheApp() async throws {
        let remoteURL = URL(string: "https://example.com/file.pdf")!
        let temporaryURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data("not a successful response".utf8).write(to: temporaryURL)
        defer { try? FileManager.default.removeItem(at: temporaryURL) }
        let response = HTTPURLResponse(url: remoteURL, statusCode: 403, httpVersion: nil, headerFields: nil)!
        let coordinator = makeCoordinator(attachmentDownloader: { _ in (temporaryURL, response) })

        coordinator.didOpenPreview(forAttachment: ChatWebAttachment(url: remoteURL, typeString: "DOCUMENT", fileName: "file.pdf")!)
        await waitUntil("the preview to fail") { coordinator.previewState.map(Self.isFailed) ?? false }

        guard case .failed(_, let fileName, let isConnectivityIssue) = coordinator.previewState else {
            return XCTFail("Expected the failed preview to keep an error state")
        }
        XCTAssertEqual(fileName, "file.pdf")
        XCTAssertFalse(isConnectivityIssue)
        XCTAssertNil(coordinator.previewAttachment)
        XCTAssertFalse(FileManager.default.fileExists(atPath: temporaryURL.path)) // the error body is not kept around
    }

    func testDidOpenPreview_ConnectivityFailureIsReportedAsSuch() async {
        let coordinator = makeCoordinator(attachmentDownloader: { _ in throw URLError(.notConnectedToInternet) })

        coordinator.didOpenPreview(forAttachment: ChatWebAttachment(
            url: URL(string: "https://example.com/file.pdf")!, typeString: "DOCUMENT", fileName: nil)!)
        await waitUntil("the preview to fail") { coordinator.previewState.map(Self.isFailed) ?? false }

        guard case .failed(_, _, let isConnectivityIssue) = coordinator.previewState else {
            return XCTFail("Expected the failed preview to keep an error state")
        }
        XCTAssertTrue(isConnectivityIssue)
    }

    func testDidOpenPreview_FailedStateKeepsTheRequestIdentitySoTheSheetIsUpdatedInPlace() async {
        let coordinator = makeCoordinator(attachmentDownloader: { _ in throw URLError(.timedOut) })

        coordinator.didOpenPreview(forAttachment: ChatWebAttachment(
            url: URL(string: "https://example.com/file.pdf")!, typeString: "DOCUMENT", fileName: nil)!)
        let loadingID = coordinator.previewState?.requestID
        await waitUntil("the preview to fail") { coordinator.previewState.map(Self.isFailed) ?? false }

        XCTAssertNotNil(loadingID)
        XCTAssertEqual(coordinator.previewState?.requestID, loadingID)
    }

    func testDidOpenPreview_DismissedWhileLoading_LateDownloadIsDiscarded() async throws {
        let remoteURL = URL(string: "https://example.com/file.pdf")!
        let temporaryURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data("%PDF-1.4 test".utf8).write(to: temporaryURL)
        defer { try? FileManager.default.removeItem(at: temporaryURL) }
        let response = HTTPURLResponse(url: remoteURL, statusCode: 200, httpVersion: nil, headerFields: nil)!
        let downloadStarted = expectation(description: "download started")
        let gate = AsyncGate()
        let coordinator = makeCoordinator(attachmentDownloader: { _ in
            downloadStarted.fulfill()
            await gate.wait()
            return (temporaryURL, response)
        })

        coordinator.didOpenPreview(forAttachment: ChatWebAttachment(url: remoteURL, typeString: "DOCUMENT", fileName: "file.pdf")!)
        await fulfillment(of: [downloadStarted], timeout: 5)
        coordinator.dismissPreview()
        await gate.open()

        // The download task is cancelled and its result must neither be published nor staged; it is removed instead
        await waitUntil("the late download to be discarded") { !FileManager.default.fileExists(atPath: temporaryURL.path) }
        XCTAssertNil(coordinator.previewState)
    }

    func testDidOpenPreview_StagedDocumentSurvivesTheChatCacheCleanup() async throws {
        let remoteURL = URL(string: "https://example.com/file.pdf")!
        let temporaryURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data("%PDF-1.4 test".utf8).write(to: temporaryURL)
        defer { try? FileManager.default.removeItem(at: temporaryURL) }
        let response = HTTPURLResponse(url: remoteURL, statusCode: 200, httpVersion: nil, headerFields: nil)!
        let coordinator = makeCoordinator(attachmentDownloader: { _ in (temporaryURL, response) })

        coordinator.didOpenPreview(forAttachment: ChatWebAttachment(url: remoteURL, typeString: "DOCUMENT", fileName: "file.pdf")!)
        await waitUntil("the document to be staged") { coordinator.previewAttachment != nil }
        let stagedURL = try XCTUnwrap(coordinator.previewAttachment?.sourceURL)
        XCTAssertFalse(stagedURL.path.hasPrefix(URL.chatAttachmentDestinationFolderUrl(createIfNotExist: false).path))

        await MobileMessaging.inAppChat?.cleanCache()

        XCTAssertTrue(FileManager.default.fileExists(atPath: stagedURL.path))
        coordinator.dismissPreview()
        XCTAssertFalse(FileManager.default.fileExists(atPath: stagedURL.path))
    }

    func testDidFailToRenderPreview_KeepsThePreviewOpen() throws {
        let imageURL = URL(string: "https://example.com/image.jpg")!
        let coordinator = makeCoordinator()
        coordinator.didOpenPreview(forAttachment: ChatWebAttachment(url: imageURL, typeString: "IMAGE", fileName: nil)!)

        coordinator.didFailToRenderPreview()

        // LiveChatUI shows its own error inside the preview, which stays up until the user closes it
        XCTAssertEqual(coordinator.previewAttachment?.sourceURL, imageURL)
        XCTAssertNil(coordinator.bannerMessage)
    }

    func testIsConnectivityError_OnlyMatchesNetworkReachabilityFailures() {
        XCTAssertTrue(ChatAttachmentPreviewHandler.isConnectivityError(URLError(.notConnectedToInternet)))
        XCTAssertTrue(ChatAttachmentPreviewHandler.isConnectivityError(URLError(.timedOut)))
        XCTAssertTrue(ChatAttachmentPreviewHandler.isConnectivityError(URLError(.cannotFindHost)))
        XCTAssertTrue(ChatAttachmentPreviewHandler.isConnectivityError(URLError(.networkConnectionLost)))
        XCTAssertFalse(ChatAttachmentPreviewHandler.isConnectivityError(URLError(.badServerResponse)))
        XCTAssertFalse(ChatAttachmentPreviewHandler.isConnectivityError(CocoaError(.fileWriteNoPermission)))
    }

    private static func isFailed(_ state: ChatSwiftUICoordinator.PreviewState) -> Bool {
        if case .failed = state { return true }
        return false
    }

    // MARK: - Controls and screen visibility

    func testDidEnableControls_DrivesTheComposerEnabledState() {
        let coordinator = makeCoordinator()

        coordinator.didEnableControls(true)
        XCTAssertTrue(coordinator.isComposerEnabled)

        coordinator.didEnableControls(false)
        XCTAssertFalse(coordinator.isComposerEnabled)
    }

    func testOnAppearOnDisappear_TrackChatScreenVisibility() {
        let coordinator = makeCoordinator()

        coordinator.onAppear()
        XCTAssertTrue(MobileMessaging.inAppChat?.isChatScreenVisible ?? false)

        coordinator.onDisappear()
        XCTAssertFalse(MobileMessaging.inAppChat?.isChatScreenVisible ?? true)
    }

    func testOnAppear_RegistersItselfAsTheWebViewDelegate() {
        let coordinator = makeCoordinator()

        coordinator.onAppear()

        XCTAssertTrue(MobileMessaging.inAppChat?.webViewDelegate === coordinator)
    }

    func testOnDisappear_RestoresThePreviousWebViewDelegate() {
        let coordinator = makeCoordinator()
        let previous = StubChatWebViewDelegate()
        MobileMessaging.inAppChat?.webViewDelegate = previous

        coordinator.onAppear()
        XCTAssertTrue(MobileMessaging.inAppChat?.webViewDelegate === coordinator)

        coordinator.onDisappear()
        XCTAssertTrue(MobileMessaging.inAppChat?.webViewDelegate === previous)

        MobileMessaging.inAppChat?.restoreWebViewDelegate(nil)
    }

    /// The restored holder is off screen, so it must not be handed the widget again: that would reload its web
    /// view and reopen its socket, which suppresses chat push notifications while no chat is visible.
    func testOnDisappear_DoesNotPushTheWidgetIntoTheRestoredDelegate() {
        let coordinator = makeCoordinator()
        let previous = StubChatWebViewDelegate()
        MobileMessaging.inAppChat?.webViewDelegate = previous
        coordinator.onAppear()
        MobileMessaging.inAppChat?.chatWidget = makeWidget(multiThread: false)
        previous.didLoadCount = 0

        coordinator.onDisappear()

        XCTAssertTrue(MobileMessaging.inAppChat?.webViewDelegate === previous)
        XCTAssertEqual(previous.didLoadCount, 0)

        MobileMessaging.inAppChat?.restoreWebViewDelegate(nil)
    }

    // MARK: - Chat delegate interception

    func testOnAppear_WithoutCallbacks_DoesNotInterceptTheChatDelegate() {
        let coordinator = makeCoordinator()
        let previous = StubChatDelegate()
        install(previous)

        coordinator.onAppear()

        XCTAssertTrue(MobileMessaging.inAppChat?.delegate === previous)
        coordinator.onDisappear()
    }

    func testOnAppear_WithCallbacks_InterceptsAndOnDisappearRestoresTheChatDelegate() {
        let coordinator = makeCoordinator(callbacks: MMChatSwiftUIViewCallbacks(onChatEnabled: { _ in }))
        let previous = StubChatDelegate()
        install(previous)

        coordinator.onAppear()
        XCTAssertTrue(MobileMessaging.inAppChat?.delegate === coordinator)

        coordinator.onDisappear()
        XCTAssertTrue(MobileMessaging.inAppChat?.delegate === previous)
    }

    func testInterceptedEvents_ReachBothTheCallbackAndThePreviousDelegate() {
        var states: [MMChatWebViewState] = []
        var enabledValues: [Bool] = []
        var counts: [Int] = []
        let coordinator = makeCoordinator(callbacks: MMChatSwiftUIViewCallbacks(
            onChatStateChange: { states.append($0) },
            onChatEnabled: { enabledValues.append($0) },
            onUnreadMessagesCountChange: { counts.append($0) }))
        let previous = StubChatDelegate()
        install(previous)
        coordinator.onAppear()

        coordinator.chatDidChange(to: .thread)
        coordinator.inAppChatIsEnabled(true)
        coordinator.didUpdateUnreadMessagesCounter(3)

        // Setting a delegate also reports the availability asynchronously, so only the presence of each event is asserted
        XCTAssertTrue(states.contains(.thread))
        XCTAssertTrue(enabledValues.contains(true))
        XCTAssertTrue(counts.contains(3))
        XCTAssertTrue(previous.states.contains(.thread))
        XCTAssertTrue(previous.enabledValues.contains(true))
        XCTAssertTrue(previous.counts.contains(3))
        coordinator.onDisappear()
    }

    func testDidReceiveException_CallbackDecidesTheDisplayMode_PreviousDelegateStillInformed() {
        let coordinator = makeCoordinator(callbacks: MMChatSwiftUIViewCallbacks(onChatException: { _ in .noDisplay }))
        let previous = StubChatDelegate()
        previous.displayMode = .displayDefaultAlert
        install(previous)
        coordinator.onAppear()

        let displayMode = coordinator.didReceiveException(MMChatException(code: 1, name: "test", message: nil))

        XCTAssertEqual(displayMode, .noDisplay)
        XCTAssertEqual(previous.exceptions.count, 1)
        coordinator.onDisappear()
    }

    func testGetJWT_PrefersTheCallbackOverThePreviousDelegate() {
        // Both coordinators are made before the delegate is installed: `makeCoordinator` restarts the SDK
        let withProvider = makeCoordinator(callbacks: MMChatSwiftUIViewCallbacks(
            jwtProvider: { "callback-jwt" },
            onChatEnabled: { _ in }))
        let withoutProvider = ChatSwiftUICoordinator(callbacks: MMChatSwiftUIViewCallbacks(onChatEnabled: { _ in }))
        let previous = StubChatDelegate()
        previous.jwt = "previous-jwt"
        install(previous)

        withProvider.onAppear()
        XCTAssertEqual(withProvider.getJWT(), "callback-jwt")
        withProvider.onDisappear()

        withoutProvider.onAppear()
        XCTAssertEqual(withoutProvider.getJWT(), "previous-jwt")
        withoutProvider.onDisappear()
    }

    // MARK: - Remote and setup errors

    func testDidReceive_ConnectivityError_ShowsANonDismissingBanner() async {
        shortenBannerDisplayDuration()
        let coordinator = makeCoordinator()

        coordinator.didReceive(.noInternetConnectionError)
        await waitUntil("the connectivity banner") { coordinator.bannerMessage != nil }

        try? await Task.sleep(nanoseconds: 1_500 * NSEC_PER_MSEC) // past the auto-dismiss duration
        XCTAssertNotNil(coordinator.bannerMessage, "connectivity banners stay until the network is back")
    }

    func testDidReceive_GenericError_BannerAutoDismisses() async {
        shortenBannerDisplayDuration()
        let coordinator = makeCoordinator()

        coordinator.didReceive(.jsError)
        await waitUntil("the error banner") { coordinator.bannerMessage != nil }

        await waitUntil("the error banner to auto-dismiss") { coordinator.bannerMessage == nil }
    }

    func testDidReceive_NoErrors_ClearsErrorAndBanner() async throws {
        let coordinator = makeCoordinator()
        try XCTSkipUnless(MMInAppChatService.sharedInstance?.isNetworkReachable ?? false,
                          "without network, no errors is reported as a connectivity banner instead")
        coordinator.didDetectWrongSetup(.noWidget)
        coordinator.didReceive(.jsError)
        await waitUntil("the error state") { coordinator.error != nil && coordinator.bannerMessage != nil }

        coordinator.didReceive(.none)

        await waitUntil("the errors to be cleared") { coordinator.error == nil && coordinator.bannerMessage == nil }
    }

    func testDidReceive_ExceptionHandledByDelegate_SuppressesTheBanner() async {
        let coordinator = makeCoordinator()
        let delegate = StubChatDelegate()
        delegate.displayMode = .noDisplay
        install(delegate)

        coordinator.didReceive(.jsError)

        await waitUntil("the delegate to be asked") { delegate.exceptions.count == 1 }
        XCTAssertNil(coordinator.bannerMessage)
    }

    func testDidDetectWrongSetup_PublishesAFullScreenError() async {
        let coordinator = makeCoordinator()

        coordinator.didDetectWrongSetup(.noWidget)

        await waitUntil("the full screen error") { coordinator.error != nil }
    }

    func testDidLoad_ClearsAPreviouslyReportedSetupError() async {
        let coordinator = makeCoordinator()
        coordinator.didDetectWrongSetup(.noWidget)
        await waitUntil("the full screen error") { coordinator.error != nil }

        await load(coordinator, makeWidget(multiThread: false))

        XCTAssertNil(coordinator.error)
    }

    // MARK: - Banner timer

    /// A connectivity banner never auto-dismisses, so it only disappears here if the replaced banner's timer was left running.
    func testShowingANewBanner_CancelsThePreviousAutoDismiss() async {
        shortenBannerDisplayDuration()
        let coordinator = makeCoordinator()
        coordinator.handleAttachmentPickingError(.unreadable()) // auto-dismissing

        coordinator.didReceive(.noInternetConnectionError)
        await waitUntil("the connectivity banner") { coordinator.bannerMessage != nil }

        try? await Task.sleep(nanoseconds: 1_500 * NSEC_PER_MSEC) // past the first banner's deadline
        XCTAssertNotNil(coordinator.bannerMessage)
    }

    // MARK: - Draft failures

    func testFlushDraft_FailedSend_RollsBackSoTheNextKeystrokeResends() async {
        let coordinator = makeCoordinator()
        coordinator.webViewHandler.currentViewState = .thread // the widget counts as loaded, so the draft reaches validation right away
        let tooLongDraft = String(repeating: "a", count: Int(ChatAttachmentUtils.DefaultMaxTextLength) + 1)

        coordinator.textDidChange(tooLongDraft)
        coordinator.flushDraft()
        XCTAssertEqual(coordinator.lastSentDraft, tooLongDraft)

        await waitUntil("the rejected draft to be rolled back") { coordinator.lastSentDraft == "" }
    }
}

/// Stands in for a chat surface that held the `webViewDelegate` role before the coordinator claimed it,
/// counting the widget pushes it receives.
private final class StubChatWebViewDelegate: ChatWebViewDelegate {
    var didLoadCount = 0

    func didLoad(_ widget: ChatWidget) { didLoadCount += 1 }
    func didReceive(_ errors: MMChatRemoteError) {}
    func didDetectWrongSetup(_ localError: MMChatLocalError) {}
    func didEnableControls(_ enabled: Bool) {}
    func didShowComposeBar(_ visible: Bool) {}
    func didOpenPreview(forAttachment attachment: ChatWebAttachment) {}
    func didChangeView(_ state: MMChatWebViewState) {}
    @MainActor func sendContextualData(_ contextualData: ContextualData) async throws {}
}

/// Suspends an async caller until `open()` is called, to hold a fake download in flight.
private actor AsyncGate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        guard !isOpen else { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func open() {
        isOpen = true
        waiters.forEach { $0.resume() }
        waiters.removeAll()
    }
}

/// Stands in for the integrator's `MMInAppChatDelegate`, recording the events it is forwarded.
private final class StubChatDelegate: NSObject, MMInAppChatDelegate {
    var states: [MMChatWebViewState] = []
    var enabledValues: [Bool] = []
    var counts: [Int] = []
    var exceptions: [MMChatException] = []
    var displayMode: MMChatExceptionDisplayMode = .displayDefaultAlert
    var jwt: String?

    func chatDidChange(to state: MMChatWebViewState) { states.append(state) }
    func inAppChatIsEnabled(_ enabled: Bool) { enabledValues.append(enabled) }
    func didUpdateUnreadMessagesCounter(_ count: Int) { counts.append(count) }
    func didReceiveException(_ exception: MMChatException) -> MMChatExceptionDisplayMode {
        exceptions.append(exception)
        return displayMode
    }
    func getJWT() -> String? { jwt }
}
