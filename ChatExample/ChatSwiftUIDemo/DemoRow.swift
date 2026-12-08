//
//  ChatSwiftUIDemo/ChatSwiftUIDemo/DemoRow.swift
//  ChatSwiftUIDemo
//
//  Copyright (c) 2016-2026 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

import SwiftUI

struct DemoRow: SwiftUI.View {
    let icon: String
    let tint: Color
    let title: String
    let subtitle: String?

    init(icon: String, tint: Color = Color(red: 242/255,  green: 103/255, blue: 34/255), title: String, subtitle: String? = nil) {
        self.icon = icon
        self.tint = tint
        self.title = title
        self.subtitle = subtitle
    }

    var body: some SwiftUI.View {
        HStack(spacing: 14) {
            iconBadge

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body)
                    .foregroundStyle(tint)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var iconBadge: some SwiftUI.View {
        if #available(iOS 26.0, *) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 36, height: 36)
                .glassEffect(.regular.tint(tint.opacity(0.4)), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        } else {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(tint.opacity(0.15))
                .frame(width: 36, height: 36)
                .overlay(
                    Image(systemName: icon)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(tint)
                        .tint(tint)
                )
        }
    }
}

extension Color {
    init(hex: String) {
        var hexValue = UInt64(0)
        Scanner(string: hex).scanHexInt64(&hexValue)
        let r = Double((hexValue & 0xFF0000) >> 16) / 255
        let g = Double((hexValue & 0x00FF00) >> 8) / 255
        let b = Double(hexValue & 0x0000FF) / 255
        self.init(red: r, green: g, blue: b)
    }
}
