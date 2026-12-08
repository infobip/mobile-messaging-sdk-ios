// 
//  ChatAttachment.swift
//  MobileMessaging
//
//  Copyright (c) 2016-2025 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

import Foundation

final class ChatMobileAttachment: ChatBaseAttachment, Encodable, @unchecked Sendable {
    let base64: String
    let mimeType: String
    let fileExtension: String?

    init(_ name: String? = nil, data: Data, mimeType: String? = nil) {
        self.base64 = data.base64EncodedString(options: NSData.Base64EncodingOptions.init(rawValue: 0))
        let resolvedMimeType = mimeType ?? ChatAttachmentUtils.mimeType(forData: data, fileName: name)
        self.mimeType = resolvedMimeType
        let fileName = name ?? DateStaticFormatters.filenameDateString(from: Date())

        let namedExtension = name.flatMap { URL(fileURLWithPath: $0).pathExtension }.flatMap { $0.isEmpty ? nil : $0 }
        // Sniffing the bytes comes first on purpose: the widget's allowed extensions are validated against
        // whatever we resolve here, and both the file name and the caller supplied mime type are only claims.
        let resolvedFileExtension = ChatAttachmentUtils.fileExtension(forData: data)
            ?? namedExtension
            ?? ChatAttachmentUtils.fileExtension(forMimeType: resolvedMimeType)

        guard let fileExtension = resolvedFileExtension else {
            let filenameComponents = fileName.components(separatedBy: ".")
            self.fileExtension = filenameComponents.count > 1 ? filenameComponents.last : nil
            super.init(fileName: fileName)
            return
        }
        self.fileExtension = fileExtension
        super.init(fileName: name ?? (fileName  + "." + fileExtension))
    }
    
    func base64UrlString() -> String {
        return "data:\(self.mimeType);base64,\(self.base64)"
    }
}

final class ChatWebAttachment: ChatBaseAttachment, @unchecked Sendable {
    let url: URL
    let type: ChatAttachmentType
    init?(url: URL, typeString: String, fileName: String?) {
        guard let type = ChatAttachmentType(rawValue: typeString) else {
            MMLogDebug("[InAppChat] type \(typeString) not supported")
            return nil
        }
        self.url = url
        self.type = type
        super.init(fileName: fileName)
    }
}

enum ChatAttachmentType: String {
    case image = "IMAGE"
    case video = "VIDEO"
    case document = "DOCUMENT"
}

// `@unchecked` because a non final class cannot be checked for `Sendable`. It holds immutable value type
// storage only, and both subclasses are `final` and do the same, so it is safe to hand across concurrency
// domains. Keep any new subclass `final` and its storage immutable, or this conformance stops being sound.
class ChatBaseAttachment: @unchecked Sendable {
    let fileName: String?
    init(fileName: String?) {
        self.fileName = fileName
    }
}
