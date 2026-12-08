//
//  AttachmentPreviewController.swift
//  MobileMessaging
//
//  Copyright (c) 2016-2026 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

import Foundation
import WebKit

class AttachmentPreviewController: MMModalDismissableViewController, ChatSettingsApplicable, NamedLogger {

    let attachment: ChatWebAttachment

    lazy var contentView: ChatAttachmentPreview = {
        var contentView = ChatAttachmentPreview(frame: view.bounds)
        switch self.attachment.type {
        case .image:
            contentView = ChatAttachmentImagePreview(frame: view.bounds)
        case .video:
            contentView = ChatAttachmentVideoPreview(
                frame: view.bounds,
                navigationDelegate: self,
                onPlaybackFailure: { [weak self] in self?.failPreview(reason: "video playback failed") })
        case .document:
            contentView = ChatAttachmentWebViewPreview(frame: view.bounds, navigationDelegate: self)
        }
        contentView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        return contentView
    }()

    lazy var shareButtonItem: UIBarButtonItem = {
        let barButtonItem =  UIBarButtonItem(barButtonSystemItem: .action, target: self, action: #selector(didPressShareButton))
        barButtonItem.isEnabled = false
        return barButtonItem
    }()

    var infoLabel: UILabel?

    lazy var urlSession: URLSession = {
        let config = MobileMessaging.urlSessionConfiguration
        config.timeoutIntervalForResource = 20
        config.timeoutIntervalForRequest = 20
        return URLSession(configuration: config)
    }()

    var responseData: MMDownloadResult?
    private var downloadTask: URLSessionDownloadTask?

    init(type: CPBackButtonType, attachment: ChatWebAttachment) {
        self.attachment = attachment
        super.init(type: type)
    }

    public required init(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        super.loadView()
        setupToolbars()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        registerToChatSettingsChanges()
        contentView.onPreviewFailure = { [weak self] in
            self?.previewDidFail()
        }
        loadAttachment(forURL: attachment.url)
    }

    deinit {
        downloadTask?.cancel()
    }

    static func makeRootInNavigationController(forAttachment attachment: ChatWebAttachment) -> UINavigationController {
        let nvc = UINavigationController(rootViewController: AttachmentPreviewController(type: .dismiss, attachment: attachment))
        nvc.modalPresentationStyle = .overFullScreen
        nvc.view.backgroundColor = .black
        return nvc
    }

    private func loadAttachment(forURL url: URL) {
        view.addSubview(contentView)
        contentView.startLoading()

        let request = URLRequest(url: url)
        downloadTask = urlSession.downloadTask(with: request) { [weak self] tempURL, response, error in
            guard let self else { return }

            DispatchQueue.main.async {
                self.downloadTask = nil
                self.contentView.stopLoading()

                if let error {
                    if let tempURL { try? FileManager.default.removeItem(at: tempURL) }
                    let nsError = error as NSError
                    if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled { return }
                    self.failPreview(reason: "attachment download failed: \(error)")
                    return
                }

                guard let tempURL, let response,
                      let httpResponse = response as? HTTPURLResponse,
                      (200..<300).contains(httpResponse.statusCode) else {
                    if let tempURL { try? FileManager.default.removeItem(at: tempURL) }
                    self.failPreview(reason: "attachment download returned an invalid response")
                    return
                }

                if let suggestedFilename = response.suggestedFilename {
                    self.title = suggestedFilename
                }

                let destinationURL = URL.chatAttachmentDestinationUrl(sourceUrl: tempURL, suggestedFileName: response.suggestedFilename)
                do {
                    let fm = FileManager.default
                    if fm.fileExists(atPath: destinationURL.path) {
                        try fm.removeItem(at: destinationURL)
                    }
                    try fm.moveItem(at: tempURL, to: destinationURL)
                } catch {
                    try? FileManager.default.removeItem(at: tempURL)
                    self.failPreview(reason: "attachment file move failed: \(error)")
                    return
                }

                guard FileManager.default.isReadableFile(atPath: destinationURL.path) else {
                    try? FileManager.default.removeItem(at: destinationURL)
                    self.failPreview(reason: "attachment file could not be read")
                    return
                }
                let data: Data?
                if self.attachment.type == .image {
                    do {
                        data = try Data(contentsOf: destinationURL)
                    } catch {
                        try? FileManager.default.removeItem(at: destinationURL)
                        self.failPreview(reason: "attachment image file could not be read: \(error)")
                        return
                    }
                } else {
                    data = nil
                }
                let downloadResult = MMDownloadResult(value: data, destinationURL: destinationURL, error: nil)
                self.responseData = downloadResult
                self.shareButtonItem.isEnabled = true
                self.contentView.showContentFrom(responseData: downloadResult)
            }
        }
        downloadTask?.resume()
    }

    private func failPreview(reason: String) {
        logError(reason)
        contentView.showError()
    }

    /// Invoked by `contentView` whenever it ends up showing its error, either requested by `failPreview` or because the downloaded content could not be rendered.
    private func previewDidFail() {
        responseData = nil
        shareButtonItem.isEnabled = false
        contentView.stopLoading()
    }

    private func setupToolbars() {
        //toolbar
        setToolbarItems([UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: self, action: nil), shareButtonItem], animated: true)
        navigationController?.isToolbarHidden = false
        navigationController?.toolbar.isTranslucent = false
        applySettings()
    }

    func applySettings() {
        guard MMChatSettings.sharedInstance.shouldSetNavBarAppearance else { return }
        let settings = MMChatSettings.sharedInstance
        let backgroundTint = settings.attachmentPreviewBarsColor ?? UIColor.black
        let itemsTint = settings.attachmentPreviewItemsColor ?? UIColor.white
        navigationController?.toolbar.barTintColor = backgroundTint
        navigationController?.toolbar.tintColor = itemsTint
        navigationController?.navigationBar.tintColor = itemsTint
        navigationController?.navigationBar.titleTextAttributes = [NSAttributedString.Key.foregroundColor : itemsTint]
        navigationController?.navigationBar.barTintColor = backgroundTint
        let appearance = UINavigationBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = backgroundTint
        appearance.titleTextAttributes = [NSAttributedString.Key.foregroundColor: itemsTint]
        navigationController?.navigationBar.standardAppearance = appearance
        navigationController?.navigationBar.scrollEdgeAppearance = appearance
    }

    @objc func didPressShareButton() {
        guard let responseData = responseData, let url = responseData.destinationURL else {
            return
        }
        let activity = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        activity.completionWithItemsHandler = { [weak self] (type, completed, items, error) in
            self?.logInfo("attachment sharing completed: \(completed) error: \(String(describing: error))")
        }

        self.present(activity, animated: true, completion: nil)
    }
}

extension AttachmentPreviewController: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        guard navigationResponse.canShowMIMEType else {
            decisionHandler(.cancel)
            failPreview(reason: "attachment mimeType isn't supported")
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        //PDFs can have external links, they will be disabled.
        guard navigationAction.navigationType != .linkActivated  else {
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        contentView.stopLoading()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        contentView.stopLoading()
        guard !isNavigationCancellation(error) else { return }
        failPreview(reason: "attachment preview navigation failed: \(error)")
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        contentView.stopLoading()
        guard !isNavigationCancellation(error) else { return }
        failPreview(reason: "attachment preview navigation failed: \(error)")
    }

    private func isNavigationCancellation(_ error: Error) -> Bool {
        let nsError = error as NSError
        // WebKit reports a frame load interrupted by navigation policy as WebKitErrorDomain code 102.
        return (nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled) ||
            (nsError.domain == "WebKitErrorDomain" && nsError.code == 102)
    }
}

extension URL {

    static func chatAttachmentDestinationFolderUrl(createIfNotExist: Bool = true) -> URL {
        let fileManager = FileManager.default
        let tempFolderUrl = URL.init(fileURLWithPath: NSTemporaryDirectory())

        var destinationFolderURL = tempFolderUrl.appendingPathComponent("com.mobile-messaging.in-app-chat-attachments", isDirectory: true)

        var isDir: ObjCBool = true
        if createIfNotExist && !fileManager.fileExists(atPath: destinationFolderURL.path, isDirectory: &isDir) {
            do {
                try fileManager.createDirectory(at: destinationFolderURL, withIntermediateDirectories: true, attributes: nil)
            } catch _ {
                destinationFolderURL = tempFolderUrl
            }
        }

        return destinationFolderURL
    }

    static func chatAttachmentDestinationUrl(sourceUrl: URL, suggestedFileName: String?) -> URL {
        return URL.chatAttachmentDestinationFolderUrl().appendingPathComponent(suggestedFileName ?? (sourceUrl.absoluteString.sha256() + "." + sourceUrl.pathExtension))
    }
    
    var chatFilename: String? {
        let fileExtension = self.pathExtension
        guard !fileExtension.isEmpty else {
            return self.lastPathComponent
        }
        return DateStaticFormatters.filenameDateString(from: Date()) + ".\(fileExtension)"
    }
}
