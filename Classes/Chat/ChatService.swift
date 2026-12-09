// 
//  ChatService.swift
//  MobileMessaging
//
//  Copyright (c) 2016-2025 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

import Foundation
import WebKit
import UIKit
import LiveChatUI

public extension MobileMessaging {

	/// You access the In-app Chat service APIs through this property.
    class var inAppChat: MMInAppChatService? {
		if MMInAppChatService.sharedInstance == nil {
			guard let defaultContext = MobileMessaging.sharedInstance else {
				return nil
			}
			MMInAppChatService.sharedInstance = MMInAppChatService(mmContext: defaultContext)
		}
		return MMInAppChatService.sharedInstance
	}

	/// Fabric method for Mobile Messaging session.
	/// Use this method to enable the In-app Chat service.
    func withInAppChat() -> MobileMessaging {
		if MMInAppChatService.sharedInstance == nil {
			if let defaultContext = MobileMessaging.sharedInstance
			{
				MMInAppChatService.sharedInstance = MMInAppChatService(mmContext: defaultContext)
			}
		}
		return self
	}

    /// Enables SDK presentation for inbound and open chat push taps. `.uikit` presents a view controller;
    /// `.swiftUI` uses `mmChatNotificationPresentation()` for new-design widgets on iOS 16 and later.
    /// Passing `nil` clears the saved mode; calling `withInAppChat()` leaves it unchanged.
    func withInAppChat(pushPresentationMode: InAppChatPushPresentationMode?) -> MobileMessaging {
        _ = withInAppChat()
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                MMInAppChatService.pushPresentationMode = pushPresentationMode
            }
        } else {
            DispatchQueue.main.sync {
                MMInAppChatService.pushPresentationMode = pushPresentationMode
            }
        }
        return self
    }

    enum InAppChatPushPresentationMode: Equatable {
        case uikit, swiftUI
    }
}

// MARK: MMInAppChat Service

public class MMInAppChatService: MobileMessagingService {
    private let q: DispatchQueue
    static var sharedInstance: MMInAppChatService?
    static let resourceBundle: Bundle = Bundle.module

    private let chatMessageCounterService: ChatMessageCounterService
    private let getWidgetQueue, getChatRegistrationQueue: MMOperationQueue
    private let widgetLock = NSLock()
    private let legacyWidgetRefreshLock = NSLock()
    private var isLegacyWidgetRefreshInFlight = false
    private var _chatWidget: ChatWidget?
    private var lastKnownUseNewDesign: Bool?
    var chatWidget: ChatWidget? {
        get { widgetLock.withLock { _chatWidget } }
        set {
            widgetLock.withLock {
                _chatWidget = newValue
                if let useNewDesign = newValue?.useNewDesign {
                    lastKnownUseNewDesign = useNewDesign
                }
            }
            notifyInstallationReceivers()
        }
    }
    var knownUseNewDesign: Bool? {
        // This variable avoids flickering in future openings on dark mode: we know new design exists, and prepare for it
        widgetLock.withLock { lastKnownUseNewDesign }
    }
    private(set) var isConfigurationSynced: Bool = false
    private var callsEnabled: Bool?
    var isUsingJWT = false
    var isUsingAPI = false
    @available(*, deprecated, message: "This variable is going to be deprecated in a future version. Please use MMInAppChatDelegate's method getJWT() instead")
    public var jwt: String?
    public var domain: String? // Do not edit unless you have an agreement with Infobip to define the auth domain. 
    internal var chatRegistrationId: String? {
        didSet {
            if let newRegId = chatRegistrationId {
                UserEventsManager.postChatRegistrationReceived(newRegId)
            }
        }
    }
    var isChatScreenVisible: Bool = false
    var contextualData: ContextualData?
    @MainActor static var pushPresentationMode: MobileMessaging.InAppChatPushPresentationMode?
    
    public lazy var api: MMInAppChatWidgetAPIProtocol = MMInAppChatWidgetAPI()
    @MainActor public private(set) var uiMode: LCUIChatTheme.ColorMode = .auto
    public static let uiModeDidChangeNotification = Notification.Name("com.mobile-messaging.chat.ui-mode.updated")

    // MARK: - SwiftUI presentation
    @MainActor static weak var notificationPresentationHost: MMChatNotificationPresentationHost?

    // The following refresh is a temporal measure while clients transition to new design: a max of once per day, an extra backend sync will check for the widget configuration if old design is still used (in case new design has been enabled)
    private static let legacyWidgetRefreshInterval: TimeInterval = 24 * 60 * 60 // once per day
    static let lastLegacyWidgetRefreshDateKey = "com.mobile-messaging.chat.last-legacy-widget-refresh-date"
    
    /// Updates the loaded widget and the native chat colors. A widget loaded later uses the stored mode.
    @MainActor
    public func setUIMode(_ mode: LCUIChatTheme.ColorMode) {
        uiMode = mode
        NotificationCenter.default.post(name: Self.uiModeDidChangeNotification, object: self)
    }

    /// Interface-style compatibility for clients that set an explicit appearance.
    /// Explicit styles update the chat UI mode; `.unspecified` restores automatic mode.
    @MainActor
    public var interfaceStyle: UIUserInterfaceStyle {
        get {
            switch uiMode {
            case .auto: return .unspecified
            case .light: return .light
            case .dark: return .dark
            }
        }
        set {
            switch newValue {
            case .light: setUIMode(.light)
            case .dark: setUIMode(.dark)
            case .unspecified: setUIMode(.auto)
            @unknown default: setUIMode(.auto)
            }
        }
    }

	init(mmContext: MobileMessaging) {
        self.q = DispatchQueue(label: "chat-service", qos: DispatchQoS.default, attributes: .concurrent, autoreleaseFrequency: DispatchQueue.AutoreleaseFrequency.inherit, target: nil)
        self.getWidgetQueue = MMOperationQueue.newSerialQueue(underlyingQueue: q, name: "getWidgetQueue")
        self.getChatRegistrationQueue = MMOperationQueue.newSerialQueue(underlyingQueue: q, name: "getChatRegistrationQueue")
        self.chatMessageCounterService = ChatMessageCounterService(mmContext: mmContext)
		super.init(mmContext: mmContext, uniqueIdentifier: "InAppChatService")
        self.chatMessageCounterService.chatService = self
	}
    
	///Method for clean up WKWebView's cache. Mobile Messaging SDK will call it in case of user depersonalization. You can call it additionaly in case your user logouts from In-app Chat.
	///`completion` will be called when cache clean up is finished.
	public func cleanCache(completion: (() -> Void)? = nil) {
		logDebug("cache cleanup")
        
        //removing saved attachments
        do {
            try FileManager.default.removeItem(at: URL.chatAttachmentDestinationFolderUrl(createIfNotExist: false))
        } catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileNoSuchFileError {
            logDebug("attachments folder does not exist, nothing to remove")
        } catch {
            logError("error while removing attachments folder: \(error)")
        }
        
		DispatchQueue.main.async {
            WKWebsiteDataStore.default().removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
                                                    modifiedSince: Date.init(timeIntervalSince1970: 0)) { [weak self] in
                guard let _self = self else {
                    completion?()
                    return
                }
                _self.update(withChatWidget: _self.chatWidget)
                completion?()
            }
            self.contextualData = nil
        }
    }
	
	///In-app Chat delegate, can be set to receive additional chat info.
	weak public var delegate: MMInAppChatDelegate? {
		didSet {
            DispatchQueue.main.async { [unowned self] in
                self.delegate?.inAppChatIsEnabled?(self.isConfigurationSynced)
            }
		}
	}
    
    ///Resets current unread chat push message counter to zero. MM SDK automatically resets the counter when MMChatViewController appears on screen.
    public func resetMessageCounter() {
        chatMessageCounterService.resetCounter()
    }
    
    ///Returns current unread chat push message counter.
    public var getMessageCounter: Int {
        return chatMessageCounterService.getCounter()
    }
	
    public override var systemData: [String: AnyHashable]? {
		return ["inappchat": true]
	}

    private weak var _webViewDelegate: ChatWebViewDelegate?

    var webViewDelegate: ChatWebViewDelegate? {
        get { _webViewDelegate }
        set {
            _webViewDelegate = newValue
            update(for: newValue)
        }
    }

    /// Hands the delegate role back to whoever held it before the current owner claimed it, without replaying `update(for:)` on it. 
    func restoreWebViewDelegate(_ delegate: ChatWebViewDelegate?) {
        _webViewDelegate = delegate
    }
    
    public var onRawMessageReceived: ((Any) -> Void)?

    public override func suspend() {
        NotificationCenter.default.removeObserver(self)
        getWidgetQueue.cancelAllOperations()
        getChatRegistrationQueue.cancelAllOperations()
        isConfigurationSynced = false
        notifyForChatAvailabilityChange()
        widgetLock.withLock { lastKnownUseNewDesign = nil }
        chatWidget = nil
        cleanCache()
        stopReachabilityListener()
        super.suspend()
    }
    
    public override func stopService(_ completion: @escaping (Bool) -> Void) {
        super.stopService(completion)
        MMInAppChatService.sharedInstance = nil
    }
	
    public override func mobileMessagingWillStart(_ completion: @escaping () -> Void) {
		start { _ in completion() }
	}
    
    public override func start(_ completion: @escaping (Bool) -> Void) {
        guard isRunning == false else {
            completion(isRunning)
            return
        }
        super.start(completion)
        startReachabilityListener()
        syncWithServer { _ in}
        // Personalisation changes LiveChat registration - we listen to it locally
        NotificationCenter.default.addObserver(self, selector: #selector(personalizedEventReceived), name: NSNotification.Name(rawValue: MMNotificationPersonalized), object: nil)
        // We also listen to request for chat registration Id propagation (ie, from WebRTCUI)
        NotificationCenter.default.addObserver(self, selector: #selector(chatRegistrationRequested), name: NSNotification.Name(rawValue: MMNotificationChatRegistrationRequested), object: nil)
    }
    	
    public override func depersonalizeService(_ mmContext: MobileMessaging, userInitiated: Bool, completion: @escaping () -> Void) {
        getWidgetQueue.cancelAllOperations()
        getChatRegistrationQueue.cancelAllOperations()
		cleanCache(completion: completion)
	}
	
    public override func handlesInAppNotification(forMessage message: MM_MTMessage?) -> Bool {
		logDebug("handlesInAppNotification: \(message?.isChatMessage ?? false)")
		return message?.isChatMessage ?? false
	}
	
    public override func showBannerNotificationIfNeeded(forMessage message: MM_MTMessage?, showBannerWithOptions: @escaping (UNNotificationPresentationOptions) -> Void) {
		logDebug("showBannerNotificationIfNeeded isChatMessage: \(message?.isChatMessage ?? false), isExpired: \(message?.isExpired ?? false),  isChatScreenVisible: \(isChatScreenVisible), enabled: \(MMInteractiveMessageAlertSettings.enabled)")
		guard let message = message, !message.isExpired, MMInteractiveMessageAlertSettings.enabled, !isChatScreenVisible else {
				showBannerWithOptions([])
				return
		}
		
		showBannerWithOptions(UNNotificationPresentationOptions.make(with:  MobileMessaging.sharedInstance?.userNotificationType ?? []))
	}
    
    public override func appWillEnterForeground(_ completion: @escaping () -> Void) {
        syncWithServer({_ in completion() })
    }
    
    func update(for subscriber: WidgetSubscriber?) {
        subscriber?.didReceive(chatErrors)
        update(withChatWidget: chatWidget, for: subscriber)
    }

    func syncWithServer(_ completion: @escaping (NSError?) -> Void) {
        if MobileMessaging.currentInstallation?.pushRegistrationId != nil {
            syncWithServerIfNeeded(completion)
        } else {
            NotificationCenter.default.addObserver(self, selector: #selector(notificationRegistrationUpdatedHandler), name: NSNotification.Name(rawValue: MMNotificationRegistrationUpdated), object: nil)
            completion(nil)
        }
    }
    
    func resetErrors() {
        chatErrors = MMChatRemoteError.none
    }
    
    func syncWithServerIfNeeded(_ completion: @escaping (NSError?) -> Void) {
        guard !chatErrors.contains(.noInternetConnectionError) else {
            completion(nil)
            return
        }

        if isConfigurationSynced {
            refreshLegacyWidgetIfNeeded(completion)
        } else {
            resetErrors()
            getChatWidget(completion)
            obtainChatRegistrations()
        }
    }

    private func refreshLegacyWidgetIfNeeded(_ completion: @escaping (NSError?) -> Void) {
        guard isRunning else {
            completion(nil)
            return
        }

        // Temporary behavior during the transition to the new redesign; to be removed in the upcoming months.
        let refreshWidgetWhenNoRedesign = legacyWidgetRefreshLock.withLock {
            let cachedWidget = chatWidget
            let lastRefreshDate = UserDefaults.standard.object(forKey: Self.lastLegacyWidgetRefreshDateKey) as? Date
            guard !isLegacyWidgetRefreshInFlight,
                  cachedWidget?.useNewDesign == false,
                  (lastRefreshDate?.addingTimeInterval(Self.legacyWidgetRefreshInterval) ?? .distantPast) <= MobileMessaging.date.now else {
                return false
            }
            isLegacyWidgetRefreshInFlight = true
            return true
        }

        guard refreshWidgetWhenNoRedesign else {
            completion(nil)
            return
        }

        getWidgetQueue.addOperation(GetChatWidgetOperation(mmContext: mmContext) { [weak self] error, widget in
            guard let _self = self else { return }
            if error == nil, let widget {
                _self.chatWidget = widget
                _self.updateChatWidgetSettings(with: widget)
                _self.recordLegacyWidgetRefreshDateIfNeeded(for: widget)
            }
            _self.legacyWidgetRefreshLock.withLock {
                _self.isLegacyWidgetRefreshInFlight = false
            }
            completion(error)
        })
    }
	
	private func getChatWidget(_ completion: ((NSError?) -> Void)? = nil) {
        guard isRunning else {
            completion?(nil)
            return
        }

        getWidgetQueue.addOperation(GetChatWidgetOperation(mmContext: mmContext) { [weak self] error, widget in
            guard let _self = self else {
                return
            }
            _self.chatWidget = widget
            _self.isConfigurationSynced = (error == nil)
            if error == nil { _self.recordLegacyWidgetRefreshDateIfNeeded(for: widget) }
            _self.notifyForChatAvailabilityChange()
            if !_self.isConfigurationSynced {
                var errors = _self.chatErrors // We first use a copy to overwrite the original (and call didSet) just once
                errors.insert(.configurationSyncError)
                errors.rawDescription = error?.localizedDescription
                _self.chatErrors = errors
            }
            _self.update(withChatWidget: _self.chatWidget)
            completion?(error)
		})
	}

    private func recordLegacyWidgetRefreshDateIfNeeded(for widget: ChatWidget?) {
        guard widget?.useNewDesign == false else { return }
        legacyWidgetRefreshLock.withLock {
            UserDefaults.standard.set(MobileMessaging.date.now, forKey: Self.lastLegacyWidgetRefreshDateKey)
        }
    }
	
    @MainActor private(set) var installationReceivers: [WidgetSubscriberWeak] = []
    
    func cleanEmptyReceiverWrappers() {
        Task { @MainActor in
            installationReceivers = installationReceivers.filter { $0.value != nil }
        }
    }
        
    private func update(withChatWidget: ChatWidget?, for subscriber: WidgetSubscriber? = nil) {
        guard let chatWidget = chatWidget else {
            // If widget is not ready, the subscriber is saved and it will be informed later
            if let loader = subscriber {
                Task { @MainActor in
                    installationReceivers.append(WidgetSubscriberWeak(loader))
                }
            }
            return
        }
        subscriber?.didLoad(chatWidget)
        obtainChatRegistrations()
        updateChatWidgetSettings(with: chatWidget)
        if let defaultUIMode = chatWidget.defaultUiMode.flatMap(LCUIChatTheme.ColorMode.init(rawValue:)) {
            Task { @MainActor [weak self] in
                guard let self, self.uiMode == .auto else { return }
                self.setUIMode(defaultUIMode)
            }
        }
	}

    private func updateChatWidgetSettings(with widget: ChatWidget) {
        MMChatSettings.sharedInstance.update(withChatWidget: widget)
    }
    
    @objc
    private func chatRegistrationRequested() {
        guard let chatRegistrationId else { return }
        UserEventsManager.postChatRegistrationReceived(chatRegistrationId)
    }

    @objc
    private func personalizedEventReceived() {
        if chatWidget == nil {
            // This could be the case where the operations were cancelled due to forceDepersonalization
            getChatWidget { _ in }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            // We give time to People to reflect the change
            self?.obtainChatRegistrations()
        }
    }

    internal func obtainChatRegistrations() {
        // Chat registrations are only needed for "calls enabled" widgets. Skip otherwise.
        guard let widgetId = chatWidget?.id, (chatWidget?.callsEnabled ?? true) else { return }
        getChatRegistrationQueue.addOperation(
            GetChatRegistrationsOperation(mmContext: mmContext) { [weak self] (error, ChatRegistrations) in
                if let error = error {
                    self?.logError("Error while requesting Chat registrations: \(error)")
                } else if let newRegistrationId = ChatRegistrations?[widgetId] {
                    DispatchQueue.main.async {
                        self?.chatRegistrationId = newRegistrationId
                    }
                }
        })
    }

    // MARK: Notifications handling
    
    func notifyInstallationReceivers() {
        guard let chatWidget = chatWidget else { return }
        Task { @MainActor in
            installationReceivers.forEach {
                $0.value?.didLoad(chatWidget)
            }
            installationReceivers.removeAll()
        }
    }
    
    @objc func notificationRegistrationUpdatedHandler() {
        self.syncWithServerIfNeeded { _ in}
        NotificationCenter.default.removeObserver(self, name: NSNotification.Name(rawValue: MMNotificationRegistrationUpdated), object: nil)
    }
    
    // MARK: Error handling
    internal var chatErrors: MMChatRemoteError = .none {
        didSet {
            webViewDelegate?.didReceive(chatErrors)
        }
    }
    private let networkReachabilityManager = MMNetworkReachabilityManager();
    
   func handleJSError(_ error: ErrorJSMessage) {
       var errors = chatErrors
       errors.insert(.jsError)
       errors.rawDescription = error.message
       errors.additionalInfo = error.additionalInfo
       chatErrors = errors
    }
    
    private func startReachabilityListener() {
        networkReachabilityManager.listener = { [weak self] status in
            guard let _self = self else {
                return
            }
            if status == .notReachable {
                _self.chatErrors.insert(.noInternetConnectionError)
            } else {
                if _self.chatErrors.contains(.noInternetConnectionError) {
                    _self.chatErrors.remove(.noInternetConnectionError)
                    _self.syncWithServer { [weak self] _ in
                        // When we reconnect, and JWT is used, we need to reload the widget with fresh JWT, as network reconnections trigger 'identify' method in widget
                        guard (self?.isUsingJWT ?? false) else { return }
                        self?.reloadChat()
                    }
                }
            }
        }
        networkReachabilityManager.startListening()
    }
    
    private func stopReachabilityListener() {
        networkReachabilityManager.stopListening()
    }
    
    public var isNetworkReachable: Bool {
        return networkReachabilityManager.isReachable
    }
    
    private func notifyForChatAvailabilityChange() {
        DispatchQueue.main.async { [unowned self] in
            UserEventsManager.postInAppChatAvailabilityUpdatedEvent(self.isConfigurationSynced)
            self.delegate?.inAppChatIsEnabled?(self.isConfigurationSynced)
        }
    }
    
    public override func handleAnyMessage(
        _ message: MM_MTMessage,
        completion: @escaping (MessageHandlingResult) -> Void
    ) {
        Task { @MainActor [weak self] in
            let tapIdentifier = message.appliedAction?.identifier
            let isTapped = tapIdentifier == MMNotificationAction.DefaultActionId ||
                           tapIdentifier == MMNotificationAction.PrimaryActionId
            let handlesInboundTap = message.isChatMessage &&
                (Self.pushPresentationMode != nil || MobileMessaging.messageHandlingDelegate?.inAppInboundLiveChatPushTapped != nil)
            guard isTapped && (message.isOpenLiveChat || handlesInboundTap) else { return }
            self?.handleOpenLiveChatAction(message, attempt: 0)
        }
        completion(.noData) // MMMessageHandler's dispatchgroup doesn't need to wait for chat actions and navigation, so we complete asap in all scenarios
    }
}

// MARK: - Async/Await Alternatives

extension MMInAppChatService {
    /**
     Asynchronously cleans up WKWebView's cache using async/await.
     Mobile Messaging SDK will call it in case of user depersonalization.
     You can call it additionally in case your user logs out from In-app Chat.
     */
    public func cleanCache() async {
        await withCheckedContinuation { continuation in
            self.cleanCache {
                continuation.resume()
            }
        }
    }
}
