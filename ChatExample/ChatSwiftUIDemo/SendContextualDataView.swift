//
//  ChatSwiftUIDemo/ChatSwiftUIDemo/SendContextualDataView.swift
//  ChatSwiftUIDemo
//
//  Copyright (c) 2016-2026 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

import SwiftUI
import MobileMessaging
import InAppChat

struct SendContextualDataView: SwiftUI.View {
    @Environment(\.dismiss) private var dismiss
    @State private var message = ""

    let onResult: (String) -> Void

    var body: some SwiftUI.View {
        Form {
            Section("Message") {
                TextField("Message", text: $message)
            }
        }
        .navigationTitle("Send contextual data")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button("Send") {
                    send()
                }
                .disabled(message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    private func send() {
        guard let json = try? JSONSerialization.data(withJSONObject: ["demoKey": message]),
              let metadata = String(data: json, encoding: .utf8) else {
            onResult("Unable to build the contextual data payload")
            return
        }
        Task {
            await MobileMessaging.inAppChat?.sendContextualData(metadata, multiThreadStrategy: .ALL_PLUS_NEW)
            onResult("Contextual data sent")
            dismiss()
        }
    }
}
