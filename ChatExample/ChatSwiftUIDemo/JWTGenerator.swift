//
//  ChatSwiftUIDemo/ChatSwiftUIDemo/JWTGenerator.swift
//  ChatSwiftUIDemo
//
//  Copyright (c) 2016-2026 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

import Foundation
import CryptoKit

// Minimal HS256 JWT signer, so the demo doesn't need to add a SwiftJWT dependency
// just to show authenticated chat.
enum JWTGenerator {
    private struct Header: Encodable {
        let alg = "HS256"
        let typ = "JWT"
    }

    private struct Claims: Encodable {
        let jti: String
        let sub: String
        let stp: String
        let iss: String
        let iat: Int
        let exp: Int
        let ski: String
        let sid: String
    }

    static func generateJWT(identityMode: String, identifier: String) -> String? {
        // Always define widget id/key/secret as obfuscated values in production apps.
        let widgetId = "<# your widget ID #>"
        let widgetKeyId = "<# your widget key ID #>"
        let widgetSecretKeyId = "<# your widget secret key ID #>"

        let uniqueId = UUID().uuidString
        let now = Date()
        let claims = Claims(
            jti: uniqueId,
            sub: identifier,
            stp: identityMode,
            iss: widgetId,
            iat: Int(now.timeIntervalSince1970),
            exp: Int(now.addingTimeInterval(20).timeIntervalSince1970),
            ski: widgetKeyId,
            sid: uniqueId)

        guard let headerData = try? JSONEncoder().encode(Header()),
              let claimsData = try? JSONEncoder().encode(claims),
              let secretData = Data(base64Encoded: widgetSecretKeyId, options: .ignoreUnknownCharacters) else {
            return nil
        }

        let signingInput = "\(base64URLEncode(headerData)).\(base64URLEncode(claimsData))"
        let signature = HMAC<SHA256>.authenticationCode(for: Data(signingInput.utf8), using: SymmetricKey(data: secretData))
        let signatureData = Data(signature)

        return "\(signingInput).\(base64URLEncode(signatureData))"
    }

    private static func base64URLEncode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
