//
//  Example/Tests/MobileMessagingTests/PluginApplicationDelegateTests.swift
//  MobileMessagingExample
//
//  Copyright (c) 2016-2025 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

import XCTest
@testable import MobileMessaging

/// Stands in for the app's own delegate that MobileMessagingPluginApplicationDelegate forwards to.
private final class OriginalAppDelegateStub: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    var receivedUserInfo: [AnyHashable: Any]?
    var receivedDeviceToken: Data?
    var customMethodCalled = false

    func application(_ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any], fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void) {
        receivedUserInfo = userInfo
        completionHandler(.newData)
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        receivedDeviceToken = deviceToken
    }

    @objc func customAppDelegateMethod() {
        customMethodCalled = true
    }
}

/// An app delegate that implements none of the push callbacks.
private final class MinimalAppDelegateStub: UIResponder, UIApplicationDelegate {}

class PluginApplicationDelegateTests: MMTestCase {

    /// A push without `messageId` isn't a Mobile Messaging message.
    private let foreignPushPayload: [AnyHashable: Any] = ["aps": ["alert": "Hello"], "provider": "other"]

    private func makeProxy(wrapping originalDelegate: UIApplicationDelegate) -> MobileMessagingPluginApplicationDelegate {
        let proxy = MobileMessagingPluginApplicationDelegate()
        proxy.originalDelegate = originalDelegate
        return proxy
    }

    func testMobileMessagingPushIsInterceptedAndNotForwardedToOriginalDelegate() {
        let original = OriginalAppDelegateStub()
        let proxy = makeProxy(wrapping: original)
        let payload = apnsNormalMessagePayload("m1")
        XCTAssertNotNil(MM_MTMessage.make(withPayload: payload), "precondition: payload must be a Mobile Messaging message")

        proxy.application(UIApplication.shared, didReceiveRemoteNotification: payload) { _ in }

        XCTAssertNil(original.receivedUserInfo, "a Mobile Messaging push must go to the SDK, not to the app's own delegate")
    }

    func testExtendedUserInfoAddsLaunchKeyWhenAppIsInactive() {
        let proxy = MobileMessagingPluginApplicationDelegate()
        let payload = apnsNormalMessagePayload("m1")

        let extended = proxy.extendedUserInfo(from: payload, applicationState: .inactive)

        XCTAssertEqual(extended[ApplicationLaunchedByNotification_Key] as? Bool, true)
        XCTAssertEqual(extended["messageId"] as? String, "m1", "the original payload must be preserved")
    }

    func testExtendedUserInfoDoesNotAddLaunchKeyWhenAppIsActiveOrInBackground() {
        let proxy = MobileMessagingPluginApplicationDelegate()
        let payload = apnsNormalMessagePayload("m1")

        for state: UIApplication.State in [.active, .background] {
            let extended = proxy.extendedUserInfo(from: payload, applicationState: state)
            XCTAssertNil(extended[ApplicationLaunchedByNotification_Key], "unexpected launch key for state \(state.rawValue)")
            XCTAssertEqual(extended.count, payload.count, "payload must be unchanged for state \(state.rawValue)")
        }
    }

    func testInjectedLaunchKeyMakesMessageHandlerTreatNotificationAsTapped() {
        let proxy = MobileMessagingPluginApplicationDelegate()
        let payload = apnsNormalMessagePayload("m1")
        // The key is injected at receipt while inactive; by the time the message is handled the app may already be active.
        let extended = proxy.extendedUserInfo(from: payload, applicationState: .inactive) as? [String: Any]
        let plain = payload as? [String: Any]

        XCTAssertTrue(MMMessageHandler.isNotificationTapped(extended, applicationState: .active))
        XCTAssertFalse(MMMessageHandler.isNotificationTapped(plain, applicationState: .active))
    }

    func testForeignPushIsForwardedToOriginalDelegate() {
        let original = OriginalAppDelegateStub()
        let proxy = makeProxy(wrapping: original)
        var result: UIBackgroundFetchResult?

        proxy.application(UIApplication.shared, didReceiveRemoteNotification: foreignPushPayload) { result = $0 }

        XCTAssertEqual(original.receivedUserInfo?["provider"] as? String, "other")
        XCTAssertEqual(result, .newData)
    }

    func testForeignPushCompletesWithNoDataWhenOriginalDelegateDoesNotHandleIt() {
        let proxy = makeProxy(wrapping: MinimalAppDelegateStub())
        var result: UIBackgroundFetchResult?

        proxy.application(UIApplication.shared, didReceiveRemoteNotification: foreignPushPayload) { result = $0 }

        XCTAssertEqual(result, .noData)
    }

    func testDeviceTokenIsForwardedToOriginalDelegate() {
        let original = OriginalAppDelegateStub()
        let proxy = makeProxy(wrapping: original)
        let token = Data([0x01, 0x02, 0x03])

        proxy.application(UIApplication.shared, didRegisterForRemoteNotificationsWithDeviceToken: token)

        XCTAssertEqual(original.receivedDeviceToken, token)
    }

    func testUnknownSelectorIsForwardedToOriginalDelegate() {
        let original = OriginalAppDelegateStub()
        let proxy = makeProxy(wrapping: original)
        let selector = #selector(OriginalAppDelegateStub.customAppDelegateMethod)

        XCTAssertTrue(proxy.responds(to: selector))
        proxy.perform(selector)

        XCTAssertTrue(original.customMethodCalled)
    }

    func testDoesNotRespondToSelectorUnknownToOriginalDelegate() {
        let proxy = makeProxy(wrapping: MinimalAppDelegateStub())

        XCTAssertFalse(proxy.responds(to: #selector(OriginalAppDelegateStub.customAppDelegateMethod)))
    }

    func testWindowIsReadFromAndWrittenToOriginalDelegate() {
        let original = OriginalAppDelegateStub()
        let proxy = makeProxy(wrapping: original)
        let firstWindow = UIWindow()
        let secondWindow = UIWindow()

        original.window = firstWindow
        XCTAssertTrue(proxy.window === firstWindow)

        proxy.window = secondWindow
        XCTAssertTrue(original.window === secondWindow, "setting window on the proxy must reach the app's own delegate")
    }
}
