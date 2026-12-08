//
//  ChatSwiftUIDemo/ChatSwiftUIDemo/ShowChatListView.swift
//  ChatSwiftUIDemo
//
//  Copyright (c) 2016-2026 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

import SwiftUI
import InAppChat
import LiveChatUI

@available(iOS 16, *)
enum DemoChatSettings {
    static let flat = LCUIChatSettings(
        theme: LCUIChatTheme(layout: LCUIChatTheme.Layout(prefersLiquidGlass: false)),
        texts: .mmLocalizedDefault)

    // Use one settings value in both MMChatSwiftUIView(settings:) and the root
    // mmChatNotificationPresentation(settings:) so notification taps keep your chat's appearance.
    // For example, replace `flat` with your own shared value:
    // static let branded = LCUIChatSettings(
    //     theme: LCUIChatTheme(lightPrimaryColor: .orange),
    //     texts: .mmLocalizedDefault)
}

@available(iOS 16, *)
struct ShowChatListView: SwiftUI.View {
    private enum Destination: CaseIterable {
        case liquidGlass, flat, customComposer, callbacks, darkMode, legacy, legacyDarkMode

        var interfaceStyle: UIUserInterfaceStyle {
            self == .darkMode || self == .legacyDarkMode ? .dark : .light
        }

        var icon: String {
            switch self {
            case .liquidGlass: return "sparkles"
            case .flat: return "rectangle.fill"
            case .customComposer: return "text.cursor"
            case .callbacks: return "bell.badge.fill"
            case .darkMode: return "moon.fill"
            case .legacy: return "clock.arrow.circlepath"
            case .legacyDarkMode: return "moon.stars.fill"
            }
        }

        var title: String {
            switch self {
            case .liquidGlass: return "Show chat (translucent)"
            case .flat: return "Show chat (opaque)"
            case .customComposer: return "Show chat (injected composer)"
            case .callbacks: return "Show chat (with callbacks)"
            case .darkMode: return "Show chat (dark mode)"
            case .legacy: return "Legacy chat"
            case .legacyDarkMode: return "Legacy chat (dark mode)"
            }
        }

        var subtitle: String {
            switch self {
            case .liquidGlass: return "Liquid Glass enabled."
            case .flat: return "Liquid Glass disabled."
            case .customComposer: return "Minimal custom composer with staged attachments and captions."
            case .callbacks: return "Example of per-view state, unread count and exception handling (see console logs)."
            case .darkMode: return "Dark color mode enabled."
            case .legacy: return "Old MMChatViewController (UIKit)."
            case .legacyDarkMode: return "Old MMChatViewController (UIKit), dark color mode."
            }
        }
    }

    @State private var destination: Destination?

    var body: some SwiftUI.View {
        List {
            ForEach(Destination.allCases, id: \.self) { item in
                Button {
                    // Set this before pushing: the new-design view reads it during its appearance setup.
                    MobileMessaging.inAppChat?.interfaceStyle = item.interfaceStyle
                    destination = item
                } label: {
                    HStack {
                        DemoRow(icon: item.icon, title: item.title, subtitle: item.subtitle)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .listStyle(.plain)
        .safeAreaInset(edge: .bottom) {
            InfobipLogoFooter()
        }
        .navigationTitle("LiveChat Example")
        .navigationDestination(isPresented: Binding(
            get: { destination != nil },
            set: { if !$0 { destination = nil } }
        )) {
            destinationView
        }
    }

    @ViewBuilder
    private var destinationView: some SwiftUI.View {
        switch destination {
        case .liquidGlass: LiquidGlassChatScreen()
        case .flat: FlatChatScreen()
        case .customComposer: CustomComposerChatScreen()
        case .callbacks: CallbacksChatScreen()
        case .darkMode: DarkModeChatScreen()
        case .legacy, .legacyDarkMode:
            LegacyChatScreen(initialMode: MobileMessaging.inAppChat?.uiMode ?? .auto)
                .navigationBarTitleDisplayMode(.inline)
        case nil: EmptyView()
        }
    }
}

@available(iOS 16, *)
private struct LiquidGlassChatScreen: SwiftUI.View {
    var body: some SwiftUI.View {
        MMChatSwiftUIView(settings: LCUIChatSettings(theme: LCUIChatTheme(layout: LCUIChatTheme.Layout(prefersLiquidGlass: true)), texts: .mmLocalizedDefault))
    }
}

@available(iOS 16, *)
private struct FlatChatScreen: SwiftUI.View {
    var body: some SwiftUI.View {
        MMChatSwiftUIView(settings: DemoChatSettings.flat)
    }
}

@available(iOS 16, *)
private struct DarkModeChatScreen: SwiftUI.View {
    var body: some SwiftUI.View {
        MMChatSwiftUIView()
    }
}

@available(iOS 16, *)
private struct CustomComposerChatScreen: SwiftUI.View {
    var body: some SwiftUI.View {
        MMChatSwiftUIView(composer: MinimalChatComposerView.self)
    }
}

@available(iOS 16, *)
private struct CallbacksChatScreen: SwiftUI.View {
    @State private var unreadCount = 0
    @State private var isChatEnabled = false
    @State private var actions: MMChatSwiftUIViewActions?
    var body: some SwiftUI.View {
        MMChatSwiftUIView(callbacks: MMChatSwiftUIViewCallbacks(
            onChatStateChange: { state in
                print("Chat state changed to \(state)")
            },
            onChatEnabled: { enabled in
                isChatEnabled = enabled
            },
            onUnreadMessagesCountChange: { count in
                unreadCount = count
            },
            onChatException: { exception in
                print("Chat exception: \(exception.message ?? exception.name ?? "unknown")")
                return .displayDefaultAlert
            },
            // `onBackAction` is left unset on purpose: setting it replaces the default navigation from a thread back to the
            // threads list, so only provide it when handling multithread navigation yourself.
            onMakeActions: { actions = $0 }
        ))
        .overlay(alignment: .top) {
            if !isChatEnabled {
                Text("Connecting…")
                    .font(.footnote)
                    .padding(6)
                    .background(.thinMaterial, in: Capsule())
            }
        }
        .navigationTitle(unreadCount > 0 ? "Chat (\(unreadCount) unread)" : "Chat")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("Set dark mode") {
                        MobileMessaging.inAppChat?.setUIMode(.dark)
                    }
                    Button("Set brand theme") {
                        Task { try? await actions?.setWidgetTheme("dark") }
                    }
                    Button("Switch to French") {
                        Task { try? await actions?.setLanguage(.fr) }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
    }
}
