//
//  ChatSwiftUIDemo/ChatSwiftUIDemo/PersonalizeView.swift
//  ChatSwiftUIDemo
//
//  Copyright (c) 2016-2026 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

import SwiftUI
import MobileMessaging

struct PersonalizeView: SwiftUI.View {
    @Environment(\.dismiss) private var dismiss
    @State private var phone = "123000000000"
    @State private var email = "name@domain.com"
    @State private var firstName = "FirstName"
    @State private var lastName = "Lastname"
    @State private var keepAsLead = false

    let onResult: (String) -> Void

    var body: some SwiftUI.View {
        Form {
            Section("Identity") {
                TextField("Phone", text: $phone)
                    .keyboardType(.phonePad)
                TextField("Email", text: $email)
                    .keyboardType(.emailAddress)
            }
            Section("Attributes") {
                TextField("First name", text: $firstName)
                TextField("Last name", text: $lastName)
                Toggle("Keep as lead", isOn: $keepAsLead)
            }
            Section {
                Button("Personalize") {
                    personalize()
                }
            }
        }
        .navigationTitle("Personalize")
    }

    private func personalize() {
        let identity = MMUserIdentity(phones: [phone], emails: [email], externalUserId: nil)
        let attributes = MMUserAttributes(firstName: firstName, middleName: nil, lastName: lastName, tags: nil, gender: .Male, birthday: nil, customAttributes: nil)
        guard let identity else { return }
        DemoChatJWTIdentity.beginIdentityChange()
        Task {
            do {
                try await MobileMessaging.personalize(forceDepersonalize: true, keepAsLead: keepAsLead, userIdentity: identity, userAttributes: attributes)
                onResult("Personalization completed successfully")
                dismiss()
            } catch {
                onResult("Personalization failed: \(error.localizedDescription)")
            }
        }
    }
}
