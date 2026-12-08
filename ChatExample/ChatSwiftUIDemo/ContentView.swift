//
//  ChatSwiftUIDemo/ChatSwiftUIDemo/ContentView.swift
//  ChatSwiftUIDemo
//
//  Copyright (c) 2016-2026 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

import SwiftUI
import MobileMessaging
import InAppChat

private enum DemoSegment: String, CaseIterable {
    case showChat = "Show chat"
    case advanced = "Advanced"
}

@MainActor
private final class NotificationChatAccess: ObservableObject {
    @Published var isAllowed = true
}

struct ContentView: SwiftUI.View {
    @State private var segment: DemoSegment = .showChat
    @State private var chatLayoutDirection: LayoutDirection = MMLanguage.sessionLanguage.isRightToLeft ? .rightToLeft : .leftToRight
    @StateObject private var notificationChatAccess = NotificationChatAccess()

    var body: some SwiftUI.View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("", selection: $segment) {
                    ForEach(DemoSegment.allCases, id: \.self) { segment in
                        Text(segment.rawValue).tag(segment)
                    }
                }
                .pickerStyle(.segmented)
                .padding()

                Group {
                    if #available(iOS 16, *) {
                        switch segment {
                        case .showChat:
                            ShowChatListView()
                        case .advanced:
                            AdvancedListView(allowOpeningChatFromNotifications: $notificationChatAccess.isAllowed)
                        }
                    } else {
                        Text("Requires iOS 16 or later")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("InAppChat Demo")
            .navigationBarTitleDisplayMode(.inline)
        }
        // The NavigationStack places its toolbar buttons, so its direction must match the chat language.
        .environment(\.layoutDirection, chatLayoutDirection)
        .onAppear {
            chatLayoutDirection = MMLanguage.sessionLanguage.isRightToLeft ? .rightToLeft : .leftToRight
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name(rawValue: "com.mobile-messaging.chat.settings.updated"))) { _ in
            chatLayoutDirection = MMLanguage.sessionLanguage.isRightToLeft ? .rightToLeft : .leftToRight
        }
        // Notification taps present a separate chat, using the same appearance as the flat demo.
        .mmChatNotificationPresentation(settings: DemoChatSettings.flat) { _ in
            notificationChatAccess.isAllowed
        }
    }
}

#Preview {
    ContentView()
}
