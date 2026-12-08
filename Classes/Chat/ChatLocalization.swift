// 
//  ChatLocalization.swift
//  MobileMessaging
//
//  Copyright (c) 2016-2025 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

import Foundation
@_spi(InAppChat) import MobileMessaging

class ChatLocalization {
    private static let table = "InAppChat"

    /// Returns the string for `key` in the SDK resource language, falling back to the English string.
    class func localizedString(forKey key: String) -> String {
        let english = bundle(for: "en").localizedString(forKey: key, value: nil, table: table)
        return localizedString(forKey: key, defaultString: english)
    }

    class func localizedString(forKey key: String?, defaultString: String) -> String {
        guard let key else { return defaultString }
        return bundle(for: MMLanguage.resourceLanguageCode)
            .localizedString(forKey: key, value: defaultString, table: table)
    }

    private class func bundle(for language: String) -> Bundle {
        MMLocalizationBundleResolver.bundle(
            for: MMInAppChatService.resourceBundle,
            languageCode: language
        )
    }
}
