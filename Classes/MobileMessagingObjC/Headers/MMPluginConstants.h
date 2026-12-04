//
//  MMPluginConstants.h
//  MobileMessaging
//
//  Copyright (c) 2016-2025 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

#import <Foundation/Foundation.h>

/**
 Added to a notification's `userInfo` when the app was in the `inactive` state at the moment the notification was received,
 meaning the user opened the app by tapping the notification. The SDK treats such notifications as tapped.

 Set by `MobileMessagingPluginApplicationDelegate`. Plugins that hook the app delegate themselves can set it too.
 Declared in Objective-C so that both Swift and Objective-C code can use it.
 */
FOUNDATION_EXPORT NSString * const ApplicationLaunchedByNotification_Key;
