//
//  Example/Tests/MobileMessagingTests/FullFeaturedInAppDisplayTests.swift
//  MobileMessagingExample
//
//  Copyright (c) 2016-2025 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

import XCTest
import UIKit
@testable import MobileMessaging

// MARK: - Helpers

private let nowSeconds = testEnvironmentTimestampMillisSince1970 / 1000

/// HTML page implementing the part of the in-app script API the presenter relies on.
private let inAppTestPageUrl: String = {
    let html = "<html><body><script>window.InfobipMobileMessaging = { readBodyHeight: function() { return 120; } };</script>in-app</body></html>"
    return "data:text/html;charset=utf-8," + html.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!
}()

/// - parameter type: 0 banner, 1 popup, 2 fullscreen
/// - parameter expiresIn: seconds from the test environment "now"
/// - parameter sentAgo: seconds before the test environment "now" the message was sent. Not set by default, then the
///   SDK uses the time the message is parsed.
func fullFeaturedInAppPayload(_ messageId: String, type: Int = 1, expiresIn: TimeInterval? = nil, url: String = "about:blank", sentAgo: TimeInterval? = nil) -> MMAPNSPayload {
    var internalData: [String: Any] = [
        "inAppDetails": ["url": url, "type": type, "position": 0]
    ]
    if let sentAgo {
        internalData["sendDateTime"] = (nowSeconds - sentAgo) * 1000
    }
    if let expiresIn {
        internalData["inAppExpiryDateTime"] = (nowSeconds + expiresIn) * 1000
    }
    return [
        "messageId": messageId,
        "aps": ["alert": ["body": "text \(messageId)"]],
        "internalData": internalData
    ]
}

func fullFeaturedInApp(_ messageId: String, type: Int = 1, expiresIn: TimeInterval? = nil, url: String = "about:blank", sentAgo: TimeInterval? = nil) -> MMInAppMessage {
    return MMInAppMessage(payload: fullFeaturedInAppPayload(messageId, type: type, expiresIn: expiresIn, url: url, sentAgo: sentAgo),
                          deliveryMethod: .push,
                          seenDate: nil,
                          deliveryReportDate: nil,
                          seenStatus: .NotSeen,
                          isDeliveryReportSent: false)!
}

private extension AlertOperation {
    var messageId: String { message.messageId }
}

class SeenRecordingMessageHandler: MMMessageHandler {
    private let lock = NSLock()
    private var _seenMessageIds: [String] = []
    var seenMessageIds: [String] {
        lock.lock(); defer { lock.unlock() }
        return _seenMessageIds
    }
    var onSetSeen: (() -> Void)?
    
    override func setSeen(userInitiated: Bool, messageIds: [String], immediately: Bool, completion: @escaping () -> Void) {
        lock.lock()
        _seenMessageIds.append(contentsOf: messageIds)
        lock.unlock()
        onSetSeen?()
        completion()
    }
}

private class RecordingAlertsDelegate: InAppAlertDelegate {
    private let lock = NSLock()
    private var _displayedMessageIds: [String] = []
    var displayedMessageIds: [String] {
        lock.lock(); defer { lock.unlock() }
        return _displayedMessageIds
    }
    var onWillDisplay: ((MM_MTMessage) -> Void)?
    
    func willDisplay(_ message: MM_MTMessage) {
        lock.lock()
        _displayedMessageIds.append(message.messageId)
        lock.unlock()
        onWillDisplay?(message)
    }
}

// MARK: - Controller

/// Covers the pending-message state machine of `FullFeaturedInAppDisplayController` with a fake application state and
/// an alert queue which only records operations.
final class FullFeaturedInAppDisplayControllerTests: MMTestCase {
    private var appState: UIApplication.State = .active
    private var enqueued: [AlertOperation] = []
    private var controller: FullFeaturedInAppDisplayController!
    
    override func setUp() {
        super.setUp()
        appState = .active
        enqueued = []
        controller = FullFeaturedInAppDisplayController(
            applicationState: { [unowned self] in self.appState },
            enqueueOperation: { [unowned self] in self.enqueued.append($0) })
    }
    
    override func tearDown() {
        controller = nil
        enqueued = []
        super.tearDown()
    }
    
    func testThatDisplayIsEnabledByDefaultAndMessagesArePresentedRightAway() {
        XCTAssertTrue(controller.isDisplayEnabled)
        
        controller.submit(fullFeaturedInApp("A"))
        
        XCTAssertEqual(enqueued.map(\.messageId), ["A"])
        XCTAssertNil(controller.pendingMessageForTesting)
    }
    
    func testThatMessagesArePresentedSequentiallyWhileActiveAndEnabled() {
        controller.submit(fullFeaturedInApp("A"))
        controller.submit(fullFeaturedInApp("B"))
        
        XCTAssertEqual(enqueued.map(\.messageId), ["A", "B"])
    }
    
    // AC 1, 2
    func testThatOnlyTheLatestMessageIsPresentedAfterEnabling() {
        controller.setDisplayEnabled(false)
        
        controller.submit(fullFeaturedInApp("A"))
        controller.submit(fullFeaturedInApp("B"))
        controller.submit(fullFeaturedInApp("C"))
        
        XCTAssertTrue(enqueued.isEmpty)
        XCTAssertEqual(controller.pendingMessageForTesting?.messageId, "C")
        
        controller.setDisplayEnabled(true)
        
        XCTAssertEqual(enqueued.map(\.messageId), ["C"])
        XCTAssertNil(controller.pendingMessageForTesting)
    }
    
    // AC 3
    func testThatBecomingActiveWhileDisabledPresentsNothing() {
        controller.setDisplayEnabled(false)
        appState = .background
        controller.submit(fullFeaturedInApp("C"))
        
        appState = .active
        controller.applicationDidBecomeActive()
        
        XCTAssertTrue(enqueued.isEmpty)
        XCTAssertEqual(controller.pendingMessageForTesting?.messageId, "C")
    }
    
    // AC 4
    func testThatEnablingWhileInBackgroundWaitsUntilApplicationBecomesActive() {
        controller.setDisplayEnabled(false)
        controller.submit(fullFeaturedInApp("C"))
        appState = .background
        
        controller.setDisplayEnabled(true)
        XCTAssertTrue(enqueued.isEmpty)
        
        appState = .inactive
        controller.applicationDidBecomeActive() // still not active, nothing should happen
        XCTAssertTrue(enqueued.isEmpty)
        
        appState = .active
        controller.applicationDidBecomeActive()
        XCTAssertEqual(enqueued.map(\.messageId), ["C"])
    }
    
    func testThatMessagesReceivedWhileNotActiveArePresentedOnceActive() {
        appState = .background
        controller.submit(fullFeaturedInApp("A"))
        controller.submit(fullFeaturedInApp("B"))
        XCTAssertTrue(enqueued.isEmpty)
        
        appState = .active
        controller.applicationDidBecomeActive()
        
        XCTAssertEqual(enqueued.map(\.messageId), ["B"])
    }
    
    // AC 5
    func testThatExpiredLatestMessageIsDiscardedWithoutFallingBackToOlderOnes() {
        controller.setDisplayEnabled(false)
        controller.submit(fullFeaturedInApp("A"))
        controller.submit(fullFeaturedInApp("B"))
        controller.submit(fullFeaturedInApp("C", expiresIn: 10))
        
        timeTravel(to: Date(timeIntervalSince1970: nowSeconds + 20)) {
            controller.setDisplayEnabled(true)
        }
        
        XCTAssertTrue(enqueued.isEmpty)
        XCTAssertNil(controller.pendingMessageForTesting)
    }
    
    func testThatUnexpiredLatestMessageIsPresented() {
        controller.setDisplayEnabled(false)
        controller.submit(fullFeaturedInApp("C", expiresIn: 30))
        
        timeTravel(to: Date(timeIntervalSince1970: nowSeconds + 20)) {
            controller.setDisplayEnabled(true)
        }
        
        XCTAssertEqual(enqueued.map(\.messageId), ["C"])
    }
    
    // AC 6
    func testThatRepeatedEnablingDoesNotReplayConsumedContent() {
        controller.setDisplayEnabled(false)
        controller.submit(fullFeaturedInApp("C"))
        
        controller.setDisplayEnabled(true)
        controller.setDisplayEnabled(true)
        XCTAssertEqual(enqueued.count, 1)
        
        XCTAssertTrue(enqueued[0].shouldPresent(), "presentation should start")
        
        controller.setDisplayEnabled(false)
        controller.setDisplayEnabled(true)
        controller.applicationWillResignActive()
        controller.applicationDidBecomeActive()
        
        XCTAssertEqual(enqueued.count, 1)
        XCTAssertNil(controller.pendingMessageForTesting)
    }
    
    // AC 7
    func testThatPausingWhileQueuedPreventsPresentationAndRetainsTheMessage() {
        controller.submit(fullFeaturedInApp("C"))
        let operation = enqueued[0]
        
        controller.setDisplayEnabled(false)
        
        XCTAssertTrue(operation.isCancelled, "queued operation must be released")
        XCTAssertFalse(operation.shouldLoadResources())
        XCTAssertFalse(operation.shouldPresent())
        XCTAssertEqual(controller.pendingMessageForTesting?.messageId, "C")
        XCTAssertTrue(controller.unshownAttemptsForTesting.isEmpty)
        
        controller.setDisplayEnabled(true)
        XCTAssertEqual(enqueued.map(\.messageId), ["C", "C"])
        XCTAssertFalse(enqueued[1].isCancelled)
    }
    
    // AC 7
    func testThatPausingFromBackgroundThreadWhileLoadingPreventsPresentation() {
        controller.submit(fullFeaturedInApp("C"))
        let operation = enqueued[0]
        XCTAssertTrue(operation.shouldLoadResources(), "resources are loading")
        
        // The permission takes effect immediately, even before the main thread reconciles the pending state.
        let disabled = expectation(description: "disabled")
        DispatchQueue.global().async {
            self.controller.setDisplayEnabled(false)
            XCTAssertFalse(operation.shouldLoadResources())
            disabled.fulfill()
        }
        wait(for: [disabled], timeout: 5)
        
        XCTAssertFalse(operation.shouldPresent())
        XCTAssertTrue(operation.isCancelled)
        XCTAssertEqual(controller.pendingMessageForTesting?.messageId, "C")
    }
    
    func testThatResigningActiveRetainsOnlyTheLatestUnshownMessage() {
        controller.submit(fullFeaturedInApp("A"))
        controller.submit(fullFeaturedInApp("B"))
        let queued = enqueued
        
        appState = .inactive
        controller.applicationWillResignActive()
        
        XCTAssertTrue(queued.allSatisfy(\.isCancelled))
        XCTAssertEqual(controller.pendingMessageForTesting?.messageId, "B")
        
        appState = .active
        controller.applicationDidBecomeActive()
        XCTAssertEqual(enqueued.map(\.messageId), ["A", "B", "B"])
    }
    
    /// A is presenting, B and C are queued behind it. C (the newest) expires.
    private func queueBehindPresentingMessage(newestExpiresIn: TimeInterval) -> (b: AlertOperation, c: AlertOperation) {
        controller.submit(fullFeaturedInApp("A"))
        XCTAssertTrue(enqueued[0].shouldPresent(), "A is presenting")
        controller.submit(fullFeaturedInApp("B"))
        controller.submit(fullFeaturedInApp("C", expiresIn: newestExpiresIn))
        XCTAssertEqual(enqueued.map(\.messageId), ["A", "B", "C"])
        return (enqueued[1], enqueued[2])
    }
    
    func testThatExpiredNewestQueuedMessageDoesNotFallBackToOlderOneOnResignActive() {
        let queued = queueBehindPresentingMessage(newestExpiresIn: 10)
        
        timeTravel(to: Date(timeIntervalSince1970: nowSeconds + 20)) {
            appState = .background
            controller.applicationWillResignActive()
            
            XCTAssertTrue(queued.b.isCancelled && queued.c.isCancelled)
            XCTAssertNil(controller.pendingMessageForTesting, "B must not be retained when the newer C expired")
            
            appState = .active
            controller.applicationDidBecomeActive()
        }
        XCTAssertEqual(enqueued.count, 3, "nothing is replayed")
    }
    
    func testThatExpiredNewestQueuedMessageDoesNotFallBackToOlderOneOnPause() {
        let queued = queueBehindPresentingMessage(newestExpiresIn: 10)
        
        timeTravel(to: Date(timeIntervalSince1970: nowSeconds + 20)) {
            controller.setDisplayEnabled(false)
            XCTAssertTrue(queued.b.isCancelled && queued.c.isCancelled)
            XCTAssertNil(controller.pendingMessageForTesting, "B must not be retained when the newer C expired")
            controller.setDisplayEnabled(true)
        }
        XCTAssertEqual(enqueued.count, 3, "nothing is replayed")
    }
    
    func testThatOlderAttemptDeferredAtPresentationTimeDoesNotWinOverNewerQueuedOne() {
        let queued = queueBehindPresentingMessage(newestExpiresIn: 10)
        
        // B reaches its presentation step while the app isn't active (lifecycle event not delivered yet)
        appState = .inactive
        XCTAssertFalse(queued.b.shouldPresent())
        XCTAssertNil(controller.pendingMessageForTesting, "B is dropped, the newer C decides")
        
        timeTravel(to: Date(timeIntervalSince1970: nowSeconds + 20)) {
            controller.applicationWillResignActive()
            XCTAssertNil(controller.pendingMessageForTesting, "C expired, nothing is retained")
            appState = .active
            controller.applicationDidBecomeActive()
        }
        XCTAssertEqual(enqueued.count, 3, "nothing is replayed")
    }
    
    func testThatUnexpiredNewestQueuedMessageIsRetainedOverOlderOnes() {
        let queued = queueBehindPresentingMessage(newestExpiresIn: 60)
        
        appState = .inactive
        XCTAssertFalse(queued.b.shouldPresent())
        controller.applicationWillResignActive()
        XCTAssertEqual(controller.pendingMessageForTesting?.messageId, "C")
        
        appState = .active
        controller.applicationDidBecomeActive()
        XCTAssertEqual(enqueued.map(\.messageId), ["A", "B", "C", "C"])
    }
    
    // MARK: Batches in any order (PR review)
    
    func testThatOlderMessageHandledLaterInBatchDoesNotReplaceNewerPendingOne() {
        controller.setDisplayEnabled(false)
        
        // One batch: B (newer) reaches the controller before A (older).
        controller.submit(fullFeaturedInApp("B", sentAgo: 10))
        controller.submit(fullFeaturedInApp("A", sentAgo: 60))
        
        XCTAssertEqual(controller.pendingMessageForTesting?.messageId, "B")
        controller.setDisplayEnabled(true)
        XCTAssertEqual(enqueued.map(\.messageId), ["B"])
    }
    
    func testThatNewerMessageReplacesPendingOne() {
        controller.setDisplayEnabled(false)
        controller.submit(fullFeaturedInApp("A", sentAgo: 60))
        controller.submit(fullFeaturedInApp("B", sentAgo: 10))
        XCTAssertEqual(controller.pendingMessageForTesting?.messageId, "B")
    }
    
    func testThatMessagesSentAtTheSameTimeAreOrderedByReception() {
        controller.setDisplayEnabled(false)
        controller.submit(fullFeaturedInApp("A", sentAgo: 10))
        controller.submit(fullFeaturedInApp("B", sentAgo: 10))
        XCTAssertEqual(controller.pendingMessageForTesting?.messageId, "B")
    }
    
    func testThatNewestQueuedMessageIsChosenBySendDateWhenPausing() {
        // Batch while active: B (newer) queued before A (older), behind an older presenting message.
        controller.submit(fullFeaturedInApp("X", sentAgo: 120))
        XCTAssertTrue(enqueued[0].shouldPresent())
        controller.submit(fullFeaturedInApp("B", sentAgo: 10))
        controller.submit(fullFeaturedInApp("A", sentAgo: 60))
        
        controller.setDisplayEnabled(false)
        
        XCTAssertEqual(controller.pendingMessageForTesting?.messageId, "B")
    }
    
    func testThatOlderQueuedMessageIsNotRetainedAfterNewerOneWasPresented() {
        // Delivered out of order while active: the newer N arrives first and is presented, the older O is queued behind it.
        controller.submit(fullFeaturedInApp("N", sentAgo: 10))
        XCTAssertTrue(enqueued[0].shouldPresent(), "N is presenting")
        controller.submit(fullFeaturedInApp("O", sentAgo: 60))
        XCTAssertEqual(enqueued.map(\.messageId), ["N", "O"])
        
        // Paused (or the application resigns active) before O is shown.
        controller.setDisplayEnabled(false)
        
        XCTAssertTrue(enqueued[1].isCancelled)
        XCTAssertNil(controller.pendingMessageForTesting, "O is older than the already presented N, it must not be shown later")
        controller.setDisplayEnabled(true)
        XCTAssertEqual(enqueued.count, 2, "nothing is replayed")
    }
    
    func testThatOlderQueuedMessageIsNotRetainedAfterNewerOneWasDiscardedAsExpired() {
        controller.submit(fullFeaturedInApp("X", sentAgo: 120))
        XCTAssertTrue(enqueued[0].shouldPresent(), "X is presenting")
        controller.submit(fullFeaturedInApp("O", sentAgo: 60))
        // N is newer but already expired: it's discarded right away and never queued.
        controller.submit(fullFeaturedInApp("N", expiresIn: -1, sentAgo: 10))
        XCTAssertEqual(enqueued.map(\.messageId), ["X", "O"])
        
        // O reaches its show step while the application isn't active.
        appState = .inactive
        XCTAssertFalse(enqueued[1].shouldPresent())
        
        XCTAssertNil(controller.pendingMessageForTesting, "no fallback to the older O after the newer N")
        appState = .active
        controller.applicationDidBecomeActive()
        XCTAssertEqual(enqueued.count, 2, "nothing is replayed")
    }
    
    func testThatPendingContentClearResetsTheNewestMessage() {
        controller.submit(fullFeaturedInApp("N", sentAgo: 10))
        XCTAssertTrue(enqueued[0].shouldPresent())
        controller.clearPendingContent()
        
        controller.submit(fullFeaturedInApp("O", sentAgo: 60))
        controller.setDisplayEnabled(false)
        XCTAssertEqual(controller.pendingMessageForTesting?.messageId, "O", "after a clear an older message is not blocked by N")
    }
    
    // MARK: Quick pause and resume (PR review)
    
    func testThatOperationStoppedByDisabledPermissionIsRetainedAfterQuickResume() {
        controller.submit(fullFeaturedInApp("C"))
        let operation = enqueued[0]
        
        // The main thread is busy while, from another thread, display is paused, the alert operation sees it disabled
        // and stops, and display is resumed again. The main thread then sees the permission already enabled.
        let mainBlocked = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            self.controller.setDisplayEnabled(false)
            operation.start()
            XCTAssertTrue(operation.isFinished, "the stopped operation must release the alert queue")
            self.controller.setDisplayEnabled(true)
            mainBlocked.signal()
        }
        mainBlocked.wait()
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        
        XCTAssertEqual(enqueued.map(\.messageId), ["C", "C"], "C must not be lost, it is presented again")
        XCTAssertNil(controller.pendingMessageForTesting)
    }
    
    func testThatOperationStoppedByDisabledPermissionStaysPendingWhileStillDisabled() {
        controller.submit(fullFeaturedInApp("C"))
        let attempt = enqueued[0].fullFeaturedAttempt!
        
        controller.attemptDidFinish(attempt, reason: .displayDisabled)
        
        // The permission is enabled in this controller (the operation saw an earlier value), so C is presented again.
        XCTAssertEqual(enqueued.map(\.messageId), ["C", "C"])
        
        controller.setDisplayEnabled(false)
        let secondAttempt = enqueued[1].fullFeaturedAttempt!
        controller.attemptDidFinish(secondAttempt, reason: .displayDisabled)
        XCTAssertEqual(controller.pendingMessageForTesting?.messageId, "C")
        XCTAssertEqual(enqueued.count, 2)
    }
    
    func testThatExpiredMessageStoppedByDisabledPermissionIsDropped() {
        controller.submit(fullFeaturedInApp("C", expiresIn: 10))
        let attempt = enqueued[0].fullFeaturedAttempt!
        
        timeTravel(to: Date(timeIntervalSince1970: nowSeconds + 20)) {
            controller.attemptDidFinish(attempt, reason: .displayDisabled)
        }
        XCTAssertNil(controller.pendingMessageForTesting)
        XCTAssertEqual(enqueued.count, 1)
    }
    
    func testThatPresentationIsDeferredIfApplicationIsNotActiveAtPresentationTime() {
        controller.submit(fullFeaturedInApp("C"))
        let operation = enqueued[0]
        
        appState = .inactive
        XCTAssertFalse(operation.shouldPresent())
        XCTAssertEqual(controller.pendingMessageForTesting?.messageId, "C")
        
        appState = .active
        controller.applicationDidBecomeActive()
        XCTAssertEqual(enqueued.map(\.messageId), ["C", "C"])
    }
    
    // AC 8
    func testThatLateCallbacksCannotReplaceNewerPendingMessage() {
        controller.submit(fullFeaturedInApp("A"))
        let operationA = enqueued[0]
        let attemptA = operationA.fullFeaturedAttempt!
        
        appState = .inactive // no notification yet, as if the callback races the lifecycle event
        controller.submit(fullFeaturedInApp("C"))
        XCTAssertEqual(controller.pendingMessageForTesting?.messageId, "C")
        
        // A reaches the presentation step late.
        XCTAssertFalse(operationA.shouldPresent())
        XCTAssertEqual(controller.pendingMessageForTesting?.messageId, "C")
        
        // Late completion callbacks of A.
        controller.attemptDidFinish(attemptA, reason: .other)
        controller.attemptDidFinish(attemptA, reason: .cancelled)
        XCTAssertFalse(controller.beginPresentation(attemptA))
        XCTAssertEqual(controller.pendingMessageForTesting?.messageId, "C")
        
        appState = .active
        controller.applicationDidBecomeActive()
        XCTAssertEqual(enqueued.map(\.messageId), ["A", "C"])
        XCTAssertNil(controller.pendingMessageForTesting)
        
        // Another late callback of A after C got consumed must not bring A back.
        controller.attemptDidFinish(attemptA, reason: .other)
        controller.setDisplayEnabled(false)
        controller.setDisplayEnabled(true)
        XCTAssertEqual(enqueued.map(\.messageId), ["A", "C", "C"], "only C, which was not shown yet, can come back")
    }
    
    func testThatPausingDoesNotCancelContentThatStartedPresenting() {
        controller.submit(fullFeaturedInApp("C"))
        let operation = enqueued[0]
        XCTAssertTrue(operation.shouldPresent())
        
        controller.setDisplayEnabled(false)
        controller.applicationWillResignActive()
        
        XCTAssertFalse(operation.isCancelled, "visible content must not be dismissed")
        XCTAssertNil(controller.pendingMessageForTesting)
    }
    
    func testThatCancellationBySomebodyElseDropsTheMessage() {
        controller.submit(fullFeaturedInApp("C"))
        
        enqueued[0].cancel() // i.e. AlertQueue.cancelAllAlerts()
        
        XCTAssertTrue(controller.unshownAttemptsForTesting.isEmpty)
        controller.setDisplayEnabled(false)
        controller.setDisplayEnabled(true)
        XCTAssertEqual(enqueued.count, 1)
        XCTAssertNil(controller.pendingMessageForTesting)
    }
    
    func testThatFailureWhilePresentationIsAllowedDropsTheMessage() {
        controller.submit(fullFeaturedInApp("C"))
        let attempt = enqueued[0].fullFeaturedAttempt!
        
        controller.attemptDidFinish(attempt, reason: .other)
        
        XCTAssertNil(controller.pendingMessageForTesting)
        controller.applicationDidBecomeActive()
        XCTAssertEqual(enqueued.count, 1)
    }
    
    func testThatOperationStoppedWhilePresentationIsNotAllowedIsDeferred() {
        controller.submit(fullFeaturedInApp("C"))
        let attempt = enqueued[0].fullFeaturedAttempt!
        
        appState = .background
        controller.attemptDidFinish(attempt, reason: .other)
        
        XCTAssertEqual(controller.pendingMessageForTesting?.messageId, "C")
    }
    
    func testThatClearingPendingContentKeepsPermission() {
        controller.setDisplayEnabled(false)
        controller.submit(fullFeaturedInApp("C"))
        
        controller.clearPendingContent()
        
        XCTAssertNil(controller.pendingMessageForTesting)
        XCTAssertFalse(controller.isDisplayEnabled)
        controller.setDisplayEnabled(true)
        XCTAssertTrue(enqueued.isEmpty)
    }
    
    func testThatClearingPendingContentReleasesUnshownAttemptsWithoutRetainingThem() {
        controller.submit(fullFeaturedInApp("C"))
        let operation = enqueued[0]
        
        controller.clearPendingContent()
        
        XCTAssertTrue(operation.isCancelled)
        XCTAssertNil(controller.pendingMessageForTesting)
        XCTAssertTrue(controller.unshownAttemptsForTesting.isEmpty)
    }
    
    func testThatResetRestoresTheInitialPermission() {
        controller.configureInitialDisplayEnabled(false)
        XCTAssertFalse(controller.isDisplayEnabled)
        controller.setDisplayEnabled(true)
        controller.setDisplayEnabled(false)
        controller.submit(fullFeaturedInApp("C"))
        
        controller.reset()
        
        XCTAssertFalse(controller.isDisplayEnabled)
        XCTAssertNil(controller.pendingMessageForTesting)
        
        controller.configureInitialDisplayEnabled(true)
        controller.setDisplayEnabled(false)
        controller.reset()
        XCTAssertTrue(controller.isDisplayEnabled)
    }
}

// MARK: - SDK integration

final class FullFeaturedInAppDisplayTests: MMTestCase {
    override func tearDown() {
        AlertQueue.sharedInstace.cancelAllAlerts()
        super.tearDown()
    }
    
    private var controller: FullFeaturedInAppDisplayController {
        mobileMessagingInstance.fullFeaturedInAppDisplayController
    }
    
    func testThatPermissionIsEnabledByDefault() {
        XCTAssertTrue(MobileMessaging.isFullFeaturedInAppDisplayEnabled, "default when the SDK isn't initialized")
        MMTestCase.startWithCorrectApplicationCode()
        XCTAssertTrue(MobileMessaging.isFullFeaturedInAppDisplayEnabled)
    }
    
    func testThatInitialPermissionCanBeConfiguredBeforeStartAndChangedAtRuntime() {
        let mm = MMTestCase.stubbedMMInstanceWithApplicationCode(MMTestConstants.kTestCorrectApplicationCode)!
            .withFullFeaturedInApps()
            .withFullFeaturedInAppDisplayEnabled(false)
        mm.apnsRegistrationManager = ApnsRegistrationManagerDisabledStub(mmContext: mm)
        XCTAssertFalse(MobileMessaging.isFullFeaturedInAppDisplayEnabled)
        mm.doStart()
        XCTAssertFalse(MobileMessaging.isFullFeaturedInAppDisplayEnabled)
        
        MobileMessaging.setFullFeaturedInAppDisplayEnabled(true)
        XCTAssertTrue(MobileMessaging.isFullFeaturedInAppDisplayEnabled)
        
        MobileMessaging.setFullFeaturedInAppDisplayEnabled(false)
        XCTAssertFalse(MobileMessaging.isFullFeaturedInAppDisplayEnabled)
    }
    
    func testThatRuntimePermissionIsNotCarriedOverToTheNextSession() {
        MMTestCase.startWithCorrectApplicationCode()
        MobileMessaging.setFullFeaturedInAppDisplayEnabled(false)
        mobileMessagingInstance.doStop(nil)
        XCTAssertNil(MobileMessaging.sharedInstance)
        
        MMTestCase.startWithCorrectApplicationCode()
        XCTAssertTrue(MobileMessaging.isFullFeaturedInAppDisplayEnabled)
    }
    
    func testThatStopClearsPendingContentAndRestoresInitialPermission() {
        let mm = MMTestCase.stubbedMMInstanceWithApplicationCode(MMTestConstants.kTestCorrectApplicationCode)!
            .withFullFeaturedInAppDisplayEnabled(false)
        mm.apnsRegistrationManager = ApnsRegistrationManagerDisabledStub(mmContext: mm)
        mm.doStart()
        let controller = mm.fullFeaturedInAppDisplayController
        controller.submit(fullFeaturedInApp("C"))
        MobileMessaging.setFullFeaturedInAppDisplayEnabled(true)
        MobileMessaging.setFullFeaturedInAppDisplayEnabled(false)
        
        mm.doStop(nil)
        
        XCTAssertNil(controller.pendingMessageForTesting)
        XCTAssertFalse(controller.isDisplayEnabled, "initial permission")
    }
    
    func testThatCleanupClearsPendingContent() {
        MMTestCase.startWithCorrectApplicationCode()
        MobileMessaging.setFullFeaturedInAppDisplayEnabled(false)
        controller.submit(fullFeaturedInApp("C"))
        
        MobileMessaging.doCleanUp()
        
        XCTAssertNil(controller.pendingMessageForTesting)
    }
    
    func testThatDepersonalizationClearsPendingContentButKeepsPermission() {
        MMTestCase.startWithCorrectApplicationCode()
        MobileMessaging.setFullFeaturedInAppDisplayEnabled(false)
        controller.submit(fullFeaturedInApp("C"))
        
        let depersonalized = expectation(description: "depersonalized")
        mobileMessagingInstance.notificationsInteractionService!.depersonalizeService(mobileMessagingInstance, userInitiated: true) {
            depersonalized.fulfill()
        }
        wait(for: [depersonalized], timeout: 5)
        
        XCTAssertNil(controller.pendingMessageForTesting)
        XCTAssertFalse(MobileMessaging.isFullFeaturedInAppDisplayEnabled)
    }
    
    // AC 1, 9 and "resuming doesn't emit another message-received event"
    func testThatMessagesAreReceivedNormallyWhileDisplayIsPausedAndNativeInAppsKeepWorking() {
        MMTestCase.startWithCorrectApplicationCode()
        mobileMessagingInstance.fullFeaturedInAppsEnabled = true
        MobileMessaging.application = DefaultApplicationStub()
        let alertsDelegate = RecordingAlertsDelegate()
        mobileMessagingInstance.interactiveAlertManager.delegate = alertsDelegate
        
        var receivedMessageIds: [String] = []
        let messageHandlingDelegate = MessageHandlingDelegateMock()
        messageHandlingDelegate.didReceiveNewMessageHandler = { message in
            DispatchQueue.main.async { receivedMessageIds.append(message.messageId) }
        }
        MobileMessaging.messageHandlingDelegate = messageHandlingDelegate
        
        MobileMessaging.setFullFeaturedInAppDisplayEnabled(false)
        
        for messageId in ["A", "B", "C"] {
            weak let handled = expectation(description: "\(messageId) handled")
            mobileMessagingInstance.didReceiveRemoteNotification(userInitiated: true, userInfo: fullFeaturedInAppPayload(messageId)) { _ in
                handled?.fulfill()
            }
            waitForExpectations(timeout: 20)
        }
        
        XCTAssertEqual(MMTestCase.allStoredMessagesCount(storage.mainThreadManagedObjectContext!), 3, "all messages received")
        XCTAssertTrue(alertsDelegate.displayedMessageIds.isEmpty, "no FF in-app displayed while paused")
        XCTAssertEqual(controller.pendingMessageForTesting?.messageId, "C")
        
        // Native in-app is not affected.
        weak let nativeDisplayed = expectation(description: "native displayed")
        alertsDelegate.onWillDisplay = { message in
            if message.messageId == "native" { nativeDisplayed?.fulfill() }
        }
        mobileMessagingInstance.didReceiveRemoteNotification(userInitiated: true, userInfo: [
            "messageId": "native",
            "aps": ["alert": ["body": "text"]],
            "internalData": ["inApp": true, "inAppStyle": 0]
        ], completion: { _ in })
        waitForExpectations(timeout: 20)
        XCTAssertEqual(controller.pendingMessageForTesting?.messageId, "C", "native in-app doesn't touch FF pending state")
        
        // Resuming shows only the latest FF message.
        weak let ffDisplayed = expectation(description: "C displayed")
        alertsDelegate.onWillDisplay = { message in
            if message.messageId == "C" { ffDisplayed?.fulfill() }
        }
        MobileMessaging.setFullFeaturedInAppDisplayEnabled(true)
        waitForExpectations(timeout: 20)
        
        XCTAssertEqual(alertsDelegate.displayedMessageIds, ["native", "C"])
        XCTAssertNil(controller.pendingMessageForTesting)
        XCTAssertEqual(receivedMessageIds.sorted(), ["A", "B", "C", "native"], "no repeated message-received events")
    }
    
    func testThatFullFeaturedInAppsAreNotRetainedIfTheFeatureIsNotEnabled() {
        MMTestCase.startWithCorrectApplicationCode()
        MobileMessaging.setFullFeaturedInAppDisplayEnabled(false)
        
        mobileMessagingInstance.interactiveAlertManager.showModalNotificationAutomatically(forMessage: fullFeaturedInApp("C"))
        
        XCTAssertNil(controller.pendingMessageForTesting)
    }
    
    func testThatDelegateEligibilityIsPreservedForFullFeaturedInApps() {
        MMTestCase.startWithCorrectApplicationCode()
        mobileMessagingInstance.fullFeaturedInAppsEnabled = true
        MobileMessaging.setFullFeaturedInAppDisplayEnabled(false)
        let delegate = InAppMessageHandlingDelegateShouldNotShow()
        MobileMessaging.messageHandlingDelegate = delegate
        
        mobileMessagingInstance.interactiveAlertManager.showModalNotificationAutomatically(forMessage: fullFeaturedInApp("C"))
        XCTAssertNil(controller.pendingMessageForTesting, "ineligible message is not retained")
        
        MMInteractiveMessageAlertSettings.enabled = false
        defer { MMInteractiveMessageAlertSettings.enabled = true }
        MobileMessaging.messageHandlingDelegate = nil
        mobileMessagingInstance.interactiveAlertManager.showModalNotificationAutomatically(forMessage: fullFeaturedInApp("D"))
        XCTAssertNil(controller.pendingMessageForTesting, "disabled in-app alerts are not retained")
    }
    
    func testThatManualPresentationRespectsThePermission() {
        MMTestCase.startWithCorrectApplicationCode()
        mobileMessagingInstance.fullFeaturedInAppsEnabled = true
        MobileMessaging.setFullFeaturedInAppDisplayEnabled(false)
        let alertsDelegate = RecordingAlertsDelegate()
        mobileMessagingInstance.interactiveAlertManager.delegate = alertsDelegate
        
        MobileMessaging.showModalInAppNotification(forMessage: fullFeaturedInApp("C"))
        
        XCTAssertEqual(controller.pendingMessageForTesting?.messageId, "C")
        XCTAssertTrue(alertsDelegate.displayedMessageIds.isEmpty)
    }
}

// MARK: - Seen reporting

final class FullFeaturedInAppSeenReportingTests: MMTestCase {
    private var seenRecorder: SeenRecordingMessageHandler!
    
    override func setUp() {
        super.setUp()
        let mm = MMTestCase.stubbedMMInstanceWithApplicationCode(MMTestConstants.kTestCorrectApplicationCode)!
        seenRecorder = SeenRecordingMessageHandler(storage: mm.internalStorage, mmContext: mm)
        mm.messageHandler = seenRecorder
        mm.apnsRegistrationManager = ApnsRegistrationManagerDisabledStub(mmContext: mm)
        mm.fullFeaturedInAppsEnabled = true
        mm.doStart()
    }
    
    override func tearDown() {
        AlertQueue.sharedInstace.cancelAllAlerts()
        seenRecorder = nil
        super.tearDown()
    }
    
    func testThatLoadingFailureDeferralAndCancellationDoNotMarkSeen() {
        var operations: [AlertOperation] = []
        let localController = FullFeaturedInAppDisplayController(applicationState: { .active }, enqueueOperation: { operations.append($0) })
        
        localController.submit(fullFeaturedInApp("A"))
        let operation = operations[0]
        XCTAssertTrue(operation.shouldLoadResources())
        operation.didFailToPresent()
        operation.didAbortPresentation()
        localController.setDisplayEnabled(false) // deferral and cancellation
        XCTAssertFalse(operation.shouldPresent())
        operation.cancel()
        
        XCTAssertTrue(seenRecorder.seenMessageIds.isEmpty)
        
        localController.setDisplayEnabled(true)
        XCTAssertTrue(operations[1].shouldPresent())
        operations[1].didPresent()
        XCTAssertEqual(seenRecorder.seenMessageIds, ["A"])
    }
}

// MARK: - Presenter

private class PresenterDelegateMock: InAppMessagePresenterDelegate {
    var shouldLoad = true
    var allowPresentation = true
    var presenterViewController: UIViewController?
    
    var onShouldPresent: (() -> Void)?
    var onDidPresent: (() -> Void)?
    var onDidFail: (() -> Void)?
    var onDidAbort: (() -> Void)?
    
    private(set) var didPresentCount = 0
    private(set) var shouldPresentCount = 0
    
    func shouldLoadResources() -> Bool { shouldLoad }
    func getPresenterViewController() -> UIViewController? { presenterViewController }
    func shouldPresent() -> Bool {
        XCTAssertTrue(Thread.isMainThread)
        shouldPresentCount += 1
        onShouldPresent?()
        return allowPresentation
    }
    func didDismissMessage() {}
    func didFailToPresent() { onDidFail?() }
    func didAbortPresentation() { onDidAbort?() }
    func didPresent() {
        didPresentCount += 1
        onDidPresent?()
    }
}

/// Exercises the real web view based presenter in the test host application.
final class WebInAppMessagePresenterTests: XCTestCase {
    private var presenter: WebInAppMessagePresenter?
    
    override func tearDown() {
        let dismissed = expectation(description: "dismissed")
        DispatchQueue.main.async {
            self.presenter?.dismissPresentedMessage()
            self.presenter = nil
            if let presented = self.topViewController()?.presentingViewController {
                presented.dismiss(animated: false) { dismissed.fulfill() }
            } else {
                dismissed.fulfill()
            }
        }
        wait(for: [dismissed], timeout: 5)
        super.tearDown()
    }
    
    private func topViewController() -> UIViewController? {
        var top = WebInAppBannerManager.usableWindow?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }
    
    private func requireWindow() throws -> UIViewController {
        guard let top = topViewController() else {
            throw XCTSkip("Test host application has no active key window")
        }
        return top
    }
    
    func testThatNothingIsLoadedNorSeenWhenLoadingIsNotAllowed() {
        let delegate = PresenterDelegateMock()
        delegate.shouldLoad = false
        let aborted = expectation(description: "aborted")
        delegate.onDidAbort = { aborted.fulfill() }
        
        presenter = WebInAppMessagePresenter(forMessage: fullFeaturedInApp("A", url: inAppTestPageUrl), withDelegate: delegate, inAppsEnabled: true)
        presenter?.presentMessage()
        
        wait(for: [aborted], timeout: 5)
        XCTAssertEqual(delegate.shouldPresentCount, 0)
        XCTAssertEqual(delegate.didPresentCount, 0)
    }
    
    func testThatPopupIsSeenOnlyAfterUIKitConfirmedThePresentation() throws {
        try assertModalSeenAfterPresentation(type: 1)
    }
    
    func testThatFullscreenIsSeenOnlyAfterUIKitConfirmedThePresentation() throws {
        try assertModalSeenAfterPresentation(type: 2)
    }
    
    private func assertModalSeenAfterPresentation(type: Int) throws {
        let presenterViewController = try requireWindow()
        let delegate = PresenterDelegateMock()
        delegate.presenterViewController = presenterViewController
        delegate.onShouldPresent = {
            XCTAssertNil(presenterViewController.presentedViewController, "nothing is presented before the last check")
        }
        let presented = expectation(description: "presented")
        delegate.onDidPresent = {
            XCTAssertTrue(presenterViewController.presentedViewController is WebInteractiveMessageAlertController)
            presented.fulfill()
        }
        delegate.onDidFail = { XCTFail("presentation failed") }
        
        presenter = WebInAppMessagePresenter(forMessage: fullFeaturedInApp("A", type: type, url: inAppTestPageUrl), withDelegate: delegate, inAppsEnabled: true)
        presenter?.presentMessage()
        
        wait(for: [presented], timeout: 20)
        XCTAssertEqual(delegate.didPresentCount, 1)
    }
    
    func testThatPopupRefusedByUIKitIsAFailureAndNotSeen() throws {
        let presenterViewController = try requireWindow()
        let blocker = expectation(description: "other view controller presented")
        presenterViewController.present(UIViewController(), animated: false) { blocker.fulfill() }
        wait(for: [blocker], timeout: 5)
        
        let delegate = PresenterDelegateMock()
        delegate.presenterViewController = presenterViewController // already presenting, UIKit refuses
        let failed = expectation(description: "failed")
        delegate.onDidFail = { failed.fulfill() }
        
        presenter = WebInAppMessagePresenter(forMessage: fullFeaturedInApp("A", type: 1, url: inAppTestPageUrl), withDelegate: delegate, inAppsEnabled: true)
        presenter?.presentMessage()
        
        wait(for: [failed], timeout: 20)
        XCTAssertEqual(delegate.didPresentCount, 0)
        XCTAssertFalse(presenterViewController.presentedViewController is WebInteractiveMessageAlertController)
    }
    
    func testThatBannerIsSeenAfterItWasPresented() throws {
        _ = try requireWindow()
        let delegate = PresenterDelegateMock()
        let presented = expectation(description: "presented")
        delegate.onDidPresent = { presented.fulfill() }
        delegate.onDidFail = { XCTFail("presentation failed") }
        
        presenter = WebInAppMessagePresenter(forMessage: fullFeaturedInApp("A", type: 0, url: inAppTestPageUrl), withDelegate: delegate, inAppsEnabled: true)
        presenter?.presentMessage()
        
        wait(for: [presented], timeout: 20)
        XCTAssertEqual(delegate.shouldPresentCount, 1)
        XCTAssertEqual(delegate.didPresentCount, 1)
    }
    
    func testThatPopupIsNeitherPresentedNorSeenWhenPresentationIsDeferredAtTheLastMoment() throws {
        try assertDeferredAtTheLastMoment(type: 1)
    }
    
    func testThatBannerIsNeitherPresentedNorSeenWhenPresentationIsDeferredAtTheLastMoment() throws {
        try assertDeferredAtTheLastMoment(type: 0)
    }
    
    private func assertDeferredAtTheLastMoment(type: Int) throws {
        let presenterViewController = try requireWindow()
        let window = WebInAppBannerManager.usableWindow!
        let subviewsBefore = window.subviews
        let delegate = PresenterDelegateMock()
        delegate.presenterViewController = presenterViewController
        delegate.allowPresentation = false
        let aborted = expectation(description: "aborted")
        delegate.onDidAbort = { aborted.fulfill() }
        delegate.onDidFail = { XCTFail("deferral is not a failure") }
        
        presenter = WebInAppMessagePresenter(forMessage: fullFeaturedInApp("A", type: type, url: inAppTestPageUrl), withDelegate: delegate, inAppsEnabled: true)
        presenter?.presentMessage()
        
        wait(for: [aborted], timeout: 20)
        XCTAssertEqual(delegate.didPresentCount, 0)
        XCTAssertNil(presenterViewController.presentedViewController)
        XCTAssertFalse(window.subviews.contains { view in view is WebInAppMessageView && !subviewsBefore.contains(view) }, "no banner added")
    }
}
