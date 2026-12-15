//
//  ChatSwiftUICoordinator+Delegates.swift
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

extension ChatSwiftUICoordinator: ChatWebViewNavigationPolicy {
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard !self.webView.isReset else {
            self.webView.isReset = false // a blank page has no widget to observe
            return
        }
        webView.addViewChangedListener(completion: { [weak self] error in
            guard let error else { return }
            self?.logError(error.description)
        })
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        await decideChatNavigationPolicy(for: navigationAction)
    }
}

extension ChatSwiftUICoordinator: @MainActor ChatWebViewDelegate {
    func didLoad(_ widget: ChatWidget) {
        // Receiving the widget proves the setup is valid, so any previously reported setup error must go, otherwise it keeps the full screen error up and shadows the error banner
        error = nil
        webViewHandler.chatWidget = widget
        applyTheme()
        if let title = MMChatSettings.sharedInstance.title ?? widget.title {
            widgetNavigationTitle = Text(title)
            applyTexts()
        }
        isMultithreadWidget = widget.multiThread ?? false
        widgetAttachmentSettings = widget.attachments
        applyViewState(webViewHandler.currentViewState)
        trackDraftThread(for: webViewHandler.currentViewState)
        onNavigationStateChanged?()
        webViewHandler.ensureWidgetLoaded { [weak self] error in
            guard let self else { return }
            self.applyViewState(self.webViewHandler.currentViewState)
            self.webViewHandler.triggerPendingActions(with: error)
            self.handle(error)
        }
    }

    func didReceive(_ errors: MMChatRemoteError) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            if errors == .none {
                guard MMInAppChatService.sharedInstance?.isNetworkReachable ?? false else {
                    self.display(MMChatRemoteError.noInternetConnectionError, autoDismissing: true)
                    return
                }
                self.error = nil
                self.showBanner(nil)
                if !self.webView.isLoaded {
                    self.webView.reload()
                }
            } else {
                self.display(errors)
            }
        }
    }

    private func display(_ errors: MMChatRemoteError, autoDismissing: Bool? = nil) {
        let displayMode = MMInAppChatService.sharedInstance?.delegate?.didReceiveException?(errors.exception) ?? .displayDefaultAlert
        guard displayMode == .displayDefaultAlert else { return }
        let isConnectivityError = errors.contains(.noInternetConnectionError)
        showBanner(
            isConnectivityError ? texts.errors.noConnection : texts.errors.defaultError,
            // connectivity banners are dismissed only when the network is back
            autoDismissing: autoDismissing ?? !isConnectivityError)
    }

    func didDetectWrongSetup(_ localError: MMChatLocalError) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.error = LCUIChatError(
                title: Text(MMLoc.somethingWentWrong),
                subtitle: Text(String(
                    format: ChatLocalization.localizedString(
                        forKey: "mm_error_try_again_or_contact_support",
                        defaultString: "Try again later or contact customer support. Error code: %1$@."), "\(localError.exception.code)"))
            )
            self.webViewHandler.triggerPendingActions(with: localError.foundationError)
        }
    }

    func didEnableControls(_ enabled: Bool) {
        webView.isUserInteractionEnabled = enabled
        webView.isLoaded = enabled
        if enabled {
            MMInAppChatService.sharedInstance?.obtainChatRegistrations()
            MobileMessaging.inAppChat?.resetMessageCounter()
        }
        isComposerEnabled = enabled
    }

    func didShowComposeBar(_ visible: Bool) {
        guard !isMultithreadWidget else { return } // in multithread the composer visibility is derived from the view state
        isComposerVisible = visible
    }

    func didOpenPreview(forAttachment attachment: ChatWebAttachment) {
        attachmentPreviewHandler.didOpenPreview(forAttachment: attachment)
    }

    /// LiveChatUI already shows its own error in the preview; this only leaves a trace of it. The URL is not logged, as it may carry access tokens.
    func didFailToRenderPreview() {
        logError("attachment preview could not be rendered")
    }

    func dismissPreview() {
        guard previewState != nil else { return }
        attachmentPreviewHandler.dismissPreview()
    }

    func didChangeView(_ state: MMChatWebViewState) {
        if let viewString = state.viewString {
            UserEventsManager.postInAppChatViewChangedEvent(viewString)
        }

        applyViewState(state)
        trackDraftThread(for: state)
        onNavigationStateChanged?()
        webViewHandler.updateViewState(
            state,
            isValid: { _ in state != .loading && state != .unknown },
            addingMessageListener: { MobileMessaging.inAppChat?.onRawMessageReceived != nil })
        MMInAppChatService.sharedInstance?.delegate?.chatDidChange?(to: state)
    }

    func sendContextualData(_ contextualData: ContextualData) async throws {
        try await webViewHandler.sendContextualData(contextualData.metadata, multiThreadStrategy: contextualData.multiThreadStrategy)
    }
}
extension ChatSwiftUICoordinator: MMInAppChatDelegate {
    func chatDidChange(to state: MMChatWebViewState) {
        callbacks.onChatStateChange?(state)
        previousChatDelegate?.chatDidChange?(to: state)
    }

    func inAppChatIsEnabled(_ enabled: Bool) {
        callbacks.onChatEnabled?(enabled)
        previousChatDelegate?.inAppChatIsEnabled?(enabled)
    }

    func didUpdateUnreadMessagesCounter(_ count: Int) {
        callbacks.onUnreadMessagesCountChange?(count)
        previousChatDelegate?.didUpdateUnreadMessagesCounter?(count)
    }

    func attachmentSizeExceeded(_ maxSize: UInt) {
        previousChatDelegate?.attachmentSizeExceeded?(maxSize)
    }

    func textLengthExceeded(_ maxLength: UInt) {
        previousChatDelegate?.textLengthExceeded?(maxLength)
    }

    func didReceiveException(_ exception: MMChatException) -> MMChatExceptionDisplayMode {
        // The previous delegate is always informed, even when `onChatException` also handles it.
        let previousDisplayMode = previousChatDelegate?.didReceiveException?(exception)
        if let handler = callbacks.onChatException { return handler(exception) }
        return previousDisplayMode ?? .displayDefaultAlert
    }

    func getJWT() -> String? {
        callbacks.jwtProvider?() ?? previousChatDelegate?.getJWT?()
    }

    func onChatURIInteracted(_ uri: URL) -> Bool {
        previousChatDelegate?.onChatURIInteracted?(uri) ?? true
    }
}

