//
//  MMChatSwiftUIView.swift
//  MobileMessaging
//
//  Copyright (c) 2016-2026 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

import SwiftUI
import LiveChatUI

/// This is the public entry point for SwiftUI integrators who want the new design in native SwiftUI from existing InAppChat module.
/// For UIKit integrators, `MMChatViewController` embeds this automatically when the widget's `useNewDesign` flag is enabled.
/// Present only one chat screen at a time. Presenting another chat while the current chat is still visible or dismissing is unsupported.
@available(iOS 16, *)
public struct MMChatSwiftUIView<Composer: LCUIChatComposing>: View {
    @StateObject private var coordinator: ChatSwiftUICoordinator
    @SwiftUI.State private var presentedSheet: MMChatSheet? // A single sheet slot: SwiftUI silently drops a second concurrent presentation, and an attachment preview can arrive from the widget while the picker is still up.
    @SwiftUI.State private var isVisible = false
    @Environment(\.dismiss) private var dismiss
    private let composerType: Composer.Type
    private let settings: LCUIChatSettings
    private let embedsNavigationStack: Bool // `true` when this view has no navigation (e.g. presented via `.sheet`/`.fullScreenCover`).
    private let onLeaveScreen: (() -> Void)? // invoked when the user asks to leave the chat entirely, as opposed to returning to threads list. Defaults to `nil` which falls back to default `dismiss`
    private let showsOwnBackButton: Bool // `false` when a host (e.g. `MMChatViewController`) already draws its own back button and must be the single source of navigation chrome.
    private var isBackSwipeEnabled = true
    private let callbacks: MMChatSwiftUIViewCallbacks
    private let actions = MMChatSwiftUIViewActions()

    // Initialiser used to replace the built-in composer with own custom `LCUIChatComposing` view
    public init(
        composer: Composer.Type,
        settings: LCUIChatSettings = .mmDefault,
        embedsNavigationStack: Bool = false,
        onLeaveScreen: (() -> Void)? = nil,
        callbacks: MMChatSwiftUIViewCallbacks = MMChatSwiftUIViewCallbacks()
    ) {
        self.init(
            composer: composer,
            settings: settings,
            embedsNavigationStack: embedsNavigationStack,
            onLeaveScreen: onLeaveScreen,
            showsOwnBackButton: true,
            callbacks: callbacks,
            makeCoordinator: { ChatSwiftUICoordinator(callbacks: callbacks, initialSettings: settings) })
    }

    init(
        composer: Composer.Type,
        settings: LCUIChatSettings,
        embedsNavigationStack: Bool,
        onLeaveScreen: (() -> Void)?,
        showsOwnBackButton: Bool = true,
        callbacks: MMChatSwiftUIViewCallbacks = MMChatSwiftUIViewCallbacks(),
        makeCoordinator: @escaping () -> ChatSwiftUICoordinator
    ) {
        self.composerType = composer
        self.settings = settings
        self.embedsNavigationStack = embedsNavigationStack
        self.onLeaveScreen = onLeaveScreen
        self.showsOwnBackButton = showsOwnBackButton
        self.callbacks = callbacks
        self._coordinator = StateObject(wrappedValue: makeCoordinator()) // The coordinator is taken as a factory, never as an instance: SwiftUI re-constructs this on every parent body evaluation, which is very inefficient.
    }

    /// Controls the chat's leading-edge Back gesture. The gesture is enabled by default.
    public func backSwipeEnabled(_ isEnabled: Bool) -> Self {
        var view = self
        view.isBackSwipeEnabled = isEnabled
        return view
    }

    public var body: some View {
        if showsOwnBackButton {
            chatScreen.accessibilityAction(.escape, handleBackButtonTapped)
        } else {
            chatScreen
        }
    }

    private var chatScreen: some View {
        LCUIChatScreenView(
            composer: composerType,
            isComposerEnabled: coordinator.isComposerReady,
            showsComposer: coordinator.isComposerVisible,
            error: coordinator.error,
            bannerMessage: coordinator.bannerMessage,
            onBannerTapped: coordinator.handleBannerTapped,
            text: $coordinator.composerText, // kept outside the composer, which is removed whenever it is hidden
            attachment: $coordinator.composerAttachment,
            onSend: coordinator.send,
            onSendAttachment: { caption, attachment in
                coordinator.sendAttachment(caption: caption, attachment: attachment)
            },
            onAttachmentTapped: { presentedSheet = .attachmentPicker },
            onTextChange: coordinator.textDidChange,
            embedsNavigationStack: embedsNavigationStack,
            showsCustomBackButton: showsOwnBackButton && needsExplicitBackButton && !usesCustomDarkBackButton,
            onBackButtonTapped: handleBackButtonTapped
        ) {
            LCUIChatWebContentHost(webView: coordinator.webView)
                .overlay(alignment: .bottom) { composerTopSeparator }
        }
        .background {
            if showsOwnBackButton && isBackSwipeEnabled {
                MMChatBackSwipeHost(
                    isEnabled: { isVisible && presentedSheet == nil && coordinator.previewState == nil },
                    takesPrecedenceOverNativePop: {
                        coordinator.isChattingInMultithread || callbacks.onBackAction != nil || onLeaveScreen != nil
                    },
                    onBack: handleBackButtonTapped
                )
                .accessibilityHidden(true)
            }
        }
        .lcuiChatSettings(effectiveSettings)
        .environment(\.layoutDirection, coordinator.layoutDirection)
        .environment(\.colorScheme, coordinator.theme.currentColorMode == .dark ? .dark : .light)
        .toolbarColorScheme(usesLiquidGlassChrome && coordinator.theme.currentColorMode == .dark ? .dark : nil, for: .navigationBar)
        .navigationBarBackButtonHidden(usesCustomDarkBackButton || (showsOwnBackButton && needsExplicitBackButton))
        // LiveChatUI owns the bar background. The dark back icon bypasses its screen-wide brand tint.
        .toolbar {
            if usesCustomDarkBackButton {
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: handleBackButtonTapped) {
                        settings.icons.back
                            .foregroundStyle(coordinator.navigationTitleColor)
                    }
                    .accessibilityLabel(coordinator.texts.back)
                }
            }
            if showsOwnBackButton {
                ToolbarItem(placement: .principal) {
                    coordinator.texts.navigationTitle
                        .foregroundStyle(coordinator.navigationTitleColor)
                }
            }
        }
        .onAppear {
            isVisible = true
            actions.coordinator = coordinator // Wired here rather than in `init`: only the instance SwiftUI actually kept as `@StateObject` drives the web view on screen, and `init` cannot tell whether its own coordinator was the one kept.
            coordinator.apply(settings)
            coordinator.onAppear()
            callbacks.onMakeActions?(actions)
        }
        .onDisappear {
            isVisible = false
            coordinator.flushDraft()
            coordinator.onDisappear()
        }
        .onChange(of: coordinator.previewState) { state in
            // The widget can request a preview at any moment, including while the picker sheet is up. We route it through the same slot instead of losing it.
            if let state {
                presentedSheet = .preview(state)
            } else if case .preview = presentedSheet {
                presentedSheet = nil
            }
        }
        .sheet(item: $presentedSheet, onDismiss: handleSheetDismissed) { sheet in
            switch sheet {
            case .attachmentPicker:
                LCUIChatAttachmentPickerView(
                    onPick: coordinator.stageAttachment,
                    onError: coordinator.handleAttachmentPickingError
                )
            case .preview(.loading(_, let fileName)):
                MMChatPreviewPlaceholderView(fileName: fileName) {
                    ProgressView().tint(coordinator.theme.colors.primary)
                }
            case .preview(.failed(_, let fileName, let isConnectivityIssue)):
                MMChatPreviewPlaceholderView(fileName: fileName) {
                    LCUIChatFullScreenErrorView(error: LCUIChatError(
                        title: isConnectivityIssue ? coordinator.texts.errors.noInternetError : coordinator.texts.errors.defaultError,
                        subtitle: nil))
                }
            case .preview(.ready(_, let attachment)):
                LCUIChatAttachmentPreview(
                    attachment: attachment,
                    onShare: coordinator.share,
                    onPreviewFailure: { _ in coordinator.didFailToRenderPreview() },
                    bannerMessage: coordinator.bannerMessage,
                    onBannerTapped: coordinator.dismissBanner
                )
            }
        }
    }

    /// Custom settings, but with the constraints the coordinator derives once the widget has reported its attachment policy. 
    private var effectiveSettings: LCUIChatSettings {
        LCUIChatSettings(
            theme: coordinator.theme,
            texts: coordinator.texts,
            icons: settings.icons,
            constraints: coordinator.constraints)
    }

    /// 1 pt line between the chat and the composer. Not needed with liquid glass, where the composer floats over the content.
    @ViewBuilder
    private var composerTopSeparator: some View {
        if !usesLiquidGlassChrome, coordinator.isComposerVisible {
            coordinator.theme.colors.secondary.opacity(0.2)
                .frame(height: 1)
                .padding(.bottom, coordinator.theme.layout.composerContentOverlap) // the web content extends this far under the composer, which would hide the line
        }
    }

    private var usesLiquidGlassChrome: Bool {
        if #available(iOS 26, *) {
            return settings.theme.layout.prefersLiquidGlass
        }
        return false
    }

    private var usesCustomDarkBackButton: Bool {
        showsOwnBackButton && coordinator.theme.currentColorMode == .dark
    }

    // A notification presents the chat at the root of a new NavigationStack, where SwiftUI
    // cannot supply a system back button. The leave callback gives that root a way to close.
    private var needsExplicitBackButton: Bool {
        coordinator.isMultithreadWidget || onLeaveScreen != nil
    }

    // Also invoked when one sheet replaces another, where `presentedSheet` already holds the incoming sheet and the coordinator state must be left alone.
    private func handleSheetDismissed() {
        guard presentedSheet == nil else { return }
        coordinator.dismissPreview()
    }

    private func handleBackButtonTapped() {
        // `false` means the chat handled it internally by going back to the threads list.
        guard callbacks.onBackAction?() ?? coordinator.handleBackAction() else { return }
        if let onLeaveScreen {
            onLeaveScreen()
        } else {
            dismiss()
        }
    }
}

/// The sheets `MMChatSwiftUIView` can present, sharing a single presentation slot.
private enum MMChatSheet: Identifiable {
    case attachmentPicker
    case preview(ChatAttachmentPreviewHandler.PreviewState)

    // Stable for a whole preview request, so moving from loading to ready or failed updates the sheet instead of presenting a new one
    var id: String {
        switch self {
        case .attachmentPicker: return "attachmentPicker"
        case .preview(let state): return "preview-\(state.requestID)"
        }
    }
}

/// Same chrome as `LCUIChatAttachmentPreview` (title and close button) for a preview that has no attachment to show yet, or will not have one.
@available(iOS 16, *)
private struct MMChatPreviewPlaceholderView<Content: View>: View {
    @Environment(\.lcuiChatSettings) private var settings
    @Environment(\.dismiss) private var dismiss
    let fileName: String?
    @ViewBuilder let content: () -> Content

    var body: some View {
        NavigationStack {
            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(settings.theme.colors.background)
                .navigationTitle(fileName ?? "")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            dismiss()
                        } label: {
                            settings.icons.closing
                                .imageScale(.medium)
                                .font(.headline)
                        }
                        .tint(settings.theme.colors.primary)
                        .accessibilityLabel(settings.texts.close)
                    }
                }
        }
    }
}

public extension LCUIChatSettings {
    static var mmDefault: LCUIChatSettings {
        return LCUIChatSettings(texts: .mmLocalizedDefault)
    }
}

private func chatString(_ key: String) -> String {
    ChatLocalization.localizedString(forKey: key)
}

private func chatText(_ key: String) -> Text {
    Text(chatString(key))
}

public extension LCUIChatTexts {
    static var mmLocalizedDefault: LCUIChatTexts {
        LCUIChatTexts(
            attachments: .mmLocalizedDefault,
            errors: .mmLocalizedDefault,
            navigationTitle: chatText("mm_chat_title"),
            sendAMessage: chatString("mm_send_message_placeholder"),
            cancel: Text(MMLoc.buttonCancel),
            back: chatText("mm_button_back"),
            send: chatText("mm_button_send"),
            messageInput: chatText("mm_message_input_label"),
            characterCountFormatted: chatString("mm_character_count_label"),
            characterLimitExceeded: chatString("mm_character_limit_exceeded"),
            close: chatText("mm_button_close"),
            loading: chatText("mm_loading_label")
        )
    }

    func withNavigationTitle(_ title: Text) -> LCUIChatTexts {
        LCUIChatTexts(
            attachments: attachments,
            errors: errors,
            navigationTitle: title,
            sendAMessage: sendAMessage,
            cancel: cancel,
            back: back,
            send: send,
            messageInput: messageInput,
            characterCountFormatted: characterCountFormatted,
            characterLimitExceeded: characterLimitExceeded,
            close: close,
            loading: loading)
    }

    /// Every text still equal to its `oldDefaults` counterpart takes the one from `newDefaults`; customised ones are kept.
    internal func relocalized(from oldDefaults: LCUIChatTexts, to newDefaults: LCUIChatTexts) -> LCUIChatTexts {
        func pick<T: Equatable>(_ current: T, _ old: T, _ new: T) -> T { current == old ? new : current }
        let a = attachments, oldA = oldDefaults.attachments, newA = newDefaults.attachments
        let e = errors, oldE = oldDefaults.errors, newE = newDefaults.errors
        return LCUIChatTexts(
            attachments: LCUIChatTexts.Attachments(
                takePhotoOrVideo: pick(a.takePhotoOrVideo, oldA.takePhotoOrVideo, newA.takePhotoOrVideo),
                photoLibrary: pick(a.photoLibrary, oldA.photoLibrary, newA.photoLibrary),
                browse: pick(a.browse, oldA.browse, newA.browse),
                uploadError: pick(a.uploadError, oldA.uploadError, newA.uploadError),
                maximumAllowedSizeError: pick(a.maximumAllowedSizeError, oldA.maximumAllowedSizeError, newA.maximumAllowedSizeError),
                toGivePermission: pick(a.toGivePermission, oldA.toGivePermission, newA.toGivePermission),
                goToSettings: pick(a.goToSettings, oldA.goToSettings, newA.goToSettings),
                share: pick(a.share, oldA.share, newA.share),
                attachments: pick(a.attachments, oldA.attachments, newA.attachments),
                removeAttachment: pick(a.removeAttachment, oldA.removeAttachment, newA.removeAttachment),
                addAttachment: pick(a.addAttachment, oldA.addAttachment, newA.addAttachment),
                attachmentRemoved: pick(a.attachmentRemoved, oldA.attachmentRemoved, newA.attachmentRemoved),
                image: pick(a.image, oldA.image, newA.image),
                video: pick(a.video, oldA.video, newA.video),
                document: pick(a.document, oldA.document, newA.document),
                attachment: pick(a.attachment, oldA.attachment, newA.attachment)),
            errors: LCUIChatTexts.Errors(
                defaultError: pick(e.defaultError, oldE.defaultError, newE.defaultError),
                apiErrorFormatted: pick(e.apiErrorFormatted, oldE.apiErrorFormatted, newE.apiErrorFormatted),
                noInternetError: pick(e.noInternetError, oldE.noInternetError, newE.noInternetError),
                noConnection: pick(e.noConnection, oldE.noConnection, newE.noConnection)),
            navigationTitle: pick(navigationTitle, oldDefaults.navigationTitle, newDefaults.navigationTitle),
            sendAMessage: pick(sendAMessage, oldDefaults.sendAMessage, newDefaults.sendAMessage),
            cancel: pick(cancel, oldDefaults.cancel, newDefaults.cancel),
            back: pick(back, oldDefaults.back, newDefaults.back),
            send: pick(send, oldDefaults.send, newDefaults.send),
            messageInput: pick(messageInput, oldDefaults.messageInput, newDefaults.messageInput),
            characterCountFormatted: pick(characterCountFormatted, oldDefaults.characterCountFormatted, newDefaults.characterCountFormatted),
            characterLimitExceeded: pick(characterLimitExceeded, oldDefaults.characterLimitExceeded, newDefaults.characterLimitExceeded),
            close: pick(close, oldDefaults.close, newDefaults.close),
            loading: pick(loading, oldDefaults.loading, newDefaults.loading))
    }
}

public extension LCUIChatTexts.Attachments {
    static var mmLocalizedDefault: LCUIChatTexts.Attachments {
        LCUIChatTexts.Attachments(
            takePhotoOrVideo: chatText("mm_action_sheet_take_photo_or_video"),
            photoLibrary: chatText("mm_action_sheet_photo_library"),
            browse: chatText("mm_action_sheet_browse"),
            uploadError: chatText("mm_attachment_upload_failed_alert_title"),
            maximumAllowedSizeError: chatText("mm_attachment_upload_failed_alert_message"),
            toGivePermission: chatText("mm_permissions_alert_message"),
            goToSettings: chatText("mm_button_settings"),
            share: chatText("mm_button_share"),
            attachments: chatText("mm_attachments_title"),
            removeAttachment: chatText("mm_remove_attachment"),
            addAttachment: chatText("mm_add_attachment"),
            attachmentRemoved: chatString("mm_attachment_removed"),
            image: chatText("mm_attachment_type_image"),
            video: chatText("mm_attachment_type_video"),
            document: chatText("mm_attachment_type_document"),
            attachment: chatText("mm_attachment")
        )
    }
}

public extension LCUIChatTexts.Errors {
    static var mmLocalizedDefault: LCUIChatTexts.Errors {
        LCUIChatTexts.Errors(
            defaultError: Text(MMLoc.somethingWentWrong),
            apiErrorFormatted: chatString("mm_error_try_again_or_contact_support"),
            noInternetError: Text(MMLoc.noInternetConnection),
            noConnection: chatText("mm_no_connection_label")
        )
    }
}

// Default composer when no custom one is injected.
@available(iOS 16, *)
public extension MMChatSwiftUIView where Composer == LCUIChatComposerView {
    init(
        settings: LCUIChatSettings = .mmDefault,
        embedsNavigationStack: Bool = false,
        onLeaveScreen: (() -> Void)? = nil,
        callbacks: MMChatSwiftUIViewCallbacks = MMChatSwiftUIViewCallbacks()
    ) {
        self.init(
            composer: LCUIChatComposerView.self,
            settings: settings,
            embedsNavigationStack: embedsNavigationStack,
            onLeaveScreen: onLeaveScreen,
            callbacks: callbacks)
    }

    internal init(
        settings: LCUIChatSettings,
        embedsNavigationStack: Bool,
        onLeaveScreen: (() -> Void)?,
        showsOwnBackButton: Bool = true,
        callbacks: MMChatSwiftUIViewCallbacks = MMChatSwiftUIViewCallbacks(),
        makeCoordinator: @escaping () -> ChatSwiftUICoordinator
    ) {
        self.init(
            composer: LCUIChatComposerView.self,
            settings: settings,
            embedsNavigationStack: embedsNavigationStack,
            onLeaveScreen: onLeaveScreen,
            showsOwnBackButton: showsOwnBackButton,
            callbacks: callbacks,
            makeCoordinator: makeCoordinator)
    }
}

/// Captured once, when the view's coordinator is created (as with `@StateObject`): later re-creations of `MMChatSwiftUIView`
/// do not replace the closures used for `jwtProvider` and the chat events. 
public struct MMChatSwiftUIViewCallbacks {
    /// Called on a background thread, so the chat's loading never blocks the UI: it must be thread safe and must not touch UI.
    public var jwtProvider: (() -> String?)?
    public var onChatStateChange: ((MMChatWebViewState) -> Void)?
    public var onChatEnabled: ((Bool) -> Void)?
    public var onUnreadMessagesCountChange: ((Int) -> Void)?
    public var onChatException: ((MMChatException) -> MMChatExceptionDisplayMode)?
    /// Overrides the back-button decision. Return `true` to leave the chat entirely (triggers `onLeaveScreen`/`dismiss`),
    /// `false` if this handler took care of it internally (e.g. navigating from a thread back to the threads list).
    /// `nil` (default) falls back to the coordinator's own multithread-aware logic.
    public var onBackAction: (() -> Bool)?
    /// Hands out the live actions for this view instance once it appears (change theme/language, manage threads, send contextual data, etc.).
    public var onMakeActions: ((MMChatSwiftUIViewActions) -> Void)?

    public init(
        jwtProvider: (() -> String?)? = nil,
        onChatStateChange: ((MMChatWebViewState) -> Void)? = nil,
        onChatEnabled: ((Bool) -> Void)? = nil,
        onUnreadMessagesCountChange: ((Int) -> Void)? = nil,
        onChatException: ((MMChatException) -> MMChatExceptionDisplayMode)? = nil,
        onBackAction: (() -> Bool)? = nil,
        onMakeActions: ((MMChatSwiftUIViewActions) -> Void)? = nil
    ) {
        self.jwtProvider = jwtProvider
        self.onChatStateChange = onChatStateChange
        self.onChatEnabled = onChatEnabled
        self.onUnreadMessagesCountChange = onUnreadMessagesCountChange
        self.onChatException = onChatException
        self.onBackAction = onBackAction
        self.onMakeActions = onMakeActions
    }
}

@MainActor
public final class MMChatSwiftUIViewActions {
    weak var coordinator: ChatSwiftUICoordinator?

    public func setLanguage(_ language: MMLanguage) async throws {
        try await coordinator?.setLanguage(language)
    }

    public func setWidgetTheme(_ themeName: String) async throws {
        try await coordinator?.setWidgetTheme(themeName)
    }

    public func sendContextualData(_ metadata: String, multiThreadStrategy: MMChatMultiThreadStrategy = .ACTIVE) async throws {
        try await coordinator?.sendContextualData(metadata, multiThreadStrategy: multiThreadStrategy)
    }

    public func send(_ payload: MMLivechatPayload) async throws {
        try await coordinator?.send(payload)
    }

    public func getThreads() async throws -> [MMLiveChatThread] {
        try await coordinator?.getThreads() ?? []
    }

    public func openThread(with id: String) async throws -> MMLiveChatThread? {
        try await coordinator?.openThread(with: id)
    }

    public func getActiveThread() async throws -> MMLiveChatThread? {
        try await coordinator?.getActiveThread()
    }

    public func createThread(_ payload: MMLivechatPayload) async throws -> MMLiveChatThread? {
        try await coordinator?.createThread(payload)
    }

    public func openNewThread() async throws {
        try await coordinator?.openNewThread()
    }

    public func reset() {
        coordinator?.reset()
    }

    public func stopConnection() {
        coordinator?.stopConnection()
    }

    public func restartConnection() {
        coordinator?.restartConnection()
    }
}
