// 
//  AlertOperation.swift
//  MobileMessaging
//
//  Copyright (c) 2016-2025 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

/// Presents the in-app message and waits until it is dismissed, or dismisses it manually if the alert operation gets cancelled. It uses the appropriate
/// implementation of `InAppMessagePresenter` depending on the type of the in-app message (old-style native type or new-style web type).
class AlertOperation: Foundation.Operation, NamedLogger, InAppMessagePresenterDelegate {
    let semaphore: DispatchSemaphore = DispatchSemaphore(value: 0)
    let message: MM_MTMessage
    let text: String
    /// Set for Full-Featured in-app messages, whose presentation is coordinated by `FullFeaturedInAppDisplayController`.
    let fullFeaturedAttempt: FullFeaturedInAppAttempt?
    
    private var presenter: (any InAppMessagePresenter)?
    
    /// Set once this operation sees the display permission disabled. Written on the operation thread or on the main
    /// thread (when the presenter checks again), read when the operation finishes.
    private let stateLock = NSLock()
    private var _sawDisplayDisabled = false
    private var sawDisplayDisabled: Bool {
        get { stateLock.lock(); defer { stateLock.unlock() }; return _sawDisplayDisabled }
        set { stateLock.lock(); _sawDisplayDisabled = newValue; stateLock.unlock() }
    }
    
    init(withMessage message: MM_MTMessage, text: String, fullFeaturedAttempt: FullFeaturedInAppAttempt? = nil) {
        self.message = message
        self.text = text
        self.fullFeaturedAttempt = fullFeaturedAttempt
        super.init()
        self.addObserver(self, forKeyPath: "isCancelled", options: NSKeyValueObservingOptions.new, context: nil)
    }
    
    deinit {
        self.removeObserver(self, forKeyPath: "isCancelled")
    }
    
    override func main() {
        guard notCancelledNorMessageExpired, fullFeaturedDisplayEnabled else {
            cancelPresenter()
            notifyAttemptFinished()
            return
        }
        
        
        guard let _presenter = createPresenter() else {
            semaphore.signal()
            notifyAttemptFinished()
            return
        }
        
        presenter = _presenter
        
        MobileMessaging.sharedInstance?.interactiveAlertManager?.delegate?.willDisplay(self.message)
        presenter?.presentMessage()
        waitUntilAlertDismissed()
        notifyAttemptFinished()
    }
    
    // MARK: - Semaphore
    private func waitUntilAlertDismissed() {
        semaphore.wait()
    }
    
    private func notifyAlertDismissed() {
        semaphore.signal()
    }
    
    // MARK: - KVO
    override func observeValue(forKeyPath keyPath: String?, of object: Any?, change: [NSKeyValueChangeKey : Any]?, context: UnsafeMutableRawPointer?) {
        if keyPath == "isCancelled" {
            if (change?[NSKeyValueChangeKey.newKey] as? Bool ?? false) == true {
                cancelPresenter()
                notifyAttemptFinished()
            }
        } else {
            return
        }
    }
    
    // MARK: - InAppMessagePresenterDelegate
    func shouldLoadResources() -> Bool {
        notCancelledNorMessageExpired && fullFeaturedDisplayEnabled
    }
    
    func getPresenterViewController() -> UIViewController? {
        guard notCancelledNorMessageExpired else { return nil }
        
        return MobileMessaging.messageHandlingDelegate?.inAppPresentingViewController?(for: message)
        ?? MobileMessaging.application.visibleViewController
    }
    
    func shouldPresent() -> Bool {
        guard notCancelledNorMessageExpired else { return false }
        guard let fullFeaturedAttempt else { return true }
        return fullFeaturedAttempt.controller?.beginPresentation(fullFeaturedAttempt) ?? false
    }
    
    func didDismissMessage() {
        notifyAlertDismissed()
    }
    
    func didFailToPresent() {
        logError("in-app message couldn't be presented")
        notifyAlertDismissed()
    }
    
    func didAbortPresentation() {
        logDebug("in-app message presentation aborted")
        notifyAlertDismissed()
    }
    
    func didPresent() {
        MobileMessaging.sharedInstance?.setSeen(userInitiated: false, messageIds: [message.messageId], immediately: true, completion: {})
    }
    
    // MARK: -
    private var notCancelledNorMessageExpired: Bool { !isCancelled && !message.isExpired }
    
    /// Thread-safe check of the display permission for Full-Featured in-app messages. Always `true` for other messages.
    /// Remembers when the permission was seen disabled, so the controller can retain the message.
    private var fullFeaturedDisplayEnabled: Bool {
        guard let fullFeaturedAttempt else { return true }
        let enabled = fullFeaturedAttempt.controller?.isDisplayEnabled ?? false
        if !enabled {
            sawDisplayDisabled = true
        }
        return enabled
    }
    
    /// Creates the appropriate `InAppMessagePresenter` depending on the type of the message.
    private func createPresenter() -> (any InAppMessagePresenter)? {
        if let inAppMessage = message as? MMInAppMessage {
            return WebInAppMessagePresenter(forMessage: inAppMessage, withDelegate: self, inAppsEnabled: MobileMessaging.sharedInstance?.fullFeaturedInAppsEnabled ?? false)
        } else {
            return NativeInAppMessagePresenter(forMessage: message, text: message.text ?? "", withDelegate: self)
        }
    }
    
    private func cancelPresenter() {
        logDebug("canceled. Message expired?: \(message.isExpired.description)")
        DispatchQueue.main.async() {
            self.presenter?.dismissPresentedMessage()
        }
        notifyAlertDismissed()
    }
    
    /// Lets the display controller release the attempt. Ignored by the controller if the attempt is already presenting or finished.
    private func notifyAttemptFinished() {
        guard let fullFeaturedAttempt else { return }
        let reason: FullFeaturedInAppAttempt.StopReason = isCancelled ? .cancelled : (sawDisplayDisabled ? .displayDisabled : .other)
        inMain {
            fullFeaturedAttempt.controller?.attemptDidFinish(fullFeaturedAttempt, reason: reason)
        }
    }
}
