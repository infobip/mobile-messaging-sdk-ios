//
//  Example/Tests/MobileMessagingTests/RetryableDownloadTaskTests.swift
//  MobileMessagingExample
//
//  Copyright (c) 2016-2025 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

import XCTest
import UIKit
@testable import MobileMessaging

/// Callers of `downloadImageAttachment` don't keep the returned task. The download must still complete.
final class RetryableDownloadTaskTests: MMTestCase {
    private var imageFileUrl: URL!
    
    override func setUp() {
        super.setUp()
        let image = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        }
        imageFileUrl = FileManager.default.temporaryDirectory.appendingPathComponent("mm-download-test-\(UUID().uuidString).png")
        try! image.pngData()!.write(to: imageFileUrl)
    }
    
    override func tearDown() {
        try? FileManager.default.removeItem(at: imageFileUrl)
        super.tearDown()
    }
    
    private func messageWithAttachment(_ url: URL) -> MM_MTMessage {
        let payload: MMAPNSPayload = [
            "messageId": "attachment-message",
            "aps": ["alert": ["body": "text"]],
            "internalData": ["atts": [["url": url.absoluteString, "t": "image"]], "inApp": true, "inAppStyle": 0]
        ]
        return MM_MTMessage(payload: payload, deliveryMethod: .push, seenDate: nil, deliveryReportDate: nil, seenStatus: .NotSeen, isDeliveryReportSent: false)!
    }
    
    func testThatDownloadCompletesWhenTheTaskIsNotRetained() {
        let completed = expectation(description: "download completed")
        var downloadedUrl: URL?
        
        // The returned task is dropped right away, like all callers do.
        messageWithAttachment(imageFileUrl).downloadImageAttachment { url, error in
            downloadedUrl = url
            completed.fulfill()
        }
        
        wait(for: [completed], timeout: 10)
        XCTAssertNotNil(downloadedUrl)
    }
    
    func testThatNativeInAppWithImageReachesPresentationStep() {
        // Before the fix the presenter never got the image, so the alert operation waited forever and blocked the queue.
        let delegate = NativePresenterDelegateMock()
        let reachedPresentation = expectation(description: "presentation step reached")
        delegate.onGetPresenterViewController = { reachedPresentation.fulfill() }
        
        let presenter = NativeInAppMessagePresenter(forMessage: messageWithAttachment(imageFileUrl), text: "text", withDelegate: delegate)
        presenter.presentMessage()
        
        withExtendedLifetime(presenter) {
            wait(for: [reachedPresentation], timeout: 10)
            XCTAssertTrue(waitForFailure(delegate), "no presenter view controller in tests, so presentation must fail instead of hanging")
        }
    }
    
    func testThatAlertOperationReleasedDuringImageDownloadDoesNotCrash() {
        // The alert operation (the presenter's delegate) gets cancelled and released while the image is downloading.
        // When the download finishes, the presenter must not touch the released delegate.
        var delegate: NativePresenterDelegateMock? = NativePresenterDelegateMock()
        weak var releasedDelegate = delegate
        let presenter = NativeInAppMessagePresenter(forMessage: messageWithAttachment(imageFileUrl), text: "text", withDelegate: delegate!)
        presenter.presentMessage()
        delegate = nil
        XCTAssertNil(releasedDelegate, "the delegate must really be released for this test")
        
        withExtendedLifetime(presenter) {
            // give the download time to finish and the presenter time to continue on the main thread
            RunLoop.current.run(until: Date().addingTimeInterval(2))
        }
    }
    
    private func waitForFailure(_ delegate: NativePresenterDelegateMock) -> Bool {
        let deadline = Date().addingTimeInterval(5)
        while !delegate.didFail && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        return delegate.didFail
    }
}

private class NativePresenterDelegateMock: InAppMessagePresenterDelegate {
    var onGetPresenterViewController: (() -> Void)?
    private(set) var didFail = false
    
    func shouldLoadResources() -> Bool { true }
    func getPresenterViewController() -> UIViewController? {
        onGetPresenterViewController?()
        return nil
    }
    func shouldPresent() -> Bool { true }
    func didDismissMessage() {}
    func didFailToPresent() { didFail = true }
    func didAbortPresentation() {}
    func didPresent() {}
}
