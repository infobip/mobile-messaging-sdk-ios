//
//  ChatAttachmentImageView.swift
//  MobileMessaging
//
//  Copyright (c) 2016-2026 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

import Foundation
import WebKit
import UIKit

class ChatAttachmentPreview: UIView {
    var contentView: UIView?
    let bckgrColor = MMChatSettings.sharedInstance.attachmentPreviewBarsColor ?? .black
    let vTintColor = MMChatSettings.sharedInstance.attachmentPreviewItemsColor ?? .white
    var onPreviewFailure: (() -> Void)? // Called on the main thread every time the error is shown

    lazy var activityIndicatior: UIActivityIndicatorView = {
        let activityIndicator = UIActivityIndicatorView(frame: bounds)
        activityIndicator.autoresizingMask = [.flexibleTopMargin, .flexibleLeftMargin, .flexibleRightMargin, .flexibleBottomMargin]
        activityIndicator.color = vTintColor
        activityIndicator.style = .large
        return activityIndicator
    }()

    lazy var errorView: UIImageView = {
        let view = UIImageView(frame: bounds)
        view.image = UIImage(mm_chat_named: "fileNotFound")?.withRenderingMode(.alwaysTemplate)
        view.autoresizingMask = [.flexibleTopMargin, .flexibleLeftMargin, .flexibleRightMargin, .flexibleBottomMargin]
        view.contentMode = .center
        view.isHidden = true
        view.tintColor = vTintColor
        view.backgroundColor = .clear
        return view
    }()

    func startLoading() {
        activityIndicatior.startAnimating()
    }
    func stopLoading() {
        activityIndicatior.stopAnimating()
    }
    func showError() {
        DispatchQueue.mmEnsureMain {
            self.contentView?.isHidden = true // a partially rendered document or a broken video player must not show behind the error
            self.errorView.isHidden = false
            self.onPreviewFailure?()
        }
    }

    func setupViews() {
        backgroundColor = bckgrColor
        if let contentView = contentView {
            addSubview(contentView)
        }
        addSubview(errorView)
        addSubview(activityIndicatior)
    }

    func showContentFrom(responseData: MMDownloadResult) {}
}

class ChatAttachmentImagePreview: ChatAttachmentPreview {

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView = imageView
        setupViews()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func showContentFrom(responseData: MMDownloadResult) {
        guard let data = responseData.value,
            let image = UIImage(data: data) else {
                showError()
                return
        }
        setImage(image: image)
    }

    private lazy var imageView: UIImageView = {
        let imageView = UIImageView(frame: bounds)
        imageView.autoresizingMask = [.flexibleHeight, .flexibleWidth]
        return imageView
    }()

    private func setImage(image: UIImage) {
        imageView.image = image
        imageView.contentMode = image.size.width < bounds.width && image.size.height < bounds.height ? .center : .scaleAspectFit
    }
}

private final class AttachmentPreviewVideoFailureHandler: NSObject, WKScriptMessageHandler {
    private let onFailure: () -> Void

    init(onFailure: @escaping () -> Void) {
        self.onFailure = onFailure
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "attachmentPreviewFailure" else { return }
        onFailure()
    }
}

class ChatAttachmentVideoPreview: ChatAttachmentWebViewPreview {
    init(frame: CGRect, navigationDelegate: WKNavigationDelegate, onPlaybackFailure: @escaping () -> Void) {
        let userContentController = WKUserContentController()
        let failureHandler = AttachmentPreviewVideoFailureHandler(onFailure: onPlaybackFailure)
        userContentController.add(failureHandler, name: "attachmentPreviewFailure")
        userContentController.addUserScript(WKUserScript(
            source: "document.addEventListener('error', function(event) { if (event.target && event.target.tagName === 'VIDEO') window.webkit.messageHandlers.attachmentPreviewFailure.postMessage('video'); }, true);",
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true))
        let configuration = WKWebViewConfiguration()
        configuration.userContentController = userContentController
        super.init(frame: frame, navigationDelegate: navigationDelegate, configuration: configuration)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func showContentFrom(responseData: MMDownloadResult) {
        guard let destinationURL = responseData.destinationURL else {
            showError()
            return
        }
        let hexBckgroundColor = bckgrColor.mmHexStringFromColor()
        var safePathCharacters = CharacterSet.alphanumerics
        safePathCharacters.insert(charactersIn: "-._~")
        let videoPath = destinationURL.lastPathComponent.addingPercentEncoding(withAllowedCharacters: safePathCharacters)
            ?? destinationURL.lastPathComponent
        webView.loadHTMLString(
            "<video style=\"background-color: \(hexBckgroundColor); height: 100%; width: 100%;\" src=\"\(videoPath)\" controls playsinline></video>",
            baseURL: destinationURL.deletingLastPathComponent())
    }
}

class ChatAttachmentWebViewPreview: ChatAttachmentPreview {
    private let webViewConfiguration: WKWebViewConfiguration

    init(
        frame: CGRect,
        navigationDelegate: WKNavigationDelegate,
        configuration: WKWebViewConfiguration = WKWebViewConfiguration()
    ) {
        webViewConfiguration = configuration
        super.init(frame: frame)
        webView.navigationDelegate = navigationDelegate
        contentView = webView
        setupViews()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    lazy var webView: WKWebView = {
        webViewConfiguration.allowsInlineMediaPlayback = true
        webViewConfiguration.mediaTypesRequiringUserActionForPlayback = []
        let webView = WKWebView(frame: bounds, configuration: webViewConfiguration)
        webView.contentMode = .scaleAspectFit
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        webView.isOpaque = false
        webView.scrollView.backgroundColor = bckgrColor
        webView.backgroundColor = bckgrColor
        return webView
    }()

    override func showContentFrom(responseData: MMDownloadResult) {
        guard let destinationURL = responseData.destinationURL else {
            showError()
            return
        }

        webView.load(URLRequest(url: destinationURL))
    }
}
