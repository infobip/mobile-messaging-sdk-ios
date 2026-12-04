// 
//  WebInAppMessagePresenter.swift
//  MobileMessaging
//
//  Copyright (c) 2016-2025 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

import WebKit

/// The minimal distance between in-app message and the edge of the screen.
let inAppHorizontalMargin: CGFloat = 8

typealias WebViewWithHeight = (webView: WKWebView, height: CGFloat)

/// Protocol through which popup and banner notifiy about actions and dismissal.
protocol InAppMessageDelegate: AnyObject {
    func inAppMessageDidDismiss();
    func inAppMessageDidReceiveAction(_ action: String, internalDataKey: String, url: String);
    func inAppMessageDidClose() -> Void
}

/// Implementation of `InAppMessagePresenter` which shows a new-style web in-app message inside a web view.
class WebInAppMessagePresenter: NamedLogger,
                                InAppMessagePresenter,
                                InAppMessageDelegate {
    private var appWindow: UIWindow? {
        get {
            let activeScene = UIApplication.shared.connectedScenes.first {
                $0.activationState == .foregroundActive || $0.activationState == .foregroundInactive
            }
            
            if let windowScene = activeScene as? UIWindowScene {
                return windowScene.windows.first
            }
            return nil
        }
    }
    
    private static let requestTimeout: TimeInterval = 15.0 // seconds
    private let message: MMInAppMessage
    private var webView: WKWebView?
    private var webViewDelegate: WebViewPreloadingDelegate?
    private weak var delegate: InAppMessagePresenterDelegate?
    private var messageController: WebInteractiveMessageAlertController?
    private var bannerManager: WebInAppBannerManager?
    
    init?(forMessage message: MMInAppMessage, withDelegate delegate: InAppMessagePresenterDelegate, inAppsEnabled fullFeaturedInAppsEnabled: Bool) {
        guard fullFeaturedInAppsEnabled else {
            MMLogDebug("FullFeaturedInApps are disabled. In order to use, enable by calling withFullFeaturedInApps() on MobileMessaging.start()")
            return nil
        }
        self.message = message
        self.delegate = delegate
    }
    
    // MARK: - InAppMessagePresenter
    func presentMessage() {
        guard let delegate, delegate.shouldLoadResources() else {
            self.delegate?.didAbortPresentation()
            return
        }
        
        DispatchQueue.main.async() { [weak self] in
            guard let self else { return }
            // Display permission or application state could have changed meanwhile, check again right before loading.
            guard let delegate = self.delegate, delegate.shouldLoadResources() else {
                self.delegate?.didAbortPresentation()
                return
            }
            
            self.prepareWebView() { [weak self] webViewWithHeight in
                guard let self else { return }
                
                guard let webViewWithHeight else {
                    self.releaseWebView()
                    self.delegate?.didFailToPresent()
                    return
                }
                
                DispatchQueue.main.async() {
                    self.present(webViewWithHeight: webViewWithHeight)
                }
            }
        }
    }
    
    func dismissPresentedMessage() {
        guard messageController != nil || bannerManager != nil else {
            // Nothing presented yet, stop loading so late callbacks have nothing to present.
            releaseWebView()
            return
        }
        // We don't know weather we have `controller` or `bannerManager` so we dismiss both.
        self.messageController?.dismiss(animated: false)
        self.bannerManager?.dismiss()
    }
    
    private func prepareWebViewURLRequest(url: URL) -> URLRequest {
        var request = URLRequest(url: message.url, timeoutInterval: WebInAppMessagePresenter.requestTimeout)
        request.setValue(MobileMessaging.userAgent.currentUserAgentString, forHTTPHeaderField: MMConsts.APIHeaders.userAgent)
        if let pushRegistrationId = MobileMessaging.sharedInstance?.currentInstallation().pushRegistrationId {
            request.setValue(pushRegistrationId, forHTTPHeaderField: MMConsts.APIHeaders.pushRegistrationId)
        }
        return request
    }
    
    // MARK: - InAppMessageDelegate
    func inAppMessageDidDismiss() {
        dismissAndCleanup()
    }
    
    func inAppMessageDidReceiveAction(_ action: String, internalDataKey: String, url: String) {
        let newMessage = message.withNewInternalData { oldInternalData in
            var newInternalData = oldInternalData
            newInternalData[internalDataKey] = url
            return newInternalData
        }
        dismissAndHandleAction(action, withMessage: newMessage)
    }
    
    func inAppMessageDidClose() {
        dismissAndHandleAction(MMNotificationAction.DismissActionId, withMessage: message)
    }
    
    // MARK: -
    /// Loads the message into a web view. Must be called on the **main thread**. Loading alone doesn't mark the message seen.
    private func prepareWebView(completion completionHandler: @escaping (WebViewWithHeight?) -> Void) {
        guard let appWindow else { return completionHandler(nil) }
        let webView = WKWebView()
        self.webView = webView
        webViewDelegate = WebViewPreloadingDelegate(withCompletion: completionHandler)
        webView.navigationDelegate = webViewDelegate
        webView.frame.size.width = appWindow.frame.smallerDimension - 2 * inAppHorizontalMargin
        let request = prepareWebViewURLRequest(url: message.url)
        webView.load(request)
    }
    
    private func releaseWebView() {
        webView?.navigationDelegate = nil
        webView?.stopLoading()
        webView = nil
        webViewDelegate = nil
    }
    
    private func present(webViewWithHeight: WebViewWithHeight) -> Void {
        guard let delegate, webView === webViewWithHeight.webView else {
            // Late callback of an aborted attempt.
            return
        }
        
        if message.type != .banner {
            guard let presenterController = delegate.getPresenterViewController() else {
                logError("couldn't find the presenter view controller to present the message")
                releaseWebView()
                delegate.didFailToPresent()
                return
            }
            
            guard delegate.shouldPresent() else {
                releaseWebView()
                delegate.didAbortPresentation()
                return
            }
            
            let newMessageController = WebInteractiveMessageAlertController(message: message,
                                                                            webViewWithHeight: webViewWithHeight)
            self.messageController = newMessageController
            newMessageController.delegate = self
            presenterController.present(newMessageController, animated: true, completion: { [weak self] in
                // Popup and fullscreen messages are seen once UIKit confirms the presentation.
                self?.delegate?.didPresent()
            })
            
            if newMessageController.presentingViewController == nil {
                // UIKit refused the presentation (i.e. the presenter is already presenting) and won't call the completion.
                logError("presenter view controller refused to present the message")
                self.messageController = nil
                releaseWebView()
                delegate.didFailToPresent()
            }
        } else {
            guard let window = WebInAppBannerManager.usableWindow else {
                logError("couldn't find the window to present the banner")
                releaseWebView()
                delegate.didFailToPresent()
                return
            }
            
            guard delegate.shouldPresent() else {
                releaseWebView()
                delegate.didAbortPresentation()
                return
            }
            
            let newBannerManager = WebInAppBannerManager(message: message, webViewWithHeight: webViewWithHeight)
            self.bannerManager = newBannerManager
            newBannerManager.delegate = self
            newBannerManager.startPresenting(in: window)
            // Banners are seen once they are added to the window.
            delegate.didPresent()
        }
    }
    
    private func dismissAndHandleAction(_ actionId: String, withMessage message: MM_MTMessage?) {
        dismissAndCleanup()
        
        MobileMessaging.handleAction(
            identifier: actionId,
            category: nil,
            message: message,
            notificationUserInfo: message?.originalPayload,
            userText: nil,
            completionHandler: {}
        )
    }
    
    private func dismissAndCleanup() {
        delegate?.didDismissMessage()
        
        self.messageController = nil
        self.bannerManager = nil
        self.webView?.stopLoading()
    }
}

/// Delegate for web view which makes sure web view is ready for presentation, then it calls the provided callback with `webView`. If something fails it calls the
/// callback with `nil`.
private class WebViewPreloadingDelegate: NSObject, WKNavigationDelegate, NamedLogger {
    private let completionHandler: (WebViewWithHeight?) -> Void
    
    init(withCompletion completionHandler: @escaping (WebViewWithHeight?) -> Void) {
        self.completionHandler = completionHandler
    }
    
    // MARK: - WKNavigationDelegate
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        unasignSelfAsDelegate(webView: webView)
        
        ScriptMethodInvoker(webView: webView).readBodyHeight { [weak self] height, error in
            if let self {
                if let height {
                    self.completionHandler((webView, height))
                } else {
                    self.completionHandler(nil)
                }
            }
        }
    }
    
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        unasignSelfAsDelegate(webView: webView)
        self.completionHandler(nil)
    }
    
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        unasignSelfAsDelegate(webView: webView)
        self.completionHandler(nil)
    }
    
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        unasignSelfAsDelegate(webView: webView)
        self.completionHandler(nil)
    }
    
    // MARK: -
    private func unasignSelfAsDelegate(webView: WKWebView) {
        if webView.navigationDelegate === self {
            webView.navigationDelegate = nil
        }
    }
}

internal func calculateInAppMessageWidth(superFrame: CGRect, margin: CGFloat) -> CGFloat {
    return superFrame.width - margin * 2
}

fileprivate extension MM_MTMessage {
    typealias InternalDataProducer = (_ oldInternalData: MMStringKeyPayload) -> MMStringKeyPayload
    
    /// Creates a copy of this message with new `internalData` produced by `internalDataProducer`.
    func withNewInternalData(_ internalDataProducer: InternalDataProducer) -> MM_MTMessage? {
        var newOriginalPayload = originalPayload
        if let oldInternalData = newOriginalPayload[Consts.APNSPayloadKeys.internalData] as? MMStringKeyPayload {
            newOriginalPayload[Consts.APNSPayloadKeys.internalData] = internalDataProducer(oldInternalData)
        }
        
        return MM_MTMessage(
            payload: newOriginalPayload,
            deliveryMethod: deliveryMethod,
            seenDate: seenDate,
            deliveryReportDate: deliveryReportedDate,
            seenStatus: seenStatus,
            isDeliveryReportSent: isDeliveryReportSent)
    }
}

extension CGRect {
    var smallerDimension: CGFloat {
        get {
            return min(height, width)
        }
    }
}
