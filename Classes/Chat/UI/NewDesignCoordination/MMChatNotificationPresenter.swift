
//
//  MMChatNotificationPresenter.swift
//  MobileMessaging
//
//  Copyright (c) 2016-2026 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

import SwiftUI
import LiveChatUI

/// Some push notifications, such as broadcast and inbound-message notifications, open the chat when tapped.
/// For Legacy UIKit, the ChatService+Actions handles it all from a UIViewController, then trigger chat web delegate actions
/// For SwiftUI (this file), if  mmChatNotificationPresentation is defined in the root view, we present the chatView and then trigger chat web delegate actions
@MainActor
protocol MMChatNotificationPresentationHost: AnyObject {
    func present(_ message: MM_MTMessage, widget: ChatWidget, using service: MMInAppChatService) async
}

/// Keeps only the latest notification tap until the SwiftUI chat is ready to route it.
@MainActor
final class MMChatNotificationPresenter: ObservableObject, MMChatNotificationPresentationHost {
    struct Presentation: Identifiable {
        let id = UUID()
    }

    @Published private(set) var presentation: Presentation?

    private struct PendingAction {
        let message: MM_MTMessage
        let widget: ChatWidget
    }

    private weak var service: MMInAppChatService?
    private weak var chatDelegate: ChatWebViewDelegate?
    private var latestAction: PendingAction?
    private var routingTask: Task<Void, Never>?
    private var isDismissing = false
    private var shouldPresentAfterDismiss = false
    private var routesInLoadedChat = false
    private var requestSequence: UInt64 = 0
    private var shouldPresent: @MainActor (MM_MTMessage) async -> Bool

    init(shouldPresent: @escaping @MainActor (MM_MTMessage) async -> Bool = { _ in true }) {
        self.shouldPresent = shouldPresent
    }

    func updateShouldPresent(_ shouldPresent: @escaping @MainActor (MM_MTMessage) async -> Bool) {
        self.shouldPresent = shouldPresent
    }

    func present(_ message: MM_MTMessage, widget: ChatWidget, using service: MMInAppChatService) async {
        requestSequence &+= 1
        let sequence = requestSequence
        latestAction = nil
        shouldPresentAfterDismiss = false
        let allowed = await shouldPresent(message)
        guard sequence == requestSequence else { return }
        guard allowed else { return }
        self.service = service
        latestAction = PendingAction(message: message, widget: widget)
        if presentation != nil {
            routeLatestIfReady()
        } else {
            if isDismissing {
                shouldPresentAfterDismiss = true
            } else if let loadedChat = service.webViewDelegate {
                chatDelegate = loadedChat
                routesInLoadedChat = true
                routeLatestIfReady()
            } else {
                chatDelegate = nil
                routesInLoadedChat = false
                presentation = Presentation()
            }
        }
    }

    func didMakeActions(_ actions: MMChatSwiftUIViewActions, for id: UUID) {
        didBecomeReady(through: actions.coordinator, for: id)
    }

    func didBecomeReady(through delegate: ChatWebViewDelegate?, for id: UUID) {
        guard presentation?.id == id else { return }
        chatDelegate = delegate
        routeLatestIfReady()
    }

    private func reset() {
        presentation = nil
        chatDelegate = nil
        routesInLoadedChat = false
        latestAction = nil
    }
    
    func dismiss() {
        guard presentation != nil else { return }
        isDismissing = true
        reset()
    }

    func didDismiss() {
        if !isDismissing {
            reset()
        }
        isDismissing = false
        if shouldPresentAfterDismiss {
            shouldPresentAfterDismiss = false
            presentation = Presentation()
        }
    }

    private func routeLatestIfReady() {
        guard routingTask == nil, (presentation != nil || routesInLoadedChat), chatDelegate != nil, latestAction != nil else { return }
        routingTask = Task { @MainActor [weak self] in
            // A burst of taps in the same run-loop turn replaces the pending request before routing starts.
            await Task.yield()
            while let self,
                  (self.presentation != nil || self.routesInLoadedChat),
                  let delegate = self.chatDelegate,
                  let request = self.latestAction {
                self.latestAction = nil
                await self.service?.routeLiveChatAction(request.message, in: request.widget, through: delegate)
            }
            self?.routingTask = nil
        }
    }
}

@available(iOS 16.0, *)
private struct MMChatNotificationPresentationModifier: ViewModifier {
    @StateObject private var presenter: MMChatNotificationPresenter
    private let settings: LCUIChatSettings
    private let shouldPresent: @MainActor (MM_MTMessage) async -> Bool

    init(settings: LCUIChatSettings, shouldPresent: @escaping @MainActor (MM_MTMessage) async -> Bool) {
        self.settings = settings
        self.shouldPresent = shouldPresent
        _presenter = StateObject(wrappedValue: MMChatNotificationPresenter(shouldPresent: shouldPresent))
    }

    func body(content: Content) -> some View {
        // The presenter survives modifier value updates because it is a StateObject. Refresh its
        // non-published rule synchronously so a tap handled after this body update sees the new input.
        presenter.updateShouldPresent(shouldPresent)
        return content
            .onAppear {
                MMInAppChatService.notificationPresentationHost = presenter
            }
            .fullScreenCover(item: Binding(
                get: { presenter.presentation },
                set: { if $0 == nil { presenter.dismiss() } }
            ), onDismiss: presenter.didDismiss) { presentation in
                NavigationStack {
                    MMChatSwiftUIView(
                        settings: settings,
                        onLeaveScreen: presenter.dismiss,
                        callbacks: MMChatSwiftUIViewCallbacks(onMakeActions: { actions in
                            presenter.didMakeActions(actions, for: presentation.id)
                        })
                    )
                }
            }
    }
}

@available(iOS 16.0, *)
public extension View {
    /// Presents `MMChatSwiftUIView` for tapped chat notifications in the app's SwiftUI hierarchy.
    /// Needs to be attached to the root view of the scene.
    /// The SDK tracks one presentation host per app. If multiple windows install this modifier,
    /// the most recently appeared one receives notification taps; other windows are not selected automatically.
    /// Configure `.withInAppChat(pushPresentationMode: .swiftUI)` during app launch.
    /// A chat created by this modifier uses its own callbacks. For a widget that requires JWT authentication,
    /// assign an app-retained `MMInAppChatDelegate` to `MobileMessaging.inAppChat?.delegate` during app launch.
    /// Implement `getJWT()` to supply a fresh token for the signed-in user when the chat opens.
    /// - Parameter settings: Appearance and text settings for a chat opened by this modifier.
    /// - Parameter shouldPresent: An optional asynchronous app rule. Return `false` to suppress
    ///   presentation and chat actions for the tapped notification. An already open chat stays open.
    func mmChatNotificationPresentation(
        settings: LCUIChatSettings = .mmDefault,
        shouldPresent: @escaping @MainActor (MM_MTMessage) async -> Bool = { _ in true }
    ) -> some View {
        modifier(MMChatNotificationPresentationModifier(settings: settings, shouldPresent: shouldPresent))
    }
}
