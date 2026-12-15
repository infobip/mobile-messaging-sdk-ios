// 
//  ChatSwiftUIDemo/ChatSwiftUIDemo/ChatSwiftUIDemoApp.swift
//  ChatSwiftUIDemo
//
//  Copyright (c) 2016-2025 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

import SwiftUI
import MobileMessaging
import InAppChat
import WebRTCUI
import InfobipRTC

let mmApplicationCode = "<# your mobile application code #>"
let webrtcConfigurationId = "<# your webrtc config id #>"

struct DemoChatJWTIdentity {
    let mode: String
    let identifier: String

    private static let defaultsKey = "ChatSwiftUIDemo.jwtIdentity"
    private static let lock = NSLock()
    private static var identityChange = UUID()
    private static var storedIdentity: Self? = {
        guard let fields = UserDefaults.standard.dictionary(forKey: defaultsKey),
              let mode = fields["mode"] as? String,
              let identifier = fields["identifier"] as? String else { return nil }
        return Self(mode: mode, identifier: identifier)
    }()

    // Persist the demo selection for cold launches. JWTs are generated on demand.
    static var current: Self? { lock.withLock { storedIdentity } }

    @discardableResult
    static func beginIdentityChange() -> UUID {
        lock.withLock {
            identityChange = UUID()
            storedIdentity = nil
            UserDefaults.standard.removeObject(forKey: defaultsKey)
            return identityChange
        }
    }

    func save(for change: UUID) -> Bool {
        Self.lock.withLock {
            // A later account action may have started while personalization was running.
            guard change == Self.identityChange else { return false }
            Self.storedIdentity = self
            UserDefaults.standard.set(["mode": mode, "identifier": identifier], forKey: Self.defaultsKey)
            return true
        }
    }
}

@MainActor
class AppDelegate: NSObject, UIApplicationDelegate, ObservableObject, MMInAppChatDelegate {
    
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey : Any]? = nil) -> Bool {
        MobileMessaging.logger = MMDefaultLogger()
        MobileMessaging.logger?.logLevel = .All
        MobileMessaging.logger?.logOutput = .Console
        MobileMessaging.withApplicationCode(
            mmApplicationCode, notificationType: [.alert, .sound]
        )?
            .withInAppChat(pushPresentationMode: .swiftUI)
            .withInAppChatCalls(configurationId: webrtcConfigurationId)
            .start()
        MobileMessaging.inAppChat?.delegate = self
        return true
    }

    nonisolated func getJWT() -> String? {
        guard let identity = DemoChatJWTIdentity.current else { return nil }
        return JWTGenerator.generateJWT(identityMode: identity.mode, identifier: identity.identifier)
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        MobileMessaging.didRegisterForRemoteNotificationsWithDeviceToken(deviceToken)
    }
    
    func application(_ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable : Any], fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void) {
        MobileMessaging.didReceiveRemoteNotification(userInfo, fetchCompletionHandler: completionHandler)
    }
}


@main
struct ChatSwiftUIDemoApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
