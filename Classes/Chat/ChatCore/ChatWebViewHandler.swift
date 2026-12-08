// 
//  ChatWebViewHandler.swift
//  MobileMessaging
//
//  Copyright (c) 2016-2025 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

import Foundation
import WebKit

protocol ChatWebViewHandlerProtocol: MMChatWebViewActions { }

class ChatWebViewHandler: NamedLogger {
    var webView: ChatWebView
    var chatWidget: ChatWidget?
    var eventHandler: WebEventHandlerProtocol
    private let stateQueue = DispatchQueue(label: "com.infobip.ChatWebViewHandler.stateQueue")
    private var _pendingActions: [(Error?) -> Void] = []
    private var _currentViewState = MMChatWebViewState.unknown
    private var _loadingSlot: ChatWidgetLoadSlot?
    private var _wantsToLoad = false
    private var didSetOnMessageReceivedListener = false
    private var viewStateTask: Task<Void, Never>?
    var pendingActions: [(Error?) -> Void] {
        get { stateQueue.sync { _pendingActions } }
        set { stateQueue.sync { _pendingActions = newValue } }
    }
    var currentViewState: MMChatWebViewState {
        get { stateQueue.sync { _currentViewState } }
        set { stateQueue.sync { _currentViewState = newValue } }
    }

    init(webView: ChatWebView? = nil, eventHandler: WebEventHandlerProtocol = ChatViewEventHandler()) {
        if let webView = webView {
            self.webView = webView
        } else if Thread.isMainThread { // we need to ensure ChatWebView creation (and its JS scripting logic) is only done in main thread
            self.webView = ChatWebView(frame: .zero)
        } else {
            self.webView = DispatchQueue.main.sync { ChatWebView(frame: .zero) }
        }
        self.eventHandler = eventHandler
        DispatchQueue.mmEnsureMain {
            self.webView.scriptHandler.onChatEvent = { [weak self] event, message in
                self?.eventHandler.onEvent(type: event, jsMessage: message)
            }
        }
    }
    
    deinit {
        viewStateTask?.cancel()
        self.triggerPendingActions(with: MMChatLocalError.noWidget.foundationError)
    }
}

extension ChatWebViewHandler: ChatWebViewHandlerProtocol, MMChatInternalWebViewActions {
    // MARK: - Actions
    public func sendText(_ text: String, completion: @escaping ((any Error)?) -> Void) {
        send(text.livechatBasicPayload, completion: completion)
    }

    public func sendAttachment(_ fileName: String?, data: Data, completion: @escaping ((any Error)?) -> Void) {
        let payload = MMLivechatBasicPayload(fileName: fileName, data: data)
        send(payload, completion: completion)
    }

    public func sendDraft(_ message: String?, completion: @escaping ((any Error)?) -> Void) {
        send((message ?? "").livechatDraftPayload, completion: completion)
    }

    public func send(_ payload: any MMLivechatPayload, completion: @escaping ((any Error)?) -> Void) {
        sendMessage(payload) { _, error in completion(error) }
    }

    /// Like `send`, but also reports the thread the widget put the message in, when its response includes one.
    func sendMessage(_ payload: any MMLivechatPayload, completion: @escaping (MMLiveChatThread?, (any Error)?) -> Void) {
        ensureWidgetLoaded { [weak self] error in
            guard let self = self else { completion(nil, MMChatLocalError.noWidget.foundationError);  return }
            guard let chatError = self.validatePayload(payload, isCreating: false) else {
                self.webView.sendMessage(payload) { thread, error in completion(thread, error) }
                return
            }
            completion(nil, NSError(chatError: chatError, chatPayload: payload))
        }
    }

    public func createThread(_ payload: any MMLivechatPayload, completion: @escaping (MMLiveChatThread?, (any Error)?) -> Void) {
        ensureWidgetLoaded { [weak self] error in
            guard let self = self else { completion(nil, MMChatLocalError.noWidget.foundationError);  return }
            guard let chatError = self.validatePayload(payload, isCreating: true) else {
                self.webView.createThread(payload, completion)
                return
            }
            completion(nil, NSError(chatError: chatError, chatPayload: payload))
        }
    }

    private func validateAttachment(_ basicPayload: MMLivechatBasicPayload) -> MMChatLocalError? {
        /*
         Rules:
         - Max attachment sized checked with remote widget configuration value
         - The case of both empty (text and attachment) is invalid: we cannot create a message without payload data
         - Attachments are only allowed if their upload is enabled in the remote widget configuration
         - Attachments of extensions not in the allowed types list are to be excluded
         */
        if !validateAttachmentSize(size: basicPayload.byteCount) {
            return MMChatLocalError.attachmentSizeExceeded(maxUploadAttachmentSize)
        } else if basicPayload.text?.isEmpty ?? true, basicPayload.attachment?.isEmpty ?? true {
            return .wrongPayload
        } else if !(basicPayload.attachment?.isEmpty ?? true), !(chatWidget?.attachments.isEnabled ?? false) {
            return .attachmentNotAllowed
        } else if let attachmentExtension = basicPayload.attachmentInfo?.fileExtension,
                  !(chatWidget?.attachments.allowedExtensions.contains(where: { $0.caseInsensitiveCompare(attachmentExtension) == .orderedSame }) ?? false) {
            return .attachmentNotAllowed
        }
        return nil
    }

    private func validatePayload(_ payload: MMLivechatPayload, isCreating: Bool) -> MMChatLocalError? {
        var chatError: MMChatLocalError?
        if let basicPayload = payload as? MMLivechatBasicPayload {
            if !validateTextLength(size: (basicPayload.text ?? "").count) {
                MMInAppChatService.sharedInstance?.delegate?.textLengthExceeded?(ChatAttachmentUtils.DefaultMaxTextLength)
                chatError = .messageLengthExceeded(ChatAttachmentUtils.DefaultMaxTextLength)
            } else {
                chatError = validateAttachment(basicPayload)
            }
        } else if let draftPayload = payload as? MMLivechatDraftPayload {
            if !validateTextLength(size: draftPayload.text.count) {
                MMInAppChatService.sharedInstance?.delegate?.textLengthExceeded?(ChatAttachmentUtils.DefaultMaxTextLength)
                chatError = .messageLengthExceeded(ChatAttachmentUtils.DefaultMaxTextLength)
            } else if isCreating {
                chatError = .wrongPayload // Threads cannot be created with a draft - they will not produce a conversation as result
            }
        } else if let customPayload = payload as? MMLivechatCustomPayload {
            if !validateTextLength(size: customPayload.customData.count) ||
                  !validateTextLength(size: (customPayload.agentMessage ?? "").count) ||
                  !validateTextLength(size: (customPayload.userMessage ?? "").count) {
                MMInAppChatService.sharedInstance?.delegate?.textLengthExceeded?(ChatAttachmentUtils.DefaultMaxTextLength)
                chatError = .messageLengthExceeded(ChatAttachmentUtils.DefaultMaxTextLength)
            }
        }
        return chatError
    }

    public func sendContextualData(_ metadata: String, multiThreadStrategy: MMChatMultiThreadStrategy, completion: @escaping ((any Error)?) -> Void) {
        ensureWidgetLoaded { [weak self] error in
            guard let self = self else { completion(MMChatLocalError.noWidget.foundationError);  return }
            guard let error = error else {
                self.webView.sendContextualData(metadata, multiThreadStrategy: multiThreadStrategy, completion: completion)
                return
            }
            completion(error)
        }
    }

    public func getThreads(completion: @escaping (Swift.Result<[MMLiveChatThread], Error>) -> Void) {
        ensureWidgetLoaded { [weak self] error in
            guard let self = self else { completion(.failure(MMChatLocalError.noWidget.foundationError));  return }
            guard let error = error else {
                self.webView.getThreads(completion: completion)
                return
            }
            completion(.failure(error))
        }
    }

    func openThread(with id: String, completion: @escaping (Swift.Result<MMLiveChatThread, any Error>) -> Void) {
        ensureWidgetLoaded { [weak self] error in
            guard let self = self else { completion(.failure(MMChatLocalError.noWidget.foundationError));  return }
            guard let error = error else {
                self.webView.openThread(threadId: id, completion: completion)
                return
            }
            completion(.failure(error))
        }
    }

    func getActiveThread(completion: @escaping (Swift.Result<MMLiveChatThread?, any Error>) -> Void) {
        ensureWidgetLoaded { [weak self] error in
            guard let self = self else { completion(.failure(MMChatLocalError.noWidget.foundationError));  return }
            guard let error = error else {
                self.webView.getActiveThread(completion: completion)
                return
            }
            completion(.failure(error))
        }
    }

    func reset() {
        stateQueue.async { [weak self] in
            self?._wantsToLoad = false // Cancel any pending slot acquisition before triggering
            self?.triggerPendingActions(with: MMChatLocalError.noWidget.foundationError)
            self?.stopConnection()
            DispatchQueue.main.async {
                let dataTypes = WKWebsiteDataStore.allWebsiteDataTypes()
                self?.webView.configuration.websiteDataStore.removeData(
                    ofTypes: dataTypes,
                    modifiedSince: Date.distantPast) { }
                self?.webView.isReset = true // to avoid adding js observers to a blank page
                self?.webView.load(URLRequest(url: URL(string: "about:blank")!))
                self?.webView.isLoaded = false
                self?.currentViewState = .unknown
                // Any view state work still queued belongs to the widget we are discarding: letting it run would script a blank page.
                self?.viewStateTask?.cancel()
                self?.viewStateTask = nil
                self?.didSetOnMessageReceivedListener = false
            }
        }
    }

    func triggerPendingActions(with error: Error?) {
        stateQueue.async { [weak self] in
            guard let self = self else { return }
            let actions = self._pendingActions
            self._pendingActions.removeAll()
            self._loadingSlot?.release() // Release the global loading slot before firing callbacks
            self._loadingSlot = nil
            DispatchQueue.main.async {
                if let error = error {
                    self.logError(error.localizedDescription)
                }
                actions.forEach { $0(error) }
            }
        }
    }

    // MARK: - Chat setup
    public func setLanguage(_ language: MMLanguage, completion: @escaping ((any Error)?) -> Void) {
        ensureWidgetLoaded { [weak self] error in
            guard let self = self else { completion(MMChatLocalError.noWidget.foundationError);  return }
            guard self.webView.isLoaded else {
                MMLanguage.sessionLanguage = language
                completion(nil) // we ignore error in loading, as language is part of the autoconfig, to be used when webview loads
                return
            }
            self.webView.setLanguage(language) { error in
                completion(error)
            }
        }
    }

    // Note: this method belongs to old design and will need to be deprecated once new becomes default
    public func setWidgetTheme(_ themeName: String, completion: @escaping ((any Error)?) -> Void) {
        ensureWidgetLoaded { [weak self] error in
            guard let self = self else { completion(MMChatLocalError.noWidget.foundationError);  return }
            guard let error = error else {
                guard self.webView.isLoaded else {
                    completion(nil)
                    return
                }
                MMChatSettings.sharedInstance.widgetTheme = themeName
                self.webView.setTheme(themeName, completion: completion)
                return
            }
            completion(error)
        }
    }
    // MARK: - Connection

    func stopConnection() {
        ensureWidgetLoaded { [weak self] error in
            guard error != nil else {
                self?.webView.pauseChat() { [weak self] error in
                    if let error = error {
                        self?.logError(error.description)
                    }
                }
                return
            }
        }
    }

    func restartConnection() {
        ensureWidgetLoaded { [weak self] error in
            self?.webView.resumeChat() { [weak self] error in
                if let error = error {
                    self?.logError(error.description)
                }
            }
        }
    }
    // MARK: - UI Control
    public func showThreadsList(completion: @escaping ((any Error)?) -> Void) {
        ensureWidgetLoaded { [weak self] error in
            guard let self = self else { completion(MMChatLocalError.noWidget.foundationError);  return }
            guard let error = error else {
                self.webView.showThreadsList(completion: completion)
                return
            }
            completion(error)
        }
    }

    public func openNewThread(completion: @escaping ((any Error)?) -> Void) {
        ensureWidgetLoaded { [weak self] error in
            guard let self = self else { completion(MMChatLocalError.noWidget.foundationError);  return }
            guard let error = error else {
                self.webView.openNewThread(completion: completion)
                return
            }
            completion(error)
        }
    }

    // MARK: - Utility methods
    private func validateTextLength(size: Int) -> Bool {
        return size <= ChatAttachmentUtils.DefaultMaxTextLength
    }
    
    private func validateAttachmentSize(size: Int) -> Bool {
        return size <= maxUploadAttachmentSize
    }
    
    private var maxUploadAttachmentSize: UInt {
        return chatWidget?.attachments.maxSize ?? ChatAttachmentUtils.DefaultMaxAttachmentSize
    }

    // Called from stateQueue context only.
    private func startWidgetLoad(_ widget: ChatWidget) {
        guard !_wantsToLoad, _loadingSlot == nil else { return }
        _wantsToLoad = true
        Task { [weak self] in
            let slot = await ChatWidgetLoadCoordinator.shared.acquireLoadingSlot()
            self?.stateQueue.async { [weak self] in
                guard let self, self._wantsToLoad else {
                    // Handler gone or reset() called while waiting — release the slot and stop
                    slot.release()
                    return
                }
                self._wantsToLoad = false
                self._loadingSlot = slot
                DispatchQueue.main.async { self.webView.loadWidget(widget) }
            }
        }
    }

    // Entry point for callers outside stateQueue (e.g., MMInAppChatWidgetAPI).
    func beginLoadWidget(_ widget: ChatWidget) {
        stateQueue.async { [weak self] in
            self?.startWidgetLoad(widget)
        }
    }

    func ensureWidgetLoaded(completion: @escaping (Error?) -> Void) {
        stateQueue.async { [weak self] in
            guard let self = self else {
                DispatchQueue.main.async { completion(nil) }
                return
            }

            if self._currentViewState != .unknown, self._currentViewState != .loading {
                DispatchQueue.main.async { completion(nil) }
                return
            }

            let isFirstAction = self._pendingActions.isEmpty
            self._pendingActions.append(completion)

            if isFirstAction, let chatWidget = self.chatWidget {
                MMInAppChatService.sharedInstance?.resetErrors()
                self.startWidgetLoad(chatWidget)
            } else if self.chatWidget == nil { // an action request without widget could mean it was triggered too soon (and it will recover later), or it could be an actual environment problem, so we check for the later
                MobileMessaging.inAppChat?.validateSetup()
            }
        }
    }

    // MARK: - View state handling

    /// Stores the new view state and, when it is valid enough to run scripts on, performs the work the widget needs.
    @MainActor
    func updateViewState(
        _ state: MMChatWebViewState,
        isValid: (_ isNewState: Bool) -> Bool,
        addingMessageListener shouldAddMessageListener: @escaping @MainActor () -> Bool
    ) {
        let isNewState = currentViewState != state
        currentViewState = state
        guard isValid(isNewState) else { return }

        // Once the listener is in place and no metadata is cached, there is no script left to run and we can do queued actions right away
        let needsListener = shouldAddMessageListener() && !didSetOnMessageReceivedListener
        let hasCachedContextData = MMInAppChatService.sharedInstance?.contextualData != nil
        guard needsListener || hasCachedContextData else {
            // A listener still being added by a previous state change must settle before queued actions run
            guard let previousTask = viewStateTask else {
                triggerPendingActions(with: nil)
                return
            }
            viewStateTask = Task { @MainActor [weak self] in
                await previousTask.value
                guard let self = self, !Task.isCancelled else { return }
                self.triggerPendingActions(with: nil)
            }
            return
        }

        let previousTask = viewStateTask
        viewStateTask = Task { @MainActor [weak self] in
            await previousTask?.value // consecutive state changes are serialised, so the listener script is never evaluated twice in parallel
            guard let self = self, !Task.isCancelled else { return } // a reset discards the work queued for the widget it dropped
            var listenerSettled = true
            if shouldAddMessageListener() {
                listenerSettled = await withChatTimeout("adding the message received listener") {
                    await self.addMessageReceivedListenerIfNeeded() // "msg received listener" is a webview script that MUST be added first and waited (otherwise there could be bad javascript states in time consuming methods, such as "all_plus_new" mode of sending of contextual data).
                } != nil
            }
            if listenerSettled, !Task.isCancelled {
                // Cached contextual data is sent as second step (if defined), so it can affect future threads (created pending actions, for example).
                await withChatTimeout("sending the cached contextual data") { await self.sendCachedContextData(for: state) }
            }
            // A reset while awaiting already failed the pending actions: whatever is queued now belongs to the next widget load.
            guard !Task.isCancelled else { return }
            // In case actions are pending, we finally trigger them successfully as the view state just became valid, and script and contextual data is set.
            self.triggerPendingActions(with: nil)
        }
    }

    @MainActor
    private func addMessageReceivedListenerIfNeeded() async {
        guard !didSetOnMessageReceivedListener else { // we cannot add listeners before widget achieves a post-loading state
            return
        }
        didSetOnMessageReceivedListener = true // the slot is claimed before suspending, so parallel runs can't add the listener twice
        do {
            try await webView.addMessageReceivedListener()
        } catch {
            logError("Unable to add the message received listener: \(error.localizedDescription)")
            didSetOnMessageReceivedListener = false // a failed script is worth retrying on the next view state change
        }
    }

    @MainActor
    /// `state` is the one this call was triggered for, because a new `currentViewState` may already be stored by the time this runs.
    private func sendCachedContextData(for state: MMChatWebViewState) async {
        guard let contextualData = MMInAppChatService.sharedInstance?.contextualData else {
            return
        }
        // The contextual data strategy determines if it is compatible or not with the view state: ACTIVE needs a thread open (cannot be loading), while ALL and ALL_PLUS_NEW act on widget level to all open, and potentially to be opened, threads.
        guard contextualData.multiThreadStrategy != .ACTIVE || state != .loadingThread else {
            return
        }
        do {
            try await sendContextualData(contextualData.metadata, multiThreadStrategy: contextualData.multiThreadStrategy)
            // The cache is only cleared once the data actually reached the widget, so no transient failure silently discards the metadata.
            MMInAppChatService.sharedInstance?.contextualData = nil
        } catch {
            logError("Unable to send the cached contextual data: \(error.localizedDescription)")
        }
    }
}

protocol WebEventHandlerProtocol {
    func onEvent(type: JSMessageType, jsMessage: JSMessage)
}

extension WebEventHandlerProtocol {
    func failureDescription(for jsMessage: JSMessage, type: JSMessageType) -> String {
        return "Unable to parse JSMessage \(jsMessage) on event \(type)"
    }
}


class ChatViewEventHandler: NamedLogger, WebEventHandlerProtocol {
    func onEvent(type: JSMessageType, jsMessage: JSMessage) {
        switch type {
        case .enableControls:
            guard let jsMessage = jsMessage as? EnableControlsJSMessage else {
                logError(failureDescription(for: jsMessage, type: type))
                return
            }
            MobileMessaging.inAppChat?.webViewDelegate?.didEnableControls(jsMessage.enabled)
        case .onError:
            guard let jsMessage = jsMessage as? ErrorJSMessage else {
                logError(failureDescription(for: jsMessage, type: type))
                return
            }
            MobileMessaging.inAppChat?.handleJSError(jsMessage)
        case .openAttachmentPreview:
            guard let jsMessage = jsMessage as? AttachmentPreviewJSMessage else {
                logError(failureDescription(for: jsMessage, type: type))
                return
            }
            guard let attachment = ChatWebAttachment(
                url: jsMessage.url,
                typeString: jsMessage.type,
                fileName: jsMessage.caption) else {
                logError(failureDescription(for: jsMessage, type: type))
                return
            }
            guard let webViewDelegate = MobileMessaging.inAppChat?.webViewDelegate else {
                logError("attachment preview delegate is unavailable")
                return
            }
            webViewDelegate.didOpenPreview(forAttachment: attachment)
        case .setControlsVisibility:
            guard let jsMessage = jsMessage as? VisibilityControlsJSMessage else {
                logError(failureDescription(for: jsMessage, type: type))
                return
            }
            MobileMessaging.inAppChat?.webViewDelegate?.didShowComposeBar(jsMessage.isVisible)
        case .onViewChanged:
            guard let jsMessage = jsMessage as? ViewStateJSMessage else {
                logError(failureDescription(for: jsMessage, type: type))
                return
            }
            MobileMessaging.inAppChat?.webViewDelegate?.didChangeView(jsMessage.state)
        case .onMessageEvent:
            guard let jsMessage = jsMessage as? OnMessageReceivedJSMessage else {
                logError(failureDescription(for: jsMessage, type: type))
                return
            }
            MobileMessaging.inAppChat?.onRawMessageReceived?(jsMessage.message)
        }
    }
}

// MARK: - Async/Await Alternatives

extension ChatWebViewHandler {

    public func send(_ payload: any MMLivechatPayload) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            self.send(payload) { error in
                if let error = error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }

    /// Sends the payload and returns the thread the widget put it in, or nil when its response does not say.
    func sendMessage(_ payload: any MMLivechatPayload) async throws -> MMLiveChatThread? {
        try await withCheckedThrowingContinuation { continuation in
            self.sendMessage(payload) { thread, error in
                if let error = error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: thread)
                }
            }
        }
    }

    public func createThread(_ payload: any MMLivechatPayload) async throws -> MMLiveChatThread {
        try await withCheckedThrowingContinuation { continuation in
            self.createThread(payload) { thread, error in
                if let error = error {
                    continuation.resume(throwing: error)
                } else if let thread = thread {
                    continuation.resume(returning: thread)
                } else {
                    continuation.resume(throwing: MMChatLocalError.apiRequestFailure(.createThread, "Element not found", nil).foundationError)
                }
            }
        }
    }

    public func sendContextualData(_ metadata: String, multiThreadStrategy: MMChatMultiThreadStrategy) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            self.sendContextualData(metadata, multiThreadStrategy: multiThreadStrategy) { error in
                if let error = error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }

    public func getThreads() async throws -> [MMLiveChatThread] {
        try await withCheckedThrowingContinuation { continuation in
            self.getThreads { result in
                continuation.resume(with: result)
            }
        }
    }

    public func openThread(with id: String) async throws -> MMLiveChatThread {
        try await withCheckedThrowingContinuation { continuation in
            self.openThread(with: id) { result in
                continuation.resume(with: result)
            }
        }
    }

    public func getActiveThread() async throws -> MMLiveChatThread? {
        try await withCheckedThrowingContinuation { continuation in
            self.getActiveThread { result in
                continuation.resume(with: result)
            }
        }
    }

    public func setLanguage(_ language: MMLanguage) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            self.setLanguage(language) { error in
                if let error = error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }

    public func setWidgetTheme(_ themeName: String) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            self.setWidgetTheme(themeName) { error in
                if let error = error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }

    public func showThreadsList() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            self.showThreadsList { error in
                if let error = error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }

    public func openNewThread() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            self.openNewThread { error in
                if let error = error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }
}
