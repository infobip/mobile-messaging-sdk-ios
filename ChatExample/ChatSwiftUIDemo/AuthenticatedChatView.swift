//
//  ChatSwiftUIDemo/ChatSwiftUIDemo/AuthenticatedChatView.swift
//  ChatSwiftUIDemo
//
//  Copyright (c) 2016-2026 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

import SwiftUI
import MobileMessaging
import InAppChat

private enum IdentityKind: String, CaseIterable {
    case email = "Email"
    case phone = "Phone"
    case externalUserId = "External ID"

    var jwtMode: String {
        switch self {
        case .email: return "email"
        case .phone: return "msisdn"
        case .externalUserId: return "externalPersonId"
        }
    }
}

@available(iOS 16, *)
struct AuthenticatedChatView: SwiftUI.View {
    @State private var identity = "dsa@asd.com"
    @State private var identityKind: IdentityKind = .email
    @State private var fullName = "John Smith"
    @State private var keepAsLead = false
    @State private var presentedChat = false
    @State private var errorMessage: String?
    @State private var showError = false

    var body: some SwiftUI.View {
        Form {
            Section("Identity") {
                Picker("Type", selection: $identityKind) {
                    ForEach(IdentityKind.allCases, id: \.self) { kind in
                        Text(kind.rawValue).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
                TextField("Identity", text: $identity)
            }
            Section("Profile") {
                TextField("Full name", text: $fullName)
                Toggle("Keep as lead", isOn: $keepAsLead)
            }
            Section {
                Button("Authenticate & open chat") {
                    authenticateAndPresentChat()
                }
            }
        }
        .navigationTitle("Authenticated chat")
        .sheet(isPresented: $presentedChat) {
            NavigationStack {
                // AppDelegate.getJWT() supplies both this sheet and chat opened from a push.
                MMChatSwiftUIView()
            }
        }
        .alert("Authentication failed", isPresented: $showError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func authenticateAndPresentChat() {
        let emails = identityKind == .email ? [identity] : nil
        let phones = identityKind == .phone ? [identity] : nil
        let externalId = identityKind == .externalUserId ? identity : nil
        guard let userIdentity = MMUserIdentity(phones: phones, emails: emails, externalUserId: externalId) else { return }
        let jwtIdentity = DemoChatJWTIdentity(mode: identityKind.jwtMode, identifier: identity)

        let nameComponents = fullName.components(separatedBy: " ")
        let attributes = MMUserAttributes(firstName: nameComponents.first, middleName: nil, lastName: nameComponents.last, tags: nil, gender: nil, birthday: nil, customAttributes: nil)

        let identityChange = DemoChatJWTIdentity.beginIdentityChange()
        Task {
            do {
                try await MobileMessaging.personalize(forceDepersonalize: true, keepAsLead: keepAsLead, userIdentity: userIdentity, userAttributes: attributes)
                if jwtIdentity.save(for: identityChange) {
                    presentedChat = true
                }
            } catch {
                errorMessage = error.localizedDescription
                showError = true
            }
        }
    }
}
