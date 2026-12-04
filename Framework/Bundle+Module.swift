//
//  Bundle+Module.swift
//  MobileMessaging
//
//  Copyright (c) 2016-2025 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

import Foundation

// Compiled only by MobileMessaging.xcodeproj, never by Swift Package Manager (this file is outside Classes/).
// SwiftPM generates `Bundle.module` for every target with resources; Xcode projects don't, so this provides it
// to let the SDK sources use `Bundle.module` unconditionally. The SDK is distributed only via SwiftPM, so this
// framework build is a compile check and its resource lookup is not used at runtime.
extension Bundle {
    static let module = Bundle(for: MobileMessaging.self)
}
