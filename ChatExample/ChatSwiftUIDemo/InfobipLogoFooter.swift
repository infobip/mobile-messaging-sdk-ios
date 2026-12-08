//
//  ChatSwiftUIDemo/ChatSwiftUIDemo/InfobipLogoFooter.swift
//  ChatSwiftUIDemo
//
//  Copyright (c) 2016-2026 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

import SwiftUI

struct InfobipLogoFooter: SwiftUI.View {
    var body: some SwiftUI.View {
        Group {
            if #available(iOS 26.0, *) {
                logo
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .glassEffect(.regular, in: Capsule())
            } else {
                logo
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
    }

    private var logo: some SwiftUI.View {
        Image("InfobipLogo")
            .renderingMode(.original)
    }
}
