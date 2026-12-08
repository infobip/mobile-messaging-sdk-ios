//
//  ChatSwiftUIDemo/ChatSwiftUIDemo/LegacyChatScreen.swift
//  ChatSwiftUIDemo
//
//  Copyright (c) 2016-2026 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

import SwiftUI
import InAppChat
import LiveChatUI

struct LegacyChatScreen: SwiftUI.View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var systemColorScheme
    @State private var chat = ChatViewControllerReference()
    @State private var mode: LCUIChatTheme.ColorMode
    @State private var chatLayoutDirection: LayoutDirection = MMLanguage.sessionLanguage.isRightToLeft ? .rightToLeft : .leftToRight

    init(initialMode: LCUIChatTheme.ColorMode) {
        _mode = State(initialValue: initialMode)
    }

    private var colorScheme: ColorScheme {
        switch mode {
        case .dark: return .dark
        case .light: return .light
        case .auto: return systemColorScheme
        }
    }

    private var isDark: Bool {
        colorScheme == .dark
    }

    var body: some SwiftUI.View {
        LegacyChatRepresentable(chat: chat)
            .background((isDark ? LCUIChatTheme.Colors.dark.background : LCUIChatTheme.Colors.light.background).ignoresSafeArea())
            .preferredColorScheme(mode == .auto ? nil : colorScheme)
            .toolbarColorScheme(mode == .auto ? nil : colorScheme, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .navigationBarBackButtonHidden(true)
            .environment(\.layoutDirection, chatLayoutDirection)
            .onAppear {
                mode = MobileMessaging.inAppChat?.uiMode ?? .auto
                chatLayoutDirection = MMLanguage.sessionLanguage.isRightToLeft ? .rightToLeft : .leftToRight
            }
            .onReceive(NotificationCenter.default.publisher(for: MMInAppChatService.uiModeDidChangeNotification)) { _ in
                mode = MobileMessaging.inAppChat?.uiMode ?? .auto
            }
            .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name(rawValue: "com.mobile-messaging.chat.settings.updated"))) { _ in
                chatLayoutDirection = MMLanguage.sessionLanguage.isRightToLeft ? .rightToLeft : .leftToRight
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        // `false` means the chat went back to its threads list internally
                        if chat.viewController?.onCustomBackPressed() ?? true {
                            dismiss()
                        }
                    } label: {
                        Image(systemName: "chevron.backward")
                    }
                }
            }
    }
}

final class ChatViewControllerReference {
    weak var viewController: MMChatViewController?
}

private struct LegacyChatRepresentable: UIViewControllerRepresentable {
    let chat: ChatViewControllerReference

    func makeUIViewController(context: Context) -> MMChatViewController {
        let viewController = MMChatViewController.makeChildNavigationViewController()
        chat.viewController = viewController
        return viewController
    }

    func updateUIViewController(_ uiViewController: MMChatViewController, context: Context) {}
}
