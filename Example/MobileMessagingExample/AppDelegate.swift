// 
//  Example/MobileMessagingExample/AppDelegate.swift
//  MobileMessagingExample
//
//  Copyright (c) 2016-2025 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

import UIKit
import MobileMessaging
#if USING_SPM
import MobileMessagingInbox
import InAppChat
import WebRTCUI
#endif
import UserNotifications


@UIApplicationMain
class AppDelegate: UIResponder, UIApplicationDelegate {
    
    var window: UIWindow?
    let messagesManager = MessagesManager.sharedInstance
    
    func applicationDidFinishLaunching(_ application: UIApplication) {
        if !ProcessInfo.processInfo.arguments.contains("-IsStartedToRunTests") {    
            setupLogging()
            startMobileMessaging()
        }
        UIToolbar.setupAppearance()
    }
    
    /// Starts the SDK. Also used by the "Restart SDK" scenario of the In-App Display test screen (Tools tab).
    func startMobileMessaging() {
        let jwtSupplier = JwtSupplierExampleImpl()
        jwtSupplier.setExternalUserId("jwtExtUserId1")
        
        let jwtSupplierNil = JwtSupplierExampleNilImpl()
        
        // In-app display testing, see InAppDisplayTestViewController. Display is enabled by default.
        let inAppDisplayEnabledOnStart = !InAppDisplayStartupSettings.startDisabled
        
        MobileMessaging
            .withApplicationCode(
                "9521d5d4fab8af8bf87c2f3174affea2-b4f789ef-374a-42be-a590-2f7d1b6f2c81",
                notificationType: MMUserNotificationType(options: [.alert, .sound]))?
            .withInteractiveNotificationCategories(customCategories)
            .withFullFeaturedInApps()
            .withFullFeaturedInAppDisplayEnabled(inAppDisplayEnabledOnStart)
            .withJwtSupplier(jwtSupplier)
            .start()
        
        MobileMessaging.jwtSupplier = jwtSupplierNil
        //MobileMessaging.setJwtSupplier(jwtSupplier)
        
        let monitor = InAppDisplayMonitor.shared
        MobileMessaging.messageHandlingDelegate = monitor
        monitor.log("SDK started, display \(inAppDisplayEnabledOnStart ? "enabled" : "DISABLED") on start")
        let autoEnableDelay = InAppDisplayStartupSettings.autoEnableDelay
        if !inAppDisplayEnabledOnStart && autoEnableDelay > 0 {
            monitor.scheduleDisplayEnabled(true, after: TimeInterval(autoEnableDelay), reason: "simulated login \(autoEnableDelay) s after start")
        }
    }
    
    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        MobileMessaging.didRegisterForRemoteNotificationsWithDeviceToken(deviceToken)
    }
    
    func application(_ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable : Any], fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void) {
        
        if MM_MTMessage.isCorrectPayload(userInfo) {
            let internalData = userInfo["internalData"] as? [String: Any] ?? [:]
            let isSilent = internalData["silent"] != nil
            let isNewInApp = internalData["inAppDetails"] != nil

            let isExpired = (internalData["validUntil"] as? NSNumber).map {
                Date().timeIntervalSince1970 > $0.doubleValue / 1000.0
            } ?? false
            
            if isSilent && !isNewInApp && !isExpired {
                if let message = MM_MTMessage.make(withPayload: userInfo) {
                    MobileMessaging.scheduleUserNotification(with: message) {
                        MobileMessaging.didReceiveRemoteNotification(userInfo, fetchCompletionHandler: completionHandler)
                    }
                } else {
                    completionHandler(.noData)
                }
            } else if !isExpired {
                MobileMessaging.didReceiveRemoteNotification(userInfo, fetchCompletionHandler: completionHandler)
            } else {
                // Expired (validUntil passed), dropped on purpose. iOS still requires the completion handler to be called.
                completionHandler(.noData)
            }
        } else {
            // Other push vendors might have their code here and handle a remote notification as well.
            // completionHandler needs to be called only once.
            completionHandler(.noData)
        }
    }
    
    func application(_ app: UIApplication, open url: URL, options: [UIApplication.OpenURLOptionsKey : Any] = [:]) -> Bool {
        return LinksHandler.openDeeplink(url: url, withMessage: nil)
    }
}
