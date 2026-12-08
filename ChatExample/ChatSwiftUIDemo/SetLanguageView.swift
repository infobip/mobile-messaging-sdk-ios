//
//  ChatSwiftUIDemo/ChatSwiftUIDemo/SetLanguageView.swift
//  ChatSwiftUIDemo
//
//  Copyright (c) 2016-2026 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

import SwiftUI
import MobileMessaging
import InAppChat

struct SetLanguageView: SwiftUI.View {
    @Environment(\.dismiss) private var dismiss

    var body: some SwiftUI.View {
        List(MMLanguage.allCases, id: \.self) { language in
            Button {
                MobileMessaging.inAppChat?.setLanguage(language.locale)
                dismiss()
            } label: {
                Text(language.localisedName)
                    .foregroundStyle(.primary)
            }
        }
        .listStyle(.plain)
        .navigationTitle("Set language")
    }
}
