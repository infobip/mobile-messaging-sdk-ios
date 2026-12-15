//
//  Example/Tests/MobileMessagingTests/ChatTests.swift
//  MobileMessagingExample
//
//  Copyright (c) 2016-2026 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

import XCTest
import WebKit
import SwiftUI
import UIKit
import LiveChatUI
@testable import MobileMessaging
@testable import InAppChat

// MARK: - Settings Tests

class ChatSettingsTests: MMTestCase {
    let attachments = ChatWidgetAttachmentSettings(maxSize: 10000, isEnabled: true, allowedExtensions: ["pdf"])

	func testAppearanceNotificationFromBackgroundUpdateIsDeliveredOnMainThread() {
		let settings = MMChatSettings()
		let delivered = expectation(description: "Appearance notification delivered on main thread")
		let token = NotificationCenter.default.addObserver(
			forName: NSNotification.Name(rawValue: "com.mobile-messaging.chat.settings.updated"),
			object: settings,
			queue: nil
		) { _ in
			XCTAssertTrue(Thread.isMainThread)
			delivered.fulfill()
		}
		defer { NotificationCenter.default.removeObserver(token) }

		DispatchQueue.global(qos: .userInitiated).async {
			settings.title = "Support Chat"
		}
		wait(for: [delivered], timeout: 2)
	}

	func testUpdateWithChatWidget_NilTitle_AppliesWidgetTitle() {
		let settings = MMChatSettings()
		settings.title = nil

		let widget = ChatWidget(
			id: "test",
			title: "Support Chat",
			primaryColor: nil,
			primaryTextColor: nil,
			backgroundColor: nil,
			multiThread: false,
			callsEnabled: false,
			themeNames: [],
			attachments: attachments,
			useNewDesign: false,
			lightPrimaryColor: nil,
			darkPrimaryColor: nil,
			defaultUiMode: nil
		)

		settings.update(withChatWidget: widget)

		XCTAssertEqual(settings.title, "Support Chat")
	}

	func testUpdateWithChatWidget_ExistingTitle_PreservesTitle() {
		let settings = MMChatSettings()
		settings.title = "My Custom Title"

		let widget = ChatWidget(
			id: "test",
			title: "Support Chat",
			primaryColor: nil,
			primaryTextColor: nil,
			backgroundColor: nil,
			multiThread: false,
			callsEnabled: false,
			themeNames: [],
			attachments: attachments,
			useNewDesign: false,
			lightPrimaryColor: nil,
			darkPrimaryColor: nil,
			defaultUiMode: nil
		)

		settings.update(withChatWidget: widget)

		XCTAssertEqual(settings.title, "My Custom Title")
	}

	func testUpdateWithChatWidget_PrimaryColorNilSettings_AppliesWidgetColor() {
		let settings = MMChatSettings()
		settings.sendButtonTintColor = nil
		settings.navBarColor = nil

		let widget = ChatWidget(
			id: "test",
			title: nil,
			primaryColor: "#FF5733",
			primaryTextColor: nil,
			backgroundColor: nil,
			multiThread: false,
			callsEnabled: false,
			themeNames: [],
			attachments: attachments,
			useNewDesign: false,
			lightPrimaryColor: nil,
			darkPrimaryColor: nil,
			defaultUiMode: nil
		)

		settings.update(withChatWidget: widget)

		let expectedColor = UIColor(hexString: "#FF5733")
		XCTAssertEqual(settings.sendButtonTintColor, expectedColor)
		XCTAssertEqual(settings.navBarColor, expectedColor)
	}

	func testUpdateWithChatWidget_ExistingSendButtonColor_PreservesColor() {
		let settings = MMChatSettings()
		settings.sendButtonTintColor = UIColor.blue
		settings.navBarColor = nil

		let widget = ChatWidget(
			id: "test",
			title: nil,
			primaryColor: "#FF5733",
			primaryTextColor: nil,
			backgroundColor: nil,
			multiThread: false,
			callsEnabled: false,
			themeNames: [],
			attachments: attachments,
			useNewDesign: false,
			lightPrimaryColor: nil,
			darkPrimaryColor: nil,
			defaultUiMode: nil
		)

		settings.update(withChatWidget: widget)

		XCTAssertEqual(settings.sendButtonTintColor, UIColor.blue)
		XCTAssertEqual(settings.navBarColor, UIColor(hexString: "#FF5733"))
	}

	func testUpdateWithChatWidget_BackgroundColorNilSettings_AppliesWidgetBackgroundColor() {
		let settings = MMChatSettings()
		settings.backgroundColor = nil

		let widget = ChatWidget(
			id: "test",
			title: nil,
			primaryColor: nil,
			primaryTextColor: nil,
			backgroundColor: "#FFFFFF",
			multiThread: false,
			callsEnabled: false,
			themeNames: [],
			attachments: attachments,
			useNewDesign: false,
			lightPrimaryColor: nil,
			darkPrimaryColor: nil,
			defaultUiMode: nil
		)

		settings.update(withChatWidget: widget)

		XCTAssertEqual(settings.backgroundColor, UIColor(hexString: "#FFFFFF"))
	}

	func testUpdateWithChatWidget_AllNilWidgetProperties_NoChanges() {
		let settings = MMChatSettings()
		settings.title = "Existing Title"
		settings.navBarColor = UIColor.red

		let widget = ChatWidget(
			id: "test",
			title: nil,
			primaryColor: nil,
			primaryTextColor: nil,
			backgroundColor: nil,
			multiThread: false,
			callsEnabled: false,
			themeNames: [],
			attachments: attachments,
			useNewDesign: false,
			lightPrimaryColor: nil,
			darkPrimaryColor: nil,
			defaultUiMode: nil
		)

		settings.update(withChatWidget: widget)

		XCTAssertEqual(settings.title, "Existing Title")
		XCTAssertEqual(settings.navBarColor, UIColor.red)
	}

	func testUpdateWithChatWidget_PrimaryTextColor_AppliesNavBarTitleColor() {
		let settings = MMChatSettings()
		settings.navBarTitleColor = nil

		let widget = ChatWidget(
			id: "test",
			title: nil,
			primaryColor: nil,
			primaryTextColor: "#333333",
			backgroundColor: nil,
			multiThread: false,
			callsEnabled: false,
			themeNames: [],
			attachments: attachments,
			useNewDesign: false,
			lightPrimaryColor: nil,
			darkPrimaryColor: nil,
			defaultUiMode: nil
		)

		settings.update(withChatWidget: widget)

		XCTAssertEqual(settings.navBarTitleColor, UIColor(hexString: "#333333"))
	}
}

// MARK: - Chat back swipe tests

@MainActor
final class ChatBackSwipeTests: MMTestCase {
    func testAttachesOneRecognizerAndDetachesIt() throws {
        let swipe = MMChatBackSwipe()
        let view = UIView()
        swipe.attach(to: view)
        swipe.attach(to: view)

        let recognizers = view.gestureRecognizers ?? []
        XCTAssertEqual(recognizers.count, 1)
        let edgeSwipe = try XCTUnwrap(recognizers.first as? UIScreenEdgePanGestureRecognizer)
        XCTAssertEqual(edgeSwipe.edges, .left)

        swipe.attach(to: nil)
        XCTAssertNil(edgeSwipe.view)
    }

    func testBackRequiresCompletedInwardDragOrFlickInBothLayoutDirections() {
        for layoutDirection: LayoutDirection in [.leftToRight, .rightToLeft] {
            let swipe = MMChatBackSwipe()
            swipe.setLayoutDirection(layoutDirection)
            let inward: CGFloat = layoutDirection == .rightToLeft ? -1 : 1
            var backCount = 0
            swipe.onBack = { backCount += 1 }

            func swipeBy(_ distance: CGFloat, velocity: CGFloat = 0, state: UIGestureRecognizer.State = .ended) {
                swipe.handleSwipe(state: state, translationX: distance * inward, velocityX: velocity * inward, width: 300)
            }

            for state: UIGestureRecognizer.State in [.began, .changed, .cancelled, .failed] {
                swipeBy(110, state: state)
            }
            swipeBy(10, velocity: 600) // Too little travel even at high speed.
            swipeBy(99) // A slow drag under one-third of the width.
            swipeBy(110, velocity: -150) // A long drag released toward the edge.
            swipeBy(-110, velocity: -600) // Movement in the wrong direction.
            XCTAssertEqual(backCount, 0, "\(layoutDirection)")

            swipeBy(100)
            swipeBy(30, velocity: 600)
            XCTAssertEqual(backCount, 2, "\(layoutDirection)")
        }
    }

    func testNativePopHasPriorityUnlessTheChatHandlesBack() throws {
        let chat = UIViewController()
        let navigation = UINavigationController()
        navigation.viewControllers = [UIViewController(), chat]
        navigation.loadViewIfNeeded()
        let nativePop = try XCTUnwrap(navigation.interactivePopGestureRecognizer)
        let delegate = nativePop.delegate
        let swipe = MMChatBackSwipe()
        swipe.attach(to: chat.view)
        let edgeSwipe = try XCTUnwrap(chat.view.gestureRecognizers?.first)

        XCTAssertTrue(swipe.gestureRecognizer(edgeSwipe, shouldRequireFailureOf: nativePop))
        XCTAssertFalse(swipe.gestureRecognizer(edgeSwipe, shouldBeRequiredToFailBy: nativePop))
        swipe.takesPrecedenceOverNativePop = { true }
        XCTAssertFalse(swipe.gestureRecognizer(edgeSwipe, shouldRequireFailureOf: nativePop))
        XCTAssertTrue(swipe.gestureRecognizer(edgeSwipe, shouldBeRequiredToFailBy: nativePop))
        XCTAssertTrue(nativePop.delegate === delegate)
    }

    func testSwipeDoesNotCommitIfBackBecomesUnavailable() {
        let swipe = MMChatBackSwipe()
        var isEnabled = true
        var didGoBack = false
        swipe.canBegin = { isEnabled }
        swipe.onBack = { didGoBack = true }

        XCTAssertTrue(swipe.gestureRecognizerShouldBegin(UIScreenEdgePanGestureRecognizer()))
        isEnabled = false
        swipe.handleSwipe(state: .ended, translationX: 100, velocityX: 0, width: 300)

        XCTAssertFalse(didGoBack)
    }

    @available(iOS 16, *)
    func testSwiftUIHostUsesLeadingEdgeFromEnvironment() {
        for layoutDirection: LayoutDirection in [.leftToRight, .rightToLeft] {
            let view = Color.clear.background {
                MMChatBackSwipeHost(isEnabled: { true }, takesPrecedenceOverNativePop: { false }, onBack: {})
            }
            .environment(\.layoutDirection, layoutDirection)
            let expectedEdge: UIRectEdge = layoutDirection == .rightToLeft ? .right : .left
            XCTAssertEqual(hostedSwipeEdges(for: view), [expectedEdge])
        }
    }

    @available(iOS 16, *)
    func testSwiftUIChatCanOptOutOfBackSwipe() {
        XCTAssertEqual(hostedSwipeEdges(for: MMChatSwiftUIView()).count, 1)
        XCTAssertTrue(hostedSwipeEdges(for: MMChatSwiftUIView().backSwipeEnabled(false)).isEmpty)
    }

    private func hostedSwipeEdges<Content: View>(for content: Content) -> [UIRectEdge] {
        let host = UIHostingController(rootView: content)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 640))
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()

        return (host.view.gestureRecognizers ?? []).compactMap { ($0 as? UIScreenEdgePanGestureRecognizer)?.edges }
    }
}

// MARK: - New design navigation bar tests

@MainActor
class ChatViewControllerNewDesignNavigationBarTests: MMTestCase {
    private func makeMultithreadWidget() -> ChatWidget {
        ChatWidget(
            id: "multithread-new-design-widget",
            title: "Support",
            primaryColor: nil,
            primaryTextColor: nil,
            backgroundColor: nil,
            multiThread: true,
            callsEnabled: false,
            themeNames: nil,
            attachments: ChatWidgetAttachmentSettings(maxSize: 0, isEnabled: false, allowedExtensions: []),
            useNewDesign: true,
            lightPrimaryColor: nil,
            darkPrimaryColor: nil,
            defaultUiMode: nil)
    }

    @available(iOS 16, *)
    func testLateMultithreadConfigurationUpdatesEmbeddedBackButton() throws {
        MMTestCase.startWithCorrectApplicationCode()
        _ = mobileMessagingInstance.withInAppChat()
        let service = try XCTUnwrap(MobileMessaging.inAppChat)
        let widget = makeMultithreadWidget()
        service.chatWidget = widget
        service.chatWidget = nil // keep the known design, but deliver the widget configuration after appearance
        addTeardownBlock { @MainActor in service.chatWidget = nil }

        let controller = MMChatViewController.makeChildNavigationViewController()
        let navigationController = UINavigationController(rootViewController: controller)
        navigationController.loadViewIfNeeded()
        controller.loadViewIfNeeded()
        let coordinator = try XCTUnwrap(controller.newDesignCoordinator)
        controller.navigationItem.hidesBackButton = true
        controller.viewDidAppear(false)
        XCTAssertNil(controller.navigationItem.leftBarButtonItem)

        coordinator.didLoad(widget)
        XCTAssertNotNil(controller.navigationItem.leftBarButtonItem)
        XCTAssertTrue(controller.navigationItem.leftBarButtonItem?.isHidden == true)

        coordinator.didChangeView(.thread)
        XCTAssertTrue(controller.isChattingInMultithread)
        XCTAssertTrue(controller.navigationItem.leftBarButtonItem?.isHidden == false)

        coordinator.didChangeView(.threadList)
        XCTAssertFalse(controller.isChattingInMultithread)
        XCTAssertTrue(controller.navigationItem.leftBarButtonItem?.isHidden == true)
    }

    @available(iOS 16, *)
    func testEmbeddedControllerUpdatesMultithreadStateBeforeAppearance() throws {
        let messaging = try XCTUnwrap(MMTestCase.stubbedMMInstanceWithApplicationCode(MMTestConstants.kTestCorrectApplicationCode))
        _ = messaging.withInAppChat()
        let service = try XCTUnwrap(MobileMessaging.inAppChat)
        let widget = makeMultithreadWidget()
        service.chatWidget = widget
        service.chatWidget = nil
        addTeardownBlock { @MainActor in service.chatWidget = nil }

        let controller = MMChatViewController.makeChildNavigationViewController()
        controller.loadViewIfNeeded()
        let coordinator = try XCTUnwrap(controller.newDesignCoordinator)

        coordinator.didLoad(widget)
        XCTAssertFalse(controller.isChattingInMultithread)

        coordinator.didChangeView(.thread)
        XCTAssertTrue(controller.isChattingInMultithread)
        XCTAssertNil(controller.navigationItem.leftBarButtonItem)

        coordinator.didChangeView(.threadList)
        XCTAssertFalse(controller.isChattingInMultithread)
    }

    func testNavigationBarUsesResolvedThemeInsteadOfWidgetBranding() throws {
        MMTestCase.startWithCorrectApplicationCode()
        _ = mobileMessagingInstance.withInAppChat()
        let service = try XCTUnwrap(MobileMessaging.inAppChat)
        let originalMode = service.uiMode
        let originalSettings = MMChatSettings.settings
        addTeardownBlock { @MainActor in
            service.setUIMode(originalMode)
            service.chatWidget = nil
            MMChatSettings.settings = originalSettings
        }

        let widget = ChatWidget(
            id: "new-design-widget",
            title: "Support",
            primaryColor: "#FF0000",
            primaryTextColor: "#0000FF",
            backgroundColor: "#00FF00",
            multiThread: false,
            callsEnabled: false,
            themeNames: nil,
            attachments: ChatWidgetAttachmentSettings(maxSize: 0, isEnabled: false, allowedExtensions: []),
            useNewDesign: true,
            lightPrimaryColor: nil,
            darkPrimaryColor: nil,
            defaultUiMode: nil)
        let settings = MMChatSettings()
        MMChatSettings.settings = settings
        settings.update(withChatWidget: widget)
        service.setUIMode(.dark)
        service.chatWidget = widget

        let injectedLightColor = Color(UIColor(hexString: "#123456"))
        let injectedDarkColor = Color(UIColor(hexString: "#ABCDEF"))
        let navigationController = MMChatViewController.makeRootNavigationViewController(
            newDesignSettings: LCUIChatSettings(theme: LCUIChatTheme(
                lightPrimaryColor: injectedLightColor,
                darkPrimaryColor: injectedDarkColor,
                layout: .init(prefersLiquidGlass: false))))
        navigationController.loadViewIfNeeded()
        let chatViewController = try XCTUnwrap(navigationController.viewControllers.first as? MMChatViewController)
        chatViewController.loadViewIfNeeded()

        func assertAppearance(background: UIColor, title: UIColor, file: StaticString = #filePath, line: UInt = #line) throws {
            let appearance = try XCTUnwrap(chatViewController.navigationItem.standardAppearance, file: file, line: line)
            XCTAssertEqual(appearance.backgroundColor, background, file: file, line: line)
            XCTAssertEqual(appearance.titleTextAttributes[.foregroundColor] as? UIColor, title, file: file, line: line)
        }

        try assertAppearance(background: ChatSwiftUICoordinator.backingColor(for: .dark), title: UIColor(LCUIChatTheme.Colors.dark.secondary))
        service.setUIMode(.light)
        try assertAppearance(background: ChatSwiftUICoordinator.backingColor(for: .light), title: UIColor(LCUIChatTheme.Colors.light.secondary))

        if #available(iOS 26, *) {
            let liquidNavigationController = MMChatViewController.makeRootNavigationViewController()
            liquidNavigationController.loadViewIfNeeded()
            let liquidChatViewController = try XCTUnwrap(liquidNavigationController.viewControllers.first as? MMChatViewController)
            liquidChatViewController.loadViewIfNeeded()
            let defaultAppearance = UINavigationBarAppearance()
            defaultAppearance.configureWithDefaultBackground()

            func assertLiquidAppearance(title: UIColor, file: StaticString = #filePath, line: UInt = #line) throws {
                let appearance = try XCTUnwrap(liquidChatViewController.navigationItem.standardAppearance, file: file, line: line)
                XCTAssertEqual(appearance.backgroundColor, defaultAppearance.backgroundColor, file: file, line: line)
                XCTAssertEqual(appearance.titleTextAttributes[.foregroundColor] as? UIColor, title, file: file, line: line)
            }

            try assertLiquidAppearance(title: UIColor(LCUIChatTheme.Colors.light.secondary))
            service.setUIMode(.dark)
            try assertLiquidAppearance(title: UIColor(LCUIChatTheme.Colors.dark.secondary))
        }
    }
}

// MARK: - Attachment Utils Tests

class ChatAttachmentUtilsTests: MMTestCase {

	func testIsCameraNeeded_OnlyVideoExtensions_ReturnsTrue() {
		let allowedTypes = ["mp4", "mov", "avi"]

		let result = ChatAttachmentUtils.isCameraNeeded(for: allowedTypes)

		XCTAssertTrue(result)
	}

	func testIsCameraNeeded_OnlyImageExtensions_ReturnsTrue() {
		let allowedTypes = ["jpg", "png", "gif", "heic"]

		let result = ChatAttachmentUtils.isCameraNeeded(for: allowedTypes)

		XCTAssertTrue(result)
	}

	func testIsCameraNeeded_BothVideoAndImageExtensions_ReturnsTrue() {
		let allowedTypes = ["mp4", "jpg", "png"]

		let result = ChatAttachmentUtils.isCameraNeeded(for: allowedTypes)

		XCTAssertTrue(result)
	}

	func testIsCameraNeeded_OnlyDocumentExtensions_ReturnsFalse() {
		let allowedTypes = ["pdf", "docx", "txt", "xlsx"]

		let result = ChatAttachmentUtils.isCameraNeeded(for: allowedTypes)

		XCTAssertFalse(result)
	}

	func testIsCameraNeeded_EmptyAllowedTypes_ReturnsFalse() {
		let allowedTypes: [String] = []

		let result = ChatAttachmentUtils.isCameraNeeded(for: allowedTypes)

		XCTAssertFalse(result)
	}

	func testIsCameraNeeded_MixedVideoAndDocuments_ReturnsTrue() {
		let allowedTypes = ["mp4", "pdf", "docx"]

		let result = ChatAttachmentUtils.isCameraNeeded(for: allowedTypes)

		XCTAssertTrue(result)
	}

	func testConvertToUTType_ValidExtensions_ReturnsUTTypeArray() {
		let extensions = ["pdf", "png", "txt"]

		let result = ChatAttachmentUtils.convertToUTType(extensions)

		XCTAssertEqual(result.count, 3)
		XCTAssertTrue(result.contains(where: { $0.identifier.contains("pdf") }))
	}

	func testConvertToUTType_EmptyInput_ReturnsEmptyArray() {
		let extensions: [String] = []

		let result = ChatAttachmentUtils.convertToUTType(extensions)

		XCTAssertEqual(result.count, 0)
	}

	func testConvertToUTType_InvalidExtension_FiltersOut() {
		let extensions = ["pdf", "invalidextension123", "png"]

		let result = ChatAttachmentUtils.convertToUTType(extensions)

		// Should have at least 2 valid UTTypes (pdf and png)
		XCTAssertGreaterThanOrEqual(result.count, 2)
	}
}

// MARK: - Error Tests

class ChatErrorTests: MMTestCase {

	func testChatLocalError_MessageLengthExceeded_FormatsCorrectly() {
		let error = MMChatLocalError.messageLengthExceeded(10000)

		let userInfo = error.userInfo

		XCTAssertTrue(userInfo[NSLocalizedDescriptionKey]?.contains("10000") ?? false)
		XCTAssertTrue(userInfo[NSLocalizedDescriptionKey]?.contains("Message length exceeded") ?? false)
	}

	func testChatLocalError_AttachmentSizeExceeded_FormatsCorrectly() {
		let error = MMChatLocalError.attachmentSizeExceeded(5000000)

		let userInfo = error.userInfo

		XCTAssertTrue(userInfo[NSLocalizedDescriptionKey]?.contains("5000000") ?? false)
		XCTAssertTrue(userInfo[NSLocalizedDescriptionKey]?.contains("Attachment size exceeded") ?? false)
	}

	func testChatLocalError_WrongPayload_FormatsCorrectly() {
		let error = MMChatLocalError.wrongPayload

		let userInfo = error.userInfo

		XCTAssertTrue(userInfo[NSLocalizedDescriptionKey]?.contains("Incorrect payload values") ?? false)
	}

	func testChatLocalError_AttachmentNotAllowed_FormatsCorrectly() {
		let error = MMChatLocalError.attachmentNotAllowed

		let userInfo = error.userInfo

		XCTAssertTrue(userInfo[NSLocalizedDescriptionKey]?.contains("Attachment uploading or file extension not allowed") ?? false)
	}

	func testChatLocalError_NoPushRegistrationId_FormatsCorrectly() {
		let error = MMChatLocalError.noPushRegistrationId

		let userInfo = error.userInfo

		XCTAssertTrue(userInfo[NSLocalizedDescriptionKey]?.contains("No push registration Id") ?? false)
	}

	func testChatLocalError_NoWidget_FormatsCorrectly() {
		let error = MMChatLocalError.noWidget

		let userInfo = error.userInfo

		XCTAssertTrue(userInfo[NSLocalizedDescriptionKey]?.contains("No widget") ?? false)
	}

	func testChatLocalError_APIRequestFailure_FormatsWithAllParameters() {
		let error = MMChatLocalError.apiRequestFailure(.send, "Network timeout", "{\"data\":\"test\"}")

		let userInfo = error.userInfo

		let description = userInfo[NSLocalizedDescriptionKey] ?? ""
		XCTAssertTrue(description.contains("send"))
		XCTAssertTrue(description.contains("Network timeout"))
		XCTAssertTrue(description.contains("{\"data\":\"test\"}"))
		XCTAssertNotNil(userInfo["reason"])
		XCTAssertNotNil(userInfo["payload"])
	}

	func testChatLocalError_APIRequestFailure_FormatsWithNilParameters() {
		let error = MMChatLocalError.apiRequestFailure(.getThreads, nil, nil)

		let userInfo = error.userInfo

		let description = userInfo[NSLocalizedDescriptionKey] ?? ""
		XCTAssertTrue(description.contains("getThreads"))
		XCTAssertNil(userInfo["reason"])
		XCTAssertNil(userInfo["payload"])
	}

	func testChatLocalError_WrongPayload_TechnicalMessageContainsDocumentationLink() {
		let error = MMChatLocalError.wrongPayload

		let technicalMessage = error.technicalMessage

		XCTAssertTrue(technicalMessage.contains("https://github.com/infobip/mobile-messaging-sdk-ios/wiki"))
	}

	func testChatLocalError_NoPushRegistrationId_TechnicalMessageContainsSetupInstructions() {
		let error = MMChatLocalError.noPushRegistrationId

		let technicalMessage = error.technicalMessage

		XCTAssertTrue(technicalMessage.contains("push registration Id"))
		XCTAssertTrue(technicalMessage.contains("https://"))
	}

	func testChatLocalError_NoWidget_TechnicalMessageContainsConfigurationGuidance() {
		let error = MMChatLocalError.noWidget

		let technicalMessage = error.technicalMessage

		XCTAssertTrue(technicalMessage.contains("widget"))
		XCTAssertTrue(technicalMessage.contains("https://"))
	}
}

// MARK: - Payload Serialization Tests

class ChatPayloadTests: MMTestCase {

	func testBasicPayload_TextOnly_GeneratesCorrectJavaScript() {
		let payload = MMLivechatBasicPayload(text: "Hello world", threadId: nil)

		let jsString = payload.interfaceValue

		XCTAssertTrue(jsString.contains("'message':"))
		XCTAssertTrue(jsString.contains("'type':'BASIC'"))
		XCTAssertFalse(jsString.contains("'attachment':"))
	}

	func testBasicPayload_TextWithThreadId_IncludesThreadIdInOutput() {
		let payload = MMLivechatBasicPayload(text: "Hello", threadId: "thread-123")

		let jsString = payload.interfaceValue

		XCTAssertTrue(jsString.contains("\"thread-123\""))
	}

	func testBasicPayload_AttachmentOnly_GeneratesCorrectJavaScript() {
		let data = "test data".data(using: .utf8)!
		let payload = MMLivechatBasicPayload(text: nil, fileName: "test.pdf", data: data, threadId: nil)

		let jsString = payload.interfaceValue

		XCTAssertTrue(jsString.contains("'attachment':"))
		XCTAssertTrue(jsString.contains("'fileName':"))
		XCTAssertTrue(jsString.contains("test.pdf"))
		XCTAssertFalse(jsString.contains("'message':"))
	}

	func testBasicPayload_AttachmentAndCaption_UsesOneMessage() {
		let data = Data("file".utf8)
		let payload = MMLivechatBasicPayload(
			text: "Please check this invoice", fileName: "invoice.pdf", data: data, threadId: "thread-123")

		let jsString = payload.interfaceValue

		XCTAssertTrue(jsString.contains("'message': \"Please check this invoice\""))
		XCTAssertTrue(jsString.contains("'attachment':"))
		XCTAssertTrue(jsString.contains("'fileName': \"invoice.pdf\""))
		XCTAssertTrue(jsString.contains("\"thread-123\""))
		XCTAssertEqual(jsString.components(separatedBy: "'type':'BASIC'").count, 2)
	}

	func testBasicPayload_AttachmentCaption_IsJavaScriptEscaped() {
		let payload = MMLivechatBasicPayload(
			text: "x');alert(1);//\nnext", fileName: "notes.txt", data: Data("file".utf8))

		let jsString = payload.interfaceValue

		XCTAssertTrue(jsString.contains("'message': \""))
		XCTAssertTrue(jsString.contains(#"\nnext"#))
		XCTAssertFalse(jsString.contains("'message': 'x"))
		XCTAssertTrue(jsString.contains("'attachment':"))
	}

	func testBasicPayload_AttachmentWithEmptyCaption_OmitsMessage() {
		let payload = MMLivechatBasicPayload(text: "", fileName: "invoice.pdf", data: Data("file".utf8))

		XCTAssertTrue(payload.interfaceValue.contains("'attachment':"))
		XCTAssertFalse(payload.interfaceValue.contains("'message':"))
	}

	func testBasicPayload_AttachmentWithoutFileName_GeneratesFilename() {
		let data = "test data".data(using: .utf8)!
		let payload = MMLivechatBasicPayload(text: nil, fileName: nil, data: data, threadId: nil)

		let jsString = payload.interfaceValue

		XCTAssertTrue(jsString.contains("'fileName':"))
		// Should contain date as string or some generated filename
		XCTAssertFalse(jsString.contains("'fileName': 'null'"))
	}

	// MARK: - JavaScript escaping
	// The interface value is interpolated into source that gets evaluated in the widget's web view, so any
	// field carrying user or server supplied text must be escaped rather than wrapped in hand written quotes.

	func testBasicPayload_FileNameWithQuotesAndBackslashes_IsJavaScriptEscaped() {
		let data = "test data".data(using: .utf8)!
		let payload = MMLivechatBasicPayload(
			text: nil,
			fileName: #"it's a "test" \ file.png"#,
			data: data)

		let jsString = payload.interfaceValue

		// Escaped by JSONSerialization, so the value is double quoted and the inner quotes/backslashes are escaped
		XCTAssertTrue(jsString.contains(#"'fileName': "it's a \"test\" \\ file.png""#))
		// The raw apostrophe must never end up delimiting the value
		XCTAssertFalse(jsString.contains("'fileName': 'it's"))
	}

	func testBasicPayload_FileNameAttemptingInjection_CannotBreakOutOfTheStringLiteral() {
		let data = "test data".data(using: .utf8)!
		let payload = MMLivechatBasicPayload(
			text: nil,
			fileName: "x');window.alert(1);//.png",
			data: data)

		let jsString = payload.interfaceValue

		// The payload is a JS object literal argument: the whole hostile name must survive as one quoted
		// value. Foundation also escapes the forward slashes, which neutralises the trailing line comment.
		XCTAssertTrue(jsString.contains(##"'fileName': "x');window.alert(1);\/\/.png""##))
	}

	func testBasicPayload_FileNameWithNewline_IsEscapedIntoASingleLine() {
		let data = "test data".data(using: .utf8)!
		let payload = MMLivechatBasicPayload(text: nil, fileName: "line1\nline2.png", data: data)

		let jsString = payload.interfaceValue

		XCTAssertTrue(jsString.contains(#"line1\nline2.png"#))
	}

	func testFormattedThreadId_ThreadIdWithQuote_IsJavaScriptEscaped() {
		let payload = MMLivechatBasicPayload(text: "test", threadId: "thre'ad")

		let formatted = payload.formattedThreadId

		XCTAssertEqual(formatted, ", \"thre'ad\"")
	}

	// MARK: - Attachment type resolution
	// The resolved extension is what `ChatWebViewHandler` validates against the widget's allowed extensions,
	// so sniffing the actual bytes must win over the file name and the caller supplied mime type, which are
	// only claims and are trivially forged by renaming a file.

	private var pngData: Data {
		UIGraphicsBeginImageContext(CGSize(width: 1, height: 1))
		let image = UIGraphicsGetImageFromCurrentImageContext()
		UIGraphicsEndImageContext()
		return image!.pngData()!
	}

	func testAttachment_ShortUnrecognisedPayloads_DoNotTrapWhileSniffing() {
		// The EOT matcher used to declare a smaller `bytesCount` than the offsets it reads, so every payload
		// sized between the two crashed inside Swime. Sizes around that window are covered here.
		for byteCount in 8...40 {
			let data = Data(repeating: 0x41, count: byteCount)
			let attachment = ChatMobileAttachment("blob-\(byteCount)", data: data)
			XCTAssertEqual(attachment.mimeType, "application/octet-stream", "unexpected for \(byteCount) bytes")
		}
	}

	func testAttachment_SniffableDataWithMatchingName_ResolvesSniffedExtension() {
		let attachment = ChatMobileAttachment("photo.png", data: pngData, mimeType: "image/png")

		XCTAssertEqual(attachment.fileExtension, "png")
		XCTAssertEqual(attachment.mimeType, "image/png")
		XCTAssertEqual(attachment.fileName, "photo.png")
	}

	func testAttachment_SniffableDataWithMismatchedName_PrefersTheSniffedExtension() {
		// A PNG renamed to .pdf must not be able to pass itself off as a PDF to the allowed extensions check
		let attachment = ChatMobileAttachment("photo.pdf", data: pngData, mimeType: "application/pdf")

		XCTAssertEqual(attachment.fileExtension, "png")
	}

	func testAttachment_UnsniffableDataWithName_FallsBackToTheNamedExtension() {
		let data = "just some text".data(using: .utf8)!
		let attachment = ChatMobileAttachment("notes.txt", data: data, mimeType: "text/plain")

		XCTAssertEqual(attachment.fileExtension, "txt")
	}

	func testAttachment_UnsniffableDataWithoutName_FallsBackToTheSuppliedMimeType() {
		let data = "just some text".data(using: .utf8)!
		let attachment = ChatMobileAttachment(nil, data: data, mimeType: "application/pdf")

		XCTAssertEqual(attachment.fileExtension, "pdf")
		XCTAssertEqual(attachment.mimeType, "application/pdf")
	}

	func testAttachment_NothingResolvable_HasNoExtension() {
		let data = "just some text".data(using: .utf8)!
		let attachment = ChatMobileAttachment(nil, data: data)

		XCTAssertEqual(attachment.mimeType, "application/octet-stream")
		XCTAssertNil(attachment.fileExtension)
	}

	func testAttachment_NoMimeTypeButNamedExtension_DerivesTheMimeTypeFromTheName() {
		let data = "just some text".data(using: .utf8)!
		let attachment = ChatMobileAttachment("notes.txt", data: data)

		XCTAssertEqual(attachment.mimeType, "text/plain")
		XCTAssertEqual(attachment.fileExtension, "txt")
	}

	func testFormattedThreadId_NilThreadId_ReturnsEmptyString() {
		let payload = MMLivechatBasicPayload(text: "test", threadId: nil)

		let formatted = payload.formattedThreadId

		XCTAssertEqual(formatted, "")
	}

	func testFormattedThreadId_EmptyThreadId_ReturnsEmptyString() {
		let payload = MMLivechatBasicPayload(text: "test", threadId: "")

		let formatted = payload.formattedThreadId

		XCTAssertEqual(formatted, "")
	}

	func testFormattedThreadId_ValidThreadId_ReturnsFormattedString() {
		let payload = MMLivechatBasicPayload(text: "test", threadId: "thread-456")

		let formatted = payload.formattedThreadId

		XCTAssertEqual(formatted, ", \"thread-456\"") // JS escaped, so double quoted
	}

	func testDraftPayload_GeneratesCorrectJavaScript() {
		let payload = MMLivechatDraftPayload(text: "Draft message", threadId: "thread-789")

		let jsString = payload.interfaceValue

		XCTAssertTrue(jsString.contains("'message':"))
		XCTAssertTrue(jsString.contains("'type':'DRAFT'"))
		XCTAssertTrue(jsString.contains("\"thread-789\""))
	}

	func testDraftPayload_EmptyText_GeneratesClearingJavaScript() {
		let payload = MMLivechatDraftPayload(text: "")

		let jsString = payload.interfaceValue

		XCTAssertTrue(jsString.contains("'message': \" \""))
		XCTAssertTrue(jsString.contains("'type':'DRAFT'"))
	}

	func testCustomPayload_WithAllFields_GeneratesCorrectJavaScript() {
		let payload = MMLivechatCustomPayload(
			customData: "{\"key\":\"value\"}",
			agentMessage: "Agent says hi",
			userMessage: "User replies",
			threadId: "thread-abc"
		)

		let jsString = payload.interfaceValue

		XCTAssertTrue(jsString.contains("'customData':"))
		XCTAssertTrue(jsString.contains("'agentMessage':"))
		XCTAssertTrue(jsString.contains("'userMessage':"))
		XCTAssertTrue(jsString.contains("'type':'CUSTOM_DATA'"))
		XCTAssertTrue(jsString.contains("\"thread-abc\""))
	}

	func testCustomPayload_WithNilAgentMessage_IncludesNullAgentMessage() {
		let payload = MMLivechatCustomPayload(
			customData: "{}",
			agentMessage: nil,
			userMessage: "User message",
			threadId: nil
		)

		let jsString = payload.interfaceValue

		// agentMessage is always included, but as null when nil
		XCTAssertTrue(jsString.contains("'agentMessage':null"))
		XCTAssertTrue(jsString.contains("'userMessage':"))
	}

	// The attachment data URL embeds a caller supplied mime type and is interpolated into evaluated
	// JavaScript, so it has to be escaped rather than hand quoted.

	func testBasicPayload_AttachmentWithQuoteInMimeType_IsEscaped() {
		let data = "some bytes".data(using: .utf8)!
		let payload = MMLivechatBasicPayload(fileName: "notes.txt", data: data, mimeType: "text/plain';alert(1);//")

		// The whole hostile mime type must survive as one double quoted value. Foundation also escapes the
		// forward slashes, which neutralises the trailing line comment.
		XCTAssertTrue(payload.interfaceValue.contains(##"'attachment': "data:text\/plain';alert(1);\/\/;base64,"##))
		XCTAssertFalse(payload.interfaceValue.contains("'attachment': '")) // never hand quoted
	}

	func testBasicPayload_NoAttachment_RendersBareNullNotAString() {
		let payload = MMLivechatBasicPayload(fileName: "notes.txt")

		let jsString = payload.interfaceValue

		XCTAssertTrue(jsString.contains("'attachment': null"))
		XCTAssertFalse(jsString.contains("'null'"))
	}

	func testBasicPayload_AttachmentWithFileName_RendersEscapedDataURL() {
		let data = "some bytes".data(using: .utf8)!
		let payload = MMLivechatBasicPayload(fileName: "notes.txt", data: data, mimeType: "text/plain")

		let jsString = payload.interfaceValue

		XCTAssertTrue(jsString.contains(##"'attachment': "data:text\/plain;base64,"##))
		XCTAssertTrue(jsString.contains(##"'fileName': "notes.txt""##))
		XCTAssertTrue(jsString.contains("'type':'BASIC'"))
	}
}

// MARK: - Widget Theme Tests

class ChatWidgetThemeTests: MMTestCase {
	private func themeQueryParam(of webView: ChatWebView) -> String? {
		let components = URLComponents(string: "https://livechat.infobip.com/widget.html")!
		guard let request = webView.request("widget-1", "push-reg-1", components),
			  let url = request.url,
			  let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return nil }
		return items.first(where: { $0.name == ChatAPIKeys.QueryParams.theme })?.value
	}

	override func tearDown() {
		MMChatSettings.sharedInstance.widgetTheme = nil
		super.tearDown()
	}

	func testThemeQueryParam_FallsBackToLegacySettingsThemeWhenServiceThemeUnset() {
		MMTestCase.startWithCorrectApplicationCode()
		_ = mobileMessagingInstance.withInAppChat()
		MMChatSettings.sharedInstance.widgetTheme = "dark"

		XCTAssertEqual(themeQueryParam(of: ChatWebView(frame: .zero)), "dark")
	}

	func testThemeQueryParam_OmittedWhenNoThemeSetAnywhere() {
		MMTestCase.startWithCorrectApplicationCode()
		_ = mobileMessagingInstance.withInAppChat()

		XCTAssertNil(themeQueryParam(of: ChatWebView(frame: .zero)))
	}
}

// MARK: - Language and Locale Tests

class ChatLanguageTests: MMTestCase {
	private var previousLanguageOverride: String?

	override func setUp() {
		previousLanguageOverride = UserDefaults.standard.string(forKey: "MMInAppChatLanguage")
		super.setUp()
		MMLanguage.setSessionLanguageOverride(nil)
	}

	override func tearDown() {
		MMLanguage.setSessionLanguageOverride(previousLanguageOverride)
		super.tearDown()
	}

	func testSetLanguage_EnglishUSWithUnderscore_SetsEnglish() {
		MMTestCase.startWithCorrectApplicationCode()
		_ = mobileMessagingInstance.withInAppChat()

        guard let service = MMInAppChatService.sharedInstance else { XCTFail("Should have thrown error"); return }
		service.setLanguage("en_US")

		let language = MMLanguage.sessionLanguage
		XCTAssertEqual(language, MMLanguage.en)
	}

	func testSetLanguage_EnglishUSWithDash_SetsEnglish() {
		MMTestCase.startWithCorrectApplicationCode()
		_ = mobileMessagingInstance.withInAppChat()

        guard let service = MMInAppChatService.sharedInstance else { XCTFail("Should have thrown error"); return }
		service.setLanguage("en-US")

		let language = MMLanguage.sessionLanguage
		XCTAssertEqual(language, MMLanguage.en)
	}

	func testSetLanguage_SpanishLocale_SetsSpanish() {
		MMTestCase.startWithCorrectApplicationCode()
		_ = mobileMessagingInstance.withInAppChat()

        guard let service = MMInAppChatService.sharedInstance else { XCTFail("Should have thrown error"); return }
		service.setLanguage("es_ES")

		let language = MMLanguage.sessionLanguage
		XCTAssertEqual(language, MMLanguage.es)
		XCTAssertEqual(MMLanguage.resourceLanguageCode, "es")
		XCTAssertEqual(MMLoc.buttonAccept, "Aceptar")
	}

	func testSetLanguage_OnlyLanguageCode_ParsesCorrectly() {
		MMTestCase.startWithCorrectApplicationCode()
		_ = mobileMessagingInstance.withInAppChat()

        guard let service = MMInAppChatService.sharedInstance else { XCTFail("Should have thrown error"); return }
		service.setLanguage("fr")

		let language = MMLanguage.sessionLanguage
		// Should map to French
		XCTAssertEqual(language, MMLanguage.fr)
	}

	func testNewLocalesLoadStringsFromCoreAndChatBundles() {
		MMTestCase.startWithCorrectApplicationCode()
		_ = mobileMessagingInstance.withInAppChat()
		guard let service = MMInAppChatService.sharedInstance else { XCTFail("Chat service unavailable"); return }

		let locales: [(tag: String, language: MMLanguage, accept: String, message: String)] = [
			("bs-BA", .bs, "Prihvati", "Pošaljite poruku..."),
			("el-GR", .el, "Αποδοχή", "Στείλτε ένα μήνυμα..."),
			("lt-LT", .lt, "Priimti", "Siųskite žinutę..."),
			("lv-LV", .lv, "Pieņemt", "Sūtiet ziņu...")
		]

		for locale in locales {
			service.setLanguage(locale.tag)
			XCTAssertEqual(MMLanguage.sessionLanguage, locale.language)
			XCTAssertEqual(MMLanguage.resourceLanguageCode, locale.language.stringValue)
			XCTAssertEqual(MMLoc.buttonAccept, locale.accept)
			XCTAssertEqual(
				ChatLocalization.localizedString(forKey: "mm_send_message_placeholder"),
				locale.message
			)
		}
	}

	func testSetLanguage_ResourceOnlyLocalePreservesRequestedLanguage() {
		MMTestCase.startWithCorrectApplicationCode()
		_ = mobileMessagingInstance.withInAppChat()
		guard let service = MMInAppChatService.sharedInstance else { XCTFail("Chat service unavailable"); return }

		service.setLanguage("nl-NL")
		XCTAssertEqual(UserDefaults.standard.string(forKey: "MMInAppChatLanguage"), "nl-NL")
		XCTAssertEqual(MMLanguage.sessionLanguage, .en)
		XCTAssertEqual(
			MMLanguage.preferredResourceLanguage(
				availableLocalizations: MobileMessaging.resourceBundle.localizations,
				preferredLanguages: ["nl-NL"]
			),
			"nl"
		)
		XCTAssertEqual(MMLanguage.resourceLanguageCode, "nl")
		XCTAssertEqual(MMLoc.buttonAccept, "Accepteer")
		XCTAssertEqual(ChatLocalization.localizedString(forKey: "mm_send_message_placeholder"), "Stuur een bericht...")

		service.setLanguage("en")
		XCTAssertEqual(MMLanguage.sessionLanguage, .en)
		XCTAssertEqual(MMLanguage.resourceLanguageCode, "en")
		MMLanguage.sessionLanguage = .sw
		XCTAssertEqual(MMLanguage.sessionLanguage, .sw)
		XCTAssertEqual(MMLanguage.resourceLanguageCode, "sw")
		MMLanguage.sessionLanguage = .bs
		XCTAssertEqual(MMLanguage.sessionLanguage, .bs)
		XCTAssertEqual(MMLanguage.resourceLanguageCode, "bs")
		XCTAssertEqual(MMLoc.buttonAccept, "Prihvati")
	}

	func testResourceOnlyHebrewResolvesRightToLeftDirection() {
		MMTestCase.startWithCorrectApplicationCode()
		_ = mobileMessagingInstance.withInAppChat()
		guard let service = MMInAppChatService.sharedInstance else { XCTFail("Chat service unavailable"); return }

		service.setLanguage("he-IL")
		XCTAssertEqual(MMLanguage.sessionLanguage, .en)
		XCTAssertEqual(MMLanguage.resourceLanguageCode, "he")
		XCTAssertTrue(MMLanguage.resourceLanguageIsRightToLeft)
		XCTAssertEqual(MMLoc.buttonAccept, "אשר")
		XCTAssertEqual(ChatLocalization.localizedString(forKey: "mm_send_message_placeholder"), "שלח הודעה")
		XCTAssertEqual(ChatLocalization.localizedString(forKey: "mm_button_close"), "סגירה")

		service.setLanguage("ar-AE")
		XCTAssertEqual(MMLanguage.sessionLanguage, .ar)
		XCTAssertTrue(MMLanguage.resourceLanguageIsRightToLeft)

		service.setLanguage("en-US")
		XCTAssertFalse(MMLanguage.resourceLanguageIsRightToLeft)
	}

	@MainActor func testComposerRestoresLeftToRightLayoutAfterHebrew() {
		MMLanguage.setSessionLanguage(fromLocale: "en-US")
		let composer = ComposeBar(frame: CGRect(x: 0, y: 0, width: 320, height: 44))
		composer.sendButton.setImage(UIImage(systemName: "paperplane"), for: .normal)
		composer.utilityButtonImage = UIImage(systemName: "paperclip")
		composer.isAttachmentUploadEnabled = true
		let initialSendFrame = composer.sendButton.frame
		let initialUtilityFrame = composer.utilityButton.frame
		let initialTextFrame = composer.textContainer.frame
		let initialCounterFrame = composer.charCounterLabel.frame
		composer.applyLayoutDirection()
		XCTAssertEqual(composer.sendButton.frame, initialSendFrame)
		XCTAssertEqual(composer.utilityButton.frame, initialUtilityFrame)
		XCTAssertEqual(composer.textContainer.frame, initialTextFrame)
		XCTAssertEqual(composer.charCounterLabel.frame, initialCounterFrame)
		let leftToRightSendX = composer.sendButton.frame.minX
		let leftToRightUtilityX = composer.utilityButton.frame.minX
		let leftToRightTextFrame = composer.textContainer.frame
		let leftToRightCounterX = composer.charCounterLabel.frame.minX

		MMLanguage.setSessionLanguage(fromLocale: "he-IL")
		composer.applyLayoutDirection()
		XCTAssertEqual(composer.semanticContentAttribute, .forceRightToLeft)
		XCTAssertLessThan(composer.sendButton.frame.minX, leftToRightSendX)
		XCTAssertGreaterThan(composer.utilityButton.frame.minX, leftToRightUtilityX)
		XCTAssertEqual(composer.placeholderLabel.textAlignment, .right)
		XCTAssertEqual(composer.sendButton.imageView?.transform.a, -1)
		let rightToLeftSendX = composer.sendButton.frame.minX

		MMLanguage.setSessionLanguage(fromLocale: "en-US")
		composer.applyLayoutDirection()
		XCTAssertEqual(composer.semanticContentAttribute, .forceLeftToRight)
		XCTAssertEqual(composer.sendButton.frame.minX, leftToRightSendX, accuracy: 0.01)
		XCTAssertEqual(composer.utilityButton.frame.minX, leftToRightUtilityX, accuracy: 0.01)
		XCTAssertEqual(composer.textContainer.frame, leftToRightTextFrame)
		XCTAssertEqual(composer.charCounterLabel.frame.minX, leftToRightCounterX, accuracy: 0.01)
		XCTAssertEqual(composer.placeholderLabel.textAlignment, .left)
		XCTAssertEqual(composer.charCounterLabel.textAlignment, .right)
		XCTAssertEqual(composer.sendButton.imageView?.transform, .identity)
		XCTAssertEqual(composer.utilityButton.imageView?.transform, .identity)

		MMLanguage.setSessionLanguage(fromLocale: "he-IL")
		composer.applyLayoutDirection()
		XCTAssertEqual(composer.sendButton.frame.minX, rightToLeftSendX, accuracy: 0.01)

		MMLanguage.setSessionLanguage(fromLocale: "en-US")
		composer.isAttachmentUploadEnabled = false
		composer.applyLayoutDirection()
		XCTAssertNil(composer.utilityButton.superview)
		XCTAssertEqual(composer.textContainer.frame.minX, 4, accuracy: 0.01)
		XCTAssertEqual(composer.sendButton.frame.minX, leftToRightSendX, accuracy: 0.01)
	}

	func testAfricanLanguages_MapLocalesAndLoadLocalizedStrings() {
		let languages: [(tag: String, language: MMLanguage, code: String, locale: String, name: String, accept: String, message: String)] = [
			("sw-KE", .sw, "sw", "sw-KE", "Kiswahili", "Kubali", "Tuma ujumbe..."),
			("rw-RW", .rw, "rw", "rw-RW", "Ikinyarwanda", "Emera", "Ohereza ubutumwa..."),
			("lg-UG", .lg, "lg", "lg-UG", "Luganda", "Kkiriza", "Weereza obubaka...")
		]

		for item in languages {
			XCTAssertEqual(MMLanguage.mapLanguage(from: item.tag), item.language)
			XCTAssertEqual(MMLanguage.mapLanguage(from: item.tag.replacingOccurrences(of: "-", with: "_")), item.language)
			XCTAssertEqual(item.language.stringValue, item.code)
			XCTAssertEqual(item.language.locale, item.locale)
			XCTAssertEqual(item.language.localisedName, item.name)
			MMLanguage.sessionLanguage = item.language
			XCTAssertEqual(MMLoc.buttonAccept, item.accept)
			XCTAssertEqual(ChatLocalization.localizedString(forKey: "mm_send_message_placeholder"), item.message)
			let error = ChatLocalization.localizedString(forKey: "mm_error_try_again_or_contact_support")
			XCTAssertTrue(String(format: error, "E42").contains("E42"))
		}

		XCTAssertEqual(MMLanguage.mapLanguage(from: "sw-TZ"), .sw)
	}

	func testPreferredResourceLanguageUsesFirstAvailablePreference() {
		let available = ["en", "es", "cs", "zh-Hant"]
		XCTAssertEqual(
			MMLanguage.preferredResourceLanguage(availableLocalizations: available, preferredLanguages: ["cs-CZ", "es-SK"]),
			"cs"
		)
		XCTAssertEqual(
			MMLanguage.preferredResourceLanguage(availableLocalizations: available, preferredLanguages: ["zh-Hant-TW"]),
			"zh-Hant"
		)
		XCTAssertEqual(
			MMLanguage.preferredResourceLanguage(availableLocalizations: available, preferredLanguages: ["ca-ES", "es-SK"]),
			"es"
		)
	}

	func testPreferredResourceLanguageFallsBackToEnglishWhenNoPreferenceMatches() {
		let available = ["fr", "es", "en", "cs"]
		for preferred in ["ca-ES", "eu-ES", "et-EE", "lt-LT"] {
			XCTAssertEqual(
				MMLanguage.preferredResourceLanguage(availableLocalizations: available, preferredLanguages: [preferred]),
				"en"
			)
		}
	}

	func testPreferredResourceLanguageRetainsTranslationsOutsideBackendLanguageSet() {
		let core = MobileMessaging.resourceBundle.localizations
		let chat = MMInAppChatService.resourceBundle.localizations
		for code in ["cs", "fi", "he", "hi", "id", "ms", "nb", "nl", "sk", "vi"] {
			XCTAssertEqual(MMLanguage.preferredResourceLanguage(availableLocalizations: core, preferredLanguages: [code]), code)
			XCTAssertEqual(MMLanguage.preferredResourceLanguage(availableLocalizations: chat, preferredLanguages: [code]), code)
			let resolved = MMLanguage.resolveLanguages(availableLocalizations: core, preferredLanguages: [code])
			XCTAssertEqual(resolved.chatLanguage, .en)
			XCTAssertEqual(resolved.resourceCode, code)
		}
		let dutchOverride = MMLanguage.resolveLanguages(
			availableLocalizations: core,
			preferredLanguages: ["de-DE"],
			overrideLanguage: "nl-NL"
		)
		XCTAssertEqual(dutchOverride.chatLanguage, .en)
		XCTAssertEqual(dutchOverride.resourceCode, "nl")
	}

	func testNoOverrideUsesSystemPreferencesForBothLanguages() {
		MMLanguage.setSessionLanguageOverride(nil)
		let expected = MMLanguage.resolveLanguages(
			availableLocalizations: MobileMessaging.resourceBundle.localizations,
			preferredLanguages: Locale.preferredLanguages
		)
		XCTAssertEqual(MMLanguage.sessionLanguage, expected.chatLanguage)
		XCTAssertEqual(MMLanguage.resourceLanguageCode, expected.resourceCode)
	}

	func testChatLanguageDoesNotDependOnBundledStrings() {
		let resourceLocalizations = MobileMessaging.resourceBundle.localizations
		let languages: [(tag: String, language: MMLanguage)] = [
			("sl-SI", .sl)
		]
		for item in languages {
			let resolved = MMLanguage.resolveLanguages(
				availableLocalizations: resourceLocalizations,
				preferredLanguages: [item.tag, "en"]
			)
			XCTAssertEqual(resolved.chatLanguage, item.language)
			XCTAssertEqual(resolved.resourceCode, "en")
			let overridden = MMLanguage.resolveLanguages(
				availableLocalizations: resourceLocalizations,
				preferredLanguages: ["de-DE"],
				overrideLanguage: item.tag
			)
			XCTAssertEqual(overridden.chatLanguage, item.language)
			XCTAssertEqual(overridden.resourceCode, "de")
		}
		let secondPreference = MMLanguage.resolveLanguages(
			availableLocalizations: resourceLocalizations,
			preferredLanguages: ["ca-ES", "es-ES"]
		)
		XCTAssertEqual(secondPreference.chatLanguage, .es)
		XCTAssertEqual(secondPreference.resourceCode, "es")
		let unsupported = MMLanguage.resolveLanguages(
			availableLocalizations: resourceLocalizations,
			preferredLanguages: ["ca-ES"]
		)
		XCTAssertEqual(unsupported.chatLanguage, .en)
		XCTAssertEqual(unsupported.resourceCode, "en")
	}

	func testChineseRegionOnlyLocalesSelectMatchingResourceScript() {
		let available = MobileMessaging.resourceBundle.localizations
		for tag in ["zh-TW", "zh-HK", "zh-MO", "zh_TW"] {
			let resolved = MMLanguage.resolveLanguages(availableLocalizations: available, preferredLanguages: [tag])
			XCTAssertEqual(resolved.chatLanguage, .zhHant)
			XCTAssertEqual(resolved.resourceCode, "zh-Hant")
		}
		for tag in ["zh-CN", "zh-SG", "zh_CN"] {
			let resolved = MMLanguage.resolveLanguages(availableLocalizations: available, preferredLanguages: [tag])
			XCTAssertEqual(resolved.chatLanguage, .zhHans)
			XCTAssertEqual(resolved.resourceCode, "zh-Hans")
		}
	}

	func testChineseScriptAndRegionLocalesKeepTheirScript() {
		XCTAssertEqual(MMLanguage.mapLanguage(from: "zh"), .zhHans)
		XCTAssertEqual(MMLanguage.mapLanguage(from: "zh-Hans-CN"), .zhHans)
		XCTAssertEqual(MMLanguage.mapLanguage(from: "zh_Hans_CN"), .zhHans)
		XCTAssertEqual(MMLanguage.mapLanguage(from: "zh-Hans-TW"), .zhHans)
		XCTAssertEqual(MMLanguage.mapLanguage(from: "zh-Hant-TW"), .zhHant)
		XCTAssertEqual(MMLanguage.mapLanguage(from: "zh_TW"), .zhHant)
	}

	func testCoreAndChatOfferTheSameLocalizations() {
		let core = Set(MobileMessaging.resourceBundle.localizations.map { $0.lowercased() })
		let chat = Set(MMInAppChatService.resourceBundle.localizations.map { $0.lowercased() })
		XCTAssertEqual(core, chat)
	}
}

// MARK: - Thread Status Tests

class ChatThreadTests: MMTestCase {

	func testThreadStatus_OpenString_ReturnsOpenStatus() {
		let status = MMLiveChatThread.Status(rawValue: "OPEN")

		XCTAssertEqual(status, .open)
	}

	func testThreadStatus_SolvedString_ReturnsSolvedStatus() {
		let status = MMLiveChatThread.Status(rawValue: "SOLVED")

		XCTAssertEqual(status, .solved)
	}

	func testThreadStatus_ClosedString_ReturnsClosedStatus() {
		let status = MMLiveChatThread.Status(rawValue: "CLOSED")

		XCTAssertEqual(status, .closed)
	}

	func testThreadStatus_UnknownString_ReturnsUnknownStatus() {
		let status = MMLiveChatThread.Status(rawValue: "UNKNOWN")

		XCTAssertEqual(status, .unknown)
	}

	func testThreadStatus_InvalidString_ReturnsNil() {
		let status = MMLiveChatThread.Status(rawValue: "INVALIDSTATUS")

		XCTAssertNil(status)
	}
}

// MARK: - Chat Widget Tests

class ChatWidgetTests: MMTestCase {

	func testChatWidget_AttachmentsSettings_StoresCorrectly() {
		let attachmentSettings = ChatWidgetAttachmentSettings(
			maxSize: 3000000,
			isEnabled: true,
			allowedExtensions: ["pdf", "jpg", "png"]
		)

		XCTAssertTrue(attachmentSettings.isEnabled)
		XCTAssertEqual(attachmentSettings.maxSize, 3000000)
		XCTAssertEqual(attachmentSettings.allowedExtensions.count, 3)
		XCTAssertTrue(attachmentSettings.allowedExtensions.contains("pdf"))
	}
}

// MARK: - Legacy chat widget refresh tests

final class ChatLegacyWidgetRefreshTests: MMTestCase {
    private let lastRefreshDateKey = MMInAppChatService.lastLegacyWidgetRefreshDateKey

    override func setUp() {
        super.setUp()
        UserDefaults.standard.removeObject(forKey: lastRefreshDateKey)
    }

    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: lastRefreshDateKey)
        super.tearDown()
    }

    func testRefreshIsSkippedWithin24Hours() {
        let now = MobileMessaging.date.now
        let (service, requestCount, _) = makeService()
        fetchInitialWidget(for: service)
        let lastRefreshDate = now.addingTimeInterval(-23 * 60 * 60)
        UserDefaults.standard.set(lastRefreshDate, forKey: lastRefreshDateKey)

        let completion = expectation(description: "sync completes without refreshing")
        service.syncWithServerIfNeeded { error in
            XCTAssertNil(error)
            completion.fulfill()
        }
        wait(for: [completion], timeout: 1)

        XCTAssertEqual(requestCount(), 1)
        XCTAssertEqual(UserDefaults.standard.object(forKey: lastRefreshDateKey) as? Date, lastRefreshDate)
    }

    func testRefreshStartsAfter24HoursAndKeepsSyncedStateOnSuccess() {
        let now = MobileMessaging.date.now
        let (service, requestCount, _) = makeService()
        fetchInitialWidget(for: service)
        UserDefaults.standard.set(now.addingTimeInterval(-24 * 60 * 60), forKey: lastRefreshDateKey)

        let completion = expectation(description: "widget refresh completes")
        service.syncWithServerIfNeeded { error in
            XCTAssertNil(error)
            completion.fulfill()
        }
        wait(for: [completion], timeout: 2)

        XCTAssertEqual(requestCount(), 2)
        XCTAssertEqual(service.chatWidget?.id, "widget-2")
        XCTAssertTrue(service.isConfigurationSynced)
        XCTAssertEqual(UserDefaults.standard.object(forKey: lastRefreshDateKey) as? Date, now)
    }

    func testNewDesignWidgetDoesNotRefreshDaily() {
        let now = MobileMessaging.date.now
        let (service, requestCount, _) = makeService(useNewDesign: true)
        fetchInitialWidget(for: service)
        UserDefaults.standard.set(now.addingTimeInterval(-24 * 60 * 60), forKey: lastRefreshDateKey)

        let completion = expectation(description: "sync completes without refreshing new-design widget")
        service.syncWithServerIfNeeded { error in
            XCTAssertNil(error)
            completion.fulfill()
        }
        wait(for: [completion], timeout: 1)

        XCTAssertEqual(requestCount(), 1)
        XCTAssertEqual(service.chatWidget?.id, "widget-1")
        XCTAssertEqual(service.chatWidget?.useNewDesign, true)
    }

    func testSuccessfulInitialLegacyWidgetFetchRecordsRefreshDate() {
        let now = MobileMessaging.date.now
        let (service, requestCount, _) = makeService()
        fetchInitialWidget(for: service)

        XCTAssertEqual(UserDefaults.standard.object(forKey: lastRefreshDateKey) as? Date, now)
        XCTAssertEqual(service.chatWidget?.id, "widget-1")

        let foregroundSync = expectation(description: "foreground sync completes without a duplicate fetch")
        service.syncWithServerIfNeeded { error in
            XCTAssertNil(error)
            foregroundSync.fulfill()
        }
        wait(for: [foregroundSync], timeout: 1)
        XCTAssertEqual(requestCount(), 1)
    }

    func testFailedRefreshPreservesCachedWidgetAndAllowsRetry() {
        let now = MobileMessaging.date.now
        let (service, requestCount, setResponseError) = makeService()
        fetchInitialWidget(for: service)
        let cachedWidgetId = service.chatWidget?.id
        setResponseError(MMInternalErrorType.UnknownError.foundationError)
        let lastRefreshDate = now.addingTimeInterval(-24 * 60 * 60)
        UserDefaults.standard.set(lastRefreshDate, forKey: lastRefreshDateKey)

        let completion = expectation(description: "failed widget refresh completes")
        service.syncWithServerIfNeeded { error in
            XCTAssertNotNil(error)
            completion.fulfill()
        }
        wait(for: [completion], timeout: 2)

        XCTAssertEqual(requestCount(), 2)
        XCTAssertEqual(service.chatWidget?.id, cachedWidgetId)
        XCTAssertTrue(service.isConfigurationSynced)
        XCTAssertFalse(service.chatErrors.contains(.configurationSyncError))
        XCTAssertEqual(UserDefaults.standard.object(forKey: lastRefreshDateKey) as? Date, lastRefreshDate)

        setResponseError(nil)
        let retry = expectation(description: "widget refresh retry succeeds")
        service.syncWithServerIfNeeded { error in
            XCTAssertNil(error)
            retry.fulfill()
        }
        wait(for: [retry], timeout: 2)

        XCTAssertEqual(requestCount(), 3)
        XCTAssertEqual(service.chatWidget?.id, "widget-3")
        XCTAssertEqual(UserDefaults.standard.object(forKey: lastRefreshDateKey) as? Date, now)
    }

    private func fetchInitialWidget(for service: MMInAppChatService) {
        let completion = expectation(description: "initial widget fetch completes")
        service.syncWithServerIfNeeded { error in
            XCTAssertNil(error)
            completion.fulfill()
        }
        wait(for: [completion], timeout: 2)
    }

    private func makeService(useNewDesign: Bool = false) -> (MMInAppChatService, () -> Int, (NSError?) -> Void) {
        var widgetRequestCount = 0
        var responseError: NSError?
        let sessionManager = SessionManagerStubBase { request, completion in
            guard request.path == .ChatWidget else { return false }
            widgetRequestCount += 1
            if let responseError {
                completion(nil, responseError)
            } else {
                completion(JSON([
                    "id": "widget-\(widgetRequestCount)",
                    "useNewDesign": useNewDesign,
                    "callsEnabled": false,
                    "attachments": [
                        "maxSize": 0,
                        "isEnabled": false,
                        "allowedExtensions": [String]()
                    ]
                ]), nil)
            }
            return true
        }
        let mmContext = MMTestCase.stubbedMMInstanceWithApplicationCode(MMTestConstants.kTestCorrectApplicationCode)!
        mmContext.remoteApiProvider = RemoteAPIProvider(sessionManager: sessionManager)
        let service = MMInAppChatService(mmContext: mmContext)
        service.isRunning = true
        return (service, { widgetRequestCount }, { responseError = $0 })
    }

}

// MARK: - Chat notification routing tests

final class ChatNotificationRoutingTests: MMTestCase {
    private final class PresentationRuleState: ObservableObject {
        @Published var allowsPresentation = true
    }

    @available(iOS 16.0, *)
    private struct PresentationRuleHost: View {
        @ObservedObject var ruleState: PresentationRuleState
        let onRuleChange: (Bool) -> Void

        var body: some View {
            let allowsPresentation = ruleState.allowsPresentation
            Color.clear
                .mmChatNotificationPresentation(shouldPresent: { _ in allowsPresentation })
                .onChange(of: ruleState.allowsPresentation, perform: onRuleChange)
        }
    }

    private final class UnresponsivePresenter: UIViewController {
        var onPresent: (() -> Void)?
        var pendingCompletion: (() -> Void)?

        override func present(_ viewControllerToPresent: UIViewController, animated flag: Bool, completion: (() -> Void)? = nil) {
            pendingCompletion = completion
            onPresent?()
        }
    }

    private final class PresenterDelegate: MMMessageHandlingDelegate {
        let presenter: UIViewController

        init(presenter: UIViewController) {
            self.presenter = presenter
        }

        func inAppPresentingViewController(for message: MM_MTMessage) -> UIViewController? {
            presenter
        }
    }

    private final class ErrorLogger: MMLogging {
        var logOutput: MMLogOutput = .Console
        var logLevel: MMLogLevel = .All
        var logFilePaths: [String]? = nil
        var onDebug: ((String) -> Void)?
        var onError: ((String) -> Void)?

        func sendLogs(fromViewController vc: UIViewController) {}
        func logDebug(message: String) { onDebug?(message) }
        func logInfo(message: String) {}
        func logError(message: String) { onError?(message) }
        func logWarn(message: String) {}
        func logVerbose(message: String) {}
    }

    private final class PresentationDelegate: MMMessageHandlingDelegate {
        var onBroadcastChat: ((MM_MTMessage) -> Void)?
        var onInboundChat: ((MM_MTMessage) -> Void)?

        func inAppOpenLiveChatActionTapped(for message: MM_MTMessage) {
            onBroadcastChat?(message)
        }

        func inAppInboundLiveChatPushTapped(for message: MM_MTMessage) {
            onInboundChat?(message)
        }
    }

    private final class OpenNewThreadRecordingAPI: MMInAppChatWidgetAPI {
        var onOpenNewThread: (() -> Void)?

        override func loadWidget() {}

        override func openNewThread(completion: @escaping (Error?) -> Void) {
            onOpenNewThread?()
            completion(nil)
        }
    }

    private final class LoadedChat: ChatWebViewDelegate, MMLiveChatThreadsActions, LiveChatActions {
        var onOpenThread: ((String) -> Void)?
        var onOpenThreadAsync: ((String) async -> Void)?
        var onCreateThread: (() -> Void)?
        var onOpenNewThread: (() -> Void)?

        func didLoad(_ widget: ChatWidget) {}
        func didReceive(_ errors: MMChatRemoteError) {}
        func didDetectWrongSetup(_ localError: MMChatLocalError) {}
        func didEnableControls(_ enabled: Bool) {}
        func didShowComposeBar(_ visible: Bool) {}
        func didOpenPreview(forAttachment attachment: ChatWebAttachment) {}
        func didChangeView(_ state: MMChatWebViewState) {}
        @MainActor func sendContextualData(_ contextualData: ContextualData) async throws {}

        func send(_ payload: MMLivechatPayload, completion: @escaping (Error?) -> Void) {
            XCTFail("Notification routing should use the async send action")
        }

        func send(_ payload: MMLivechatPayload) async throws {
            XCTFail("Unexpected send action")
        }

        func createThread(_ payload: MMLivechatPayload, completion: @escaping (MMLiveChatThread?, Error?) -> Void) {
            XCTFail("Notification routing should use the async create-thread action")
        }

        func createThread(_ payload: MMLivechatPayload) async throws -> MMLiveChatThread {
            onCreateThread?()
            return MMLiveChatThread(id: "created-thread", conversationId: nil, status: .open)
        }

        func openNewThread(completion: @escaping (Error?) -> Void) {
            onOpenNewThread?()
            completion(nil)
        }

        func openThread(with id: String) async throws -> MMLiveChatThread {
            onOpenThread?(id)
            await onOpenThreadAsync?(id)
            return MMLiveChatThread(id: id, conversationId: nil, status: .open)
        }

        func openThread(with id: String, completion: @escaping (Result<MMLiveChatThread, Error>) -> Void) {
            XCTFail("Notification routing should use the async thread action")
        }

        func getThreads(completion: @escaping (Result<[MMLiveChatThread], Error>) -> Void) {
            XCTFail("Unexpected getThreads call")
        }

        func getThreads() async throws -> [MMLiveChatThread] {
            XCTFail("Unexpected getThreads call")
            return []
        }

        func getActiveThread(completion: @escaping (Result<MMLiveChatThread?, Error>) -> Void) {
            XCTFail("Unexpected getActiveThread call")
        }

        func getActiveThread() async throws -> MMLiveChatThread? {
            XCTFail("Unexpected getActiveThread call")
            return nil
        }

        func showThreadsList(completion: @escaping (Error?) -> Void) {
            XCTFail("Unexpected showThreadsList call")
        }

        func showThreadsList() async throws {
            XCTFail("Unexpected showThreadsList call")
        }
    }

    override func tearDown() async throws {
        await MainActor.run {
            MMInAppChatService.pushPresentationMode = nil
            MMInAppChatService.notificationPresentationHost = nil
        }
        try await super.tearDown()
    }

    override func tearDown() {
        MobileMessaging.messageHandlingDelegate = nil
        super.tearDown()
    }

    private func makeService(
        multiThread: Bool = true,
        useNewDesign: Bool = false,
        pushPresentationMode: MobileMessaging.InAppChatPushPresentationMode? = nil
    ) -> MMInAppChatService {
        let mobileMessaging = MMTestCase.stubbedMMInstanceWithApplicationCode(MMTestConstants.kTestCorrectApplicationCode)!
        let service = MMInAppChatService(mmContext: mobileMessaging)
        MMInAppChatService.sharedInstance = service
        _ = mobileMessaging.withInAppChat(pushPresentationMode: pushPresentationMode)
        service.chatWidget = ChatWidget(
            id: "notification-test-widget",
            title: nil,
            primaryColor: nil,
            primaryTextColor: nil,
            backgroundColor: nil,
            multiThread: multiThread,
            callsEnabled: false,
            themeNames: [],
            attachments: ChatWidgetAttachmentSettings(maxSize: 0, isEnabled: false, allowedExtensions: []),
            useNewDesign: useNewDesign,
            lightPrimaryColor: nil,
            darkPrimaryColor: nil,
            defaultUiMode: nil
        )
        return service
    }

    private func makeMessage(
        isChatMessage: Bool = true,
        threadId: String? = "thread-123",
        openChat: Bool = false,
        keyword: String? = nil
    ) -> MM_MTMessage {
        var payload = apnsNormalMessagePayload(UUID().uuidString)
        var internalData = payload[Consts.APNSPayloadKeys.internalData] as! [String: Any]
        if openChat {
            var openChatData: [String: Any] = [:]
            if let keyword { openChatData[Consts.InternalDataKeys.liveChatKeyword] = keyword }
            internalData[Consts.InternalDataKeys.openLiveChat] = openChatData
        } else if isChatMessage {
            internalData[Consts.InternalDataKeys.messageType] = Consts.APIValues.MessageTypeValues.chat
        }
        payload[Consts.APNSPayloadKeys.internalData] = internalData
        payload[Consts.APNSPayloadKeys.customPayload] = threadId.map { [Consts.InternalDataKeys.liveChatThreadId: $0] } ?? [:]
        return MM_MTMessage(
            payload: payload,
            deliveryMethod: .push,
            seenDate: nil,
            deliveryReportDate: nil,
            seenStatus: .NotSeen,
            isDeliveryReportSent: false
        )!
    }

    @MainActor
    func testPushPresentationModeSurvivesServiceRecreationAndCanBeCleared() {
        let service = makeService(pushPresentationMode: .swiftUI)
        _ = service.mmContext.withInAppChat()
        let recreatedService = MMInAppChatService(mmContext: service.mmContext)
        MMInAppChatService.sharedInstance = recreatedService
        XCTAssertEqual(MMInAppChatService.pushPresentationMode, .swiftUI)

        _ = service.mmContext.withInAppChat(pushPresentationMode: nil)
        XCTAssertNil(MMInAppChatService.pushPresentationMode)
    }

    func testPushPresentationModeCanBeConfiguredSynchronouslyOffMainThread() async {
        _ = makeService()
        let configured = expectation(description: "Background configuration completes")
        DispatchQueue.global().async {
            _ = MobileMessaging.sharedInstance?.withInAppChat(pushPresentationMode: .swiftUI).withInAppChat()
            configured.fulfill()
        }

        await fulfillment(of: [configured], timeout: 2)
        let mode = await MainActor.run { MMInAppChatService.pushPresentationMode }
        XCTAssertEqual(mode, .swiftUI)
    }

    private func assertChatTapReachesDelegate(action: MMNotificationAction, threadId: String? = "thread-123") async {
        let service = makeService()
        if threadId == nil {
            service.api = OpenNewThreadRecordingAPI()
        }
        let message = makeMessage(threadId: threadId)
        message.appliedAction = action
        let delegate = PresentationDelegate()
        let presented = expectation(description: "App receives tapped chat message")
        let completed = expectation(description: "Chat handling completes")
        delegate.onInboundChat = { receivedMessage in
            XCTAssertEqual(receivedMessage.messageId, message.messageId)
            XCTAssertEqual(receivedMessage.chatThreadId, threadId)
            presented.fulfill()
        }
        MobileMessaging.messageHandlingDelegate = delegate

        service.handleAnyMessage(message) { _ in completed.fulfill() }

        await fulfillment(of: [presented, completed], timeout: 2)
    }

    func testDefaultChatNotificationTapPassesThreadToPresentationDelegate() async {
        await assertChatTapReachesDelegate(action: .defaultAction)
    }

    func testPrimaryChatNotificationTapPassesThreadToPresentationDelegate() async {
        await assertChatTapReachesDelegate(action: .primaryAction)
    }

    func testChatNotificationWithoutThreadIdStillReachesPresentationDelegate() async {
        await assertChatTapReachesDelegate(action: .defaultAction, threadId: nil)
    }

    func testInboundTapWithoutWidgetUsesInboundDelegate() async {
        let service = makeService()
        service.chatWidget = nil
        let message = makeMessage()
        message.appliedAction = .defaultAction
        let delegate = PresentationDelegate()
        let inboundTap = expectation(description: "App receives inbound tap when widget is unavailable")
        let unexpectedBroadcastTap = expectation(description: "Inbound tap must not use broadcast callback")
        unexpectedBroadcastTap.isInverted = true
        delegate.onInboundChat = { receivedMessage in
            XCTAssertEqual(receivedMessage.messageId, message.messageId)
            inboundTap.fulfill()
        }
        delegate.onBroadcastChat = { _ in unexpectedBroadcastTap.fulfill() }
        MobileMessaging.messageHandlingDelegate = delegate

        service.handleAnyMessage(message) { _ in }

        await fulfillment(of: [inboundTap], timeout: 0.5)
        await fulfillment(of: [unexpectedBroadcastTap], timeout: 0.2)
    }

    func testBroadcastTapWithoutWidgetUsesBroadcastDelegate() async {
        let service = makeService()
        service.chatWidget = nil
        let message = makeMessage(isChatMessage: false, threadId: nil, openChat: true)
        message.appliedAction = .defaultAction
        let delegate = PresentationDelegate()
        let broadcastTap = expectation(description: "App receives broadcast tap when widget is unavailable")
        delegate.onBroadcastChat = { receivedMessage in
            XCTAssertEqual(receivedMessage.messageId, message.messageId)
            broadcastTap.fulfill()
        }
        MobileMessaging.messageHandlingDelegate = delegate

        service.handleAnyMessage(message) { _ in }

        await fulfillment(of: [broadcastTap], timeout: 0.5)
    }

    func testInboundChatTapWithoutOptInDoesNotPresentChat() async {
        let service = makeService()
        let presenter = await MainActor.run { UnresponsivePresenter() }
        MobileMessaging.messageHandlingDelegate = PresenterDelegate(presenter: presenter)
        let unexpectedPresentation = expectation(description: "Inbound tap must not present chat without opt-in")
        unexpectedPresentation.isInverted = true
        let completed = expectation(description: "Chat handling completes")
        await MainActor.run { presenter.onPresent = { unexpectedPresentation.fulfill() } }
        let message = makeMessage()
        message.appliedAction = .defaultAction

        service.handleAnyMessage(message) { _ in completed.fulfill() }

        await fulfillment(of: [completed, unexpectedPresentation], timeout: 0.2)
    }

    func testSwiftUIHostRegistrationDoesNotOptInInboundTaps() async {
        let service = makeService(useNewDesign: true)
        let host = await MainActor.run { MMChatNotificationPresenter() }
        await MainActor.run { MMInAppChatService.notificationPresentationHost = host }
        let message = makeMessage()
        message.appliedAction = .defaultAction

        service.handleAnyMessage(message) { _ in }

        try? await Task.sleep(nanoseconds: 200_000_000)
        let presentation = await MainActor.run { host.presentation }
        XCTAssertNil(presentation)
        withExtendedLifetime(host) {}
    }

    func testNonChatNotificationTapDoesNotOpenChat() async {
        let service = makeService()
        let message = makeMessage(isChatMessage: false)
        message.appliedAction = .defaultAction
        let delegate = PresentationDelegate()
        let unexpectedPresentation = expectation(description: "Non-chat message must not open chat")
        unexpectedPresentation.isInverted = true
        let completed = expectation(description: "Notification handling completes")
        delegate.onBroadcastChat = { _ in unexpectedPresentation.fulfill() }
        delegate.onInboundChat = { _ in unexpectedPresentation.fulfill() }
        MobileMessaging.messageHandlingDelegate = delegate

        service.handleAnyMessage(message) { _ in completed.fulfill() }

        await fulfillment(of: [completed, unexpectedPresentation], timeout: 0.2)
    }

    func testTappedChatNotificationOpensItsThreadInLoadedChat() async {
        let service = makeService(pushPresentationMode: .uikit)
        let loadedChat = LoadedChat()
        let opened = expectation(description: "Tapped thread opens in loaded chat")
        loadedChat.onOpenThread = { threadId in
            XCTAssertEqual(threadId, "thread-123")
            opened.fulfill()
        }
        service.webViewDelegate = loadedChat
        let message = makeMessage()
        message.appliedAction = .defaultAction

        service.handleAnyMessage(message) { _ in }

        await fulfillment(of: [opened], timeout: 2)
    }

    func testUIKitModeUsesUIKitPresentationForNewDesign() async {
        let service = makeService(useNewDesign: true, pushPresentationMode: .uikit)
        let uiKitPresenter = await MainActor.run { UnresponsivePresenter() }
        let uiKitPresentation = expectation(description: "Existing UIKit presentation still works")
        let presentationFinished = expectation(description: "UIKit presentation finishes routing")
        let logger = ErrorLogger()
        let previousLogger = MobileMessaging.logger
        defer { MobileMessaging.logger = previousLogger }
        logger.onDebug = { message in
            if message.contains("Chat view controller was presented after open LiveChat action") {
                presentationFinished.fulfill()
            }
        }
        MobileMessaging.logger = logger
        await MainActor.run { uiKitPresenter.onPresent = { uiKitPresentation.fulfill() } }
        let uiKitDelegate = PresenterDelegate(presenter: uiKitPresenter)
        MobileMessaging.messageHandlingDelegate = uiKitDelegate
        let message = makeMessage(threadId: nil)
        message.appliedAction = .defaultAction

        service.handleAnyMessage(message) { _ in }

        await fulfillment(of: [uiKitPresentation], timeout: 2)
        // Finish this presentation so its five-second timeout cannot fire in a later test.
        await MainActor.run { uiKitPresenter.pendingCompletion?() }
        await fulfillment(of: [presentationFinished], timeout: 2)
        withExtendedLifetime(uiKitDelegate) {}
    }

    func testDefaultSwiftUIPresentationHostWaitsForColdStartRegistration() async {
        let service = makeService(useNewDesign: true, pushPresentationMode: .swiftUI)
        let host = await MainActor.run { MMChatNotificationPresenter() }
        let uiKitPresenter = await MainActor.run { UnresponsivePresenter() }
        let unexpectedUIKitPresentation = expectation(description: "UIKit presenter must not be used")
        unexpectedUIKitPresentation.isInverted = true
        await MainActor.run { uiKitPresenter.onPresent = { unexpectedUIKitPresentation.fulfill() } }
        let uiKitDelegate = PresenterDelegate(presenter: uiKitPresenter)
        MobileMessaging.messageHandlingDelegate = uiKitDelegate
        let message = makeMessage(threadId: nil)
        message.appliedAction = .defaultAction

        service.handleAnyMessage(message) { _ in }
        let registration = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 100_000_000)
            MMInAppChatService.notificationPresentationHost = host
        }

        let deadline = Date().addingTimeInterval(2)
        while await MainActor.run(body: { host.presentation == nil }), Date() < deadline {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        let presentation = await MainActor.run { host.presentation }
        XCTAssertNotNil(presentation)
        await fulfillment(of: [unexpectedUIKitPresentation], timeout: 0.2)
        _ = await registration.value
        withExtendedLifetime((host, uiKitDelegate)) {}
    }

    func testSwiftUIPresentationSurvivesServiceRecreation() async {
        let service = makeService(useNewDesign: true, pushPresentationMode: .swiftUI)
        let host = await MainActor.run { MMChatNotificationPresenter() }
        await MainActor.run { MMInAppChatService.notificationPresentationHost = host }
        let recreatedService = MMInAppChatService(mmContext: service.mmContext)
        recreatedService.chatWidget = service.chatWidget
        MMInAppChatService.sharedInstance = recreatedService
        let message = makeMessage(threadId: nil)
        message.appliedAction = .defaultAction

        recreatedService.handleAnyMessage(message) { _ in }

        let deadline = Date().addingTimeInterval(2)
        while await MainActor.run(body: { host.presentation == nil }), Date() < deadline {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        let presentation = await MainActor.run { host.presentation }
        XCTAssertNotNil(presentation)
        withExtendedLifetime(host) {}
    }

    func testSwiftUIPresentationRoutesOnlyLatestTapWhileChatAppears() async {
        let service = makeService(useNewDesign: true)
        let host = await MainActor.run { MMChatNotificationPresenter() }
        let loadedChat = LoadedChat()
        let lastThreadOpened = expectation(description: "The newest tapped thread opens")
        let staleThreadOpened = expectation(description: "An older tapped thread must not open")
        staleThreadOpened.isInverted = true
        loadedChat.onOpenThread = { id in
            if id == "thread-19" {
                lastThreadOpened.fulfill()
            } else {
                staleThreadOpened.fulfill()
            }
        }
        let messages = (0..<20).map { makeMessage(threadId: "thread-\($0)") }

        let widget = service.chatWidget!
        for message in messages {
            await host.present(message, widget: widget, using: service)
        }
        await MainActor.run { host.didBecomeReady(through: loadedChat, for: host.presentation!.id) }

        await fulfillment(of: [lastThreadOpened], timeout: 2)
        await fulfillment(of: [staleThreadOpened], timeout: 0.2)
        withExtendedLifetime((host, loadedChat)) {}
    }

    func testSwiftUIPresentationKeepsOnlyNewestTapDuringInFlightNavigation() async {
        let service = makeService(useNewDesign: true)
        let host = await MainActor.run { MMChatNotificationPresenter() }
        let loadedChat = LoadedChat()
        let firstThreadStarted = expectation(description: "First thread navigation started")
        let lastThreadStarted = expectation(description: "Newest thread navigation started")
        loadedChat.onOpenThread = { id in
            switch id {
            case "thread-0": firstThreadStarted.fulfill()
            case "thread-19": lastThreadStarted.fulfill()
            default: XCTFail("Superseded notification opened \(id)")
            }
        }
        loadedChat.onOpenThreadAsync = { id in
            if id == "thread-0" {
                try? await Task.sleep(nanoseconds: 300_000_000)
            }
        }
        let messages = (0..<20).map { makeMessage(threadId: "thread-\($0)") }

        let widget = service.chatWidget!
        await host.present(messages[0], widget: widget, using: service)
        await MainActor.run { host.didBecomeReady(through: loadedChat, for: host.presentation!.id) }
        await fulfillment(of: [firstThreadStarted], timeout: 2)
        for message in messages.dropFirst() {
            await host.present(message, widget: widget, using: service)
        }

        await fulfillment(of: [lastThreadStarted], timeout: 2)
        withExtendedLifetime((host, loadedChat)) {}
    }

    func testSwiftUIPresentationModifierUsesUpdatedShouldPresentRule() async throws {
        guard #available(iOS 16.0, *) else {
            throw XCTSkip("SwiftUI notification presentation requires iOS 16")
        }

        let service = makeService(useNewDesign: true)
        let ruleState = PresentationRuleState()
        let deniedRuleUpdated = expectation(description: "Modifier receives the updated deny rule")
        let allowedRuleUpdated = expectation(description: "Modifier receives the updated allow rule")
        let hostingController = await MainActor.run {
            UIHostingController(rootView: PresentationRuleHost(ruleState: ruleState, onRuleChange: { allows in
                (allows ? allowedRuleUpdated : deniedRuleUpdated).fulfill()
            }))
        }
        let window = await MainActor.run {
            let window = UIWindow(frame: UIScreen.main.bounds)
            window.rootViewController = hostingController
            window.makeKeyAndVisible()
            return window
        }

        let registrationDeadline = Date().addingTimeInterval(2)
        while await MainActor.run(body: { MMInAppChatService.notificationPresentationHost == nil }),
              Date() < registrationDeadline {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        let presenter = await MainActor.run {
            MMInAppChatService.notificationPresentationHost as? MMChatNotificationPresenter
        }
        guard let presenter else {
            XCTFail("SwiftUI modifier did not register its notification presenter")
            await MainActor.run {
                window.isHidden = true
                window.rootViewController = nil
                MMInAppChatService.notificationPresentationHost = nil
            }
            return
        }

        await MainActor.run { ruleState.allowsPresentation = false }
        await fulfillment(of: [deniedRuleUpdated], timeout: 2)
        let deniedMessage = makeMessage(threadId: "denied", openChat: true, keyword: "support")
        await presenter.present(deniedMessage, widget: service.chatWidget!, using: service)
        let deniedPresentation = await MainActor.run { presenter.presentation }
        XCTAssertNil(deniedPresentation, "The updated rule should suppress the notification tap")

        await MainActor.run { ruleState.allowsPresentation = true }
        await fulfillment(of: [allowedRuleUpdated], timeout: 2)
        let allowedMessage = makeMessage(threadId: "allowed", openChat: true, keyword: "support")
        await presenter.present(allowedMessage, widget: service.chatWidget!, using: service)
        let allowedPresentation = await MainActor.run { presenter.presentation }
        XCTAssertNotNil(allowedPresentation, "The updated rule should allow the notification tap")

        await MainActor.run {
            presenter.dismiss()
            window.isHidden = true
            window.rootViewController = nil
            MMInAppChatService.notificationPresentationHost = nil
        }
        withExtendedLifetime((hostingController, window, presenter)) {}
    }

    func testSwiftUIRuleDeclinesKeywordWithoutPresentingOrSending() async {
        let service = makeService(useNewDesign: true)
        let loadedChat = LoadedChat()
        let unexpectedKeyword = expectation(description: "Declined keyword must not create a thread")
        unexpectedKeyword.isInverted = true
        loadedChat.onCreateThread = { unexpectedKeyword.fulfill() }
        service.webViewDelegate = loadedChat
        let host = await MainActor.run {
            MMChatNotificationPresenter(shouldPresent: { _ in false })
        }
        let message = makeMessage(threadId: nil, openChat: true, keyword: "support")

        await host.present(message, widget: service.chatWidget!, using: service)

        let presentation = await MainActor.run { host.presentation }
        XCTAssertNil(presentation)
        await fulfillment(of: [unexpectedKeyword], timeout: 0.2)
        withExtendedLifetime((host, loadedChat)) {}
    }

    func testNotificationRoutingChecksSwiftUIRuleEvenWhenChatIsLoaded() async {
        let service = makeService(useNewDesign: true, pushPresentationMode: .swiftUI)
        let loadedChat = LoadedChat()
        let unexpectedKeyword = expectation(description: "Denied keyword must not reach loaded chat")
        unexpectedKeyword.isInverted = true
        loadedChat.onCreateThread = { unexpectedKeyword.fulfill() }
        service.webViewDelegate = loadedChat
        let host = await MainActor.run {
            MMChatNotificationPresenter(shouldPresent: { _ in false })
        }
        await MainActor.run { MMInAppChatService.notificationPresentationHost = host }
        let uiKitPresenter = await MainActor.run { UnresponsivePresenter() }
        let unexpectedUIKitPresentation = expectation(description: "Denied tap must not open UIKit chat")
        unexpectedUIKitPresentation.isInverted = true
        await MainActor.run { uiKitPresenter.onPresent = { unexpectedUIKitPresentation.fulfill() } }
        let uiKitDelegate = PresenterDelegate(presenter: uiKitPresenter)
        MobileMessaging.messageHandlingDelegate = uiKitDelegate
        let message = makeMessage(threadId: nil, openChat: true, keyword: "support")
        message.appliedAction = .defaultAction

        service.handleAnyMessage(message) { _ in }

        await fulfillment(of: [unexpectedKeyword, unexpectedUIKitPresentation], timeout: 0.2)
        let presentation = await MainActor.run { host.presentation }
        XCTAssertNil(presentation)
        withExtendedLifetime((host, loadedChat, uiKitDelegate)) {}
    }

    func testAllowedNotificationRoutesInAlreadyLoadedChatWithoutCover() async {
        let service = makeService(useNewDesign: true, pushPresentationMode: .swiftUI)
        let loadedChat = LoadedChat()
        let opened = expectation(description: "Allowed tap opens its thread in the loaded chat")
        loadedChat.onOpenThread = { id in
            XCTAssertEqual(id, "thread-123")
            opened.fulfill()
        }
        service.webViewDelegate = loadedChat
        let host = await MainActor.run { MMChatNotificationPresenter() }
        await MainActor.run { MMInAppChatService.notificationPresentationHost = host }
        let message = makeMessage()
        message.appliedAction = .defaultAction

        service.handleAnyMessage(message) { _ in }

        await fulfillment(of: [opened], timeout: 2)
        let presentation = await MainActor.run { host.presentation }
        XCTAssertNil(presentation)
        withExtendedLifetime((host, loadedChat)) {}
    }

    func testUIKitModeIgnoresRegisteredSwiftUIHost() async {
        let service = makeService(useNewDesign: true, pushPresentationMode: .uikit)
        let loadedChat = LoadedChat()
        let opened = expectation(description: "UIKit mode routes to the loaded chat")
        loadedChat.onOpenThread = { _ in opened.fulfill() }
        service.webViewDelegate = loadedChat
        let host = await MainActor.run { MMChatNotificationPresenter(shouldPresent: { _ in false }) }
        await MainActor.run { MMInAppChatService.notificationPresentationHost = host }
        let message = makeMessage()
        message.appliedAction = .defaultAction

        service.handleAnyMessage(message) { _ in }

        await fulfillment(of: [opened], timeout: 2)
        withExtendedLifetime((host, loadedChat)) {}
    }

    func testBroadcastTapDefaultsToUIKitWithRegisteredSwiftUIHost() async {
        let service = makeService(useNewDesign: true)
        let loadedChat = LoadedChat()
        let created = expectation(description: "Broadcast keyword reaches loaded chat")
        loadedChat.onCreateThread = { created.fulfill() }
        service.webViewDelegate = loadedChat
        let host = await MainActor.run { MMChatNotificationPresenter(shouldPresent: { _ in false }) }
        await MainActor.run { MMInAppChatService.notificationPresentationHost = host }
        let message = makeMessage(threadId: nil, openChat: true, keyword: "support")
        message.appliedAction = .defaultAction

        service.handleAnyMessage(message) { _ in }

        await fulfillment(of: [created], timeout: 2)
        withExtendedLifetime((host, loadedChat)) {}
    }

    func testSwiftUIOptInDoesNotFallBackToUIKitWhileHostIsAbsent() async {
        let service = makeService(useNewDesign: true, pushPresentationMode: .swiftUI)
        let uiKitPresenter = await MainActor.run { UnresponsivePresenter() }
        let unexpectedUIKitPresentation = expectation(description: "Missing SwiftUI host must not trigger UIKit presentation")
        unexpectedUIKitPresentation.isInverted = true
        await MainActor.run { uiKitPresenter.onPresent = { unexpectedUIKitPresentation.fulfill() } }
        let uiKitDelegate = PresenterDelegate(presenter: uiKitPresenter)
        MobileMessaging.messageHandlingDelegate = uiKitDelegate
        let message = makeMessage()
        message.appliedAction = .defaultAction

        service.handleAnyMessage(message) { _ in }

        await fulfillment(of: [unexpectedUIKitPresentation], timeout: 3.5)
        withExtendedLifetime(uiKitDelegate) {}
    }

    func testDeclinedTapDoesNotDismissOpenSwiftUIChatOrRoutePendingAction() async {
        let service = makeService(useNewDesign: true)
        let host = await MainActor.run {
            MMChatNotificationPresenter(shouldPresent: { $0.chatThreadId != "denied" })
        }
        let loadedChat = LoadedChat()
        let unexpectedNavigation = expectation(description: "Superseded or denied tap must not navigate")
        unexpectedNavigation.isInverted = true
        loadedChat.onOpenThread = { _ in unexpectedNavigation.fulfill() }
        let widget = service.chatWidget!

        await host.present(makeMessage(threadId: "pending"), widget: widget, using: service)
        let presentation = await MainActor.run { host.presentation }
        XCTAssertNotNil(presentation)
        await host.present(makeMessage(threadId: "denied"), widget: widget, using: service)
        let presentationAfterDenial = await MainActor.run { host.presentation }
        XCTAssertEqual(presentationAfterDenial?.id, presentation?.id)
        if let presentation {
            await MainActor.run { host.didBecomeReady(through: loadedChat, for: presentation.id) }
        }

        await fulfillment(of: [unexpectedNavigation], timeout: 0.2)
        withExtendedLifetime((host, loadedChat)) {}
    }

    func testNewerDeniedTapSupersedesOlderAsyncAuthorization() async {
        let service = makeService(useNewDesign: true)
        let olderRuleStarted = expectation(description: "Older authorization started")
        let host = await MainActor.run {
            MMChatNotificationPresenter(shouldPresent: { message in
                if message.chatThreadId == "older" {
                    olderRuleStarted.fulfill()
                    try? await Task.sleep(nanoseconds: 200_000_000)
                    return true
                }
                return false
            })
        }
        let widget = service.chatWidget!
        let older = Task {
            await host.present(makeMessage(threadId: "older"), widget: widget, using: service)
        }
        await fulfillment(of: [olderRuleStarted], timeout: 2)

        await host.present(makeMessage(threadId: "newer"), widget: widget, using: service)
        _ = await older.value

        let presentation = await MainActor.run { host.presentation }
        XCTAssertNil(presentation)
        withExtendedLifetime(host) {}
    }

    func testOpenChatKeywordUsesAsyncActionsOfLoadedChat() async {
        let service = makeService()
        let loadedChat = LoadedChat()
        let created = expectation(description: "Keyword creates a thread in loaded chat")
        loadedChat.onCreateThread = { created.fulfill() }
        service.webViewDelegate = loadedChat
        let message = makeMessage(threadId: nil, openChat: true, keyword: "support")
        message.appliedAction = .defaultAction

        service.handleAnyMessage(message) { _ in }

        await fulfillment(of: [created], timeout: 2)
    }

    func testDelegatedBroadcastKeywordStillCreatesThread() async {
        let service = makeService()
        let widget = service.chatWidget
        service.chatWidget = nil
        let loadedChat = LoadedChat()
        let created = expectation(description: "Broadcast keyword creates a thread")
        loadedChat.onCreateThread = { created.fulfill() }
        service.webViewDelegate = loadedChat
        let delegate = PresentationDelegate()
        let routed = expectation(description: "Broadcast tap reaches app without waiting for widget")
        delegate.onBroadcastChat = { _ in routed.fulfill() }
        MobileMessaging.messageHandlingDelegate = delegate
        let message = makeMessage(isChatMessage: false, threadId: nil, openChat: true, keyword: "support")
        message.appliedAction = .defaultAction

        service.handleAnyMessage(message) { _ in }

        await fulfillment(of: [routed], timeout: 0.5)
        service.chatWidget = widget
        await fulfillment(of: [created], timeout: 2)
        withExtendedLifetime((loadedChat, delegate)) {}
    }

    func testOpenChatWithoutKeywordOpensSingleThreadInLoadedChat() async {
        let service = makeService()
        let loadedChat = LoadedChat()
        let opened = expectation(description: "Keywordless open-chat action opens the single thread view")
        await MainActor.run { loadedChat.onOpenNewThread = { opened.fulfill() } }
        service.webViewDelegate = loadedChat
        let message = makeMessage(threadId: nil, openChat: true)
        message.appliedAction = .defaultAction

        service.handleAnyMessage(message) { _ in }

        await fulfillment(of: [opened], timeout: 2)
        withExtendedLifetime(loadedChat) {}
    }

    func testOpenChatWithoutKeywordDoesNotOpenNewThreadOnSingleThreadWidget() async {
        let service = makeService(multiThread: false)
        let loadedChat = LoadedChat()
        let unexpectedOpen = expectation(description: "Single-thread widget must not open a new thread")
        unexpectedOpen.isInverted = true
        await MainActor.run { loadedChat.onOpenNewThread = { unexpectedOpen.fulfill() } }
        service.webViewDelegate = loadedChat
        let message = makeMessage(threadId: nil, openChat: true)
        message.appliedAction = .defaultAction

        service.handleAnyMessage(message) { _ in }

        await fulfillment(of: [unexpectedOpen], timeout: 0.2)
        withExtendedLifetime(loadedChat) {}
    }

    func testOpenChatWithoutKeywordLeavesActionToPresentationDelegate() async {
        let service = makeService()
        let api = OpenNewThreadRecordingAPI()
        service.api = api
        let unexpectedSDKAction = expectation(description: "Delegate-owned action must not use SDK chat API")
        unexpectedSDKAction.isInverted = true
        await MainActor.run { api.onOpenNewThread = { unexpectedSDKAction.fulfill() } }
        let message = makeMessage(threadId: nil, openChat: true)
        message.appliedAction = .defaultAction
        let delegate = PresentationDelegate()
        let routed = expectation(description: "Keywordless open-chat routing finished")
        delegate.onBroadcastChat = { routedMessage in
            if routedMessage.messageId == message.messageId { routed.fulfill() }
        }
        MobileMessaging.messageHandlingDelegate = delegate

        service.handleAnyMessage(message) { _ in }

        await fulfillment(of: [routed], timeout: 2)
        await fulfillment(of: [unexpectedSDKAction], timeout: 0.2)
        withExtendedLifetime((delegate, api)) {}
    }

    func testKeywordlessOpenChatTapDoesNotBlockLaterNotificationTap() async {
        let service = makeService(useNewDesign: true)
        let loadedChat = LoadedChat()
        service.webViewDelegate = loadedChat
        let host = await MainActor.run { MMChatNotificationPresenter() }
        let firstThreadOpened = expectation(description: "Keywordless tap opens a thread")
        let laterNavigation = expectation(description: "Later tap opens its thread")
        let firstMessage = makeMessage(threadId: nil, openChat: true)
        await MainActor.run { loadedChat.onOpenNewThread = { firstThreadOpened.fulfill() } }
        loadedChat.onOpenThread = { _ in laterNavigation.fulfill() }
        let widget = service.chatWidget!

        await host.present(firstMessage, widget: widget, using: service)
        await fulfillment(of: [firstThreadOpened], timeout: 2)
        await host.present(makeMessage(threadId: "later-thread"), widget: widget, using: service)

        await fulfillment(of: [laterNavigation], timeout: 2)
        withExtendedLifetime((host, loadedChat)) {}
    }

    func testNonChatNotificationDoesNotOpenThreadInLoadedChat() async {
        let service = makeService()
        let loadedChat = LoadedChat()
        let unexpectedOpen = expectation(description: "Non-chat notification must not open a thread")
        unexpectedOpen.isInverted = true
        loadedChat.onOpenThread = { _ in unexpectedOpen.fulfill() }
        service.webViewDelegate = loadedChat
        let message = makeMessage(isChatMessage: false)
        message.appliedAction = .defaultAction

        service.handleAnyMessage(message) { _ in }

        await fulfillment(of: [unexpectedOpen], timeout: 0.2)
    }

    func testRejectedChatPresentationTimesOutAndFinishesRouting() async {
        let service = makeService(pushPresentationMode: .uikit)
        let presenter = await MainActor.run { UnresponsivePresenter() }
        let delegate = PresenterDelegate(presenter: presenter)
        MobileMessaging.messageHandlingDelegate = delegate
        let logger = ErrorLogger()
        let previousLogger = MobileMessaging.logger
        defer { MobileMessaging.logger = previousLogger }
        let presentationAttempted = expectation(description: "Chat presentation attempted")
        let presentationTimedOut = expectation(description: "Rejected presentation timed out")
        let routingFinished = expectation(description: "Thread routing continued after timeout")
        logger.onError = { message in
            if message.contains("timed out waiting for chat presentation") {
                presentationTimedOut.fulfill()
            } else if message.contains("Unable to open thread thread-123") {
                routingFinished.fulfill()
            }
        }
        MobileMessaging.logger = logger
        await MainActor.run { presenter.onPresent = { presentationAttempted.fulfill() } }
        let message = makeMessage()
        message.appliedAction = .defaultAction

        service.handleAnyMessage(message) { _ in }

        await fulfillment(of: [presentationAttempted], timeout: 2)
        // The production timeout starts when presentation is attempted, not when routing begins.
        await fulfillment(of: [presentationTimedOut, routingFinished], timeout: 10)
        await MainActor.run { presenter.pendingCompletion?() }
        try? await Task.sleep(nanoseconds: 200_000_000)
    }

    func testRejectedBroadcastPresentationDoesNotStartHiddenUIAction() async {
        let service = makeService()
        let api = OpenNewThreadRecordingAPI()
        service.api = api
        let unexpectedAPIAction = expectation(description: "UI-only action must not run in the API web view")
        unexpectedAPIAction.isInverted = true
        await MainActor.run { api.onOpenNewThread = { unexpectedAPIAction.fulfill() } }
        let presenter = await MainActor.run { UnresponsivePresenter() }
        MobileMessaging.messageHandlingDelegate = PresenterDelegate(presenter: presenter)
        let logger = ErrorLogger()
        let previousLogger = MobileMessaging.logger
        defer { MobileMessaging.logger = previousLogger }
        let presentationTimedOut = expectation(description: "Rejected broadcast presentation timed out")
        logger.onError = { message in
            if message.contains("timed out waiting for chat presentation") {
                presentationTimedOut.fulfill()
            }
        }
        MobileMessaging.logger = logger
        let message = makeMessage(isChatMessage: false, threadId: nil, openChat: true)
        message.appliedAction = .defaultAction

        service.handleAnyMessage(message) { _ in }

        await fulfillment(of: [presentationTimedOut], timeout: 7)
        await fulfillment(of: [unexpectedAPIAction], timeout: 0.2)
        await MainActor.run { presenter.pendingCompletion?() }
    }
}

// MARK: - ChatWidgetLoadCoordinator Tests

class ChatWidgetLoadCoordinatorTests: XCTestCase {

	override func setUp() async throws {
		try await super.setUp()
		await ChatWidgetLoadCoordinator.shared.resetForTesting()
	}

	// MARK: Single Slot Acquire/Release

	func testAcquireAndRelease_SlotIsAvailableAfterRelease() async {
		let slot = await ChatWidgetLoadCoordinator.shared.acquireLoadingSlot()

		let isLoadingAfterAcquire = await ChatWidgetLoadCoordinator.shared.isLoading
		XCTAssertTrue(isLoadingAfterAcquire)

		slot.release()
		try? await Task.sleep(nanoseconds: 50_000_000)

		let isLoadingAfterRelease = await ChatWidgetLoadCoordinator.shared.isLoading
		XCTAssertFalse(isLoadingAfterRelease)
	}

	// MARK: Concurrency — Second Handler Waits

	func testSecondAcquire_WaitsUntilFirstReleases() async {
		func waitUntil(_ condition: () async -> Bool) async -> Bool {
			let deadline = ProcessInfo.processInfo.systemUptime + 5
			while !(await condition()) {
				guard ProcessInfo.processInfo.systemUptime < deadline else { return false }
				try? await Task.sleep(nanoseconds: 10_000_000)
			}
			return true
		}

		let coordinator = ChatWidgetLoadCoordinator.shared
		let firstSlot = await coordinator.acquireLoadingSlot()
		let secondAcquired = expectation(description: "Second slot acquired")

		Task {
			let secondSlot = await coordinator.acquireLoadingSlot()
			secondSlot.release()
			secondAcquired.fulfill()
		}

		let secondIsWaiting = await waitUntil { await coordinator.waitingCount == 1 }
		XCTAssertTrue(secondIsWaiting, "One continuation should be waiting")
		let isStillLoading = await coordinator.isLoading
		XCTAssertTrue(isStillLoading, "Slot should still be held before release")

		firstSlot.release()
		await fulfillment(of: [secondAcquired], timeout: 5)
		let slotIsAvailable = await waitUntil { await !coordinator.isLoading }
		XCTAssertTrue(slotIsAvailable, "The second slot should be released")
	}

	// MARK: Multiple Waiters

	func testMultipleWaiters_AllUnblockedEventually() async {
		let allAcquired = expectation(description: "All three acquired")
		allAcquired.expectedFulfillmentCount = 3

		let firstSlot = await ChatWidgetLoadCoordinator.shared.acquireLoadingSlot()

		var tasks: [Task<Void, Never>] = []
		for _ in 0..<3 {
			tasks.append(Task {
				let slot = await ChatWidgetLoadCoordinator.shared.acquireLoadingSlot()
				allAcquired.fulfill()
				slot.release()
			})
		}

		// Let all three tasks suspend on the coordinator
		try? await Task.sleep(nanoseconds: 50_000_000)

		let waiterCount = await ChatWidgetLoadCoordinator.shared.waitingCount
		XCTAssertEqual(waiterCount, 3)

		// Release the original holder — each subsequent release unblocks the next waiter
		firstSlot.release()

		await fulfillment(of: [allAcquired], timeout: 3.0)
		for t in tasks { _ = await t.result }
	}

	// MARK: Idempotent Release

	func testDoubleRelease_IsIdempotent() async {
		let slot = await ChatWidgetLoadCoordinator.shared.acquireLoadingSlot()
		slot.release()
		slot.release() // second call must be a no-op (ChatWidgetLoadSlot guards with released flag)

		try? await Task.sleep(nanoseconds: 50_000_000)

		let isLoading = await ChatWidgetLoadCoordinator.shared.isLoading
		XCTAssertFalse(isLoading)
	}

	// MARK: ChatWidgetLoadSlot RAII

	func testSlotDeinit_ReleasesCoordinator() async {
		var slot: ChatWidgetLoadSlot? = await ChatWidgetLoadCoordinator.shared.acquireLoadingSlot()
		XCTAssertNotNil(slot)

		let isLoadingBeforeDeinit = await ChatWidgetLoadCoordinator.shared.isLoading
		XCTAssertTrue(isLoadingBeforeDeinit)

		// Nil the slot — its deinit calls release() which fires an async Task
		// that calls releaseLoadingSlot() on the coordinator.
		slot = nil

		// Give deinit's internal Task a moment to reach the actor
		try? await Task.sleep(nanoseconds: 50_000_000)

		let isLoading = await ChatWidgetLoadCoordinator.shared.isLoading
		XCTAssertFalse(isLoading, "Slot deinit should have released the coordinator loading slot")
	}

	// MARK: ChatWidgetLoadSlot Explicit Release

	func testSlotExplicitRelease_DoubleCallIsIdempotent() async {
		let slot = await ChatWidgetLoadCoordinator.shared.acquireLoadingSlot()

		slot.release()
		slot.release() // second call must be a no-op

		// Give the async Task inside release() time to run
		try? await Task.sleep(nanoseconds: 50_000_000)

		let isLoading = await ChatWidgetLoadCoordinator.shared.isLoading
		XCTAssertFalse(isLoading)
	}
}

// MARK: - ChatViewController Compose Bar Visibility Tests

@MainActor
class ChatViewControllerComposeBarVisibilityTests: MMTestCase {
	private func multiThreadWidget(id: String) -> ChatWidget {
		return ChatWidget(
			id: id,
			title: nil,
			primaryColor: nil,
			primaryTextColor: nil,
			backgroundColor: nil,
			multiThread: true,
			callsEnabled: false,
			themeNames: [],
			attachments: ChatWidgetAttachmentSettings(maxSize: 0, isEnabled: false, allowedExtensions: []),
			useNewDesign: false,
			lightPrimaryColor: nil,
			darkPrimaryColor: nil,
			defaultUiMode: nil
		)
	}

	private func singleThreadWidget(id: String) -> ChatWidget {
		return ChatWidget(
			id: id,
			title: nil,
			primaryColor: nil,
			primaryTextColor: nil,
			backgroundColor: nil,
			multiThread: false,
			callsEnabled: false,
			themeNames: [],
			attachments: ChatWidgetAttachmentSettings(maxSize: 0, isEnabled: false, allowedExtensions: []),
			useNewDesign: false,
			lightPrimaryColor: nil,
			darkPrimaryColor: nil,
			defaultUiMode: nil
		)
	}

	// Regression test for the race: didLoad's completion used to overwrite isComposeBarVisible
	// with a stale guess (`!widget.multiThread`) even after didChangeView had already reported the
	// live view state, hiding the composer when it should stay visible.
	func testDidLoad_CompletionFlushedAfterDidChangeViewEstablishedThreadState_DoesNotStompComposeBarVisible() async {
		let vc = MMChatViewController()
		_ = vc.view

		vc.didLoad(multiThreadWidget(id: "test-widget-1"))
		vc.didChangeView(.thread)

		try? await Task.sleep(nanoseconds: 100_000_000) // let triggerPendingActions's async flush run

		XCTAssertTrue(vc.isComposeBarVisible, "Compose bar should remain visible: didLoad's completion must not stomp the live state set by didChangeView")
	}

	func testDidLoad_CompletionFlushedWhileStateStillUnknown_HidesComposeBarForMultiThreadWidget() async {
		let vc = MMChatViewController()
		_ = vc.view

		vc.didLoad(multiThreadWidget(id: "test-widget-2"))

		try? await Task.sleep(nanoseconds: 100_000_000)

		XCTAssertFalse(vc.isComposeBarVisible)
	}

	func testDidChangeView_SingleThreadWidget_ComposeBarAlwaysVisible() {
		let vc = MMChatViewController()
		_ = vc.view
		vc.didLoad(singleThreadWidget(id: "single"))

		vc.didChangeView(.loading)

		XCTAssertTrue(vc.isComposeBarVisible)
		XCTAssertFalse(vc.isChattingInMultithread)
	}

	func testDidChangeView_MultiThreadWidget_ComposeBarVisibleOnlyInThreadStates() {
		let vc = MMChatViewController()
		_ = vc.view
		vc.didLoad(multiThreadWidget(id: "multi"))

		vc.didChangeView(.threadList)
		XCTAssertFalse(vc.isComposeBarVisible)

		vc.didChangeView(.thread)
		XCTAssertTrue(vc.isComposeBarVisible)
		XCTAssertTrue(vc.isChattingInMultithread)

		vc.didChangeView(.singleThreadMode)
		XCTAssertTrue(vc.isComposeBarVisible)

		vc.didChangeView(.closedThread)
		XCTAssertFalse(vc.isComposeBarVisible)
		XCTAssertTrue(vc.isChattingInMultithread)
	}
}

// MARK: - URL.chatFilename Tests

class URLChatFilenameTests: MMTestCase {
	func testChatFilename_SingleExtension_ReturnsTimestampedNameWithSameExtension() {
		let url = URL(fileURLWithPath: "IMG_0001.MOV")
		let result = url.chatFilename
		XCTAssertNotNil(result)
		XCTAssertNotEqual(result, url.lastPathComponent)
		XCTAssertTrue(result!.hasSuffix(".MOV"))
	}

	func testChatFilename_MultiDotExtension_UsesLastComponentAsExtension() {
		let url = URL(fileURLWithPath: "archive.tar.gz")
		let result = url.chatFilename
		XCTAssertNotNil(result)
		XCTAssertTrue(result!.hasSuffix(".gz"))
	}

	func testChatFilename_NoExtension_ReturnsOriginalNameUnchanged() {
		let url = URL(fileURLWithPath: "README")
		XCTAssertEqual(url.chatFilename, "README")
	}
}

// MARK: - ChatAttachmentPicker Origin Detection Tests

private class MockChatAttachmentPickerDelegate: ChatAttachmentPickerDelegate {
	var receivedFilename: String?
	var receivedData: Data?

	func didSelect(filename: String?, data: Data) {
		receivedFilename = filename
		receivedData = data
	}
	func permissionNotGranted(permissionKeys: [String]?) {}
	func validateAttachmentSize(size: Int) -> Bool { return true }
	func attachmentSizeExceeded() {}
}

private class FakeCameraImagePickerController: UIImagePickerController {
	override var sourceType: UIImagePickerController.SourceType {
		get { .camera }
		set { /* no-op: avoids "Source type not available" crash on simulator */ }
	}
}

class ChatAttachmentPickerOriginTests: MMTestCase {
	private func makeTempFile(named name: String) -> URL {
		let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(name)
		try? "dummy".data(using: .utf8)?.write(to: url)
		return url
	}

	func testImagePicker_FromCamera_RenamesFilenameToTimestamp() {
		let delegate = MockChatAttachmentPickerDelegate()
		let sut = ChatAttachmentPicker(delegate: delegate, allowedContentTypes: [])
		let fileURL = makeTempFile(named: "MyClip.mov")
		let picker = FakeCameraImagePickerController()

		sut.imagePickerController(picker, didFinishPickingMediaWithInfo: [.mediaURL: fileURL])

		XCTAssertNotNil(delegate.receivedFilename)
		XCTAssertNotEqual(delegate.receivedFilename, "MyClip.mov")
		XCTAssertTrue(delegate.receivedFilename?.hasSuffix(".mov") ?? false)
	}

	func testImagePicker_FromPhotoLibrary_KeepsOriginalFilename() {
		let delegate = MockChatAttachmentPickerDelegate()
		let sut = ChatAttachmentPicker(delegate: delegate, allowedContentTypes: [])
		let fileURL = makeTempFile(named: "MyClip.mov")
		let picker = UIImagePickerController()
		picker.sourceType = .photoLibrary

		sut.imagePickerController(picker, didFinishPickingMediaWithInfo: [.mediaURL: fileURL])

		XCTAssertEqual(delegate.receivedFilename, "MyClip.mov")
	}

	func testDocumentPicker_KeepsOriginalFilename() {
		let delegate = MockChatAttachmentPickerDelegate()
		let sut = ChatAttachmentPicker(delegate: delegate, allowedContentTypes: [])
		let fileURL = makeTempFile(named: "Report.pdf")
		let documentPicker = UIDocumentPickerViewController(forOpeningContentTypes: [])

		sut.documentPicker(documentPicker, didPickDocumentAt: fileURL)

		XCTAssertEqual(delegate.receivedFilename, "Report.pdf")
	}
}

// MARK: - Attachment preview error handling

@MainActor
class ChatAttachmentPreviewErrorTests: MMTestCase {
	func testShowError_HidesContentAndNotifiesEveryTime() {
		let preview = ChatAttachmentImagePreview(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
		var failureCount = 0
		preview.onPreviewFailure = { failureCount += 1 }

		preview.showError()
		preview.showError()

		XCTAssertFalse(preview.errorView.isHidden)
		XCTAssertEqual(preview.contentView?.isHidden, true)
		XCTAssertEqual(failureCount, 2)
	}

	func testImagePreview_UndecodableDataShowsTheError() {
		let preview = ChatAttachmentImagePreview(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
		var didFail = false
		preview.onPreviewFailure = { didFail = true }

		preview.showContentFrom(responseData: MMDownloadResult(value: Data("not an image".utf8), destinationURL: nil, error: nil))

		XCTAssertTrue(didFail)
		XCTAssertFalse(preview.errorView.isHidden)
	}

	func testPreviewController_RenderingFailureDisablesSharingAndStaysOnScreen() {
		// Loading the view starts the download: a missing local file keeps the test off the network
		let missingFileURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
		let attachment = ChatWebAttachment(url: missingFileURL, typeString: "IMAGE", fileName: nil)!
		let navigationController = AttachmentPreviewController.makeRootInNavigationController(forAttachment: attachment)
		let controller = navigationController.viewControllers.first as! AttachmentPreviewController
		_ = controller.view

		let downloadResult = MMDownloadResult(value: Data("not an image".utf8), destinationURL: nil, error: nil)
		controller.responseData = downloadResult
		controller.shareButtonItem.isEnabled = true
		controller.contentView.showContentFrom(responseData: downloadResult)

		XCTAssertNil(controller.responseData)
		XCTAssertFalse(controller.shareButtonItem.isEnabled)
		XCTAssertFalse(controller.contentView.errorView.isHidden)
		XCTAssertFalse(controller.contentView.activityIndicatior.isAnimating)
		XCTAssertNil(navigationController.presentingViewController) // nothing dismissed it, nor presented anything else
	}
}

// MARK: - Chat script messages

@MainActor
class ChatViewChangedScriptMessageTests: MMTestCase {
	func testUIKitChatPostsKnownViewStateNotification() async throws {
		try await assertViewStateNotification(from: MMChatViewController(), viewString: "THREAD", expectedValue: "THREAD")
	}

	func testUIKitChatSkipsUnknownViewStateNotification() async throws {
		try await assertViewStateNotification(from: MMChatViewController(), viewString: "FUTURE_VIEW_STATE", expectedValue: nil)
	}

	func testSwiftUIChatPostsKnownViewStateNotification() async throws {
		try await assertViewStateNotification(from: ChatSwiftUICoordinator(), viewString: "THREAD_LIST", expectedValue: "THREAD_LIST")
	}

	func testSwiftUIChatSkipsUnknownViewStateNotification() async throws {
		try await assertViewStateNotification(from: ChatSwiftUICoordinator(), viewString: "FUTURE_VIEW_STATE", expectedValue: nil)
	}

	func testLiveChatAPIDoesNotPostViewStateNotification() async {
		let notification = XCTNSNotificationExpectation(
			name: Notification.Name(rawValue: MMNotificationInAppChatViewChanged)
		)
		notification.isInverted = true

		let api = MMInAppChatWidgetAPI()
		let receivedEvent = expectation(description: "The API receives the widget view change")
		let webView = loadViewChange("THREAD") { type, message in
			api.onEvent(type: type, jsMessage: message)
			receivedEvent.fulfill()
		}
		defer { webView.stopLoading() }

		await fulfillment(of: [receivedEvent], timeout: 5)
		await fulfillment(of: [notification], timeout: 0.2)
	}

	private func assertViewStateNotification(
		from delegate: ChatWebViewDelegate,
		viewString: String,
		expectedValue: String?
	) async throws {
		let mobileMessaging = try XCTUnwrap(MMTestCase.stubbedMMInstanceWithApplicationCode(
			MMTestConstants.kTestCorrectApplicationCode
		))
		_ = mobileMessaging.withInAppChat()
		MobileMessaging.inAppChat?.restoreWebViewDelegate(delegate)
		defer { MobileMessaging.inAppChat?.restoreWebViewDelegate(nil) }

		let notification = expectation(
			forNotification: Notification.Name(rawValue: MMNotificationInAppChatViewChanged),
			object: nil
		) {
			if let expectedValue {
				XCTAssertEqual($0.userInfo?[MMNotificationKeyInAppChatViewChanged] as? String, expectedValue)
			}
			return true
		}
		notification.isInverted = expectedValue == nil

		let receivedEvent = expectation(description: "The chat view receives the widget view change")
		let eventHandler = ChatViewEventHandler()
		let webView = loadViewChange(viewString) { type, message in
			eventHandler.onEvent(type: type, jsMessage: message)
			receivedEvent.fulfill()
		}
		defer { webView.stopLoading() }

		await fulfillment(of: [receivedEvent], timeout: 5)
		await fulfillment(of: [notification], timeout: expectedValue == nil ? 0.2 : 5)
	}

	private func loadViewChange(_ viewString: String, onEvent: @escaping (JSMessageType, JSMessage) -> Void) -> ChatWebView {
		let webView = ChatWebView(frame: .zero)
		webView.scriptHandler.onChatEvent = onEvent
		webView.loadHTMLString("""
			<script>window.webkit.messageHandlers.onViewChanged.postMessage("\(viewString)");</script>
			""", baseURL: nil)
		return webView
	}
}

// MARK: - Attachment preview JS event handling

@MainActor
class ChatViewEventHandlerAttachmentPreviewTests: MMTestCase {
	private final class PreviewRecordingDelegate: ChatWebViewDelegate {
		var openedAttachments: [ChatWebAttachment] = []

		func didLoad(_ widget: ChatWidget) {}
		func didReceive(_ errors: MMChatRemoteError) {}
		func didDetectWrongSetup(_ localError: MMChatLocalError) {}
		func didEnableControls(_ enabled: Bool) {}
		func didShowComposeBar(_ visible: Bool) {}
		func didOpenPreview(forAttachment attachment: ChatWebAttachment) { openedAttachments.append(attachment) }
		func didChangeView(_ state: MMChatWebViewState) {}
		func sendContextualData(_ contextualData: ContextualData) async throws {}
	}

	private final class StubScriptMessage: WKScriptMessage {
		private let stubBody: Any
		init(body: Any) { self.stubBody = body }
		override var body: Any { stubBody }
	}

	private func previewMessage(type: String) -> AttachmentPreviewJSMessage {
		AttachmentPreviewJSMessage(message: StubScriptMessage(body: [
			ChatAPIKeys.JSMessageKeys.attachmentUrl: "https://example.com/file.pdf",
			ChatAPIKeys.JSMessageKeys.attachmentType: type,
			ChatAPIKeys.JSMessageKeys.attachmentCaption: "file.pdf"
		] as [String: AnyObject]))!
	}

	override func setUp() {
		super.setUp()
		MMTestCase.startWithCorrectApplicationCode()
		_ = mobileMessagingInstance.withInAppChat()
	}

	override func tearDown() {
		MobileMessaging.inAppChat?.restoreWebViewDelegate(nil)
		super.tearDown()
	}

	func testOpenAttachmentPreview_SupportedType_IsForwardedToTheDelegate() {
		let delegate = PreviewRecordingDelegate()
		MobileMessaging.inAppChat?.restoreWebViewDelegate(delegate)

		ChatViewEventHandler().onEvent(type: .openAttachmentPreview, jsMessage: previewMessage(type: "DOCUMENT"))

		XCTAssertEqual(delegate.openedAttachments.count, 1)
		XCTAssertEqual(delegate.openedAttachments.first?.type, .document)
		XCTAssertEqual(delegate.openedAttachments.first?.fileName, "file.pdf")
	}

	func testOpenAttachmentPreview_UnsupportedType_IsIgnored() {
		let delegate = PreviewRecordingDelegate()
		MobileMessaging.inAppChat?.restoreWebViewDelegate(delegate)

		ChatViewEventHandler().onEvent(type: .openAttachmentPreview, jsMessage: previewMessage(type: "AUDIO"))

		XCTAssertTrue(delegate.openedAttachments.isEmpty)
	}

	func testOpenAttachmentPreview_WithoutDelegate_DoesNothing() {
		MobileMessaging.inAppChat?.restoreWebViewDelegate(nil)

		// Only logged: there is no screen to show the preview on
		ChatViewEventHandler().onEvent(type: .openAttachmentPreview, jsMessage: previewMessage(type: "IMAGE"))
	}
}

// MARK: - Attachment preview presentation

@MainActor
class ChatViewControllerAttachmentPreviewTests: MMTestCase {
	func testDidOpenPreview_WhenNotInAWindow_PresentsNothing() {
		let vc = MMChatViewController()
		_ = vc.view

		vc.didOpenPreview(forAttachment: ChatWebAttachment(
			url: URL(string: "https://example.com/file.pdf")!, typeString: "DOCUMENT", fileName: nil)!)

		XCTAssertNil(vc.presentedViewController)
	}
}
