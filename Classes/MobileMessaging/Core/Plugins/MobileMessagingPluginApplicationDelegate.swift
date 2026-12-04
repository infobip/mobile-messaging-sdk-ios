//
//  MobileMessagingPluginApplicationDelegate.swift
//  MobileMessaging
//
//  Copyright (c) 2016-2025 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

import UIKit

/// Application delegate proxy for cross-platform plugins (React Native, Flutter, Cordova), whose apps don't
/// forward push callbacks to the SDK themselves.
///
/// `install()` puts this object in front of the app's existing `UIApplication.shared.delegate`. It handles
/// push registration and Mobile Messaging push payloads, and forwards everything else to the original delegate.
@objc(MobileMessagingPluginApplicationDelegate)
public final class MobileMessagingPluginApplicationDelegate: UIResponder, UIApplicationDelegate, NamedLogger {

    @objc public static let sharedInstaller = MobileMessagingPluginApplicationDelegate()

    @objc public private(set) var installed = false

    /// The app's own delegate that this proxy forwards to. Internal so unit tests can set it without installing.
    var originalDelegate: UIApplicationDelegate?

    /// Replaces `UIApplication.shared.delegate` with the shared proxy. Subsequent calls have no effect.
    ///
    /// Call it on the main thread,  as calling from another thread is dispatched to the main queue,
    /// so `installed` only becomes `true` once that dispatch has run.
    @objc public static func install() {
        guard Thread.isMainThread else {
            logWarn("install() called off the main thread; dispatching to the main queue.")
            DispatchQueue.main.async { install() }
            return
        }
        sharedInstaller.installDelegate()
    }

    private func installDelegate() {
        guard !installed else { return }
        originalDelegate = UIApplication.shared.delegate
        if originalDelegate == nil {
            logWarn("UIApplication.shared.delegate is nil, so there is no app delegate to forward to. Call install() from application(_:didFinishLaunchingWithOptions:).")
        }
        UIApplication.shared.delegate = self
        installed = true
    }

    // MARK: - Window

    public var window: UIWindow? {
        get { originalDelegate?.window ?? nil }
        set {
            // `window` is an optional protocol requirement, so it's set dynamically on the original delegate.
            let setter = #selector(setter: UIApplicationDelegate.window)
            if let delegate = originalDelegate, delegate.responds(to: setter) {
                delegate.perform(setter, with: newValue)
            }
        }
    }

    // MARK: - Forwarding to the original delegate

    public override func forwardingTarget(for aSelector: Selector!) -> Any? {
        if let delegate = originalDelegate, delegate.responds(to: aSelector) {
            return delegate
        }
        return super.forwardingTarget(for: aSelector)
    }

    public override func responds(to aSelector: Selector!) -> Bool {
        return super.responds(to: aSelector) || (originalDelegate?.responds(to: aSelector) ?? false)
    }

    // MARK: - Push notifications

    public func application(_ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any], fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void) {
        if MM_MTMessage.make(withPayload: userInfo) != nil {
            MobileMessaging.didReceiveRemoteNotification(extendedUserInfo(from: userInfo, applicationState: application.applicationState), fetchCompletionHandler: completionHandler)
        } else if let delegate = originalDelegate,
                  delegate.responds(to: #selector(UIApplicationDelegate.application(_:didReceiveRemoteNotification:fetchCompletionHandler:))) {
            delegate.application?(application, didReceiveRemoteNotification: userInfo, fetchCompletionHandler: completionHandler)
        } else {
            completionHandler(.noData)
        }
    }

    public func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        MobileMessaging.didRegisterForRemoteNotificationsWithDeviceToken(deviceToken)
        if let delegate = originalDelegate,
           delegate.responds(to: #selector(UIApplicationDelegate.application(_:didRegisterForRemoteNotificationsWithDeviceToken:))) {
            delegate.application?(application, didRegisterForRemoteNotificationsWithDeviceToken: deviceToken)
        }
    }

    /// Marks a notification received while the app is `.inactive` (opened by tapping it) with
    /// `ApplicationLaunchedByNotification_Key`, which `MMMessageHandler.isNotificationTapped` relies on.
    /// Internal so unit tests can exercise each application state directly.
    func extendedUserInfo(from userInfo: [AnyHashable: Any], applicationState: UIApplication.State) -> [AnyHashable: Any] {
        var result = userInfo
        if applicationState == .inactive {
            result[ApplicationLaunchedByNotification_Key] = true
        }
        return result
    }
}
