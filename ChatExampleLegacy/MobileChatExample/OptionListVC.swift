// 
//  ChatExample/MobileChatExample/OptionListVC.swift
//  MobileChatExample
//
//  Copyright (c) 2016-2025 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

import Foundation
import UIKit
import MobileMessaging
import SwiftUI
import InAppChat
import MobileMessagingLogging
import WebRTCUI

class OptionListVC: UIViewController, MMInAppChatDelegate {
    
    @IBOutlet weak var optionsTableV: UITableView!
    @IBOutlet weak var optionsSegmentedC: UISegmentedControl!
    private weak var chatVC: MMChatViewController?
    private var isLightModeOn = true

    override func viewDidLoad() {
        super.viewDidLoad()
        MobileMessaging.inAppChat?.delegate = self
        MobileMessaging.messageHandlingDelegate = self
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        resetNavBarAppearance() // chat view controller may modify navigation appearance - we reset it to default
        MobileMessaging.inAppChat?.delegate = self // in case some other controller (ie JWT Authentication one) temporarily took control
    }

    private func resetNavBarAppearance() {
        navigationController?.navigationBar.tintColor = .white
        navigationController?.navigationBar.barTintColor = .white
        navigationController?.navigationBar.backgroundColor = .white
        let appearance = UINavigationBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = .white
        navigationController?.navigationBar.standardAppearance = appearance
        navigationController?.navigationBar.scrollEdgeAppearance = appearance
    }
    
    @IBAction func onSegmentedChanged(_ sender: Any) {
        optionsTableV.reloadData()
    }

    func showChatInNavigation() {
        let childChatVC = MMChatViewController.makeChildNavigationViewController()
        let demoBtn = UIBarButtonItem(title: "Change Theme", style: .plain, target: self, action: #selector(onChangeTheme))
        childChatVC.navigationItem.rightBarButtonItems = [demoBtn]
        navigationController?.pushViewController(childChatVC, animated: true)
        chatVC = childChatVC
    }
    
    func showChatModally() {
        let vc = MMChatViewController.makeModalViewController()
        navigationController?.present(vc, animated: true)

    }
    
    func presentRootNavigationVC() {
        let vc = MMChatViewController.makeRootNavigationViewController()
        vc.modalPresentationStyle = .fullScreen
        navigationController?.present(vc, animated: true)
    }

    func presentNavigationVCCustomTrans() {
        let vc = MMChatViewController.makeRootNavigationViewControllerWithCustomTransition()
        navigationController?.present(vc, animated: true)
    }
    
    func presentInTabBar() {
        let storyboard = UIStoryboard(name: "Main", bundle: Bundle.main)
        if let vc = storyboard.instantiateViewController(withIdentifier: "tabController") as? UITabBarController {
            vc.modalPresentationStyle = .fullScreen
            //navigationController?.present(vc, animated: true, completion: nil)
            navigationController?.pushViewController(vc, animated: true)
        }
    }
    
    func onShowSwiftUIChat() {
        let vc = UIHostingController(rootView: ExternalInputChatView())
        navigationController?.pushViewController(vc, animated: true)
    }

    func onShowSwiftUIDefaultChat() {
        let vc = UIHostingController(rootView: DefaultChatView())
        navigationController?.pushViewController(vc, animated: true)
    }
    
    func onExternalUIKitChat() {
        let vc = ExternalChatInputViewController()
        MMChatSettings.sharedInstance.shouldHandleKeyboardAppearance = false
        MMChatSettings.sharedInstance.shouldUseExternalChatInput = true
        navigationController?.pushViewController(vc, animated: true)
    }
    
    func showReplacedChatInNavigation() {
        let customInputView = CustomInputView(frame: CGRect(x: 0, y: view.frame.height-50,
                                                   width: view.frame.width, height: 50))
        let vc = MMChatViewController.makeCustomViewController(with: customInputView)
        customInputView.setupInputView()
        navigationController?.pushViewController(vc, animated: true)
    }
    
    func onSwiftUIChatWithCustomNavigation() {
        let vc = UIHostingController(rootView: ExternalInputChatViewWithCustomNavigation())
        navigationController?.present(vc, animated: true)
    }
    
    func onLivechatWidgetAPI()  {
        let vc = UIHostingController(rootView: LiveChatAPIView())
        navigationController?.present(vc, animated: true)
    }

    func onNativeSwiftUIChat() {
        let vc = MMChatViewController.makeChildNavigationViewController()
        navigationController?.pushViewController(vc, animated: true)
    }
    
    func presentAndSendContextualData() {
        // We first display the chat, and few seconds later (chat should be loaded and connected) we send
        // some contextual data. More data can be sent asynchronously while the chat is active.
        let vc = MMChatViewController.makeModalViewController()
        navigationController?.present(vc, animated: true, completion: nil)
        Task {
            try? await Task.sleep(nanoseconds: 5 * 1_000_000_000) // as example, we send metadata 5 seconds after chat is presented
            do {
                try await vc.sendContextualData("{ demoKey: 'InAppChat Metadata Value' }", multiThreadStrategy: .ALL_PLUS_NEW)
                MMLogInfo("Medatata was sent")
            } catch {
                MMLogError("Error sending metadata: \(error.localizedDescription)")
            }
        }
    }

    @objc private func onChangeTheme() {
        /*
        Themes are defined in web side, under your widget's setup => Themes => Advanced customisation.
        Please check widget documentation for more details: https://www.infobip.com/docs/live-chat/widget-customization
        In this example, we show how to change, in runtime, between two custom modes: dark and light.
         {
           "themes": {
             "default": {
               "lc-chat-message-agent-bubble-background-color": "#f7f7f7",
               "lc-chat-message-agent-bubble-text-color": "#000"
             },
             "dark": {
               "lc-chat-message-agent-bubble-background-color": "#000",
               "lc-chat-message-agent-bubble-text-color": "#f7f7f7"
             }
           }
         }
         */
        isLightModeOn = !isLightModeOn
        Task { @MainActor in
            do {
                try await chatVC?.setWidgetTheme(isLightModeOn ? "default" : "dark")
                print(">>>>Theme changed with: Success")
            } catch {
                print(">>>>Theme changed with: \(error.localizedDescription)")
            }
        }
    }

    func onDePersonalize() {
        Task {
            do {
                let result = try await MobileMessaging.depersonalize()
                print(">>>>Depersonalise result: \(result.rawValue)")
            } catch {
                print(">>>>Depersonalise error: \(error.localizedDescription)")
            }
        }
    }

    func onTapStopCalls() {
        MobileMessaging.webRTCService?.stopService({ result in
            print("Calls were stopped successfully \(result)")
        })
    }
    
    func onRestartCalls() {
        MobileMessaging.webRTCService?.configurationId = webrtcConfigurationId
        MobileMessaging.webRTCService?.identityMode = .inAppChat
        MobileMessaging.webRTCService?.start({ result in
            print("Calls process started successfully \(result)")
        })
    }
    
    func onCopyIdentityToClipboard() {
        var text = "No WebRTC identity available yet"
        UIPasteboard.general.string = ""
        if let identity = MobileMessaging.webRTCService?.identity {
            UIPasteboard.general.string = identity
            text = "Identity copied to clipboard"
        }
        MMPopOverBar.show(
            textColor: .white,
            backgroundColor: .black,
            icon: MMWebRTCSettings.sharedInstance.iconAlert,
            iconTint: .white,
            message: text,
            duration: 5,
            options: MMPopOverBar.Options(shouldConsiderSafeArea: true,
                                      isStretchable: true),
            presenterVC: self.navigationController ?? self.parent ?? self)
    }
    
    func showLanguageVC() {
        let storyboard = UIStoryboard(name: "Main", bundle: Bundle.main)
        if let vc = storyboard.instantiateViewController(withIdentifier: "setLanguage") as? LanguageTableVC {
            navigationController?.present(vc, animated: true, completion: nil)
        }
    }
    
    func showPersonalizationVC() {
        let storyboard = UIStoryboard(name: "Main", bundle: Bundle.main)
        if let vc = storyboard.instantiateViewController(withIdentifier: "personalization") as? PersonalizationVC {
            navigationController?.present(vc, animated: true, completion: nil)
        }
    }
    
    func showAuthenticationVC() {
        let storyboard = UIStoryboard(name: "Main", bundle: Bundle.main)
        if let vc = storyboard.instantiateViewController(withIdentifier: "authentication") as? AuthenticatedChatVC {
            navigationController?.present(vc, animated: true, completion: nil)
        }
    }
        
    func inAppChatIsEnabled(_ enabled: Bool) {
        enableButtons(enabled: enabled)
    }

    // To control the UI presentation of errors, this delegate method needs to be declared. Otherwise, a banner will be presented by default
//    func didReceiveException(_ exception: MMChatException) -> MMChatExceptionDisplayMode  {
//        print(exception.message ?? "Exception code \(exception.code)")
//        return .noDisplay // you can alternatively allow displaying the default banner with .displayDefaultAlert
//    }

    func attachmentSizeExceeded(_ maxSize: UInt) {
        MMLogDebug("Could not upload attachment as it exceeded the max size allowed \(maxSize)")
    }
    
    func enableButtons(enabled: Bool) {
        optionsTableV.isUserInteractionEnabled = enabled
        optionsTableV.alpha = enabled ? 1.0 : 0.3
    }
    
    func onSendContextualDataDidTap() {
        let alertController = UIAlertController(title: "Send contextual data", message: "", preferredStyle: UIAlertController.Style.alert)
        alertController.addTextField { (textField : UITextField!) -> Void in
            textField.placeholder = "Message"
        }
        let saveAction = UIAlertAction(title: "Send", style: UIAlertAction.Style.default, handler: { alert -> Void in
            guard let textField = alertController.textFields?.first else { return }
            guard let text = textField.text else { return }
            guard let json = try? JSONSerialization.data(withJSONObject: ["demoKey": text]),
                  let metadata = String(data: json, encoding: .utf8) else {
                MMLogError("Unable to build the contextual data payload")
                return
            }
            Task {
                await MobileMessaging.inAppChat?.sendContextualData(metadata, multiThreadStrategy: .ALL_PLUS_NEW)
                MMLogInfo("Metadata was sent")
            }
        })
        let cancelAction = UIAlertAction(title: "Cancel", style: UIAlertAction.Style.default, handler: {
            (action : UIAlertAction!) -> Void in })
        
        alertController.addAction(saveAction)
        alertController.addAction(cancelAction)
        
        self.present(alertController, animated: true)
    }

    private func handleUIKitChat(_ option: Int) {
        MMChatSettings.sharedInstance.shouldHandleKeyboardAppearance = true
        MMChatSettings.sharedInstance.shouldUseExternalChatInput = false
        BadgeCounterHandler.clearBadge()
        guard let suboption = ShowChatOptions(rawValue: option) else { return }
        setDefaultSettings()
        switch suboption {
        case .pushNavigationItem:
            showChatInNavigation()
        case .presentModal:
            showChatModally()
        case .presentRootNavVC:
            presentRootNavigationVC()
        case .presentRootNavVCCustomTansition:
            presentNavigationVCCustomTrans()
        case .showInTabBar:
            presentInTabBar()
        }
    }

    private func handleAdvancedChat(_ option: Int) {
        MMChatSettings.sharedInstance.shouldHandleKeyboardAppearance = true
        MMChatSettings.sharedInstance.shouldUseExternalChatInput = false
        guard let suboption = AdvancedChatOptions(rawValue: option) else { return }
        if suboption != .customisedChatInput {
            setDefaultSettings()
        } else {
            setCustomSettings()
        }
        switch suboption {
        case .setLanguage:
            showLanguageVC()
        case .customisedChatInput:
            showChatInNavigation()
        case .replacedChatInput:
            BadgeCounterHandler.clearBadge()
            showReplacedChatInNavigation()
        case .presentSendingContextualData:
            BadgeCounterHandler.clearBadge()
            presentAndSendContextualData()
        case .sendContextualData:
            onSendContextualDataDidTap()
        case .authenticatedChat:
            showAuthenticationVC()
        case .personalize:
            showPersonalizationVC()
        case .depersonalize:
            onDePersonalize()
        case .externalChatInputVC:
            BadgeCounterHandler.clearBadge()
            onExternalUIKitChat()
        case .widgetAPI:
            onLivechatWidgetAPI()
        }
    }
    
    private func handleSwiftUIOptions(_ option: Int) {
        BadgeCounterHandler.clearBadge()
        guard let suboption = SwiftUIChatOptions(rawValue: option) else { return }
        switch suboption {
        case .uikitOnSwiftUIChat:
            onShowSwiftUIDefaultChat()
        case .uikitOnSwiftUIChatWithExternalInput:
            onShowSwiftUIChat()
        case .uikitOnSwiftUIChatWithCustomNavigation:
            onSwiftUIChatWithCustomNavigation()
        case .nativeSwiftUIChat:
            onNativeSwiftUIChat()
        }
    }
    
    private func handleWebRTCUI(_ option: Int) {
        guard let suboption = WebRTCUIOptions(rawValue: option) else { return }
        switch suboption {
        case .restartCalls:
            onRestartCalls()
        case .stopCall:
            onTapStopCalls()
        case .copyIdentityToClipboard:
            onCopyIdentityToClipboard()
        }
    }
    
    func onChatURIInteracted(_ uri: URL) -> Bool {
        // This method would be use to decide if a link tapped is a webpage the user can see opened in the mobile browser, or is actually a deeplink the parent app must intercept. The decision to open in browser or not is defined by the returned boolean.
        print("onChatURIInteracted received: \(uri.absoluteString)")
        return uri.absoluteString.contains("https://")
    }
    
    private func setDefaultSettings() {
        MMChatSettings.settings = MMChatSettings()
        MMChatSettings.settings.advancedSettings = MMAdvancedChatSettings()
        MMChatSettings.settings.navBarItemsTintColor = .darkGray
        MMChatSettings.settings.navBarColor = .white
        MMChatSettings.settings.navBarTitleColor = .darkGray
    }
        
    private func setCustomSettings() {
        let advSettings = MMAdvancedChatSettings()
        advSettings.textContainerTopMargin                  = 8.0
        advSettings.textContainerBottomMargin               = 1.0
        advSettings.textContainerLeftPadding                = 10.0
        advSettings.textContainerRightPadding               = 20.0
        advSettings.textContainerTopPadding                 = 1.0
        advSettings.textContainerCornerRadius               = 8.0
        advSettings.textViewTopMargin                       = 2.0
        advSettings.placeholderHeight                       = 30.0
        advSettings.placeholderSideMargin                   = 42.0
        advSettings.placeholderTopMargin                    = 2.0
        advSettings.buttonHeight                            = 44.0
        advSettings.buttonTouchableOverlap                  = 6.0
        advSettings.buttonRightMargin                       = 1.0
        advSettings.buttonBottomMargin                      = 1.0
        advSettings.utilityButtonWidth                      = 40.0
        advSettings.utilityButtonHeight                     = 40.0
        advSettings.utilityButtonBottomMargin               = 2.0
        advSettings.initialHeight                           = 50.0
        advSettings.mainTextColor                           = .black
        advSettings.mainPlaceholderTextColor                = .orange
        advSettings.textInputBackgroundColor                = .white
        advSettings.typingIndicatorColor                    = .darkGray
        advSettings.sendButtonIcon                          = UIImage(named: "sendIcon")
        advSettings.attachmentButtonIcon                    = UIImage(named: "attachIcon")
        advSettings.isLineSeparatorHidden                   = true
        advSettings.mainFont                                = UIFont(name: "HelveticaNeue-Thin", size: 18.0)
        advSettings.charCounterFont                           = UIFont(name: "HelveticaNeue-Bold", size: 18.0)
        MMChatSettings.settings.advancedSettings = advSettings
        MMChatSettings.settings.title = "Overwriting title"
        MMChatSettings.settings.sendButtonTintColor = .white
        MMChatSettings.settings.sendButtonTintDisabledColor = .gray
        MMChatSettings.settings.attachmentButtonTintColor = .white
        MMChatSettings.settings.attachmentButtonTintDisabledColor = .gray
        MMChatSettings.settings.chatInputSeparatorLineColor = .blue
        MMChatSettings.settings.navBarItemsTintColor = .white
        MMChatSettings.settings.navBarColor = .orange
        MMChatSettings.settings.navBarTitleColor = .white
        MMChatSettings.settings.attachmentPreviewBarsColor = .brown
        MMChatSettings.settings.attachmentPreviewItemsColor = .white
        MMChatSettings.settings.backgroundColor = .orange
        MMChatSettings.settings.errorLabelTextColor = .white
        MMChatSettings.settings.errorLabelBackgroundColor = .red
        MMChatSettings.settings.networkErrorLabelTextColor = .white
        MMChatSettings.settings.networkErrorLabelBackgroundColor = .black
        MMChatSettings.settings.widgetTheme = "dark" // You need to have this theme defined in your widget's setup. See method 'onChangeTheme' for more info.
    }

// Uncomment if you want to handle call UI here.
//    func showCallUI(in callController: MMCallController) {
//        IBPIPKit.show(with: callController)
//    }
}

extension OptionListVC: UITableViewDelegate, UITableViewDataSource {
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        guard let option = MainOptions(rawValue: optionsSegmentedC.selectedSegmentIndex) else { return 0 }
        return option.caseCount
    }
    
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        guard let cell = tableView.dequeueReusableCell(withIdentifier: "optionCell") as? OptionCell else {
            return UITableViewCell()
        }
        let option = MainOptions(rawValue: optionsSegmentedC.selectedSegmentIndex)
        cell.titleLbl.text = option?.subOptionTitle(for: indexPath.row)
        return cell
    }
    
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        guard let option = MainOptions(rawValue: optionsSegmentedC.selectedSegmentIndex) else { return }
        switch option {
        case .uiKitChat:
            handleUIKitChat(indexPath.row)
        case .advancedChat:
            handleAdvancedChat(indexPath.row)
        case .webRTCUI:
            handleWebRTCUI(indexPath.row)
        case .swiftUIChat:
            handleSwiftUIOptions(indexPath.row)
        }
    }
}

class CustomInputView: UIView, MMChatComposer, UITextViewDelegate {
    weak var delegate: MMComposeBarDelegate?
    private static let elementSize = CGRect(x: 0, y: 0, width: 50, height: 50)
    let textView = UITextView(frame: CustomInputView.elementSize)
    public func setupInputView() {
        let stackView = UIStackView(frame: CGRect(x: 0, y: 0, width: self.frame.width, height: self.frame.height))
        stackView.autoresizingMask = [.flexibleTopMargin, .flexibleLeftMargin, .flexibleRightMargin, .flexibleBottomMargin]
        stackView.axis = .horizontal
        let sendPicBtn = UIButton(frame: CustomInputView.elementSize)
        sendPicBtn.setTitle("Send Picture", for: .normal)
        sendPicBtn.tintColor = .white
        sendPicBtn.addTarget(self, action: #selector(onSendPic), for: .touchUpInside)
        let sendTextBtn = UIButton(frame: CustomInputView.elementSize)
        sendTextBtn.setTitle("Send Text", for: .normal)
        sendTextBtn.tintColor = .white
        sendTextBtn.addTarget(self, action: #selector(onSendText), for: .touchUpInside)
        textView.delegate = self
        textView.backgroundColor = .white
        textView.text = "Hello world!"
        stackView.addArrangedSubview(sendPicBtn)
        stackView.addArrangedSubview(sendTextBtn)
        stackView.addArrangedSubview(textView)
        stackView.backgroundColor = .blue
        stackView.distribution = .fillEqually
        self.addSubview(stackView)
    }
    
    @objc func onSendPic() {
        guard let data = UIImage(named: "alphaLogo")?.pngData() else { return }
        Task {
            do {
                try await delegate?.send(MMLivechatBasicPayload(fileName: "alphaLogo", data: data))
                MMLogDebug(">> Picture message sent successfully")
            } catch {
                MMLogDebug(">> Picture message failed with error \(error.localizedDescription)")
            }
        }
    }

    @objc func onSendText() {
        Task { @MainActor in
            do {
                try await delegate?.send(textView.text.livechatBasicPayload)
                MMLogDebug(">> Text message sent successfully")
            } catch {
                MMLogDebug(">> Text message failed with error \(error.localizedDescription)")
            }
        }
    }

    func textViewDidChange(_ textView: UITextView) {
        Task { @MainActor in
            do {
                try await delegate?.textDidChange(textView.text)
                MMLogDebug(">> Text did change call sent successfully")
            } catch {
                MMLogDebug(">> Text did change call failed with error \(error.localizedDescription)")
            }
        }
    }
    
    override func becomeFirstResponder() -> Bool {
        return textView.becomeFirstResponder()
    }
    
    override var canBecomeFirstResponder: Bool {
        get {
            return textView.canBecomeFirstResponder
        }
    }
    
    override var isFirstResponder: Bool {
        get {
            return textView.isFirstResponder
        }
    }
}

class OptionCell: UITableViewCell {
    @IBOutlet weak var titleLbl: UILabel!
}

extension OptionListVC: MMMessageHandlingDelegate {
   // func inAppOpenLiveChatActionTapped(for message: MM_MTMessage) {
        // By implementing this delegate method, you can choose (in your app) where, how and with what input the chat view controller will be presented.
        // If you don't implement it, the SDK will try to present the chat with default input composer, in the top view controller of your app.
        //showReplacedChatInNavigation()
        // showChatInNavigation()
        // showChatModally()
        // presentRootNavigationVC()
        // onShowSwiftUIDefaultChat()
        // onShowSwiftUIChat()
   // }
    
    func inAppPresentingViewController(for message: MM_MTMessage) -> UIViewController? {
        return self
    }
}
