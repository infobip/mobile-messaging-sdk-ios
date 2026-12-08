// 
//  ChatAttachmentUtils.swift
//  MobileMessaging
//
//  Copyright (c) 2016-2025 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

import Foundation
import MobileCoreServices
import Photos

class ChatAttachmentUtils: NamedLogger {
    static let DefaultMaxAttachmentSize: UInt = 10*1024*1024 // 10Mb
    static let DefaultMaxTextLength: UInt = 1024*4 // above 4096, char counter becomes red
    static let charCounterVisibleForLength: UInt = 4000 // above, char counter becomes visible as light gray
    static func mimeType(forData data: Data, fileName: String? = nil) -> String {
        if let mimeType = Swime.mimeType(data: data)?.mime {
            return mimeType
        }
        if let pathExtension = fileName.flatMap({ URL(fileURLWithPath: $0).pathExtension }),
           !pathExtension.isEmpty,
           let mimeType = mimeType(for: pathExtension) {
            return mimeType
        }
        return "application/octet-stream"
    }

    static func fileExtension(forData data: Data) -> String? {
        return Swime.mimeType(data: data)?.ext
    }

    static func mimeType(for pathExtension: String) -> String? {
        guard let utType = UTType(filenameExtension: pathExtension) else {
               return nil
           }
       return utType.preferredMIMEType
    }

    static func fileExtension(forMimeType mimeType: String) -> String? {
        guard mimeType != "application/octet-stream" else { return nil } // unrecognised, no extension for it
        return UTType(mimeType: mimeType)?.preferredFilenameExtension
    }

    static func isInfoPlistKeyDefined(_ key: String) -> Bool {
        let result = ((Bundle.main.infoDictionary?.index(forKey: key)) != nil)
        if !result {
            logWarn("\(key) isn't defined in info.plist")
        }
        return result
    }


    static func convertToUTType(_ allowedContentTypes: [String]) -> [UTType] {
        var contentTypes: [UTType] = []
        for typeExtension in allowedContentTypes {
            if let uType = UTType(filenameExtension: typeExtension) {
                contentTypes.append(uType)
            }
        }
        return contentTypes
    }

    static func isCameraNeeded(for allowedContentTypes: [String]) -> Bool {
        let videoExtensions: Set<String> = ["mp4", "mkv", "avi", "mov", "wmv", "flv", "webm", "mpeg", "mpg", "m4v", "3gp", "ogv", "ts", "vob", "rm", "rmvb", "divx", "asf", "m2ts", "srt"]

        let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "gif", "bmp", "tiff", "tif", "webp", "svg", "ico", "heic", "heif", "raw", "cr2", "nef", "arw", "dng", "psd"]

        let allowedVideoTypes = Set(allowedContentTypes).intersection(videoExtensions)
        let alloweImagesTypes =  Set(allowedContentTypes).intersection(imageExtensions)
        return !(allowedVideoTypes.isEmpty && alloweImagesTypes.isEmpty)
    }
}
