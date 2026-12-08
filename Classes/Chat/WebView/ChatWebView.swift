// 
//  ChatWebView.swift
//  MobileMessaging
//
//  Copyright (c) 2016-2025 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

import Foundation
import WebKit
import LiveChatUI

class ChatWebView: WKWebView {
	let scriptHandler = ChatScriptMessageHandler()
    var isLoaded = false {
        didSet {
            guard isLoaded else { return }
            Task { @MainActor [weak self] in self?.applyCurrentUIMode() }
        }
    }
    var isReset = false
    var isSettingLanguage = true
    var jwtProvider: (() -> String?)?

	deinit {
		NotificationCenter.default.removeObserver(self)
		self.stopLoading()
		for value in JSMessageType.allCases {
			self.configuration.userContentController.removeScriptMessageHandler(forName: value.rawValue)
		}
	}
	
	init(frame: CGRect) {
		let configuration = WKWebViewConfiguration()
        // We ensure all widgets, whatever their origin and use case, utilize same local storage and keys. Otherwise, weird results may happen in terms of user creation
        configuration.websiteDataStore = WKWebsiteDataStore.default()
		for value in JSMessageType.allCases {
			configuration.userContentController.add(scriptHandler, name: value.rawValue)
		}
		super.init(frame: frame, configuration: configuration)
		observeUIModeChanges()
	}
	
	required init?(coder: NSCoder) {
		super.init(coder: coder)
		observeUIModeChanges()
	}

    private func observeUIModeChanges() {
        NotificationCenter.default.addObserver(
            self, selector: #selector(uiModeDidChange),
            name: MMInAppChatService.uiModeDidChangeNotification, object: nil)
    }

    @objc private func uiModeDidChange() {
        Task { @MainActor [weak self] in self?.applyCurrentUIMode() }
    }

    @MainActor
    private func applyCurrentUIMode() {
        guard isLoaded, let mode = MMInAppChatService.sharedInstance?.uiMode else { return }
        let resolvedMode = LCUIChatTheme.Colors.adaptRuntimeColorMode(for: mode)
        setUIMode(resolvedMode) { [weak self] error in
            if let error { self?.logError("can't update chat color mode: \(error.localizedDescription)") }
        }
    }
	
    func loadWidget(_ widget: ChatWidget) {
        guard let url = MMInAppChatService.resourceBundle.url(forResource: "ChatConnector", withExtension: "html"),
              loadFileURL(url, allowingReadAccessTo: url) != nil, // loadFileURL requires MT
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
                logDebug("can't load ChatConnector.html")
            return
        }

        DispatchQueue.global(qos: .background).async { [weak self] in // BT to ensure JWT doesn't block MT, for example in plugins
            guard let pushRegistrationId = MobileMessaging.sharedInstance?.currentInstallation().pushRegistrationId,
            let request = self?.request(widget.id, pushRegistrationId, components) else {
                self?.logDebug("no push registration id, can't start chat")
                return
            }
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.load(self.addingCurrentColorMode(to: request))
            }
        }
    }

	internal func request(_ widgetId: String, _ pushRegId: String, _ baseComponents: URLComponents) -> URLRequest? {
		logDebug("pushregId: \(pushRegId) widgetId: \(widgetId)")

        var components = baseComponents

		components.queryItems = [
			URLQueryItem(name: ChatAPIKeys.QueryParams.pushRegId, value: pushRegId),
			URLQueryItem(name: ChatAPIKeys.QueryParams.widgetId, value: widgetId),
		]
        if isSettingLanguage {
            let language = MMLanguage.sessionLanguage.locale
            components.queryItems?.append(URLQueryItem(name: ChatAPIKeys.QueryParams.language, value: language))
        }

        if let jwt = jwtProvider?() ?? MobileMessaging.inAppChat?.jwt ?? MobileMessaging.inAppChat?.delegate?.getJWT?() {
            components.queryItems?.append(URLQueryItem(name: ChatAPIKeys.QueryParams.jwt, value: jwt))
            MobileMessaging.inAppChat?.isUsingJWT = true
        } else {
            MobileMessaging.inAppChat?.isUsingJWT = false
        }

        if let theme = MMChatSettings.settings.widgetTheme {
            components.queryItems?.append(URLQueryItem(name: ChatAPIKeys.QueryParams.theme, value: theme))
        }
        if let domain = MobileMessaging.inAppChat?.domain {
            components.queryItems?.append(URLQueryItem(name: ChatAPIKeys.QueryParams.domain, value: domain))
        }

		guard let componentsUrl = components.url else {
			logDebug("can't load ChatConnector.html, components.url = nil")
			return nil
		}
        return URLRequest(url: componentsUrl, cachePolicy: .reloadIgnoringLocalCacheData)
	}

    /// The current app systemInterfaceStyle needs to be retrieved in main thread
    @MainActor
    private func addingCurrentColorMode(to request: URLRequest) -> URLRequest {
        guard let colorMode = MobileMessaging.inAppChat?.uiMode else { return request }
        guard let url = request.url,
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            logError("can't apply chat color mode to request: invalid URL")
            return request
        }

        let resolvedMode = LCUIChatTheme.Colors.adaptRuntimeColorMode(for: colorMode)
        components.queryItems = (components.queryItems ?? []) + [
            URLQueryItem(name: ChatAPIKeys.QueryParams.uiMode, value: resolvedMode.rawValue)
        ]
        guard let updatedURL = components.url else {
            logError("can't apply chat color mode to request: couldn't create updated URL")
            return request
        }

        var updatedRequest = request
        updatedRequest.url = updatedURL
        return updatedRequest
    }
}

@objc public enum MMChatWebViewState: Int {
    case loading = 0, threadList, loadingThread, thread, singleThreadMode, closedThread, unknown
    static func parseFrom(_ value: String) -> MMChatWebViewState {
        switch value {
        case "LOADING": // Loading spinner while initial view is being requested or rendered
            return .loading
        case "THREAD_LIST": // In a multi-thread widget, this represents a list with opened threads to be selected
            return .threadList
        case "LOADING_THREAD": // Loading state when opening new thread or existing thread
            return .loadingThread
        case "THREAD": // View for currently opened thread in multi-thread widget
            return .thread
        case "SINGLE_MODE_THREAD": // Single-thread widget, indicating multithread is disabled
            return .singleThreadMode
        case "CLOSED_THREAD":
            return .closedThread
        default:
            return .unknown // Something went wrong or your SDK is not up to date
        }
    }
}
