// 
//  ChatViewController.swift
//  MobileMessaging
//
//  Copyright (c) 2016-2025 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

import WebKit
import SwiftUI
import LiveChatUI

///Key component to use for displaying In-app chat view.
///We support two ways to quickly embed it into your own application:
/// - via Interface Builder: set it as `Custom class` for your view controller object.
/// - programmatically: use one of the `make` methods provided.
open class MMChatViewController: MMMessageComposingViewController, @MainActor ChatWebViewDelegate, ChatSettingsApplicable, NamedLogger {

    ///Will make UINavigationController with ChatViewController as root
    public static func makeRootNavigationViewController(newDesignSettings: LCUIChatSettings = .mmDefault) -> MMChatNavigationVC {
        return MMChatNavigationVC.makeChatNavigationViewController(newDesignSettings: newDesignSettings)
    }

    //Will make ChatViewController, for usage in navigation
    public static func makeChildNavigationViewController(newDesignSettings: LCUIChatSettings = .mmDefault) -> MMChatViewController {
        let vc = MMChatViewController(type: .back)
        vc.newDesignSettings = newDesignSettings
        return vc
    }

    ///Will make UINavigationController with ChatViewController as root with custom transition
    public static func makeRootNavigationViewControllerWithCustomTransition(newDesignSettings: LCUIChatSettings = .mmDefault) -> MMChatNavigationVC {
        return MMChatNavigationVC.makeChatNavigationViewController(transitioningDelegate: ChatCustomTransitionDelegate(), newDesignSettings: newDesignSettings)
    }

    ///Will make UINavigationController with ChatViewController as root with custom MMChatComposer
    public static func makeRootNavigationViewController(with inputView: MMChatComposer, customTransitionDelegate: Bool = false, newDesignSettings: LCUIChatSettings = .mmDefault) -> MMChatNavigationVC {
        return MMChatNavigationVC.makeChatNavigationViewController(transitioningDelegate: customTransitionDelegate ? ChatCustomTransitionDelegate() : nil, inputView: inputView, newDesignSettings: newDesignSettings)
    }

    //Will make ChatViewController, for presenting modally
    public static func makeModalViewController(newDesignSettings: LCUIChatSettings = .mmDefault) -> MMChatViewController {
        let vc = MMChatViewController(type: .dismiss)
        vc.newDesignSettings = newDesignSettings
        return vc
    }

    //Will make ChatViewController with a custom composeBar view
    public static func makeCustomViewController(with inputView: MMChatComposer, newDesignSettings: LCUIChatSettings = .mmDefault) -> MMChatViewController {
        let vc = MMChatViewController()
        vc.composeBarView = inputView
        vc.newDesignSettings = newDesignSettings
        return vc
    }

    private lazy var webViewHandler = ChatWebViewHandler() // placeholder never to be retrieved as such: meant to be set in loadView's setupWebView

    var webView: ChatWebView! {
        return webViewHandler.webView
    }

    public private(set) var chatWidget: ChatWidget? {
        get { return webViewHandler.chatWidget }
        set { webViewHandler.chatWidget = newValue }
    }

    public var messagesViewFrame: CGRect {
        set {
            webView.frame = newValue
        }
        get {
            return webView.frame
        }
    }

    public var chatInputViewFrame: CGRect? {
        set {
            composeBarView?.frame = newValue ?? .zero
        }

        get {
            return composeBarView?.frame
        }
    }
    
    override var scrollView: UIScrollView! {
        return webView.scrollView
    }
    
    override var scrollViewContainer: UIView! {
        return webView
    }
        
    private var chatSetupErrorView = ChatSetupErrorView(frame: .zero)
    public private(set) var isChattingInMultithread: Bool = false
    var initialBackButtonIsHidden: Bool = true
    var initialLeftNavigationItem: UIBarButtonItem?
    var initialLargeDisplayMode: UINavigationItem.LargeTitleDisplayMode = .automatic
    private var firstTimeHandlingMultithread = true
    private var isMultithreadBackButtonInstalled = false
    private var hasAppeared = false

    ///Settings used for the new SwiftUI-based design, applied only when the widget's `useNewDesign` flag is enabled.
    ///Set it before presenting the controller (or use one of the `make` methods above). Assigning it later still
    ///updates the live theme, texts, constraints, and navigation bar while the new design is active.
    public var newDesignSettings: LCUIChatSettings = .mmDefault {
        didSet {
            guard let newDesignCoordinator else { return }
            newDesignCoordinator.apply(newDesignSettings)
        }
    }
    private var newDesignHostingController: UIViewController?
    private(set) var newDesignCoordinator: ChatSwiftUICoordinator?
    private var isUsingNewDesign: Bool { newDesignHostingController != nil }
    /// `true` for a `MMChatComposer` given through the `make...(with:)` methods or `MMChatView.chatComposer`, and for
    /// an external input (`shouldUseExternalChatInput`). `ComposeBar` is internal, so only the SDK default can be one.
    private var usesIntegratorSuppliedInput: Bool {
        MMChatSettings.sharedInstance.shouldUseExternalChatInput || (composeBarView != nil && !(composeBarView is ComposeBar))
    }
    private var resolvedWebViewHandler: ChatWebViewHandler {
        isUsingNewDesign ? (newDesignCoordinator?.webViewHandler ?? webViewHandler) : webViewHandler
    }

    open override func loadView() {
        super.loadView()
        setupWebView()
        setupErrorView()
    }

    open override func viewDidLoad() {
        super.viewDidLoad()
        self.composeBarView?.isHidden = true
        MobileMessaging.inAppChat?.webViewDelegate = self
        didEnableControls(false)
        registerToChatSettingsChanges()
        setBackgroundSettings()
        NotificationCenter.default.addObserver(self, selector: #selector(appBecomeActive), name: UIApplication.willEnterForegroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(appBecomeInactive), name: UIApplication.didEnterBackgroundNotification, object: nil)
        MobileMessaging.inAppChat?.validateSetup()
        if #available(iOS 16, *) {
            activateNewDesignIfNeeded()
        }
    }

    open override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if isUsingNewDesign {
            applyNewDesignNavigationBarAppearance()
        }
    }

    @available(iOS 16, *)
    private func activateNewDesignIfNeeded() {
        guard !isUsingNewDesign, MobileMessaging.inAppChat?.knownUseNewDesign == true else { return }
        // The new design brings its own composer, so an integration that explicitly chose its input keeps the legacy design instead of silently losing it (or getting a second one)
        guard !usesIntegratorSuppliedInput else {
            logInfo("New design flag ignored: a custom composer or an external chat input is in use")
            return
        }

        // The legacy web view never loads a widget under the new design (`didLoad` returns early), so it is
        // taken out of the hierarchy rather than just hidden. It is deliberately NOT `reset()`: that clears
        // the shared `WKWebsiteDataStore`, which the coordinator's web view relies on for the chat session.
        webView.stopLoading()
        webView.isHidden = true
        webView.removeFromSuperview()
        chatSetupErrorView.isHidden = true
        chatSetupErrorView.removeFromSuperview()
        composeBarView?.isHidden = true

        let coordinator = ChatSwiftUICoordinator(initialSettings: newDesignSettings)
        newDesignCoordinator = coordinator
        coordinator.onThemeChanged = { [weak self] in self?.applyNewDesignNavigationBarAppearance() }
        coordinator.onNavigationStateChanged = { [weak self] in self?.updateNewDesignMultithreadBackButton() }
        let rootView = MMChatSwiftUIView(
            settings: newDesignSettings,
            embedsNavigationStack: false,
            onLeaveScreen: { [weak self] in self?.onInterceptedBackTap() },
            showsOwnBackButton: false,
            makeCoordinator: { coordinator })
        let hostingController = UIHostingController(rootView: rootView)
        hostingController.view.backgroundColor = ChatSwiftUICoordinator.backingColor(for: ChatSwiftUICoordinator.resolvedUIMode())
        addChild(hostingController)
        hostingController.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(hostingController.view)
        NSLayoutConstraint.activate([
            hostingController.view.topAnchor.constraint(equalTo: view.topAnchor),
            hostingController.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            hostingController.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            hostingController.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        hostingController.didMove(toParent: self)
        newDesignHostingController = hostingController
        // Activation can happen after `viewWillAppear`, when the widget config arrives late
        applyNewDesignNavigationBarAppearance()
        updateNewDesignMultithreadBackButton()
    }

    private func applyNewDesignNavigationBarAppearance() {
        guard isUsingNewDesign, let coordinator = newDesignCoordinator else { return }
        let appearance = UINavigationBarAppearance()
        if #available(iOS 26, *), newDesignSettings.theme.layout.prefersLiquidGlass {
            extendedLayoutIncludesOpaqueBars = true
            edgesForExtendedLayout = .all
            view.backgroundColor = .clear
            appearance.configureWithDefaultBackground()
        } else {
            guard MMChatSettings.sharedInstance.shouldSetNavBarAppearance else { return }
            appearance.configureWithOpaqueBackground()
            appearance.backgroundColor = coordinator.webView.backgroundColor
        }
        appearance.titleTextAttributes = [.foregroundColor: UIColor(coordinator.navigationTitleColor)]
        appearance.largeTitleTextAttributes = appearance.titleTextAttributes
        navigationItem.standardAppearance = appearance
        navigationItem.compactAppearance = appearance
        navigationItem.scrollEdgeAppearance = appearance
    }

    deinit {
        MMPopOverBar.hide() // cleanup of the queued popups 
    }

    private func setBackgroundSettings() {
        let bckgColor = settings?.backgroundColor ?? .white
        webView.backgroundColor = bckgColor
        webView.isOpaque = false
        webView.scrollView.backgroundColor = MMChatSettings.sharedInstance.chatInputSeparatorLineColor ?? bckgColor
        view.backgroundColor = bckgColor
    }

    open override func viewWillDisappear(_ animated: Bool) {
        if isUsingNewDesign {
            newDesignCoordinator?.flushDraft()
        } else {
            draftPostponer.postponeBlock(delay: 0) { [weak self] in
                let text = (self?.composeBarView as? ComposeBar)?.text
                self?.send((text ?? "").livechatDraftPayload, completion: { _ in })
            }
        }
        super.viewWillDisappear(animated)
    }
    
    open override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        hasAppeared = true
        MobileMessaging.inAppChat?.isChatScreenVisible = true
        MobileMessaging.inAppChat?.resetMessageCounter()
        if isUsingNewDesign {
            updateNewDesignMultithreadBackButton()
        } else if chatWidget?.multiThread ?? false {
           handleMultithreadBackButton(appearing: true)
        }
    }
    
    open override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        hasAppeared = false
        MobileMessaging.inAppChat?.isChatScreenVisible = false
    }

    private func updateNewDesignMultithreadBackButton() {
        guard let coordinator = newDesignCoordinator else { return }
        isChattingInMultithread = coordinator.isChattingInMultithread // IMPORTANT: we get the coordinator value BEFORE hasAppeared, due to how Flutter and React Native embedded chat views read the property without adding the controller as a child
        guard isUsingNewDesign, hasAppeared, coordinator.isMultithreadWidget else { return }
        if !isMultithreadBackButtonInstalled {
            handleMultithreadBackButton(appearing: true)
        } else {
            hideLeftButton(!isChattingInMultithread && (navigationItem.backBarButtonItem == nil || initialBackButtonIsHidden))
        }
    }
    
    private lazy var chatAttachmentPicker: ChatAttachmentPicker = ChatAttachmentPicker(
        delegate: self, allowedContentTypes: self.chatWidget?.attachments.allowedExtensions ?? [])

    private func handleMultithreadBackButton(appearing: Bool) {
        if appearing {
            isMultithreadBackButtonInstalled = true
            if firstTimeHandlingMultithread {
                initialLeftNavigationItem = self.navigationItem.leftBarButtonItem
                initialBackButtonIsHidden = self.navigationItem.hidesBackButton
                initialLargeDisplayMode = self.navigationItem.largeTitleDisplayMode
                firstTimeHandlingMultithread = false
            }
            self.navigationItem.hidesBackButton = true
            let customButton = settings?.multithreadBackButton
            let backButton = UIBarButtonItem(image: customButton?.image ?? UIImage(mm_chat_named: "backButton"),
                                             style: customButton?.style ?? UIBarButtonItem.Style.plain,
                                             target: customButton?.target ?? self,
                                             action: customButton?.action ?? #selector(onInterceptedBackTap))
            backButton.accessibilityLabel = customButton?.accessibilityLabel ?? ChatLocalization.localizedString(forKey: "mm_button_back")
            self.navigationItem.leftBarButtonItem = backButton
            hideLeftButton(!isChattingInMultithread && (self.navigationItem.backBarButtonItem == nil || initialBackButtonIsHidden))
        } else {
            isMultithreadBackButtonInstalled = false
            hideLeftButton(true) // this works as a reset for the custom left button we did create
            self.navigationItem.leftBarButtonItem = initialLeftNavigationItem
            self.navigationItem.hidesBackButton = initialBackButtonIsHidden
         }
    }

    private func hideLeftButton(_ hidden: Bool) {
        if #available(iOS 16.0, *) {
            navigationItem.leftBarButtonItem?.isHidden = hidden
            if navigationController?.navigationBar.prefersLargeTitles ?? false {
                navigationItem.largeTitleDisplayMode = hidden ? initialLargeDisplayMode : .never
                navigationController?.navigationBar.sizeToFit()
            }
        } // else not possible on older version - nothing changed
    }

    private var isLeftButtonHidden: Bool {
        if #available(iOS 16.0, *) {
            return navigationItem.leftBarButtonItem?.isHidden ?? false
        } else {
            return false // on prior OS we cannot hide left button on multithread (ie when chat is its own rootVC). Important to note that we are not replacing the navigationItem.backButtonItem here, but the leftBarButtonItem, to have full control over it
        }
    }

    //ChatSettingsApplicable
    func applySettings() {
        guard let settings = settings else {
            return
        }

        title = settings.title

        guard !isUsingNewDesign else {
            return
        }

        setNavBarBranding(settings)

        if let composerBar = composeBarView as? ComposeBar {
            if let sendButtonTintColor = settings.sendButtonTintColor {
                composerBar.sendButtonTintColor = sendButtonTintColor
            }
            if let sendButtonTintDisabledColor = settings.sendButtonTintDisabledColor {
                composerBar.sendButtonTintDisabledColor = sendButtonTintDisabledColor
            }
            if let attachmentButtonTintColor = settings.attachmentButtonTintColor {
                composerBar.utilityButtonTintColor = attachmentButtonTintColor
            }
            if let attachmentButtonTintDisabledColor = settings.attachmentButtonTintDisabledColor {
                composerBar.utilityButtonTintDisabledColor = attachmentButtonTintDisabledColor
            }
        }
        
        brandComposer()
        setBackgroundSettings()
    }

    private func setNavBarBranding(_ settings: MMChatSettings) {
        guard MMChatSettings.sharedInstance.shouldSetNavBarAppearance else { return }
        let appearance = UINavigationBarAppearance()
        appearance.configureWithOpaqueBackground()

        if let navBarColor = settings.navBarColor {
            appearance.backgroundColor = navBarColor
        }

        if let navBarTitleColor = settings.navBarTitleColor {
            appearance.titleTextAttributes = [NSAttributedString.Key.foregroundColor: navBarTitleColor]
        }
        navigationController?.navigationBar.standardAppearance = appearance
        navigationController?.navigationBar.scrollEdgeAppearance = appearance

        if let navBarColor = settings.navBarColor {
            navigationController?.navigationBar.barTintColor = navBarColor
        }

        if let navBarItemsTintColor = settings.navBarItemsTintColor {
            navigationController?.navigationBar.tintColor = navBarItemsTintColor
        }
    }
              
    @objc private func onInterceptedBackTap() {
        // When multithread is in use, the user experience and the actual navigation follow different logic.
        // When going from thread list to a thread, the navigation happens in the webView. In order to handle the expected
        // action of going "back", we interpret the chat webview state and decide if we actuall pop from navigation
        // or we invoke a method in the chat widget to go back to the thread list.
        let isMultiThreadWidget: Bool
        if isUsingNewDesign {
            guard newDesignCoordinator?.handleBackAction() ?? true else { return } // coordinator navigated internally to the threads list
            isMultiThreadWidget = newDesignCoordinator?.isMultithreadWidget ?? false
        } else {
            guard !isChattingInMultithread else {
                showThreadsList()
                return
            }
            isMultiThreadWidget = chatWidget?.multiThread ?? false
        }

        if isMultiThreadWidget {
           handleMultithreadBackButton(appearing: false) // actual back action. We do not trigger this in viewDidDisappear because we could recognise wrong a pushing of new VC instead of a popping of current (remember, we are intercepting the back action with a left button replacement)
        }

        if presentingViewController != nil {
            dismiss(animated: true) // viewController is a modal
        } else {
            navigationController?.popViewController(animated: true) // regular presentation
        }
    }
    
    public func stopConnection() {
        resolvedWebViewHandler.stopConnection()
    }

    public func restartConnection() {
        resolvedWebViewHandler.restartConnection()
    }
    
    // ChatWebViewDelegate
    func didLoad(_ widget: ChatWidget) {
        chatWidget = widget
        if #available(iOS 16, *) {
            activateNewDesignIfNeeded()
        }
        guard !isUsingNewDesign else { return }
        webViewHandler.ensureWidgetLoaded { [weak self] error in
            self?.isComposeBarVisible = self?.composeBarVisibility(for: self?.webViewHandler.currentViewState ?? .unknown) ?? false
            (self?.composeBarView as? ComposeBar)?.isAttachmentUploadEnabled = widget.attachments.isEnabled
            self?.webViewHandler.triggerPendingActions(with: error)
        }
    }
    
    public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        webView.addViewChangedListener(completion: { [weak self] error in
            if let error = error {
                self?.logError(error.description)
            }
            return
        })
    }
    
    public func setLanguage(_ language: MMLanguage, completion: @escaping (_ error: NSError?) -> Void) {
        resolvedWebViewHandler.setLanguage(language, completion: { [weak self] error in
            if error == nil {
                Task { @MainActor in self?.newDesignCoordinator?.refreshLocalizedTexts() } // the native composer and pickers are not part of the widget
            }
            completion(error as? NSError)
        })
    }

    public func setWidgetTheme(_ themeName: String, completion: @escaping (_ error: NSError?) -> Void) {
        resolvedWebViewHandler.setWidgetTheme(themeName, completion: { error in completion(error as? NSError) })
    }

    func didEnableControls(_ enabled: Bool) {
        webView.isUserInteractionEnabled = enabled
        webView.isLoaded = enabled
        if enabled {
            MMInAppChatService.sharedInstance?.obtainChatRegistrations()
        }
        if let composeBar = composeBarView as? ComposeBar {
            composeBar.isEnabled = enabled
        }
        if enabled {
            MobileMessaging.inAppChat?.resetMessageCounter()
        }
    }

    override var isComposeBarVisible: Bool {
        didSet {
            if oldValue != isComposeBarVisible {
                DispatchQueue.mmEnsureMain {
                    self.setComposeBarVisibility(isVisible: self.isComposeBarVisible)
                }
            } else if !isComposeBarVisible && !(composeBarView?.isHidden ?? true) {
                // In some cases (ie the first time a multithread widget is loaded), we want to hide the
                // composer without animation.
                DispatchQueue.mmEnsureMain {
                    self.composeBarView?.isHidden = true
                }
            }
        }
    }
    
    func didShowComposeBar(_ visible: Bool) {
        guard !(chatWidget?.multiThread ?? false) else { return }
        isComposeBarVisible = visible
    }

    
    func setComposeBarVisibility(isVisible: Bool) {
        guard !MMChatSettings.sharedInstance.shouldUseExternalChatInput else {
            composeBarView?.isHidden = !isVisible
            return
        }
        if isVisible {
            DispatchQueue.mmEnsureMain {
                self.composeBarView?.isHidden = false
            }
        }
        UIView.animate(
            withDuration: 0.3,
            delay: .zero,
            options: UIView.AnimationOptions.curveEaseIn,
            animations: { [weak self] () -> Void in
                if let composeBarView = self?.composeBarView, let webView = self?.webView {
                    webView.frame = CGRect(
                        x: webView.frame.x,
                        y: webView.frame.y,
                        width: webView.frame.width,
                        height: webView.frame.height + (isVisible ? -composeBarView.bounds.height : composeBarView.bounds.height))
                    composeBarView.frame = CGRect(
                        x: composeBarView.frame.x,
                        y: webView.frame.y + webView.frame.height,
                        width: composeBarView.frame.width,
                        height: composeBarView.frame.height)
                }
            },
            completion: { [weak self] (Bool) -> Void in
                if !isVisible, let composeBarView = self?.composeBarView {
                    composeBarView.isHidden = true
                    composeBarView.resignFirstResponder()
                }
            }
        )
    }

    override func updateViewsFor(safeAreaInsets: UIEdgeInsets, safeAreaLayoutGuide: UILayoutGuide) {
        guard MMChatSettings.sharedInstance.shouldSetNavBarAppearance else { return }
        super.updateViewsFor(safeAreaInsets: safeAreaInsets, safeAreaLayoutGuide: safeAreaLayoutGuide)
    }

    override func setupComposerBar() {
        guard !MMChatSettings.sharedInstance.shouldUseExternalChatInput else { return }
        super.setupComposerBar()
    }

    override func keyboardWillShow(_ duration: TimeInterval, curve: UIView.AnimationCurve, options: UIView.AnimationOptions, height: CGFloat) {
        guard MMChatSettings.sharedInstance.shouldHandleKeyboardAppearance, let composeBarView = composeBarView else { return }
        if composeBarView.isFirstResponder {
            super.keyboardWillShow(duration, curve: curve, options: options,
                                   height: height + (isComposeBarVisible ? composeBarView.bounds.height : 0)
            )
        }
    }
    
    override func keyboardWillHide(_ duration: TimeInterval, curve: UIView.AnimationCurve, options: UIView.AnimationOptions, height: CGFloat) {
        guard MMChatSettings.sharedInstance.shouldHandleKeyboardAppearance, let composeBarView = composeBarView  else { return }
        super.keyboardWillHide(duration, curve: curve, options: options,
                               height: (isComposeBarVisible ? composeBarView.bounds.height : 0) + self.safeAreaInsets.bottom
        )
    }
    
    private func displayThrown(_ error: MMChatThrowable) {
        let errorDisplayMode = MMInAppChatService.sharedInstance?.delegate?.didReceiveException?(error.exception) ?? .displayDefaultAlert
        switch errorDisplayMode {
        case .displayDefaultAlert:
            displayChatErrorBanner(for: error)
        default:
            break
        }
    }
    
    func didReceive(_ errors: MMChatRemoteError) {
        Task { @MainActor in
            if errors == .none {
                guard MMInAppChatService.sharedInstance?.isNetworkReachable ?? false else {
                    displayThrown(MMChatRemoteError.noInternetConnectionError)
                    return
                }
                chatSetupErrorView.setVisible(false, animated: true)
                MMPopOverBar.hide()
                if !(webView.isLoaded) {
                    webView.reload()
                }
            } else {
                displayThrown(errors)
            }

        }
    }
    
    @MainActor
    func didDetectWrongSetup(_ error: MMChatLocalError) {
        let title = settings?.fullScreenErrorTitleText ?? MMLoc.somethingWentWrong
        let subtitle = settings?.fullScreenErrorSubtitleText ?? String(
            format: ChatLocalization.localizedString(forKey: "mm_error_try_again_or_contact_support"), "\(error.exception.code)")
        chatSetupErrorView.configure(title: title, subtitle: subtitle)
        chatSetupErrorView.setVisible(true, animated: true)
        webViewHandler.triggerPendingActions(with: error.foundationError)
        logError(error.technicalMessage)
    }
    
    func didOpenPreview(forAttachment attachment: ChatWebAttachment) {
        // UIKit would silently ignore the presentation in any of these cases, so it is skipped explicitly and logged instead
        guard viewIfLoaded?.window != nil,
              presentedViewController == nil,
              !isBeingDismissed else {
            logWarn("attachment preview skipped: the chat cannot present it right now")
            return
        }
        present(AttachmentPreviewController.makeRootInNavigationController(forAttachment: attachment), animated: true)
    }

    // Private
    private func setupWebView() {
        let webView = ChatWebView(frame: view.bounds)
        webView.navigationDelegate = self
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(webView)
        self.webViewHandler = ChatWebViewHandler(webView: webView)
    }
    
    private func displayChatErrorBanner(for error: MMChatThrowable? = nil) {
        var textColor = settings?.errorLabelTextColor ?? MMChatBEPO.colorTextPrimary
        var backgroundColor = settings?.errorLabelBackgroundColor ?? MMChatBEPO.colorBackgroundModerate
        var icontTint = MMChatBEPO.colorTextPrimary
        var duration = 10.0
        if error?.exception.code == MMChatErrorCodes.noInternet {
            textColor = settings?.networkErrorLabelTextColor ?? MMChatBEPO.colorTextContrast
            backgroundColor = settings?.networkErrorLabelBackgroundColor ?? MMChatBEPO.colorBackgroundDanger
            icontTint = textColor
            duration = 9999 // dismissed only when network returns
        }
        icontTint = settings?.errorBannerIconTint ?? icontTint

        
        let icon = (settings?.errorBannerIcon ?? UIImage(mm_chat_named: "mmChatAlertBannerIcon") ?? UIImage()).withRenderingMode(.alwaysTemplate)
        
        MMPopOverBar.show(
            textColor: textColor,
            backgroundColor: backgroundColor,
            icon: icon,
            iconTint: icontTint,
            message: error?.localizedDescription ?? MMLoc.somethingWentWrong,
            duration: duration,
            options: MMPopOverBar.Options(shouldConsiderSafeArea: false, isStretchable: true),
            completion: nil,
            presenterVC: self)
    }
    
    private func setupErrorView() {
        chatSetupErrorView.translatesAutoresizingMaskIntoConstraints = false
        chatSetupErrorView.setupView()
        view.insertSubview(chatSetupErrorView, aboveSubview: webView)

        NSLayoutConstraint.activate([
            chatSetupErrorView.topAnchor.constraint(equalTo: view.topAnchor),
            chatSetupErrorView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            chatSetupErrorView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            chatSetupErrorView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }
    
    @objc private func appBecomeActive() {
        restartConnection()
    }
    
    @objc private func appBecomeInactive() {
        stopConnection()
    }
    /// Method for sending metadata to conversations backend. It can be called any time, many times, but once the chat has started and is presented.
    /// The format of the metadata must be that of Javascript objects and values (for guidance, it must be a string accepted by JSON.stringify()
    /// The multiThreadStrategy is entirely optional and we recommented to leave as default ACTIVE.
    /// `ACTIVE` metadata is sent to the active conversation only. `ALL` to all non-closed conversations of the widget.
    /// `ALL_PLUS_NEW` to all non-closed conversations, plus any conversation created afterwards.
    @objc public func sendContextualData(_ metadata: String, multiThreadStrategy: MMChatMultiThreadStrategy = .ACTIVE,
                                         completion: @escaping (_ error: NSError?) -> Void) {
        resolvedWebViewHandler.sendContextualData(metadata, multiThreadStrategy: multiThreadStrategy, completion: { error in completion(error as? NSError) })
    }
    
    private func composeBarVisibility(for state: MMChatWebViewState) -> Bool {
        guard chatWidget?.multiThread ?? false else {
            return true
        }
        return state == .loadingThread || state == .thread || state == .singleThreadMode
    }

    public func didChangeView(_ state: MMChatWebViewState) {
        if let viewString = state.viewString {
            UserEventsManager.postInAppChatViewChangedEvent(viewString)
        }

        isComposeBarVisible = composeBarVisibility(for: state)
        if !(chatWidget?.multiThread ?? false) {
            isChattingInMultithread = false
        } else {
            isChattingInMultithread = state == .loadingThread || state == .thread || state == .closedThread
        }

        if chatWidget?.multiThread ?? false {
            hideLeftButton(!isChattingInMultithread && (self.navigationItem.backBarButtonItem == nil || initialBackButtonIsHidden))
        }

        webViewHandler.updateViewState(
            state,
            isValid: { _ in state != .loading && state != .unknown },
            addingMessageListener: { MobileMessaging.inAppChat?.onRawMessageReceived != nil })

        MMInAppChatService.sharedInstance?.delegate?.chatDidChange?(to: state)
    }

    // MARK: MMComposeBarDelegate delegate
    @available(*, deprecated, message: "Method 'send' needs to be used instead. This method will be removed in a future release")
    public override func sendText(_ text: String, completion: @escaping (_ error: NSError?) -> Void) {
        webViewHandler.send(text.livechatBasicPayload, completion: { error in completion(error as? NSError) })
    }
    // Sends a draft message to be shown in a chat-to-peer chat.
    @available(*, deprecated, message: "Method 'send' needs to be used instead. This method will be removed in a future release")
    public override func sendDraft(_ message: String?, completion: @escaping (NSError?) -> Void) {
        webViewHandler.send((message ?? "").livechatDraftPayload, completion: { error in completion(error as? NSError) })
    }

    @available(*, deprecated, message: "Method 'send' needs to be used instead. This method will be removed in a future release")
    public override func sendAttachment(_ fileName: String? = nil, data: Data, completion: @escaping (_ error: NSError?) -> Void) {
        let payload = MMLivechatBasicPayload(fileName: fileName, data: data)
        webViewHandler.send(payload, completion: { error in completion(error as? NSError) })
    }

    public override func send(_ payload: MMLivechatPayload, completion: @escaping (_ error: NSError?) -> Void) {
        resolvedWebViewHandler.send(payload, completion: { error in completion(error as? NSError) })
    }

    public override func textDidChange(_ text: String?, completion: @escaping (_ error: NSError?) -> Void) {
        draftPostponer.postponeBlock(delay: userInputDebounceTimeMs) { [weak self] in
            self?.send((text ?? "").livechatDraftPayload, completion: { _ in })
        }
        completion(nil) // textDidChange completion and sending draft result are intentionally (and contextually) separated
    }
    
    public override func attachmentButtonTapped() {
        chatAttachmentPicker.present(
            presentationController: self,
            sourceView: (composeBarView as? ComposeBar)?.utilityButton)
    }
    
    public override func composeBarWillChangeFrom(_ startFrame: CGRect, to endFrame: CGRect,
                                         duration: TimeInterval, animationCurve: UIView.AnimationCurve) {
        let heightDelta = startFrame.height - endFrame.height
        scrollViewContainer?.frame.height += heightDelta;
    }
    
    public override func composeBarDidChangeFrom(_ startFrame: CGRect, to endFrame: CGRect) {}

    ///If your chat widget allows a list of multiple threads, this method will return whether the back action must pop your view or be ignored (so only
    ///the internal chat navigation handles the "back" action)
    public func onCustomBackPressed() -> Bool {
        if isUsingNewDesign {
            return newDesignCoordinator?.handleBackAction() ?? true
        }
        if isChattingInMultithread {
            showThreadsList()
            return false
        } else {
            return true
        }
    }
    
    func sendContextualData(_ contextualData: ContextualData) async throws {
        try await self.sendContextualData(contextualData.metadata, multiThreadStrategy: contextualData.multiThreadStrategy)
    }

}

extension MMChatViewController: ChatAttachmentPickerDelegate {
    func didSelect(filename: String?, data: Data) {
        let payload = MMLivechatBasicPayload(fileName: filename, data: data)
        self.send(payload, completion: { _ in })
    }
    
    func permissionNotGranted(permissionKeys: [String]?) {
        guard let permissionKeys = permissionKeys else {
            return
        }
        var accessDescription: String? = nil
        for key in permissionKeys {
            if let permissionDescription = Bundle.main.object(forInfoDictionaryKey: key) as? String {
                accessDescription = accessDescription != nil ? "\(accessDescription!)\n\(permissionDescription)" : permissionDescription
            }
        }
        let alert = UIAlertController.mmInit(
            title: accessDescription ?? "Required permissions not granted",
            message: ChatLocalization.localizedString(forKey: "mm_permissions_alert_message"),
            preferredStyle: .alert,
            sourceView: self.view)
        alert.view.tintColor = MMChatSettings.getMainTextColor()
        alert.addAction(UIAlertAction(title: MMLocalization.localizedString(forKey: "mm_button_cancel", defaultString: "Cancel"), style: .cancel, handler: nil))
        if let settingsUrl = NSURL(string: UIApplication.openSettingsURLString, relativeTo: nil) as URL?,
           UIApplication.shared.canOpenURL(settingsUrl) {
            alert.addAction(UIAlertAction(title: ChatLocalization.localizedString(forKey: "mm_button_settings"), style: .default, handler: { (action) in
                UIApplication.shared.open(settingsUrl, options: [:], completionHandler: nil)
            }))
        }
        self.present(alert, animated: true, completion: nil)
        
    }
    
    func validateAttachmentSize(size: Int) -> Bool {
        return size <= maxUploadAttachmentSize
    }

    func validateTextLength(size: Int) -> Bool {
        return size <= ChatAttachmentUtils.DefaultMaxTextLength
    }

    @objc
    internal func attachmentSizeExceeded() {
        guard let externalSizeExceededHandling = MMInAppChatService.sharedInstance?.delegate?.attachmentSizeExceeded else {
            let title = ChatLocalization.localizedString(forKey: "mm_attachment_upload_failed_alert_title")
            let message = ChatLocalization.localizedString(forKey: "mm_attachment_upload_failed_alert_message")
            logError("\(title). \(message) (\(maxUploadAttachmentSize.mbSize))")
            showAlert(title, message: message)
            return
        }
        externalSizeExceededHandling(maxUploadAttachmentSize)
    }

    private var maxUploadAttachmentSize: UInt {
        return chatWidget?.attachments.maxSize ?? ChatAttachmentUtils.DefaultMaxAttachmentSize
    }
}

extension MMChatViewController: ChatWebViewNavigationPolicy {

    public func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        await decideChatNavigationPolicy(for: navigationAction)
    }
}

extension MMChatViewController: MMLiveChatThreadsActions {
    public func showThreadsList(completion: @escaping ((any Error)?) -> Void) {
        resolvedWebViewHandler.showThreadsList(completion: completion)
    }

    public func getThreads(completion: @escaping (Swift.Result<[MMLiveChatThread], any Error>) -> Void) {
        resolvedWebViewHandler.getThreads(completion: completion)
    }

    public func openThread(with id: String, completion: @escaping (Swift.Result<MMLiveChatThread, any Error>) -> Void) {
        resolvedWebViewHandler.openThread(with: id, completion: completion)
    }

    public func getActiveThread(completion: @escaping (Swift.Result<MMLiveChatThread?, any Error>) -> Void) {
        resolvedWebViewHandler.getActiveThread(completion: completion)
    }

    public func showThreadsList() {
        let handleError: (Error?) -> Void = { [weak self] error in
            if let error = error {
                self?.logError(error.localizedDescription)
            }
        }
        resolvedWebViewHandler.showThreadsList(completion: handleError)
    }
}

extension MMChatViewController: MMChatBasicWebViewActions, MMChatInternalWebViewActions {
    public func send(_ payload: any MMLivechatPayload, completion: @escaping ((any Error)?) -> Void) {
        resolvedWebViewHandler.send(payload, completion: completion)
    }

    public func createThread(_ payload: MMLivechatPayload, completion: @escaping (MMLiveChatThread?, (any Error)?) -> Void) {
        resolvedWebViewHandler.createThread(payload, completion: completion)
    }

    func openNewThread(completion: @escaping ((any Error)?) -> Void) {
        resolvedWebViewHandler.openNewThread(completion: completion)
    }

    func reset() {
        resolvedWebViewHandler.reset()
    }
}

// MARK: - Async/Await Alternatives

extension MMChatViewController {

    public func setLanguage(_ language: MMLanguage) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            self.setLanguage(language) { error in
                if let error = error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }

    public func setWidgetTheme(_ themeName: String) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            self.setWidgetTheme(themeName) { error in
                if let error = error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }
    
    public func send(_ payload: MMLivechatPayload) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            self.send(payload) { error in
                if let error = error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }

    public func textDidChange(_ text: String?) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            self.textDidChange(text) { error in
                if let error = error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }

    public func sendContextualData(_ metadata: String, multiThreadStrategy: MMChatMultiThreadStrategy = .ACTIVE) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            self.sendContextualData(metadata, multiThreadStrategy: multiThreadStrategy) { error in
                if let error = error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }

    public func showThreadsList() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            self.showThreadsList { error in
                if let error = error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }

    public func getThreads() async throws -> [MMLiveChatThread] {
        try await withCheckedThrowingContinuation { continuation in
            self.getThreads { result in
                continuation.resume(with: result)
            }
        }
    }

    public func openThread(with id: String) async throws -> MMLiveChatThread {
        try await withCheckedThrowingContinuation { continuation in
            self.openThread(with: id) { result in
                continuation.resume(with: result)
            }
        }
    }

    public func getActiveThread() async throws -> MMLiveChatThread? {
        try await withCheckedThrowingContinuation { continuation in
            self.getActiveThread { result in
                continuation.resume(with: result)
            }
        }
    }

    public func createThread(_ payload: MMLivechatPayload) async throws -> MMLiveChatThread {
        try await withCheckedThrowingContinuation { continuation in
            self.createThread(payload) { thread, error in
                if let error = error {
                    continuation.resume(throwing: error)
                } else if let thread = thread {
                    continuation.resume(returning: thread)
                } else {
                    continuation.resume(throwing: MMChatLocalError.apiRequestFailure(.createThread, "Element not found", nil).foundationError)
                }
            }
        }
    }
}
