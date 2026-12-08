# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

This is the **Mobile Messaging SDK for iOS** by Infobip - a comprehensive push notification and mobile messaging framework. It's a Swift-based SDK (minimum iOS 15.0, Swift 5.8+) that provides push notifications, in-app messaging, chat functionality, inbox features, and WebRTC UI capabilities.

## Architecture

### Core Components Structure

The SDK follows a modular architecture with the main components in the `Classes/` directory:

- **`Classes/MobileMessaging/Core/`** - Main SDK core functionality
  - `MobileMessaging.swift` - Primary facade class and entry point
  - `Installation/` - Device registration and installation management
  - `Message/` - Message handling and processing
  - `User/` - User management and personalization
  - `HTTP/` - Network layer and API communication
  - `InternalStorage/` - Core data persistence
  - `Operations/` - Asynchronous operation management

- **`Classes/MobileMessaging/`** - Additional core modules
  - `MessageStorage/` - Message persistence layer
  - `UserSession/` - Session management
  - `InteractiveNotifications/` - Rich notification handling
  - `RichNotifications/` - Media-rich push notifications
  - `Vendor/` - Third-party integrations

- **`Classes/MobileMessagingObjC/`** - Objective-C bridge components

- **Optional Modules:**
  - `Classes/Chat/` - In-app chat functionality
  - `Classes/Inbox/` - Message inbox features
  - `Classes/WebRTCUI/` - WebRTC video calling UI
  - `Classes/Logging/` - CocoaLumberjack integration

### Distribution Methods

The SDK is distributed via **Swift Package Manager** (Package.swift). CocoaPods support has been removed.

### Modular Design

Each module is designed as an optional SPM product/target:
- Core module provides base functionality
- Optional modules (InAppChat, Inbox, WebRTCUI, Logging) can be added as needed
- Default includes CocoaLumberjack for logging

## Development Commands

### Building and Testing

**Run tests:**
```bash
# Main test suite (list simulators with: xcrun simctl list devices available)
xcodebuild test -project Example/MobileMessagingExample.xcodeproj -scheme MobileMessagingExample \
  -destination 'platform=iOS Simulator,name=<simulator name>' ENABLE_TESTABILITY=YES
```
Tests run in the Release configuration, where `assert()` is compiled out. SwiftPM doesn't build package targets with testability in Release, so `ENABLE_TESTABILITY=YES` is required for `@testable import MobileMessaging`; without it the build fails with "module was not compiled for testing". Running tests with ⌘U in Xcode hits that error, because Xcode can't pass the setting; use the command above.

**Working with Examples:**
- `Example/` - Main example project
- `Example_SPM/` - Swift Package Manager example
- `ChatExample/` - SwiftUI in-app chat demo (Swift Package Manager)
- `ChatExampleLegacy/` - UIKit in-app chat demo (Swift Package Manager)
- `InboxExample/` - Inbox functionality demo

### Development Utilities

**Localization Management:**
```bash
# Generate localized string constants from resources
./localiseStrings.sh
```
This script generates `Classes/MobileMessaging/Core/Utils/MMLoc.swift` from localization files.

**Code Quality:**
- Uses SonarQube for code analysis (sonar-project.properties)
- SwiftLint integration for code style
- Coverage reporting via `xccov-to-sonarqube-generic.sh`

## Key Architecture Patterns

### Initialization Flow
The SDK uses a fluent builder pattern for configuration:
```swift
MobileMessaging.withApplicationCode("your-app-code", notificationType: userNotificationType)
    .withDefaultMessageStorage()
    .withFullFeaturedInApps()
    .start()
```

### Message Storage Architecture
- Pluggable storage system via `MMMessageStorage` protocol
- Default implementation with Core Data
- Queue-based adapter pattern (`MessageStorageQueuedAdapter`)

### Notification Handling
- `UserNotificationCenterDelegate` for iOS notification center integration
- `MessageHandlingDelegate` for custom message processing
- Rich notifications with media attachments support

### User Management
- Installation-based tracking (device-centric)
- User personalization and custom attributes
- Privacy-compliant data handling

## Testing Structure

**Test Location:** `Example/Tests/MobileMessagingTests/`
- Unit tests integrated with main Example project
- Mock objects in `Example/Tests/mocks/`
- Device-specific test configurations

**CI/CD:** Runs `fastlane <lane>` in `Example/` (see `Example/fastlane/Fastfile`, which passes `ENABLE_TESTABILITY=YES` to the tests).

## Important Files

- `Package.swift` - Swift Package Manager configuration
- `MobileMessaging.xcodeproj/` - Main Xcode project
- `MobileMessaging-umbrella.h` - Objective-C umbrella header

## Development Notes

### Privacy and Security
- Privacy manifest included (`PrivacyInfo.xcprivacy`)
- Supports privacy-compliant data collection
- Application code obfuscation recommended for production

### Vendor Dependencies
- InfobipRTC (exact version 2.6.13) for WebRTC functionality
- CocoaLumberjack (3.10.0+) for logging
- Minimal external dependencies in core module

### Build Targets
The SDK is consumed as a Swift Package Manager package. Its library products don't declare a linkage type, so Xcode picks one per build: usually static, but it switches the whole SDK graph to dynamic frameworks when static linking would duplicate code (e.g. a hosted test target with `BUNDLE_LOADER` also linking SDK products). `MobileMessaging.xcodeproj` builds the SDK as a dynamic framework and is used by the release lane for version bumps.