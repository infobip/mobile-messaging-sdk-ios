//
//  FullFeaturedInAppDisplayController.swift
//  MobileMessaging
//
//  Copyright (c) 2016-2025 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

import Foundation
import UIKit

/// One attempt to present a Full-Featured in-app message through the `AlertQueue`.
///
/// An attempt is created on the main thread when pending content is handed over to the `AlertQueue`. Its state is
/// main-thread-confined; the `AlertOperation` running it only reads the thread-safe display permission from a
/// background thread and otherwise consults the controller on the main thread.
/// How recent an in-app message is. Newer messages win over older ones when only one can be retained.
///
/// Messages are ordered by their send date. Reception order breaks ties, because messages handled in one batch (e.g.
/// after a message sync) can reach the controller in any order.
struct FullFeaturedInAppRecency: Comparable {
    let sendDate: TimeInterval
    let sequence: UInt64

    static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.sendDate, lhs.sequence) < (rhs.sendDate, rhs.sequence)
    }
}

final class FullFeaturedInAppAttempt {
    /// Why the alert operation running an attempt stopped without presenting the message.
    enum StopReason {
        /// The operation was cancelled.
        case cancelled
        /// The operation saw the display permission disabled. The permission may have been enabled again by the time
        /// the controller learns about it, so the message must not be dropped.
        case displayDisabled
        /// Any other reason: the message expired, loading failed or there was nothing to present it with.
        case other
    }

    enum State {
        /// Queued or loading resources. Nothing is visible yet, so the attempt can still be deferred.
        case unshown
        /// Presentation started. The message is considered consumed and is never retained again.
        case presenting
        /// Deferred, cancelled or failed before presentation.
        case finished
    }

    let message: MMInAppMessage
    /// Used to keep only the latest message pending.
    let recency: FullFeaturedInAppRecency
    weak var controller: FullFeaturedInAppDisplayController?
    weak var operation: Foundation.Operation?
    fileprivate(set) var state: State = .unshown

    init(message: MMInAppMessage, recency: FullFeaturedInAppRecency, controller: FullFeaturedInAppDisplayController) {
        self.message = message
        self.recency = recency
        self.controller = controller
    }
}

/// Controls when Full-Featured (FF) in-app messages are allowed to be presented.
///
/// Presentation of FF in-app messages requires the display permission to be enabled and the application to be active.
/// While either condition is not satisfied, only the latest FF message is retained in memory (the "pending" message).
/// The pending message is re-evaluated when the permission gets enabled or when the application becomes active, and
/// it is presented only if it's not expired. Message reception, delivery reporting, native and mirror in-app messages
/// are not affected by this controller.
///
/// Except for `isDisplayEnabled`, which is thread-safe, the state of the controller is confined to the main thread.
/// Public entry points hop to the main thread by themselves.
final class FullFeaturedInAppDisplayController: NSObject, NamedLogger {
    typealias ApplicationStateProvider = () -> UIApplication.State
    typealias OperationEnqueuer = (AlertOperation) -> Void

    private let lock = NSLock()
    private var _isDisplayEnabled: Bool = true
    private var _initialDisplayEnabled: Bool = true

    // MARK: - Main-thread-confined state
    private var pending: (message: MMInAppMessage, recency: FullFeaturedInAppRecency)?
    /// The most recent message submitted since the pending content was last cleared, whether it's pending, queued,
    /// presented or discarded. Only this message can become pending again after its attempt is stopped.
    private var newestRecency: FullFeaturedInAppRecency?
    private var lastSequence: UInt64 = 0
    private var unshownAttempts: [FullFeaturedInAppAttempt] = []

    private let applicationState: ApplicationStateProvider
    private let enqueueOperation: OperationEnqueuer

    init(
        applicationState: @escaping ApplicationStateProvider = { MobileMessaging.application.applicationState },
        enqueueOperation: @escaping OperationEnqueuer = { AlertQueue.sharedInstace.enqueueAlert(operation: $0) }
    ) {
        self.applicationState = applicationState
        self.enqueueOperation = enqueueOperation
        super.init()
        setupObservers()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: - Display permission

    /// Whether FF in-app messages are currently allowed to be presented. Thread-safe.
    var isDisplayEnabled: Bool {
        lock.lock(); defer { lock.unlock() }
        return _isDisplayEnabled
    }

    /// The permission the controller starts with and returns to when the SDK stops.
    var initialDisplayEnabled: Bool {
        lock.lock(); defer { lock.unlock() }
        return _initialDisplayEnabled
    }

    /// Sets both the initial and the current permission. Meant to be used while configuring the SDK, before it starts.
    func configureInitialDisplayEnabled(_ enabled: Bool) {
        lock.lock()
        _initialDisplayEnabled = enabled
        lock.unlock()
        setDisplayEnabled(enabled)
    }

    /// Changes the current permission. The change is not persisted. Can be called from any thread; the permission
    /// takes effect immediately and the pending content is re-evaluated on the main thread.
    func setDisplayEnabled(_ enabled: Bool) {
        lock.lock()
        let changed = _isDisplayEnabled != enabled
        _isDisplayEnabled = enabled
        lock.unlock()

        if changed {
            logDebug("In-app display \(enabled ? "enabled" : "disabled")")
        }
        inMain { self.reevaluate() }
    }

    // MARK: - Messages

    /// Accepts a new FF in-app message for presentation. The message replaces an older pending message, but never a
    /// newer one. It is presented right away if presentation is allowed, otherwise it stays pending. Can be called from
    /// any thread.
    func submit(_ message: MMInAppMessage) {
        inMain {
            self.lastSequence += 1
            let recency = FullFeaturedInAppRecency(sendDate: message.sendDateTime, sequence: self.lastSequence)
            if let pending = self.pending, pending.recency > recency {
                self.logDebug("In-app \(message.messageId) is dropped, the pending in-app \(pending.message.messageId) is newer")
                return
            }
            self.pending = (message, recency)
            if self.newestRecency.map({ recency > $0 }) ?? true {
                self.newestRecency = recency
            }
            self.logDebug("In-app \(message.messageId) is pending")
            self.reevaluate()
        }
    }

    /// Drops the pending message and stops unshown attempts. Already visible content is not dismissed. The display
    /// permission is not changed. Can be called from any thread.
    func clearPendingContent() {
        inMain {
            self.pending = nil
            self.newestRecency = nil
            self.cancelUnshownAttempts(retainingLatest: false)
        }
    }

    /// Clears the pending content and returns the display permission to its initial value. Used when the SDK stops so
    /// runtime permission changes don't leak into the next session. Can be called from any thread.
    func reset() {
        lock.lock()
        _isDisplayEnabled = _initialDisplayEnabled
        lock.unlock()
        clearPendingContent()
    }

    // MARK: - Application state

    func applicationDidBecomeActive() {
        assert(Thread.isMainThread)
        reevaluate()
    }

    func applicationWillResignActive() {
        assert(Thread.isMainThread)
        // Retain only the latest message while the application is not active.
        cancelUnshownAttempts(retainingLatest: true)
    }

    // MARK: - Attempt callbacks (main thread)

    /// Called by the alert operation immediately before presentation. Returns `true` if the presentation may proceed,
    /// in which case the message is considered consumed. Otherwise the attempt is either deferred (message becomes
    /// pending again, unless a newer one is already pending) or dropped (message expired).
    func beginPresentation(_ attempt: FullFeaturedInAppAttempt) -> Bool {
        assert(Thread.isMainThread)
        guard attempt.state == .unshown, attempt.operation?.isCancelled != true else {
            return false
        }
        guard !attempt.message.isExpired else {
            logDebug("In-app \(attempt.message.messageId) expired before presentation, discarding")
            finish(attempt)
            return false
        }
        guard isPresentationAllowed else {
            logDebug("In-app \(attempt.message.messageId) presentation is not allowed now, deferring")
            deferAttempt(attempt)
            return false
        }
        attempt.state = .presenting
        removeFromUnshown(attempt)
        return true
    }

    /// Called when the alert operation running the attempt finished without presenting, or got cancelled. Late
    /// callbacks for attempts that are already finished or presenting are ignored.
    ///
    /// - A cancelled attempt is dropped.
    /// - An attempt stopped because the operation saw the permission disabled is deferred and the pending content is
    ///   re-evaluated against the current permission. After a quick pause and resume the permission can already be
    ///   enabled again here, and the message must not be lost because of that.
    /// - Otherwise the attempt is deferred if presentation is not allowed now, and dropped if it is (it failed).
    func attemptDidFinish(_ attempt: FullFeaturedInAppAttempt, reason: FullFeaturedInAppAttempt.StopReason) {
        assert(Thread.isMainThread)
        guard attempt.state == .unshown else { return }
        switch reason {
        case .cancelled:
            finish(attempt)
        case .displayDisabled:
            deferAttempt(attempt)
            reevaluate()
        case .other:
            if isPresentationAllowed {
                finish(attempt)
            } else {
                deferAttempt(attempt)
            }
        }
    }

    // MARK: - Private

    private var isPresentationAllowed: Bool {
        isDisplayEnabled && applicationState() == .active
    }

    private func reevaluate() {
        if isPresentationAllowed {
            presentPendingIfPossible()
        } else if !isDisplayEnabled {
            cancelUnshownAttempts(retainingLatest: true)
        }
    }

    private func presentPendingIfPossible() {
        guard let pending else { return }
        self.pending = nil

        guard !pending.message.isExpired else {
            logDebug("Pending in-app \(pending.message.messageId) expired, discarding")
            return
        }

        let attempt = FullFeaturedInAppAttempt(message: pending.message, recency: pending.recency, controller: self)
        let operation = AlertOperation(withMessage: pending.message, text: pending.message.text ?? "", fullFeaturedAttempt: attempt)
        attempt.operation = operation
        unshownAttempts.append(attempt)
        logDebug("In-app \(pending.message.messageId) will be presented")
        enqueueOperation(operation)
    }

    /// Stops every attempt that has not started presenting. When `retainingLatest` is set, only the newest of their
    /// messages can become pending. Older ones are always dropped, so if the newest one has expired nothing is retained
    /// and no older message is used as a fallback.
    private func cancelUnshownAttempts(retainingLatest: Bool) {
        guard let newest = unshownAttempts.max(by: { $0.recency < $1.recency }) else { return }
        for attempt in unshownAttempts where attempt !== newest {
            finish(attempt)
        }
        if retainingLatest {
            deferAttempt(newest)
        } else {
            finish(newest)
        }
    }

    /// Stops the attempt and makes its message pending again, unless it's expired, cancelled by somebody else, or a newer
    /// message was received: pending, queued, already presented or discarded as expired. In the last case the newer
    /// message decides what's retained, so an older message is never retained over a newer one and never displayed after
    /// it.
    private func deferAttempt(_ attempt: FullFeaturedInAppAttempt) {
        guard attempt.state == .unshown else { return }
        let cancelledElsewhere = attempt.operation?.isCancelled == true
        finish(attempt)
        guard !cancelledElsewhere, !attempt.message.isExpired else { return }
        let newerWasReceived = newestRecency.map { $0 > attempt.recency } ?? false
        guard !newerWasReceived else {
            logDebug("In-app \(attempt.message.messageId) is dropped, a newer in-app was received")
            return
        }
        pending = (attempt.message, attempt.recency)
        logDebug("In-app \(attempt.message.messageId) is pending again")
    }

    private func finish(_ attempt: FullFeaturedInAppAttempt) {
        guard attempt.state == .unshown else { return }
        attempt.state = .finished
        removeFromUnshown(attempt)
        // Cancelling an unshown attempt doesn't dismiss anything, it only releases the alert queue.
        attempt.operation?.cancel()
    }

    private func removeFromUnshown(_ attempt: FullFeaturedInAppAttempt) {
        unshownAttempts.removeAll { $0 === attempt }
    }

    private func setupObservers() {
        guard !isTestingProcessRunning else {
            return
        }
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleDidBecomeActive(notification:)),
            name: UIApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleWillResignActive(notification:)),
            name: UIApplication.willResignActiveNotification, object: nil)
    }

    @objc private func handleDidBecomeActive(notification: Notification) {
        applicationDidBecomeActive()
    }

    @objc private func handleWillResignActive(notification: Notification) {
        applicationWillResignActive()
    }

    // MARK: - Testing
    var pendingMessageForTesting: MMInAppMessage? {
        assert(Thread.isMainThread)
        return pending?.message
    }

    var unshownAttemptsForTesting: [FullFeaturedInAppAttempt] {
        assert(Thread.isMainThread)
        return unshownAttempts
    }
}
