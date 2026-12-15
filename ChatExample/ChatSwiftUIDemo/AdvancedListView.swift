//
//  ChatSwiftUIDemo/ChatSwiftUIDemo/AdvancedListView.swift
//  ChatSwiftUIDemo
//
//  Copyright (c) 2016-2026 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

import SwiftUI
import MobileMessaging
import InAppChat
import WebRTCUI

@available(iOS 16, *)
struct AdvancedListView: SwiftUI.View {
    @Binding var allowOpeningChatFromNotifications: Bool
    @State private var resultMessage: String?
    @State private var showResult = false

    var body: some SwiftUI.View {
        List {
            Toggle(isOn: $allowOpeningChatFromNotifications) {
                DemoRow(
                    icon: "bell.badge.fill",
                    title: "Allow opening chat from notifications")
            }

            Button {
                stopCalls()
            } label: {
                DemoRow(
                    icon: "phone.down.fill",
                    title: "Stop calls",
                    subtitle: "Suspends the WebRTC service, and no calls will be received.")
            }
            
            Button {
                restartCalls()
            } label: {
                DemoRow(
                    icon: "phone.arrow.up.right.fill",
                    title: "Restart calls",
                    subtitle: "Restarts the WebRTC service. It requires several seconds to apply.")
            }

            NavigationLink {
                SetLanguageView()
            } label: {
                DemoRow(
                    icon: "globe",
                    title: "Set language",
                    subtitle: "Allows you to changes the localisation in widget and composer.")
            }

            NavigationLink {
                SendContextualDataView(onResult: present)
            } label: {
                DemoRow(
                    icon: "doc.text.fill",
                    title: "Send contextual data",
                    subtitle: "It caches a metadata to be sent to chat threads.")
            }

            NavigationLink {
                AuthenticatedChatView()
            } label: {
                DemoRow(
                    icon: "lock.shield.fill",
                    title: "Authenticated chat",
                    subtitle: "Allows you to test the JWT authenticated chat capability.")
            }

            NavigationLink {
                PersonalizeView(onResult: present)
            } label: {
                DemoRow(
                    icon: "person.fill",
                    title: "Personalize",
                    subtitle: "For converting an anonymous user to a recognised lead user.")
            }

            Button {
                depersonalize()
            } label: {
                DemoRow(
                    icon: "person.slash.fill",
                    tint: .orange,
                    title: "Depersonalize",
                    subtitle: "Revert personalisation and anonymise the user.")
            }
        }
        .listStyle(.plain)
        .safeAreaInset(edge: .bottom) {
            InfobipLogoFooter()
        }
        .navigationTitle("LiveChat Example")
        .buttonStyle(.plain)
        .alert("Result", isPresented: $showResult) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(resultMessage ?? "")
        }
    }

    private func present(_ message: String) {
        resultMessage = message
        showResult = true
    }

    private func restartCalls() {
        MobileMessaging.webRTCService?.configurationId = webrtcConfigurationId
        MobileMessaging.webRTCService?.identityMode = .inAppChat
        MobileMessaging.webRTCService?.start { result in
            present("Calls started: \(result)")
        }
    }

    private func stopCalls() {
        MobileMessaging.webRTCService?.stopService { result in
            present("Calls stopped: \(result)")
        }
    }

    private func depersonalize() {
        DemoChatJWTIdentity.beginIdentityChange()
        Task {
            do {
                let result = try await MobileMessaging.depersonalize()
                present("Depersonalize result: \(result.rawValue)")
            } catch {
                present("Depersonalize failed: \(error.localizedDescription)")
            }
        }
    }
}
