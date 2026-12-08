//
//  ChatSwiftUICoordinator.swift
//  MobileMessaging
//
//  Copyright (c) 2016-2026 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

import Foundation
import UIKit
import WebKit
import SwiftUI
import LiveChatUI

// This coordinator bridges the "new design" LivechatUI, SwiftUI based, to InAppChat logic.
@MainActor
final class ChatSwiftUICoordinator: NSObject, ObservableObject, NamedLogger {
    typealias PreviewState = ChatAttachmentPreviewHandler.PreviewState
    typealias AttachmentDownloader = ChatAttachmentPreviewHandler.AttachmentDownloader
    // Use the same shade as the native theme while the widget has yet to paint.
    static let darkBackingColor = UIColor(LCUIChatTheme.Colors.dark.background)

    static func backingColor(for mode: LCUIChatTheme.ColorMode) -> UIColor {
        mode == .dark ? darkBackingColor : .white
    }

    static func resolvedUIMode() -> LCUIChatTheme.ColorMode {
        guard let chat = MobileMessaging.inAppChat else { return colorMode(for: .unspecified) }
        return chat.uiMode == .auto ? colorMode(for: chat.interfaceStyle) : chat.uiMode
    }

    /// `.unspecified` follows the active host window, including an app-level style override.
    private static func colorMode(for style: UIUserInterfaceStyle) -> LCUIChatTheme.ColorMode {
        switch style {
        case .light: return .light
        case .dark: return .dark
        case .unspecified: return systemInterfaceStyle == .dark ? .dark : .light
        @unknown default: return systemInterfaceStyle == .dark ? .dark : .light
        }
    }

    private static var systemInterfaceStyle: UIUserInterfaceStyle {
        (UIApplication.shared.mmkeyWindow?.traitCollection ?? UITraitCollection.current).userInterfaceStyle
    }

    @Published var isComposerEnabled: Bool = false
    @Published var isComposerVisible: Bool = false
    @Published private(set) var isChattingInMultithread: Bool = false
    @Published var isMultithreadWidget: Bool = false
    @Published var error: LCUIChatError?
    @Published private(set) var bannerMessage: Text?
    private var canRetryThreadResolution = false
    @Published private(set) var previewState: PreviewState?
    var previewAttachment: LCUIChatPreviewAttachment? {
        guard case .ready(_, let attachment) = previewState else { return nil }
        return attachment
    }
    let attachmentDownloader: AttachmentDownloader?
    lazy var attachmentURLSession: URLSession = {
        let config = MobileMessaging.urlSessionConfiguration
        config.timeoutIntervalForResource = 20
        config.timeoutIntervalForRequest = 20
        return URLSession(configuration: config)
    }()
    private var configuredTheme: LCUIChatTheme = .default
    lazy var attachmentPreviewHandler = ChatAttachmentPreviewHandler(
        session: attachmentURLSession,
        attachmentDownloader: attachmentDownloader,
        onStateChange: { [weak self] state in self?.previewState = state },
        onError: { [weak self] message in self?.logError(message) })
    @Published var theme: LCUIChatTheme = .default
    var onThemeChanged: (() -> Void)?
    var onNavigationStateChanged: (() -> Void)?
    @Published var texts: LCUIChatTexts = .init()
    @Published private(set) var layoutDirection: LayoutDirection = MMLanguage.sessionLanguage.isRightToLeft ? .rightToLeft : .leftToRight
    @Published var configuredConstraints: LCUIChatConstraints = .init()
    @Published var widgetAttachmentSettings: ChatWidgetAttachmentSettings?
    /// Owned here rather than by the composer: LiveChatUI removes the composer while the threads list is shown, which would otherwise drop its text.
    @Published var composerText: String = ""
    /// The picker stages a file here until Send is tapped or the user removes it.
    @Published var composerAttachment: LCUIChatAttachment?
    @Published var isAttachmentSending = false
    private var draftsByThreadId: [String: String] = [:]
    private var failedAttachmentsByThreadId: [String: LCUIChatAttachment] = [:]
    private struct ThreadHandoff {
        let threadId: String
        let attachment: LCUIChatAttachment?
    }
    private var pendingThreadHandoff: ThreadHandoff?
    private var hasDisappeared = false
    @Published private(set) var activeThreadId: String?
    @Published private(set) var isCreatingNewThread = false
    private var lastObservedViewState: MMChatWebViewState = .unknown
    private var activeThreadTask: Task<Void, Never>?
    private var activeThreadResolution: UInt64 = 0
    /// Changes only when the user leaves the thread on screen, for the list or another thread. Unlike `activeThreadResolution`,
    /// a duplicate THREAD notification leaves it alone, so a send can tell whether a thread without an ID is still the one shown.
    private(set) var threadContextGeneration: UInt64 = 0
    // Tests replace this before view-state callbacks to simulate delayed widget replies.
    var activeThreadIDResolver: @MainActor (ChatWebViewHandler) async throws -> String? = {
        try await $0.getActiveThread()?.id
    }
    // Tests replace the widget boundary to exercise a complete attachment submission.
    // It returns the ID of the thread the message went to, when the widget reports one.
    var attachmentMessageSender: (@MainActor (MMLivechatBasicPayload) async throws -> String?)?
    /// The texts as configured, before the widget title is applied, and the SDK defaults they were compared against, so a language change only replaces the latter.
    private var configuredTexts: LCUIChatTexts = .init()
    private var localizedDefaultTexts: LCUIChatTexts = .mmLocalizedDefault
    var widgetNavigationTitle: Text?

    var constraints: LCUIChatConstraints {
        guard let widgetAttachmentSettings else { return configuredConstraints }
        return LCUIChatConstraints(
            maximumCharacterCount: configuredConstraints.maximumCharacterCount,
            charCounterVisibleThreshold: configuredConstraints.charCounterVisibleThreshold,
            allowedFileExtensions: widgetAttachmentSettings.allowedExtensions,
            isAttachmentUploadEnabled: widgetAttachmentSettings.isEnabled,
            maximumAttachmentByteCount: Int(clamping: widgetAttachmentSettings.maxSize)
        )
    }

    /// Single-thread chats need no ID. Multi-thread chats can send to a known thread, a new thread,
    /// or the opened thread while its ID lookup is still pending.
    private var hasSendableThreadContext: Bool {
        !isMultithreadWidget || activeThreadId != nil || isCreatingNewThread || activeThreadTask != nil
    }

    var isComposerReady: Bool {
        isComposerEnabled && !isAttachmentSending && hasSendableThreadContext
    }

    private var layout: LCUIChatTheme.Layout { theme.layout }
    private var textAttachments: LCUIChatTexts.Attachments { texts.attachments }
    private var textErrors: LCUIChatTexts.Errors { texts.errors }
    /// value in navigation matches the typing text color - it cannot have dynamic contrast rules applied
    var navigationTitleColor: Color {
        theme.secondaryColor
    }

    let webView: ChatWebView
    let webViewHandler: ChatWebViewHandler
    private var chatWidget: ChatWidget? { webViewHandler.chatWidget }
    private var bannerDismissTask: Task<Void, Never>?
    static var bannerDisplayDuration: UInt64 = 10 // seconds, only shortened by tests. Connectivity banners are kept until the network is back instead
    private var draftTask: Task<Void, Never>?
    private(set) var pendingDraft: String?
    private(set) var lastSentDraft: String = ""
    private static let draftDebounceDuration: UInt64 = 250 * NSEC_PER_MSEC
    let callbacks: MMChatSwiftUIViewCallbacks
    weak var previousChatDelegate: MMInAppChatDelegate?
    private weak var previousWebViewDelegate: ChatWebViewDelegate?
    private var needsDelegateInterception: Bool {
        callbacks.onChatStateChange != nil || callbacks.onChatEnabled != nil ||
        callbacks.onUnreadMessagesCountChange != nil || callbacks.onChatException != nil
    }

    init(
        callbacks: MMChatSwiftUIViewCallbacks = MMChatSwiftUIViewCallbacks(),
        attachmentDownloader: AttachmentDownloader? = nil,
        initialSettings: LCUIChatSettings = .mmDefault
    ) {
        self.callbacks = callbacks
        self.attachmentDownloader = attachmentDownloader
        let webView = ChatWebView(frame: .zero)
        webView.jwtProvider = callbacks.jwtProvider
        self.webView = webView
        self.webViewHandler = ChatWebViewHandler(webView: webView)
        super.init()
        webView.navigationDelegate = self
        apply(initialSettings)
        self.isMultithreadWidget = MobileMessaging.inAppChat?.chatWidget?.multiThread ?? false
        NotificationCenter.default.addObserver(
            self, selector: #selector(appBecomeActive),
            name: UIApplication.willEnterForegroundNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(appBecomeInactive),
            name: UIApplication.didEnterBackgroundNotification, object: nil)
        // Posted, among others, by `MMInAppChatService.setLanguage(_:)`
        NotificationCenter.default.addObserver(
            self, selector: #selector(chatSettingsUpdated),
            name: NSNotification.Name(rawValue: "com.mobile-messaging.chat.settings.updated"), object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(uiModeDidChange),
            name: MMInAppChatService.uiModeDidChangeNotification, object: nil)
    }

    deinit {
        bannerDismissTask?.cancel()
        draftTask?.cancel()
        activeThreadTask?.cancel()
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func appBecomeActive() {
        Task { @MainActor [weak self] in self?.webViewHandler.restartConnection() }
    }

    @objc private func appBecomeInactive() {
        Task { @MainActor [weak self] in self?.stopConnection() }
    }

    @objc private func chatSettingsUpdated() {
        Task { @MainActor [weak self] in self?.refreshLocalizedTexts() }
    }

    @objc private func uiModeDidChange() {
        MainActor.assumeIsolated { refreshUIMode() }
    }

    /// Pushes the parts of the settings this coordinator owns. Icons stay with the owning view, which reads them from its own stored settings when it builds its body.
    func apply(_ settings: LCUIChatSettings) {
        configuredTheme = settings.theme
        applyTheme()
        refreshLayoutDirection()
        configuredTexts = settings.texts
        localizedDefaultTexts = .mmLocalizedDefault
        applyTexts()
        configuredConstraints = settings.constraints
    }

    // A configured theme (from app side) has priority over widget values, which has over default's
    func applyTheme() {
        let defaultTheme = LCUIChatTheme.default
        let lightColor: Color
        if configuredTheme.lightPrimaryColor != defaultTheme.lightPrimaryColor {
            lightColor = configuredTheme.lightPrimaryColor
        } else if let lightHexString = chatWidget?.lightPrimaryColor {
            lightColor = Color(UIColor(hexString: lightHexString))
        } else {
            lightColor = defaultTheme.lightPrimaryColor
        }
        let darkColor: Color
        if configuredTheme.darkPrimaryColor != defaultTheme.darkPrimaryColor {
            darkColor = configuredTheme.darkPrimaryColor
        } else if let darkHexString = chatWidget?.darkPrimaryColor {
            darkColor = Color(UIColor(hexString: darkHexString))
        } else {
            darkColor = defaultTheme.darkPrimaryColor
        }
        theme = LCUIChatTheme(
            lightPrimaryColor: lightColor,
            darkPrimaryColor: darkColor,
            currentColorMode: theme.currentColorMode,
            layout: configuredTheme.layout,
            banner: configuredTheme.banner)
        refreshUIMode()
    }

    private func refreshUIMode() {
        let mode = Self.resolvedUIMode()
        theme.currentColorMode = mode
        let backingColor = Self.backingColor(for: mode)
        webView.isOpaque = false
        webView.backgroundColor = backingColor
        webView.scrollView.backgroundColor = backingColor
        onThemeChanged?()
    }

    /// Re-reads the SDK's localized strings for the current session language. Texts the integrator customised are kept as they are.
    func refreshLocalizedTexts() {
        refreshLayoutDirection()
        let newDefaults = LCUIChatTexts.mmLocalizedDefault
        configuredTexts = configuredTexts.relocalized(from: localizedDefaultTexts, to: newDefaults)
        localizedDefaultTexts = newDefaults
        applyTexts()
    }

    func applyTexts() {
        texts = widgetNavigationTitle.map { configuredTexts.withNavigationTitle($0) } ?? configuredTexts
    }

    private func refreshLayoutDirection() {
        layoutDirection = MMLanguage.sessionLanguage.isRightToLeft ? .rightToLeft : .leftToRight
    }

    func onAppear() {
        hasDisappeared = false
        MobileMessaging.inAppChat?.isChatScreenVisible = true
        MobileMessaging.inAppChat?.resetMessageCounter()
        if needsDelegateInterception, MobileMessaging.inAppChat?.delegate !== self {
            previousChatDelegate = MobileMessaging.inAppChat?.delegate
            MobileMessaging.inAppChat?.delegate = self
        }
        guard MobileMessaging.inAppChat?.webViewDelegate !== self else { return }
        // Registration for `webViewDelegate` happens here and not the `init` above because `init` may construct the owning view several times, thus risking registering the delegate on a weak discarded instance. `onAppear` follows more closely the SwiftUI lifecycle
        previousWebViewDelegate = MobileMessaging.inAppChat?.webViewDelegate
        MobileMessaging.inAppChat?.webViewDelegate = self
        MobileMessaging.inAppChat?.validateSetup()
    }

    func onDisappear() {
        hasDisappeared = true
        invalidateActiveThreadResolution()
        composerAttachment?.discard()
        composerAttachment = nil
        failedAttachmentsByThreadId.values.forEach { $0.discard() }
        failedAttachmentsByThreadId.removeAll()
        MobileMessaging.inAppChat?.isChatScreenVisible = false
        if MobileMessaging.inAppChat?.delegate === self {
            MobileMessaging.inAppChat?.delegate = previousChatDelegate
        }
        if MobileMessaging.inAppChat?.webViewDelegate === self {
            // Restored without notifying the previous holder: it is off screen, and a widget push would reload its web view
            MobileMessaging.inAppChat?.restoreWebViewDelegate(previousWebViewDelegate)
        }
    }

    func handleBackAction() -> Bool {
        guard isChattingInMultithread else { return true }
        showThreadsList()
        return false
    }

    func restartConnection() {
        error = nil
        showBanner(nil)
        webViewHandler.restartConnection()
    }

    // Dismisses a banner immediately, regardless of its auto-dismiss timer.
    func dismissBanner() {
        showBanner(nil)
    }

    func handleBannerTapped() {
        guard canRetryThreadResolution else {
            dismissBanner()
            return
        }
        canRetryThreadResolution = false
        showBanner(nil)
        trackDraftThread(for: .thread)
    }

    // Single entry point for the error banner, so its auto-dismissal is never left dangling
    func showBanner(
        _ message: Text?,
        autoDismissing: Bool = true,
        allowsThreadResolutionRetry: Bool = false
    ) {
        bannerDismissTask?.cancel()
        bannerDismissTask = nil
        canRetryThreadResolution = message != nil && allowsThreadResolutionRetry
        bannerMessage = message
        guard message != nil, autoDismissing else { return }
        bannerDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: Self.bannerDisplayDuration * NSEC_PER_SEC)
            guard !Task.isCancelled else { return }
            self?.bannerMessage = nil
        }
    }

    func stopConnection() {
        webViewHandler.stopConnection()
    }

    func didSubmit(_ text: String) {
        // Drop the debounced caption draft. The composer's subsequent empty text clears the peer's draft.
        draftTask?.cancel()
        draftTask = nil
        pendingDraft = nil
        lastSentDraft = text
    }

    func send(_ text: String) {
        guard hasSendableThreadContext else {
            showBanner(textErrors.defaultError, autoDismissing: !canRetryThreadResolution)
            return
        }
        didSubmit(text)
        Task { [weak self] in
            guard let self else { return }
            do {
                try await self.webViewHandler.send(text.livechatBasicPayload)
            } catch {
                self.handle(error)
            }
        }
    }

    // Keystrokes are debounced, and a draft failure is logged but never banner worthy
    func textDidChange(_ text: String) {
        pendingDraft = text
        draftTask?.cancel()
        draftTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: Self.draftDebounceDuration)
            guard !Task.isCancelled else { return }
            self?.flushDraft()
        }
    }

    func flushDraft() {
        draftTask?.cancel()
        draftTask = nil
        // The widget may still be on the previous thread while the new one is loading.
        guard !isMultithreadWidget || activeThreadId != nil else { return }
        guard let text = pendingDraft else { return }
        pendingDraft = nil
        guard text != lastSentDraft else { return }
        let previouslySentDraft = lastSentDraft
        let threadResolution = activeThreadResolution
        lastSentDraft = text
        webViewHandler.sendDraft(text, completion: { error in
            guard let error else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.logChatFailure(error, whileDoing: "sending a draft")
                // A failure for an older draft is ignored: a newer one has already taken its place
                guard self.activeThreadResolution == threadResolution, self.lastSentDraft == text else { return }
                // Rolling back is all that is done here: nothing re-queues a draft, since only a keystroke or
                // leaving the screen flushes one. It lets the next keystroke push this text again
                self.lastSentDraft = previouslySentDraft
            }
        })
    }

    func showThreadsList() {
        Task { [weak self] in
            guard let self else { return }
            do {
                try await self.webViewHandler.showThreadsList()
            } catch {
                self.handle(error)
            }
        }
    }

    func setLanguage(_ language: MMLanguage) async throws {
        try await webViewHandler.setLanguage(language)
        refreshLocalizedTexts() // the native composer and pickers are not part of the widget
    }

    func setWidgetTheme(_ themeName: String) async throws {
        try await webViewHandler.setWidgetTheme(themeName)
    }

    func sendContextualData(_ metadata: String, multiThreadStrategy: MMChatMultiThreadStrategy) async throws {
        try await webViewHandler.sendContextualData(metadata, multiThreadStrategy: multiThreadStrategy)
    }

    func send(_ payload: MMLivechatPayload) async throws {
        try await webViewHandler.send(payload)
    }

    func getThreads() async throws -> [MMLiveChatThread] {
        try await webViewHandler.getThreads()
    }

    func openThread(with id: String) async throws -> MMLiveChatThread {
        try await webViewHandler.openThread(with: id)
    }

    func getActiveThread() async throws -> MMLiveChatThread? {
        try await webViewHandler.getActiveThread()
    }

    func createThread(_ payload: MMLivechatPayload) async throws -> MMLiveChatThread {
        try await webViewHandler.createThread(payload)
    }

    func openNewThread() async throws {
        try await webViewHandler.openNewThread()
    }

    func reset() {
        webViewHandler.reset()
    }

    private func logChatFailure(_ error: Error, whileDoing context: String) {
        let nsError = error as NSError
        // Only an API request failure carries a `reason`: for every other error the localized description is
        // the one holding the details, so it is the fallback rather than nothing at all
        let detail = (nsError.userInfo[MMChatLocalError.reasonKey] as? String) ?? nsError.localizedDescription
        logError("\(context) failed: \(nsError.domain) \(nsError.code) - \(detail)")
    }

    // Failures of the widget methods called internally (sending a message, an attachment, navigating threads).
    // They are not part of `MMChatRemoteError`, so they reach the banner from here
    func handle(
        _ error: Error?,
        message: Text? = nil,
        autoDismissing: Bool = true,
        allowsThreadResolutionRetry: Bool = false
    ) {
        guard let error else { return }
        logChatFailure(error, whileDoing: "a widget request")
        let nsError = error as NSError
        let exception = (error as? MMChatException) ?? MMChatException(
            code: nsError.code,
            name: nsError.domain,
            message: nsError.localizedDescription)
        guard (MMInAppChatService.sharedInstance?.delegate?.didReceiveException?(exception) ?? .displayDefaultAlert) == .displayDefaultAlert else { return }
        showBanner(
            message ?? Text(String(format: textErrors.apiErrorFormatted, "\(exception.code)")),
            autoDismissing: autoDismissing,
            allowsThreadResolutionRetry: allowsThreadResolutionRetry)
    }

    // MARK: - Per thread drafts

    private func invalidateActiveThreadResolution() {
        activeThreadTask?.cancel()
        activeThreadTask = nil
        pendingThreadHandoff?.attachment?.discard()
        pendingThreadHandoff = nil
        if canRetryThreadResolution {
            showBanner(nil)
        }
        activeThreadResolution &+= 1
    }

    private func detachDraftThread() {
        threadContextGeneration &+= 1
        composerAttachment?.discard()
        composerAttachment = nil
        if let activeThreadId {
            draftsByThreadId[activeThreadId] = composerText.isEmpty ? nil : composerText
        }
        activeThreadId = nil
        draftTask?.cancel()
        draftTask = nil
        pendingDraft = nil
        lastSentDraft = ""
        composerText = ""
    }

    func restoreFailedSubmission(caption: String, attachment: LCUIChatAttachment?, threadId: String?) {
        if hasDisappeared {
            attachment?.discard()
            if let threadId { draftsByThreadId[threadId] = caption }
            else { composerText = caption }
            return
        }
        if isMultithreadWidget, let threadId, activeThreadId != threadId {
            draftsByThreadId[threadId] = caption
            if let attachment {
                failedAttachmentsByThreadId[threadId]?.discard()
                failedAttachmentsByThreadId[threadId] = attachment
            }
            return
        }
        if composerText.isEmpty { composerText = caption }
        if composerAttachment == nil {
            composerAttachment = attachment
        } else {
            attachment?.discard()
        }
    }

    /// In multithread, the composer text is kept per thread: it is put aside when going back to the threads list, and restored when that thread is opened again.
    /// The same handoff applies when opening another thread directly, without visiting the list.
    func trackDraftThread(for state: MMChatWebViewState) {
        guard isMultithreadWidget else { return }
        let cameFromThreadList = lastObservedViewState == .threadList
        lastObservedViewState = state
        if state == .thread {
            // A direct transition from the list opens a new thread with no ID until its first message.
            // New thread: THREAD_LIST -> THREAD
            // Existing thread: THREAD_LIST -> LOADING_THREAD -> THREAD
            // Single thread just remain in LOADING -> SINGLE_MODE_THREAD
            if cameFromThreadList { isCreatingNewThread = true }
        } else {
            isCreatingNewThread = false
        }
        switch state {
        case .threadList, .loadingThread:
            invalidateActiveThreadResolution()
            detachDraftThread()
        case .thread:
            // Duplicate THREAD notifications can arrive while getActiveThread() is still pending.
            // Keep the current lookup alive so it cannot lose the draft or attachment handoff.
            guard case nil = activeThreadTask else { return }
            invalidateActiveThreadResolution()
            let previousThreadId = activeThreadId
            let previousAttachment = composerAttachment
            if let previousThreadId {
                threadContextGeneration &+= 1
                draftsByThreadId[previousThreadId] = composerText.isEmpty ? nil : composerText
                pendingThreadHandoff = ThreadHandoff(threadId: previousThreadId, attachment: previousAttachment)
                composerAttachment = nil
                activeThreadId = nil
                draftTask?.cancel()
                draftTask = nil
                pendingDraft = nil
                lastSentDraft = ""
                composerText = ""
            }
            let resolution = activeThreadResolution
            let handler = webViewHandler
            let resolve = activeThreadIDResolver
            activeThreadTask = Task { @MainActor [weak self] in
                let id: String?
                do {
                    id = try await resolve(handler)
                } catch {
                    guard !Task.isCancelled, let self, self.activeThreadResolution == resolution else { return }
                    self.activeThreadTask = nil
                    if let handoff = self.pendingThreadHandoff {
                        self.pendingThreadHandoff = nil
                        if let attachment = handoff.attachment {
                            self.failedAttachmentsByThreadId[handoff.threadId]?.discard()
                            self.failedAttachmentsByThreadId[handoff.threadId] = attachment
                        }
                    }
                    self.handle(
                        error,
                        autoDismissing: false,
                        allowsThreadResolutionRetry: true)
                    return
                }
                guard !Task.isCancelled, let self, self.activeThreadResolution == resolution else { return }
                self.activeThreadTask = nil
                guard let id else {
                    self.pendingThreadHandoff?.attachment?.discard()
                    self.pendingThreadHandoff = nil
                    self.isCreatingNewThread = true
                    return
                }
                if let handoff = self.pendingThreadHandoff {
                    self.pendingThreadHandoff = nil
                    if id == handoff.threadId, self.composerAttachment == nil {
                        self.composerAttachment = handoff.attachment
                    } else {
                        handoff.attachment?.discard()
                    }
                }
                self.isCreatingNewThread = false
                self.activeThreadId = id
                // Whatever was typed while the thread was being resolved wins over the stored draft
                if self.composerText.isEmpty, let draft = self.draftsByThreadId[id] {
                    self.composerText = draft
                }
                if self.composerAttachment == nil, let attachment = self.failedAttachmentsByThreadId.removeValue(forKey: id) {
                    self.composerAttachment = attachment
                }
                if let pendingDraft = self.pendingDraft {
                    if pendingDraft == self.composerText {
                        self.textDidChange(pendingDraft)
                    } else {
                        self.pendingDraft = nil
                    }
                }
            }
        default:
            break
        }
    }

    // Single source of truth for the state derived from the web view
    func applyViewState(_ state: MMChatWebViewState) {
        guard chatWidget != nil else { return }
        if isMultithreadWidget {
            isComposerVisible = state == .loadingThread || state == .thread || state == .singleThreadMode
            isChattingInMultithread = state == .loadingThread || state == .thread || state == .closedThread
        } else {
            isComposerVisible = true
            isChattingInMultithread = false
        }
    }
}

