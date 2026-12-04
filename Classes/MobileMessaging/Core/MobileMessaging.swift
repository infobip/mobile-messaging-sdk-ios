// 
//  MobileMessaging.swift
//  MobileMessaging
//
//  Copyright (c) 2016-2025 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

import Foundation
import UserNotifications

@objcMembers
public final class MobileMessaging: NSObject, NamedLogger {
    //MARK: Public
    
    /**
     Fabric method for Mobile Messaging session.
     - parameter code: The application code of your Application from Push Portal website.
     - parameter notificationType: Preferable notification types that indicating how the app alerts the user when a push notification arrives.
     */
    public class func withApplicationCode(_ code: String, notificationType: MMUserNotificationType) -> MobileMessaging? {
        return MobileMessaging(appCode: code, notificationType: notificationType, backendBaseURL: Consts.APIValues.prodDynamicBaseURLString)
    }
    
    /**
     Fabric method for Mobile Messaging session.
     - parameter code: The application code of your Application from Push Portal website.
     - parameter notificationType: Preferable notification types that indicating how the app alerts the user when a push notification arrives.
     - parameter forceCleanup: Defines whether the SDK must be cleaned up on startup.
     - warning: The cleanup (parameter `forceCleanup = true`) must be performed manually if you changed the application code while `PrivacySettings.applicationCodePersistingDisabled` is set to `true`.
     */
    @available(*, deprecated, message: "The function is deprecated. `forceCleanup` argument is always considered false, however we detect app code change and cleanup SDK data for you.")
    public class func withApplicationCode(_ code: String, notificationType: MMUserNotificationType, forceCleanup: Bool) -> MobileMessaging? {
        return MobileMessaging(appCode: code, notificationType: notificationType, backendBaseURL: Consts.APIValues.prodDynamicBaseURLString)
    }
    
    /**
     Fabric method for Mobile Messaging session.
     - parameter notificationType: Preferable notification types that indicating how the app alerts the user when a push notification arrives.
     - parameter code: The application code of your Application from Push Portal website.
     - parameter backendBaseURL: Your backend server base URL, optional parameter. Default is https://oneapi.infobip.com.
     */
    public class func withApplicationCode(_ code: String, notificationType: MMUserNotificationType, backendBaseURL: String) -> MobileMessaging? {
        return MobileMessaging(appCode: code, notificationType: notificationType, backendBaseURL: backendBaseURL)
    }
    
    /**
     Fabric method for Mobile Messaging session.
     It is possible to supply a default implementation of Message Storage to the Mobile Messaging library during initialization. In this case the library will save all received Push messages using the `MMDefaultMessageStorage`. Library can also be initialized either without message storage or with user-provided one (see `withMessageStorage(messageStorage:)`).
     */
    public func withDefaultMessageStorage() -> MobileMessaging {
        self.messageStorages[MessageStorageKind.messages.rawValue] = MessageStorageQueuedAdapter.makeDefaultMessagesStoragaAdapter()
        return self
    }
    
    /**
     Fabric method for Mobile Messaging session.
     It is possible to supply an implementation of Message Storage to the Mobile Messaging library during initialization. In this case the library will save all received Push messages to the supplied `messageStorage`. Library can also be initialized either without message storage or with the default message storage (see `withDefaultMessageStorage()` method).
     - parameter messageStorage: a storage object, that implements the `MessageStorage` protocol
     */
    public func withMessageStorage(_ messageStorage: MMMessageStorage) -> MobileMessaging {
        self.messageStorages[MessageStorageKind.messages.rawValue] = MessageStorageQueuedAdapter.makeMessagesStoragaAdapter(storage: messageStorage)
        return self
    }
    
    /**
     Fabric method for Mobile Messaging session.
     MobileMessaging SDK by default registers for remote notifications during `MobileMessaging.start()` procedure. It is possible to disable this default behavior. This might be needed in case your app should support other push notifications vendors in addition to (or instead of) Infobip's one, or you want to have a more flexible approach of when and where the user will be prompt to allow receiving Push Notifications.
     - remark: Don't forget to register for Push Notifications explicitly by calling `MobileMessaging.registerForRemoteNotifications()`.
     */
    public func withoutRegisteringForRemoteNotifications() -> MobileMessaging {
        registeringForRemoteNotificationsDisabled = true
        return self
    }
    
    /**
     Fabric method for Mobile Messaging session.
     Use this method to enable In-App notifications (more about this feature - https://github.com/infobip/mobile-messaging-sdk-ios/wiki/In-app-notifications#full-featured-in-app-notifications)
     - remark: Without enabling In-App notifications `MMNotificationMessageReceived` event is triggered, but In-App not processed and not displayed within WebView.
     */
    public func withFullFeaturedInApps() -> MobileMessaging {
        fullFeaturedInAppsEnabled = true
        return self
    }
    
    /**
     Fabric method for Mobile Messaging session.
     Use this method to configure whether In-App notifications may be displayed from the start of the session. Display is enabled by default.
     Disable it if In-App notifications must not appear before your UI is ready, i.e. before login or while the application is locked, and enable it later with `MobileMessaging.setFullFeaturedInAppDisplayEnabled(true)`.
     - parameter enabled: Initial display permission for In-App notifications.
     - remark: This setting doesn't enable In-App notifications, `withFullFeaturedInApps()` is still required. It doesn't affect message reception and delivery reporting, nor mirror push notifications. The permission isn't persisted: every new session starts with the value configured here.
     */
    public func withFullFeaturedInAppDisplayEnabled(_ enabled: Bool) -> MobileMessaging {
        fullFeaturedInAppDisplayController.configureInitialDisplayEnabled(enabled)
        return self
    }
    
    /**
     Fabric method for Mobile Messaging session.
     MobileMessaging SDK by default contains logic to unregister from Remote Notifications in certain cases: when depersonalization transitions to the pending state; when you explicitly stop MobileMessaging. It is possible to disable this default behavior. This might be needed in case your app should support other push notifications vendors in addition to (or instead of) Infobip's one.
     - remark: We don't recommend having multiple push notifications vendors functioning within the same application because they might collide and interfere with each other.
     */
    public func withoutUnregisteringForRemoteNotifications() -> MobileMessaging {
        unregisteringForRemoteNotificationsDisabled = true
        return self
    }
    
    /**
     Fabric method for Mobile Messaging session.
     It is possible to disable a Mobile Messaging default Notification Center Delegate implementation (UserNotificationCenterDelegate.swift:38). This might be needed in case your app should support other push notifications vendors in addition to (or instead of) Infobip's one. Implementing UNUserNotificationCenterDelegate protocol is required to handle user-selected actions from notifications, and to process notifications that arrive when your app is running in the foreground. (More details here https://developer.apple.com/documentation/usernotifications/unusernotificationcenterdelegate)
     - remark: We don't recommend having multiple push notifications vendors functioning within the same application because they might collide and interfere with each other.
     */
    public func withoutOverridingNotificationCenterDelegate() -> MobileMessaging {
        overridingNotificationCenterDeleageDisabled = true
        return self
    }
    
    /**
     Fabric method for Mobile Messaging session.
     Sets the MMJwtSupplier to be used for API authorization during initialization.
     The provided MMJwtSupplier will be called to obtain JWT tokens for requests to
     APIs that support JWT-based authorization, specifically personalization, fetching and updating the user.
     The token is expected to be supplied by the MMJwtSupplier.getJwt() method when
     an authorized API call is made.
     If set, the JWT returned by MMJwtSupplier.getJwt() will be included in the
     appropriate authorization header for supported API requests. This allows for
     more secure authentication compared to using application code alone.
     The SDK will check if a MMJwtSupplier is available, and if so, it will use the provided
     JWT token instead of the default authentication method.
     - parameter jwtSupplier: The supplier that provides JWT tokens for API authorization.
     - seealso: MMJwtSupplier.swift
     */
    public func withJwtSupplier(_ jwtSupplier: MMJwtSupplier) -> MobileMessaging {
        MobileMessaging.jwtSupplier = jwtSupplier
        return self
    }
    
    /**
     Fabric method for Mobile Messaging session.
     Use this method to configure trusted domains for URLs that can be opened in webviews or external browsers.
     Only URLs matching the specified trusted domains will be allowed to open. URLs from untrusted domains will be blocked.
     If no trusted domains are configured, all URLs will be allowed (default behavior).
     
     - parameter domains: Array of trusted domain strings. Each domain should be in the format "example.com" or "subdomain.example.com".
     - remark: This is an optional security feature. If not configured, all URLs will be processed as before.
     */
    public func withTrustedDomains(_ domains: [String]) -> MobileMessaging {
        trustedDomains = domains
        return self
    }
    
    /**
     Asynchronously starts a new Mobile Messaging session.
     This method should be called from AppDelegate's `application(_:didFinishLaunchingWithOptions:)` callback.
     - remark: For now, Mobile Messaging SDK doesn't support Badge. You should handle the badge counter by yourself.
     */
    public func start(_ completion: (() -> Void)? = nil) {
        queue.async {
            if self.requiresRestart {
                self.requiresRestart = false
                self.doStop() {
                    self.doStart()
                    completion?()
                }
            } else {
                self.doStart()
                completion?()
            }
        }
    }
    
    /**
     Asynchronously cleans up all persisted data.
     Use this method to completely drop any data persisted by the SDK (i.e. internal SDK data, optional user data, optional messages metadata).
     - parameter clearKeychain: defines whether the internalId in keychain will be cleaned. True by default.
     */
    public class func cleanUpAndStop(_ clearKeychain: Bool = true, completion: @escaping () -> Void) {
        if let mm = MobileMessaging.sharedInstance {
            mm.cleanUpAndStop(clearKeychain, completion: completion)
        } else {
            completion()
        }
    }
    
    /**
     Asynchronously stops all the currently running Mobile Messaging services.
     - parameter cleanUpData: defines whether the Mobile Messaging internal storage will be dropped. False by default.
     - attention: This function doesn't disable push notifications, they are still being received by the OS.
     */
    public class func stop(_ cleanUpData: Bool = false, completion: (() -> Void)? = nil) {
        if let mm = MobileMessaging.sharedInstance {
            if cleanUpData {
                mm.cleanUpAndStop(true, completion: completion ?? {})
            } else {
                mm.stop(completion ?? {})
            }
        } else {
            completion?()
        }
    }
    
    /** Call this method to initiate the registration process with Apple Push Notification service. User will be prompt to allow receiving Push Notifications. */
    public class func registerForRemoteNotifications() {
        MobileMessaging.sharedInstance?.apnsRegistrationManager.registerForRemoteNotifications(userInitiated: true)
    }
    
    /**
     Logging utility is used for:
     - setting up the logging options and logging levels.
     - obtaining a path to the logs file in case the Logging utility is set up to log in file (logging options contains `.file` option).
     */
    public static var logger: MMLogging? = (MMLoggerFactory() as MMLoggerFactoryProtocol).createLogger?()
    
    /**
     This method handles a new APNs device token and updates user's registration on the server.
     This method should be called from AppDelegate's `application(_:didRegisterForRemoteNotificationsWithDeviceToken:)` callback.
     - parameter token: A token that identifies a particular device to APNs.
     */
    public class func didRegisterForRemoteNotificationsWithDeviceToken(_ token: Data) {
        // The app might call this method in other rare circumstances, such as when the user launches an app after having restored a device from data that is not the device’s backup data. In this exceptional case, the app won’t know the new device’s token until the user launches it. Thus we must persist this token as soon as we can so the SDK knows about it regardless of SDK's startup delays.
        MobileMessaging.sharedInstance?.queue.async {
            MobileMessaging.sharedInstance?.didRegisterForRemoteNotificationsWithDeviceToken(userInitiated: false, token: token) { _ in }
        }
    }
    
    /**
     This method handles incoming remote notifications and triggers sending procedure for delivery reports. The method should be called from AppDelegate's `application(_:didReceiveRemoteNotification:fetchCompletionHandler:)` callback.
     - parameter userInfo: A dictionary that contains information related to the remote notification, potentially including a badge number for the app icon, an alert sound, an alert message to display to the user, a notification identifier, and custom data.
     - parameter completionHandler: A block to execute when the download operation is complete. The block is originally passed to AppDelegate's `application(_:didReceiveRemoteNotification:fetchCompletionHandler:)` callback as a `fetchCompletionHandler` parameter. Mobile Messaging will execute this block after sending notification's delivery report.
     */
    public class func didReceiveRemoteNotification(_ userInfo: [AnyHashable : Any], fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void) {
        if let mm = MobileMessaging.sharedInstance {
            mm.queue.async {
                mm.didReceiveRemoteNotification(userInitiated: false, userInfo: userInfo, completion: { result in
                    completionHandler(result.backgroundFetchResult)
                })
            }
        } else {
            completionHandler(UIBackgroundFetchResult.failed)
        }
    }
    
    /** Returns the default message storage if used. For more information see `MMDefaultMessageStorage` class description. */
    public class var defaultMessageStorage: MMDefaultMessageStorage? {
        return MobileMessaging.sharedInstance?.messageStorages[MessageStorageKind.messages.rawValue]?.adapteeStorage as? MMDefaultMessageStorage
    }
    
    /**
     Synchronously retrieves current installation data such as APNs device token, badge number, etc.
     
     For more information and examples see: [Users and installations](https://github.com/infobip/mobile-messaging-sdk-ios/wiki/Users-and-installations)
     */
    public class func getInstallation() -> MMInstallation? {
        return MobileMessaging.sharedInstance?.dirtyInstallation()
    }
    
    /**
     Synchronously retrieves current user data such as unique push registration id for the registered user, emails, phones, custom data, external user id, etc.
     
     For more information and examples see: [Users and installations](https://github.com/infobip/mobile-messaging-sdk-ios/wiki/Users-and-installations)
     */
    public class func getUser() -> MMUser? {
        return MobileMessaging.sharedInstance?.dirtyUser()
    }

    /**
     Asynchronously fetches the user data from the server.
     A repeated call within 1 second of an identical one (or of its successful completion) is not sent again: it completes right away without error with the locally stored data. A call that failed does not block a retry.
     
     For more information and examples see: [Users and installations](https://github.com/infobip/mobile-messaging-sdk-ios/wiki/Users-and-installations)
     - parameter completion: The block to execute after the server responded.
     - parameter user: Fetched user. Contains actual data if not error happened.
     - parameter error: Optional error.
     */
    public class func fetchUser(completion: @escaping (_ user: MMUser?, _ error: NSError?) -> Void) {
        if let mm = MobileMessaging.sharedInstance {
            mm.queue.async {
                mm.userService.fetchFromServer(userInitiated: true) { (fetched, error) in
                    DispatchQueue.main.async(execute: { completion(fetched, error) })
                }
            }
        } else {
            completion(nil, NSError(type: .MobileMessagingInstanceNotInitialized))
        }
    }
    
    /**
     Asynchronously fetches the installation data from the server.
     
     For more information and examples see: [Users and installations](https://github.com/infobip/mobile-messaging-sdk-ios/wiki/Users-and-installations)
     - parameter completion: The block to execute after the server responded.
     - parameter installation: Fetched installation. Contains actual data if not error happened.
     - parameter error: Optional error.
     */
    public class func fetchInstallation(completion: @escaping (_ installation: MMInstallation?, _ error: NSError?) -> Void) {
        if let mm = MobileMessaging.sharedInstance {
            mm.queue.async {
                mm.installationService.fetchFromServer(userInitiated: true) { (fetched, error) in
                    DispatchQueue.main.async(execute: { completion(fetched, error) })
                }
            }
        } else {
            completion(nil, NSError(type: .MobileMessagingInstanceNotInitialized))
        }
    }
    
    /**
     Asynchronously saves changed user data on the server.

     A repeated call with the same changes within 1 second after an identical one succeeded is not sent again: it completes right away without error. A repeated call made while the identical one is still in progress is queued behind it: if that one succeeds, nothing is left to send and it completes without error; if it fails, the repeated call is sent and reports its own result.
     For more information and examples see: [Users and installations](https://github.com/infobip/mobile-messaging-sdk-ios/wiki/Users-and-installations)
     - parameter user: User data to save on server.
     - parameter completion: The block to execute after the server responded.
     - parameter error: Optional error.
     */
    public class func saveUser(_ user: MMUser, completion: @escaping (_ error: NSError?) -> Void) {
        if let mm = MobileMessaging.sharedInstance {
            mm.queue.async {
                mm.userService.save(userInitiated: true, userData: user, completion: { error in
                    DispatchQueue.main.async(execute: { completion(error) })
                })
            }
        } else {
            completion(NSError(type: .MobileMessagingInstanceNotInitialized))
        }
    }
    
    /**
     Asynchronously saves changed installation (registration data, custom installation attributes abd system data) on the server.
     
     For more information and examples see: [Users and installations](https://github.com/infobip/mobile-messaging-sdk-ios/wiki/Users-and-installations)
     - parameter installation: Installation data to save on server.
     - parameter completion: The block to execute after the server responded.
     - parameter error: Optional error.
     */
    public class func saveInstallation(_ installation: MMInstallation, completion: @escaping (_ error: NSError?) -> Void) {
        if let mm = MobileMessaging.sharedInstance {
            mm.queue.async {
                mm.installationService.save(userInitiated: true, installationData: installation, completion: { error in
                    DispatchQueue.main.async(execute: { completion(error) })
                })
            }
        } else {
            completion(NSError(type: .MobileMessagingInstanceNotInitialized))
        }
    }
    
    /**
     Synchronously persists user data to the disk. Privacy settings are applied according to `MobileMessaging.privacySettings` settings.
     
     For more information and examples see: [Users and installations](https://github.com/infobip/mobile-messaging-sdk-ios/wiki/Users-and-installations)
     - parameter user: User data to persist.
     */
    public class func persistUser(_ user: MMUser) {
        user.archiveDirty()
        // a local change of the user: identical calls made before it are no longer equivalent to new ones
        MobileMessaging.sharedInstance?.debouncingGuard.invalidate(after: .userData)
    }
    
    /**
     Synchronously persists installation data to the disk. Privacy settings are applied according to `MobileMessaging.privacySettings` settings.
     
     For more information and examples see: [Users and installations](https://github.com/infobip/mobile-messaging-sdk-ios/wiki/Users-and-installations)
     */
    public class func persistInstallation(_ installation: MMInstallation) {
        installation.archiveDirty()
        // a local change of the installation: an identical logout made before it is no longer equivalent
        MobileMessaging.sharedInstance?.debouncingGuard.invalidate(after: .installationData)
    }
    
    // MARK: - Personalize/Depersonalize
    
    /**
     Asynchronously erases currently persisted user data associated with push registration along with messages in SDK storage.
     User's data synced over MobileMessaging is by default associated with created push registration. Depersonalizing an installation means that a push registration and device specific data will remain, but user's data (such as first name, custom data, ...) will be wiped out.
     If you depersonalize an installation from person, there is a way to personalize it again by providing new user data (either by UserDataService data setters or `InstallationDataService.personalize()` method) in order to target this user specifically.
     - Remark: There is another version of depersonalize method that doesn't require a `completion` parameter which means the SDK will handle any unsuccessful depersonalize request by itself. See the method documentation for more details. Use this method in following cases:
     - you want to handle possible failures of server depersonalize request, retry and maintain pending depersonalize state by yourself
     - you're syncing user data to our server;
     - your application has logout functionality;
     - you don't want new personalized installation to be targeted by other user's data, e.g. first name;
     - you want depersonalized installation from user and still be able to receive broadcast notifications (otherwise, you need to disable push registration via Installation.isPushRegistrationEnabled).
     
     A repeated call within 1 second after a successful one is not sent again and does not erase local data again: it completes right away without error. A repeated call made while the first one is still in progress waits for it: if that one succeeds, the repeated call is not sent; if it fails, the repeated call is sent and reports its own result.
     For more information and examples see: [Users and installations](https://github.com/infobip/mobile-messaging-sdk-ios/wiki/Users-and-installations)
     - parameter completion: The block to execute after the server responded.
     - parameter status: Current depersonalization status.
     - parameter error: Optional error.
     */
    public class func depersonalize(completion: @escaping (_ status: MMSuccessPending, _ error: NSError?) -> Void) {
        if let mm = MobileMessaging.sharedInstance {
            mm.queue.async {
                mm.installationService.depersonalize(userInitiated: true, completion: { (status, error) in
                    DispatchQueue.main.async(execute: { completion(status, error) })
                })
            }
        } else {
            completion(MMSuccessPending.undefined, NSError(type: .MobileMessagingInstanceNotInitialized))
        }
    }
    
    /**
     Asynchronously personalizes current installation with a person on the server.
     Each user can have Phone numbers, Emails and External user ID. These fields are unique identifiers of a user profile on Infobip platform and provide capability to personalize any app installation with a user profile. The platform provides data grouping functions based on these parameters. For example, if two installations of a particular app will try to save the same Phone number, then both of them will be collected under a single user. Phone number, Email and External user ID are also widely used when targeting users with messages across different channels via Infobip platform.
     - remark: This API doesn't depersonalize current installation from any person that it may be currently personalized with. In order to depersonalize current possible person from current installation and personalize it with another person at once, use another API:
     ```
     MobileMessaging.personalize(forceDepersonalize: true, userIdentity: userAttributes: completion:)
     ```
     
     A repeated identical call within 1 second after an identical one succeeded is not sent again: it completes right away without error. A repeated call made while the identical one is still in progress waits for it: if that one succeeds, the repeated call is not sent and completes without error; if it fails, the repeated call is sent and reports its own result.
     For more information and examples see: [Users and installations](https://github.com/infobip/mobile-messaging-sdk-ios/wiki/Users-and-installations)
     - parameter userIdentity: A combination of phones, emails and an external user id that will form a unique key for a person.
     - parameter userAttributes: Optional user data to be saved for the person.
     - parameter keepAsLead: Whether to keep the installation as a lead. Default is false.
     - parameter setDeviceAsPrimary: Whether to mark this installation as primary for the personalized user. Default is false.
     - parameter completion: The block to execute after the server responded.
     - parameter error: Optional error. */
    public class func personalize(withUserIdentity identity: MMUserIdentity, userAttributes: MMUserAttributes?, keepAsLead: Bool = false, setDeviceAsPrimary: Bool = false, completion: @escaping (_ error: NSError?) -> Void) {
        personalize(forceDepersonalize: false, keepAsLead: keepAsLead, setDeviceAsPrimary: setDeviceAsPrimary, userIdentity: identity, userAttributes: userAttributes, completion: completion)
    }
    
    /**
     Asynchronously personalizes current installation with a person on the server.
     Each user can have Phone numbers, Emails and External user ID. These fields are unique identifiers of a user profile on Infobip platform and provide capability to personalize any app installation with a user profile. The platform provides data grouping functions based on these parameters. For example, if two installations of a particular app will try to save the same Phone number, then both of them will be collected under a single user. Phone number, Email and External user ID are also widely used when targeting users with messages across different channels via Infobip platform.

     A repeated identical call within 1 second after an identical one succeeded is not sent again: it completes right away without error. A repeated call made while the identical one is still in progress waits for it: if that one succeeds, the repeated call is not sent and completes without error; if it fails, the repeated call is sent and reports its own result.
     For more information and examples see: [Users and installations](https://github.com/infobip/mobile-messaging-sdk-ios/wiki/Users-and-installations)
     - parameter forceDepersonalize: Determines whether or not the depersonalization should be performed on our server in order to depersonalize the installation from previous user profile.
     - parameter keepAsLead: Whether to keep the installation as a lead. Default is false.
     - parameter setDeviceAsPrimary: Whether to mark this installation as primary for the personalized user. Default is false.
     - parameter userIdentity: A combination of phones, emails and an external user id that will form a unique key for a person.
     - parameter userAttributes: Optional user data to be saved for the person.
     - parameter completion: The block to execute after the server responded.
     - parameter error : Optional error. */
    public class func personalize(forceDepersonalize: Bool, keepAsLead: Bool = false, setDeviceAsPrimary: Bool = false, userIdentity: MMUserIdentity, userAttributes: MMUserAttributes?, completion: @escaping (_ error: NSError?) -> Void) {
        if let mm = MobileMessaging.sharedInstance {
            mm.queue.async {
                mm.userService.personalize(userInitiated: true, forceDepersonalize: forceDepersonalize, keepAsLead: keepAsLead, setDeviceAsPrimary: setDeviceAsPrimary, userIdentity: userIdentity, userAttributes: userAttributes, completion: { error in
                    DispatchQueue.main.async(execute: { completion(error) })
                })
            }
        } else {
            completion(NSError(type: .MobileMessagingInstanceNotInitialized))
        }
    }
    
    /**
     Asynchronously sets a current users arbitrary installation as primary.
     
     For more information and examples see: [Users and installations](https://github.com/infobip/mobile-messaging-sdk-ios/wiki/Users-and-installations)
     - parameter pushRegId: Push Registration Id of the installation to be updated.
     - parameter primary: New primary value.
     - parameter completion: The block to execute after the server responded.
     - parameter installations: A list of installations. Contains actual data if no error happened.
     - parameter error: Optional error.
     */
    public class func setInstallation(withPushRegistrationId pushRegId: String, asPrimary primary: Bool, completion: @escaping (_ installations: [MMInstallation]?, _ error: NSError?) -> Void) {
        if let mm = MobileMessaging.sharedInstance {
            mm.queue.async {
                mm.userService.setInstallation(withPushRegistrationId: pushRegId, asPrimary: primary, completion: completion)
            }
        } else {
            completion(nil, NSError(type: .MobileMessagingInstanceNotInitialized))
        }
    }
    
    /**
     Asynchronously depersonalizes current users arbitrary installation from the current user.
     A repeated call for the same push registration within 1 second after an identical one succeeded is not sent again: it completes right away without error with the locally stored installations. A repeated call while the identical one is still in progress is sent and reports its own result.
     
     For more information and examples see: [Users and installations](https://github.com/infobip/mobile-messaging-sdk-ios/wiki/Users-and-installations)
     - parameter pushRegId: Push Registration Id of the installation to be depersonalized.
     - parameter completion: The block to execute after the server responded.
     - parameter installations: A list of installations. Contains actual data if no error happened.
     - parameter error: Optional error.
     */
    public class func depersonalizeInstallation(withPushRegistrationId pushRegId: String, completion: @escaping (_ installations: [MMInstallation]?, _ error: NSError?) -> Void) {
        if let mm = MobileMessaging.sharedInstance {
            mm.queue.async {
                mm.userService.depersonalizeInstallation(userInitiated: true, withPushRegistrationId: pushRegId, completion: { (installations, error) in
                    DispatchQueue.main.async(execute: { completion(installations, error) })
                })
            }
        } else {
            completion(nil, NSError(type: .MobileMessagingInstanceNotInitialized))
        }
    }
    
    /**
     Asynchronously fetches all installations personalized with the current user.
     A repeated call within 1 second of an identical one (or of its successful completion) is not sent again: it completes right away without error with the locally stored data. A call that failed does not block a retry.
     
     For more information and examples see: [Users and installations](https://github.com/infobip/mobile-messaging-sdk-ios/wiki/Users-and-installations)
     - parameter completion: The block to execute after the server responded.
     - parameter installations: A list of fetched installations. Contains actual data if no error happened.
     - parameter error: Optional error.
     */
    public class func fetchInstallations(completion: @escaping (_ installations: [MMInstallation]?, _ error: NSError?) -> Void) {
        if let mm = MobileMessaging.sharedInstance {
            mm.queue.async {
                mm.userService.fetchFromServer(userInitiated: true) { (user, error) in
                    DispatchQueue.main.async(execute: { completion(user.installations, error) })
                }
            }
        } else {
            completion(nil, NSError(type: .MobileMessagingInstanceNotInitialized))
        }
    }
    
    /**
     Asynchronously sets seen status for messages and sends a corresponding request to the server. If something went wrong, the library will repeat the request until it reaches the server.
     - parameter messageIds: Array of identifiers of messages that need to be marked as seen.
     - parameter completion: The block to execute after the seen status "SeenNotSent" is persisted. Synchronization with the server will be performed eventually.
     */
    public class func setSeen(messageIds: [String], completion: @escaping () -> Void) {
        if let mm = MobileMessaging.sharedInstance {
            mm.queue.async {
                mm.setSeen(userInitiated: true, messageIds: messageIds, immediately: false, completion: {
                    DispatchQueue.main.async(execute: { completion() })
                })
            }
        } else {
            completion()
        }
    }
    
    /**
     Asynchronously sends mobile originated messages to the server.
     - parameter messages: Array of objects of `MM_MOMessage` class that need to be sent.
     - parameter completion: The block to execute after the server responded, passes an array of `MM_MOMessage` messages
     - parameter messages: List of messages sent if no error happened
     - parameter error: Optional error
     */
    public class func sendMessages(_ messages: [MM_MOMessage], completion: @escaping (_ messages: [MM_MOMessage]?, _ error: NSError?) -> Void) {
        //TODO: make sharedInstance non optional in order to avoid such boilerplate and decrease places for mistake
        if let mm = MobileMessaging.sharedInstance {
            mm.queue.async {
                mm.sendMessagesUserInitiated(messages, completion: completion)
            }
        } else {
            completion(nil, NSError(type: .MobileMessagingInstanceNotInitialized))
        }
    }
    
    /**
     The MMJwtSupplier protocol defines method which will be called to obtain JWT tokens for requests to APIs that
     support JWT-based authorization. The token is expected to be supplied by the MMJwtSupplier.getJwt()
     method when an authorized API call is made.
     */
    public static var jwtSupplier: MMJwtSupplier? = nil
    
    /** An auxiliary component provides the convenient access to the user agent data. */
    public internal(set) static var userAgent = MMUserAgent()
    
    /**
     The `MessageHandlingDelegate` protocol defines methods for responding to actionable notifications and receiving new notifications. You assign your delegate object to the `messageHandlingDelegate` property of the `MobileMessaging` class. The MobileMessaging SDK calls methods of your delegate at appropriate times to deliver information. */
    public static var messageHandlingDelegate: MMMessageHandlingDelegate? = nil
    
    /**
     The `URLSessionConfiguration` used for all url connections in the SDK
     Default value is `URLSessionConfiguration.default`.
     You can provide your own configuration to define a custom NSURLProtocol, policies etc.
     */
    public static var urlSessionConfiguration: URLSessionConfiguration {
        let config = URLSessionConfiguration.default
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        return config
    }

    /** The `MMPrivacySettings` class encapsulates privacy settings that affect the SDK behaviour and business logic. */
    public internal(set) static var privacySettings = MMPrivacySettings()
    
    /** The number currently set as the badge of the app icon in Springboard.
     Set to 0 (zero) to hide the badge number. The default value of this property is 0. */
    public static var badgeNumber: Int {
        get {
            let fact = MobileMessaging.application.applicationIconBadgeNumber
            InternalData.modifyCurrent { (data) in
                data.badgeNumber = fact
            }
            return fact
        }
        set {
            MobileMessaging.application.applicationIconBadgeNumber = newValue
            InternalData.modifyCurrent { (data) in
                data.badgeNumber = newValue
            }
        }
    }
    
    /**
     Asynchronously submits a custom event and immediately sends it to the server. If any connection error occurred or the server responded with "Bad request" error, you have to handle the error yourself, perform retries if needed.
     - parameter customEvent: Custom event to be sent to the server.
     - parameter completion: The block to execute after the server responded.
     - parameter error: Optional error.
     */
    public class func submitEvent(_ customEvent: MMCustomEvent, completion: @escaping (_ error: NSError?) -> Void) {
        if let mm = MobileMessaging.sharedInstance {
            mm.queue.async {
                mm.eventsService.submitEvent(customEvent: customEvent, reportImmediately: true, completion: completion)
            }
        } else {
            completion(NSError(type: .MobileMessagingInstanceNotInitialized))
        }
    }
    
    /**
     Asynchronously submits the custom event and sends it to the server eventually. If something went wrong during the communication with the server, the request will be retied until the event successfully accepted.
     - parameter customEvent: Custom event to be sent to the server.
     */
    public class func submitEvent(_ customEvent: MMCustomEvent) {
        MobileMessaging.sharedInstance?.queue.async {
            MobileMessaging.sharedInstance?.eventsService.submitEvent(customEvent: customEvent, reportImmediately: false, completion: {_ in})
        }
    }
    
    /**
     You can define your own custom appearance for in-app webView, which will appear if user taps on push notification, by accessing a webView settings object.
     */
    public let webViewSettings: MMWebViewSettings = MMWebViewSettings.sharedInstance
    
    /**
     Displays `MODAL` in-app notification for provided message, if message isn't expired.
     - parameter message: `MM_MTMessage` object.
     */
    public class func showModalInAppNotification(forMessage message: MM_MTMessage) {
        MobileMessaging.sharedInstance?.interactiveAlertManager.showModalNotificationManually(forMessage: message)
    }
    
    /**
     Pauses or resumes displaying of In-App notifications at runtime.
     
     While the display is disabled, or while the application isn't active, In-App notifications are received and reported as usual, but not displayed. Only the latest of them is retained in memory and it is displayed once the display gets enabled and the application is active, provided it hasn't expired. Older messages are never displayed afterwards.
     Disabling the display doesn't dismiss an In-App notification that is already visible. The permission isn't persisted: every new session starts with the value configured by `withFullFeaturedInAppDisplayEnabled(_:)` (enabled by default).
     - parameter enabled: Whether In-App notifications may be displayed.
     - remark: Enable the display only once your UI is ready to show In-App notifications. This isn't an authentication or data-access security mechanism. Mirror push notifications aren't affected.
     */
    public class func setFullFeaturedInAppDisplayEnabled(_ enabled: Bool) {
        guard let mm = MobileMessaging.sharedInstance else {
            MMLogWarn("[MobileMessaging] In-app display permission can't be changed, the SDK isn't initialized")
            return
        }
        mm.fullFeaturedInAppDisplayController.setDisplayEnabled(enabled)
    }
    
    /**
     Whether In-App notifications may currently be displayed. See `setFullFeaturedInAppDisplayEnabled(_:)`. Returns `true` (the default) if the SDK isn't initialized.
     */
    public class var isFullFeaturedInAppDisplayEnabled: Bool {
        return MobileMessaging.sharedInstance?.fullFeaturedInAppDisplayController.isDisplayEnabled ?? true
    }
    
    /**
     It is strongly recommended to setup UNUserNotificationCenter delegate as soon as possible during the app launch in order to handle user notifications interactions properly. This method allows you to set the delegate up independently from MobileMessaging initialization.
     */
    public class func setupUserNotificationCenterDelegate() {
        UNUserNotificationCenter.current().delegate = UserNotificationCenterDelegate.sharedInstance
    }
    
    /**
     Schedules a local user notification with the provided MM_MTMessage.
     - parameter message: The MM_MTMessage object containing notification content.
     - parameter completion: The block which executes after local notification has been added to the Notification Center.
     */
    public class func scheduleUserNotification(with message: MM_MTMessage, completion: (() -> Void)?) {
        LocalNotifications.scheduleUserNotification(with: message, completion: completion)
    }
    
    //MARK: Internal
    public static var sharedInstance: MobileMessaging?
    public let userNotificationType: MMUserNotificationType
    public let applicationCode: String
    var registeringForRemoteNotificationsDisabled: Bool = false
    var fullFeaturedInAppsEnabled: Bool = false
    /// Display permission and pending content of In-App notifications. Lives in memory only, for the lifetime of this instance.
    let fullFeaturedInAppDisplayController = FullFeaturedInAppDisplayController()
    var overridingNotificationCenterDeleageDisabled: Bool = false
    var unregisteringForRemoteNotificationsDisabled: Bool = false
    var storageType: MMStorageType = .SQLite
    public var remoteAPIBaseURL: String
    var trustedDomains: [String]? = nil

    func doStart() {
        if appCodeChanged {
            Self.logDebug("Data will be cleaned up due to the application code change.")
            appCodeChanged = false
            MobileMessaging.doCleanUp(false)
            do {
                self.internalStorage = try MMCoreDataStorage.makeInternalStorage(self.storageType)
            } catch {
                MobileMessaging.logCoreDataInitializationError()
                return
            }
        }
        
        self.logDebug("Starting service (with apns registration disabled=\(self.registeringForRemoteNotificationsDisabled), apns unregistering disabled=\(self.unregisteringForRemoteNotificationsDisabled), notification center delegate disabled=\(self.overridingNotificationCenterDeleageDisabled))...")
        
        MobileMessaging.keychain.applicationCode = self.applicationCode
        
        if overridingNotificationCenterDeleageDisabled == false {
            UNUserNotificationCenter.current().delegate = UserNotificationCenterDelegate.sharedInstance
        }
        self.startComponents()
        NotificationCenter.default.post(name: Notification.Name.init("mobileMessagingWillStart"), object: self)
        self.apnsRegistrationManager.registerForRemoteNotifications(userInitiated: false)
        NotificationCenter.default.post(name: Notification.Name.init("mobileMessagingDidStart"), object: self)
        self.logDebug("Service started with subservices: \(self.subservices)")
    }
    
    func cleanUpAndStop(_ clearKeychain: Bool = true, completion: @escaping () -> Void) {
        queue.async {
            self.doCleanupAndStop(clearKeychain, completion: completion)
        }
    }
    
    /**
        Pass nil completion only from tests to run doCleanupAndStop synchronously
     */
    func doCleanupAndStop(_ clearKeychain: Bool = true, completion: (() -> Void)?) {
        MobileMessaging.doCleanUp(clearKeychain)
        self.doStop(completion)
    }
    
    class func doCleanUp(_ clearKeychain: Bool = true) {
        self.logDebug("Cleaning up MobileMessaging service...")
        if let mm = MobileMessaging.sharedInstance {
            mm.sharedNotificationExtensionStorage?.cleanupMessages()
            mm.httpSessionManager?.resetBaseUrl()
            
            MMCoreDataStorage.dropStorages(internalStorage: mm.internalStorage, messageStorages: mm.messageStorages)
            
            if (clearKeychain) {
                MobileMessaging.keychain.clear()
            }
            mm.apnsRegistrationManager.cleanup()
            mm.fullFeaturedInAppDisplayController.clearPendingContent()
            MobileMessaging.keychain.applicationCode = nil
        }
        
        
        InternalData.resetCurrent()
        MMUser.resetAll()
        MMInstallation.resetAll()
    }
    
    func stop(_ completion: @escaping () -> Void) {
        queue.async {
            self.doStop(completion)
        }
    }
    
    /**
        Pass nil completion only from tests to run doStop synchronously
     */
    func doStop(_ completion: (() -> Void)?) {
        logInfo("Stopping MobileMessaging service...")
        NotificationCenter.default.post(name: Notification.Name.init("mobileMessagingWillStop"), object: self)
        
        apnsRegistrationManager.stop()
        // Pending in-app content must not outlive the session, and runtime permission changes must not leak into the next one.
        fullFeaturedInAppDisplayController.reset()
        
        let dispatchGroup = DispatchGroup()
        performForEachSubservice { subservice in
            dispatchGroup.enter()
            subservice.stopService({ _ in
                dispatchGroup.leave()
            })
        }
        logDebug("Waiting subservices stop...")
        notifyOrWait(dispatchGroup: dispatchGroup, queue: queue, block: {
            self.logDebug("All subservices stopped.")
            
            self.messageStorages.values.forEach({$0.stop()})
            self.messageStorages.removeAll()
            self.logDebug("messageStorages removed.")
            self.debouncingGuard.resetAll()
            
            MobileMessaging.messageHandlingDelegate = nil
            MobileMessaging.jwtSupplier = nil
            
            // just to break retain cycles:
            self.apnsRegistrationManager = nil
            self.registeringForRemoteNotificationsDisabled = false
            self.overridingNotificationCenterDeleageDisabled = false
            self.trustedDomains = nil
            self.messageHandler = nil
            self.remoteApiProvider = nil
            self.userSessionService = nil
            self.installationService = nil
            self.userService = nil
            self.eventsService = nil
            self.baseUrlManager = nil
            self.webInAppClickService = nil
            self.notificationsInteractionService = nil
            self.httpSessionManager = nil
            InternalData.cached.reset()
            
            self.sharedNotificationExtensionStorage = nil
            self.logInfo("MobileMessaging service stopped")
            MobileMessaging.application = MainThreadedUIApplication()
            MobileMessaging.sharedInstance = nil
            self.cleanupSubservices()
        }, completion: completion)
    }
    
    func didRegisterForRemoteNotificationsWithDeviceToken(userInitiated: Bool, token: Data, completion: @escaping (NSError?) -> Void) {
        self.apnsRegistrationManager.didRegisterForRemoteNotificationsWithDeviceToken(userInitiated: userInitiated, token: token, completion: completion)
    }
    
    func didReceiveRemoteNotification(userInitiated: Bool, userInfo: [AnyHashable : Any], completion: @escaping (MessageHandlingResult) -> Void) {
        logDebug("New remote notification received \(userInfo)")
        messageHandler.handleAPNSMessage(userInitiated: userInitiated, userInfo: userInfo, completion: completion)
    }
    
    func updateRegistrationEnabledSubservicesStatus() {
        NotificationCenter.default.post(name: Notification.Name.init("pushRegistrationStatusDidChange"), object: self)
    }
    
    func updateDepersonalizeStatusForSubservices() {
        NotificationCenter.default.post(name: Notification.Name.init("depersonalizationStatusDidChange"), object: self)
    }
    
    func baseUrlDidChange() {
        NotificationCenter.default.post(name: Notification.Name.init("baseUrlDidChange"), object: self)
    }
    
    func setSeen(userInitiated: Bool, messageIds: [String], immediately: Bool, completion: @escaping () -> Void) {
        logDebug("Setting seen status: \(messageIds), immediately \(immediately)")
        messageHandler.setSeen(userInitiated: userInitiated, messageIds: messageIds, immediately: immediately, completion: completion)
    }
    
    func sendMessagesSDKInitiated(_ messages: [MM_MOMessage], completion: @escaping ([MM_MOMessage]?, NSError?) -> Void) {
        logDebug("Sending mobile originated messages (SDK initiated)...")
        messageHandler.sendMessages(messages: messages, isUserInitiated: false, completion: completion)
    }
    
    func retryMoMessageSending(completion: @escaping ([MM_MOMessage]?, NSError?) -> Void) {
        logDebug("Retrying sending mobile originated messages...")
        messageHandler.sendMessages(messages: [], isUserInitiated: false, completion: completion)
    }
    
    func sendMessagesUserInitiated(_ messages: [MM_MOMessage], completion: @escaping ([MM_MOMessage]?, NSError?) -> Void) {
        logDebug("Sending mobile originated messages (User initiated)...")
        messageHandler.sendMessages(messages: messages, isUserInitiated: true, completion: completion)
    }
    
    var subservices: [String: MobileMessagingService] = [:]
    func registerSubservice(_ ss: MobileMessagingService) {
        subservices[ss.uniqueIdentifier] = ss
    }
    func cleanupSubservices() {
        subservices.values.forEach { $0.didRemoveFromMobileMessaging() }
        subservices.removeAll()
    }
    
    func performForEachSubservice(_ block: (MobileMessagingService) -> Void) {
        subservices.values.forEach { subservice in
            block(subservice)
        }
    }
    
    internal init?(appCode: String, notificationType: MMUserNotificationType, backendBaseURL: String, internalStorage: MMCoreDataStorage? = nil) {
        
        NSKeyedUnarchiver.mm_setMappingForRenamedClasses()
        
        guard let storage = internalStorage == nil ? try? MMCoreDataStorage.makeInternalStorage(self.storageType) : internalStorage else {
            MobileMessaging.logCoreDataInitializationError()
            return nil
        }
        
        if let sharedInstance = MobileMessaging.sharedInstance, sharedInstance.applicationCode != appCode || sharedInstance.userNotificationType != notificationType || sharedInstance.remoteAPIBaseURL != backendBaseURL {
            requiresRestart = true
        }
        
        if let appGroupId = Bundle.mainAppBundle.appGroupId, sharedNotificationExtensionStorage == nil {
            sharedNotificationExtensionStorage = DefaultSharedDataStorage(applicationCode: appCode, appGroupId: appGroupId)
        }
        
        if applicationCodeChanged(newApplicationCode: appCode) {
            appCodeChanged = true
        }
        self.internalStorage = storage
        self.applicationCode = appCode
        self.userNotificationType = notificationType
        self.remoteAPIBaseURL = backendBaseURL
        self.appGroupId = Bundle.mainAppBundle.appGroupId
        
        super.init()
        MobileMessaging.sharedInstance = self
        logInfo("SDK successfully initialized!")
    }
    
    private func startComponents() {
        if webInAppClickService == nil && fullFeaturedInAppsEnabled {
            webInAppClickService = WebInAppClickService(mmContext: self)
        }
        if notificationsInteractionService == nil {
            notificationsInteractionService = NotificationsInteractionService(mmContext: self, categories: nil)
            notificationsInteractionService?.start({ _ in }) // lets start as soon as possible to handle interactions for terminated app
        }
        baseUrlManager = BaseUrlManager(mmContext: self)
        userSessionService = UserSessionService(mmContext: self)
        userService = UserDataService(mmContext: self)
        eventsService = EventsService(mmContext: self)
        installationService = InstallationDataService(mmContext: self)
        messageStorages.values.forEach({ $0.start() })
        
        messageHandler.start({ _ in }) // lets start as soon as possible to handle interactions for terminated app
        
        if !isTestingProcessRunning {
#if DEBUG
            VersionManager(mmContext: self).validateVersion()
#endif
        }
    }
    
    var messageStorages: [String: MessageStorageQueuedAdapter] = [:]
    var messageStorageAdapter: MessageStorageQueuedAdapter?
    
    public var internalStorage: MMCoreDataStorage
    
    public func internalData() -> InternalData { return InternalData.unarchiveCurrent() }
    public func currentInstallation() -> MMInstallation { return MMInstallation.unarchiveCurrent() }
    func currentUser() -> MMUser { return MMUser.unarchiveCurrent() }
    
    func dirtyInstallation() -> MMInstallation { return MMInstallation.unarchiveDirty() }
    func dirtyUser() -> MMUser { return MMUser.unarchiveDirty().copy() as! MMUser }
    
    public func resolveInstallation() -> MMInstallation { return dirtyInstallation() }
    func resolveUser() -> MMUser { return dirtyUser() }
    var userService: UserDataService!
    /// Drops identical user/session API calls repeated within a short window.
    let debouncingGuard = MMDebouncingGuard()
    var installationService: InstallationDataService!
    var userSessionService: UserSessionService!
    var baseUrlManager: BaseUrlManager!
    var eventsService: EventsService!
    var webInAppClickService: WebInAppClickService?
    var notificationsInteractionService: NotificationsInteractionService?
    
    public lazy var messageHandler: MMMessageHandler! = MMMessageHandler(storage: self.internalStorage, mmContext: self)
    lazy var apnsRegistrationManager: ApnsRegistrationManager! = ApnsRegistrationManager(mmContext: self)
    public lazy var remoteApiProvider: RemoteAPIProvider! = {
        return RemoteAPIProvider(sessionManager: self.httpSessionManager)
    }()
    static let keychain: MMKeychain = MMKeychain(accessGroup: Bundle.mainAppBundle.appGroupId)
    lazy var interactiveAlertManager: InteractiveMessageAlertManager! = InteractiveMessageAlertManager.sharedInstance
    public lazy var httpSessionManager: DynamicBaseUrlHTTPSessionManager! = DynamicBaseUrlHTTPSessionManager(baseURL: URL(string: remoteAPIBaseURL)!, sessionConfiguration: MobileMessaging.urlSessionConfiguration, appGroupId: appGroupId)
    
    public static var application: MMApplication = MainThreadedUIApplication()
    public static var date: MMDate = MMDate() // testability
    public static var timeZone: TimeZone = TimeZone.current // for tests
    public static var calendar: Calendar = Calendar.current // for tests
    var appGroupId: String?
    var sharedNotificationExtensionStorage: AppGroupMessageStorage?
    lazy var userNotificationCenterStorage: UserNotificationCenterStorage = DefaultUserNotificationCenterStorage()
    
    static let bundle = Bundle(for: MobileMessaging.self)
    static let resourceBundle: Bundle = {
#if SWIFT_PACKAGE
        return Bundle.module
#else
        guard let resourceBundleURL = MobileMessaging.bundle.url(forResource: "MMCore", withExtension: "bundle"),
              let result = Bundle(url: resourceBundleURL) else {
            //in case of Carthage usage, MobileMessaging bundle will be used for getting resources
            return MobileMessaging.bundle
        }
        return result
#endif
    }()
    
    let queue = DispatchQueue(label: "com.mobile-messaging.queue.concurrent.main")
    
    fileprivate class func logCoreDataInitializationError() {
        Self.logError("Unable to initialize Core Data stack. MobileMessaging SDK service stopped because of the fatal error!")
    }
    private var appCodeChanged = false
    private var requiresRestart = false
}

// MARK: - Async/Await Alternatives

extension MobileMessaging {
    /**
     Asynchronously starts a new Mobile Messaging session using async/await.
     This method should be called from AppDelegate's `application(_:didFinishLaunchingWithOptions:)` callback.
     - remark: For now, Mobile Messaging SDK doesn't support Badge. You should handle the badge counter by yourself.
     */
    public func start() async {
        await withCheckedContinuation { continuation in
            self.start {
                continuation.resume()
            }
        }
    }

    /**
     Asynchronously cleans up all persisted data using async/await.
     Use this method to completely drop any data persisted by the SDK (i.e. internal SDK data, optional user data, optional messages metadata).
     - parameter clearKeychain: defines whether the internalId in keychain will be cleaned. True by default.
     */
    public class func cleanUpAndStop(_ clearKeychain: Bool = true) async {
        await withCheckedContinuation { continuation in
            MobileMessaging.cleanUpAndStop(clearKeychain) {
                continuation.resume()
            }
        }
    }

    /**
     Asynchronously stops all the currently running Mobile Messaging services using async/await.
     - parameter cleanUpData: defines whether the Mobile Messaging internal storage will be dropped. False by default.
     - attention: This function doesn't disable push notifications, they are still being received by the OS.
     */
    public class func stop(_ cleanUpData: Bool = false) async {
        await withCheckedContinuation { continuation in
            MobileMessaging.stop(cleanUpData) {
                continuation.resume()
            }
        }
    }

    /**
     Handles incoming remote notifications and triggers sending procedure for delivery reports using async/await.
     The method should be called from AppDelegate's `application(_:didReceiveRemoteNotification:fetchCompletionHandler:)` callback.
     - parameter userInfo: A dictionary that contains information related to the remote notification.
     - returns: UIBackgroundFetchResult indicating the result of the background fetch.
     */
    public class func didReceiveRemoteNotification(_ userInfo: [AnyHashable : Any]) async -> UIBackgroundFetchResult {
        await withCheckedContinuation { continuation in
            MobileMessaging.didReceiveRemoteNotification(userInfo) { result in
                continuation.resume(returning: result)
            }
        }
    }

    /**
     Asynchronously fetches the user data from the server using async/await.
     A repeated call within 1 second of an identical one (or of its successful completion) is not sent again: it completes right away without error with the locally stored data. A call that failed does not block a retry.

     For more information and examples see: [Users and installations](https://github.com/infobip/mobile-messaging-sdk-ios/wiki/Users-and-installations)
     - returns: Fetched user data.
     - throws: NSError if the operation fails.
     */
    public class func fetchUser() async throws -> MMUser {
        try await withCheckedThrowingContinuation { continuation in
            MobileMessaging.fetchUser { user, error in
                if let error = error {
                    continuation.resume(throwing: error)
                    return
                }
                guard let user = user else {
                    continuation.resume(throwing: MMInternalErrorType.ResponseDeserializationFailed.foundationError)
                    return
                }
                continuation.resume(returning: user)
            }
        }
    }

    /**
     Asynchronously fetches the installation data from the server using async/await.

     For more information and examples see: [Users and installations](https://github.com/infobip/mobile-messaging-sdk-ios/wiki/Users-and-installations)
     - returns: Fetched installation data.
     - throws: NSError if the operation fails.
     */
    public class func fetchInstallation() async throws -> MMInstallation {
        try await withCheckedThrowingContinuation { continuation in
            MobileMessaging.fetchInstallation { installation, error in
                guard let installation = installation else {
                    continuation.resume(throwing: error ?? MMInternalErrorType.ResponseDeserializationFailed.foundationError)
                    return
                }
                continuation.resume(returning: installation)
            }
        }
    }

    /**
     Asynchronously saves changed user data on the server using async/await.

     A repeated call with the same changes within 1 second after an identical one succeeded is not sent again: it completes right away without error. A repeated call made while the identical one is still in progress is queued behind it: if that one succeeds, nothing is left to send and it completes without error; if it fails, the repeated call is sent and reports its own result.
     For more information and examples see: [Users and installations](https://github.com/infobip/mobile-messaging-sdk-ios/wiki/Users-and-installations)
     - parameter user: User data to save on server.
     - throws: NSError if the operation fails.
     */
    public class func saveUser(_ user: MMUser) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            MobileMessaging.saveUser(user) { error in
                guard let error = error else {
                    continuation.resume()
                    return
                }
                continuation.resume(throwing: error)
            }
        }
    }

    /**
     Asynchronously saves changed installation data on the server using async/await.

     For more information and examples see: [Users and installations](https://github.com/infobip/mobile-messaging-sdk-ios/wiki/Users-and-installations)
     - parameter installation: Installation data to save on server.
     - throws: NSError if the operation fails.
     */
    public class func saveInstallation(_ installation: MMInstallation) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            MobileMessaging.saveInstallation(installation) { error in
                guard let error = error else {
                    continuation.resume()
                    return
                }
                continuation.resume(throwing: error)
            }
        }
    }

    /**
     Asynchronously erases currently persisted user data using async/await.

     A repeated call within 1 second after a successful one is not sent again and does not erase local data again: it completes right away without error. A repeated call made while the first one is still in progress waits for it: if that one succeeds, the repeated call is not sent; if it fails, the repeated call is sent and reports its own result.
     For more information and examples see: [Users and installations](https://github.com/infobip/mobile-messaging-sdk-ios/wiki/Users-and-installations)
     - returns: A tuple containing the depersonalization status and optional error.
     - throws: NSError if the operation fails.
     */
    public class func depersonalize() async throws -> MMSuccessPending {
        try await withCheckedThrowingContinuation { continuation in
            MobileMessaging.depersonalize { status, error in
                guard let error = error else {
                    continuation.resume(returning: status)
                    return
                }
                continuation.resume(throwing: error)
            }
        }
    }

    /**
     Asynchronously personalizes current installation with a person on the server using async/await.

     A repeated identical call within 1 second after an identical one succeeded is not sent again: it completes right away without error. A repeated call made while the identical one is still in progress waits for it: if that one succeeds, the repeated call is not sent and completes without error; if it fails, the repeated call is sent and reports its own result.
     For more information and examples see: [Users and installations](https://github.com/infobip/mobile-messaging-sdk-ios/wiki/Users-and-installations)
     - parameter identity: A combination of phones, emails and an external user id.
     - parameter userAttributes: Optional user data to be saved for the person.
     - parameter keepAsLead: Whether to keep the installation as a lead. Default is false.
     - parameter setDeviceAsPrimary: Whether to mark this installation as primary for the personalized user. Default is false.
     - throws: NSError if the operation fails.
     */
    public class func personalize(withUserIdentity identity: MMUserIdentity, userAttributes: MMUserAttributes?, keepAsLead: Bool = false, setDeviceAsPrimary: Bool = false) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            MobileMessaging.personalize(withUserIdentity: identity, userAttributes: userAttributes, keepAsLead: keepAsLead, setDeviceAsPrimary: setDeviceAsPrimary) { error in
                guard let error = error else {
                    continuation.resume()
                    return
                }
                continuation.resume(throwing: error)
            }
        }
    }

    /**
     Asynchronously personalizes current installation with a person on the server using async/await.

     A repeated identical call within 1 second after an identical one succeeded is not sent again: it completes right away without error. A repeated call made while the identical one is still in progress waits for it: if that one succeeds, the repeated call is not sent and completes without error; if it fails, the repeated call is sent and reports its own result.
     For more information and examples see: [Users and installations](https://github.com/infobip/mobile-messaging-sdk-ios/wiki/Users-and-installations)
     - parameter forceDepersonalize: Determines whether depersonalization should be performed first.
     - parameter keepAsLead: Whether to keep the installation as a lead. Default is false.
     - parameter setDeviceAsPrimary: Whether to mark this installation as primary for the personalized user. Default is false.
     - parameter userIdentity: A combination of phones, emails and an external user id.
     - parameter userAttributes: Optional user data to be saved for the person.
     - throws: NSError if the operation fails.
     */
    public class func personalize(forceDepersonalize: Bool, keepAsLead: Bool = false, setDeviceAsPrimary: Bool = false, userIdentity: MMUserIdentity, userAttributes: MMUserAttributes?) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            MobileMessaging.personalize(forceDepersonalize: forceDepersonalize, keepAsLead: keepAsLead, setDeviceAsPrimary: setDeviceAsPrimary, userIdentity: userIdentity, userAttributes: userAttributes) { error in
                guard let error = error else {
                    continuation.resume()
                    return
                }
                continuation.resume(throwing: error)
            }
        }
    }

    /**
     Asynchronously sets a current user's installation as primary using async/await.

     For more information and examples see: [Users and installations](https://github.com/infobip/mobile-messaging-sdk-ios/wiki/Users-and-installations)
     - parameter pushRegId: Push Registration Id of the installation to be updated.
     - parameter primary: New primary value.
     - returns: A list of installations.
     - throws: NSError if the operation fails.
     */
    public class func setInstallation(withPushRegistrationId pushRegId: String, asPrimary primary: Bool) async throws -> [MMInstallation]? {
        try await withCheckedThrowingContinuation { continuation in
            MobileMessaging.setInstallation(withPushRegistrationId: pushRegId, asPrimary: primary) { installations, error in
                guard let error = error else {
                    continuation.resume(returning: installations)
                    return
                }
                continuation.resume(throwing: error)
            }
        }
    }

    /**
     Asynchronously depersonalizes current user's installation using async/await.
     A repeated call for the same push registration within 1 second after an identical one succeeded is not sent again: it completes right away without error with the locally stored installations. A repeated call while the identical one is still in progress is sent and reports its own result.

     For more information and examples see: [Users and installations](https://github.com/infobip/mobile-messaging-sdk-ios/wiki/Users-and-installations)
     - parameter pushRegId: Push Registration Id of the installation to be depersonalized.
     - returns: A list of installations.
     - throws: NSError if the operation fails.
     */
    public class func depersonalizeInstallation(withPushRegistrationId pushRegId: String) async throws -> [MMInstallation]? {
        try await withCheckedThrowingContinuation { continuation in
            MobileMessaging.depersonalizeInstallation(withPushRegistrationId: pushRegId) { installations, error in
                guard let error = error else {
                    continuation.resume(returning: installations)
                    return
                }
                continuation.resume(throwing: error)
            }
        }
    }

    /**
     Asynchronously fetches all installations personalized with the current user using async/await.
     A repeated call within 1 second of an identical one (or of its successful completion) is not sent again: it completes right away without error with the locally stored data. A call that failed does not block a retry.

     For more information and examples see: [Users and installations](https://github.com/infobip/mobile-messaging-sdk-ios/wiki/Users-and-installations)
     - returns: A list of fetched installations.
     - throws: NSError if the operation fails.
     */
    public class func fetchInstallations() async throws -> [MMInstallation]? {
        try await withCheckedThrowingContinuation { continuation in
            MobileMessaging.fetchInstallations { installations, error in
                guard let error = error else {
                    continuation.resume(returning: installations)
                    return
                }
                continuation.resume(throwing: error)
            }
        }
    }

    /**
     Asynchronously sets seen status for messages using async/await.
     - parameter messageIds: Array of identifiers of messages that need to be marked as seen.
     */
    public class func setSeen(messageIds: [String]) async {
        await withCheckedContinuation { continuation in
            MobileMessaging.setSeen(messageIds: messageIds) {
                continuation.resume()
            }
        }
    }

    /**
     Asynchronously sends mobile originated messages to the server using async/await.
     - parameter messages: Array of MM_MOMessage objects to be sent.
     - returns: List of messages sent.
     - throws: NSError if the operation fails.
     */
    public class func sendMessages(_ messages: [MM_MOMessage]) async throws -> [MM_MOMessage]? {
        try await withCheckedThrowingContinuation { continuation in
            MobileMessaging.sendMessages(messages) { sentMessages, error in
                guard let error = error else {
                    continuation.resume(returning: sentMessages)
                    return
                }
                continuation.resume(throwing: error)
            }
        }
    }

    /**
     Asynchronously submits a custom event using async/await.
     - parameter customEvent: Custom event to be sent to the server.
     - throws: NSError if the operation fails.
     */
    public class func submitEvent(_ customEvent: MMCustomEvent) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            MobileMessaging.submitEvent(customEvent) { error in
                guard let error = error else {
                    continuation.resume()
                    return
                }
                continuation.resume(throwing: error)
            }
        }
    }

    /**
     Schedules a local user notification using async/await.
     - parameter message: The MM_MTMessage object containing notification content.
     */
    public class func scheduleUserNotification(with message: MM_MTMessage) async {
        await withCheckedContinuation { continuation in
            MobileMessaging.scheduleUserNotification(with: message) {
                continuation.resume()
            }
        }
    }
}
