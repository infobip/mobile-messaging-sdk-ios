// swift-tools-version: 5.8
// 
//  Package.swift
//  MobileMessaging
//
//  Copyright (c) 2016-2025 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

import PackageDescription

let package = Package(
    name: "InfobipMobileMessaging",
    defaultLocalization: "en",
    platforms: [
        .iOS(.v15)
    ],
    products: [
        .library(
            name: "MobileMessaging",
            targets: ["MobileMessaging", "MobileMessagingObjC"]
        ),
        .library(
            name: "MobileMessagingLogging",
            targets: ["MobileMessagingLogging"]
        ),
        .library(
            name: "MobileMessagingInbox",
            targets: ["MobileMessagingInbox"]
        ),
        .library(
            name: "InAppChat",
            targets: ["InAppChat"]
        ),
        .library(
            name: "WebRTCUI",
            targets: ["WebRTCUI"]
        ),
        .library(
            name: "MobileMessagingNotificationExtension",
            targets: ["MobileMessagingNotificationExtension"]
        )
    ],
    dependencies: [
        .package(url: "https://github.com/infobip/infobip-rtc-ios.git", exact: "2.6.19"),
        .package(url: "https://github.com/infobip/infobip-mobile-ui-ios.git", exact: "1.0.16"),
        .package(url: "https://github.com/CocoaLumberjack/CocoaLumberjack.git", from: "3.10.0"),
        .package(url: "https://github.com/infobip/infobip-mobile-livechat-ui-ios.git", exact: "1.0.0")
    ],
    targets: [
        .target(
            name: "MobileMessaging",
            dependencies: ["MobileMessagingObjC"],
            path: "Classes/MobileMessaging",
            resources: [.process("Resources/InteractiveNotifications/PredefinedNotificationCategories.plist"),
                        .copy("Resources/PrivacyInfo.xcprivacy")]
        ),
        .target(
            name: "MobileMessagingObjC",
            path: "Classes/MobileMessagingObjC",
            publicHeadersPath: "Headers"
        ),
        .target(
            name: "MobileMessagingInbox",
            dependencies: ["MobileMessaging"],
            path: "Classes/Inbox"
        ),
        .target(
            name: "InAppChat",
            dependencies: [
                "MobileMessaging",
                .product(name: "LiveChatUI", package: "infobip-mobile-livechat-ui-ios")
            ],
            path: "Classes/Chat",
            resources: [.copy("Resources/ChatConnector.html")]
        ),
        .target(
            name: "WebRTCUI",
            dependencies: [
                "MobileMessaging",
                .product(name: "InfobipRTC", package: "infobip-rtc-ios"),
                .product(name: "IBWebRTC", package: "infobip-rtc-ios"),
                .product(name: "InfobipMobileUI", package: "infobip-mobile-ui-ios")
            ],
            path: "Classes/WebRTCUI",
            cSettings: [.define("WEBRTCUI_ENABLED")],
            swiftSettings: [.define("WEBRTCUI_ENABLED")]
        ),
        .target(
            name: "MobileMessagingLogging",
            dependencies: ["CocoaLumberjack", "MobileMessaging"],
            path: "Classes/Logging"
        ),
        .target(
            name: "MobileMessagingNotificationExtension",
            dependencies: [],
            path: "Classes/NotificationExtension"
        ),
    ]
)
