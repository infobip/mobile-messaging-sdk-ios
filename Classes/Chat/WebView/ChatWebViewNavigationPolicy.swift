//
//  ChatWebViewNavigationPolicy.swift
//  MobileMessaging
//
//  Copyright (c) 2016-2026 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

import Foundation
import UIKit
import WebKit

/// Navigation rules shared by every displayed chat web view. Mainly used to avoid navigating to arbitrary URLs.
@MainActor
protocol ChatWebViewNavigationPolicy: WKNavigationDelegate, NamedLogger {}

extension ChatWebViewNavigationPolicy {
    func openIfPossible(_ uri: URL) async {
        if UIApplication.shared.canOpenURL(uri) {
            await UIApplication.shared.open(uri)
        }
    }

    func decideChatNavigationPolicy(for navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard navigationAction.navigationType == .linkActivated, let uri = navigationAction.request.url else {
            return .allow // Other navigationType include reload, etc, which are allowed.
        }
        logDebug("Deciding policy for URL: \(uri)")
        guard let proceed = MobileMessaging.inAppChat?.delegate?.onChatURIInteracted?(uri) else {
            await openIfPossible(uri) // Undefined delegate method, we keep original logic: open URI if possible
            return .cancel // We always skip loading an URI in the same webview the widget is loaded (browser must be opened instead)
        }
        if proceed {
            await openIfPossible(uri)
        }
        return .cancel
    }
}
