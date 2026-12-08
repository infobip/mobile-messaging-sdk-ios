//
//  ChatSwiftUIDemo/ChatSwiftUIDemo/MinimalChatComposerView.swift
//  ChatSwiftUIDemo
//
//  Copyright (c) 2016-2026 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

import SwiftUI
import InAppChat
import LiveChatUI

@available(iOS 16, *)
struct MinimalChatComposerView: LCUIChatComposing {
    @Environment(\.lcuiChatSettings) private var settings

    private let isEnabled: Bool
    private let externalText: Binding<String>?
    private let attachment: Binding<LCUIChatAttachment?>?
    private let onSend: (String) -> Void
    private let onSendAttachment: ((String, LCUIChatAttachment) -> Void)?
    private let onAttachmentTapped: () -> Void
    private let onTextChange: (String) -> Void

    @State private var internalText: String = ""

    private var text: Binding<String> { externalText ?? $internalText }
    private var selectedAttachment: LCUIChatAttachment? { attachment?.wrappedValue }
    private var canPickAttachment: Bool {
        isEnabled && settings.constraints.isAttachmentUploadEnabled && selectedAttachment == nil
    }
    private var isSendEnabled: Bool {
        guard isEnabled, UInt(text.wrappedValue.count) <= settings.constraints.maximumCharacterCount else { return false }
        if selectedAttachment != nil { return onSendAttachment != nil }
        return !text.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    init(configuration: LCUIChatComposerConfiguration) {
        self.isEnabled = configuration.isEnabled
        self.externalText = configuration.text
        self.attachment = configuration.attachment
        self.onSend = configuration.onSend
        self.onSendAttachment = configuration.onSendAttachment
        self.onAttachmentTapped = configuration.onAttachmentTapped
        self.onTextChange = configuration.onTextChange
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let selectedAttachment {
                LCUIChatComposerAttachmentThumbnail(attachment: selectedAttachment) {
                    attachment?.wrappedValue = nil
                    selectedAttachment.discard()
                }
                .id(selectedAttachment.id)
            }

            HStack(spacing: 10) {
                Button(action: onAttachmentTapped) {
                    Image(systemName: "paperclip")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(canPickAttachment ? settings.theme.colors.secondary : settings.theme.secondaryColorDisabled)
                        .frame(width: 32, height: 32)
                }
                .disabled(!canPickAttachment)

                TextField(settings.texts.sendAMessage, text: text)
                    .disabled(!isEnabled)
                    .foregroundStyle(settings.theme.colors.primary)
                    .tint(settings.theme.colors.primary)
                    .onChange(of: text.wrappedValue) { onTextChange($0) }

                Button(action: submit) {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 26))
                        .foregroundStyle(isSendEnabled ? settings.theme.colors.sendButtonTint : settings.theme.sendButtonTintColorDisabled)
                        .background(
                            Circle()
                                .fill(isSendEnabled ? settings.theme.colors.sendButtonBackground : settings.theme.sendButtonBackgroundColorDisabled)
                                .frame(width: 20, height: 20)
                        )
                }
                .disabled(!isSendEnabled)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background {
            if selectedAttachment == nil {
                Capsule(style: .continuous).fill(settings.theme.colors.secondary.opacity(0.1))
            } else {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(settings.theme.colors.secondary.opacity(0.1))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(settings.theme.colors.background)
    }

    private func submit() {
        guard isSendEnabled else { return }
        let message = text.wrappedValue
        if let selectedAttachment, let onSendAttachment {
            attachment?.wrappedValue = nil
            text.wrappedValue = ""
            onSendAttachment(message, selectedAttachment)
        } else {
            onSend(message)
            text.wrappedValue = ""
        }
    }
}
