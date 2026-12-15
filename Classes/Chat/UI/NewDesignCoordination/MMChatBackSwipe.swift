//
//  MMChatBackSwipe.swift
//  MobileMessaging
//
//  Copyright (c) 2016-2026 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

import SwiftUI
import UIKit

@MainActor
final class MMChatBackSwipe: NSObject, UIGestureRecognizerDelegate {
    var canBegin: () -> Bool = { true }
    var takesPrecedenceOverNativePop: () -> Bool = { false }
    var onBack: (() -> Void)?
    weak var touchBoundsView: UIView?

    private lazy var recognizer: UIScreenEdgePanGestureRecognizer = {
        let recognizer = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(didSwipe(_:)))
        recognizer.edges = .left
        recognizer.delegate = self
        return recognizer
    }()

    func attach(to view: UIView?) {
        guard recognizer.view !== view else { return }
        recognizer.view?.removeGestureRecognizer(recognizer)
        view?.addGestureRecognizer(recognizer)
    }

    func setLayoutDirection(_ layoutDirection: LayoutDirection) {
        let edge: UIRectEdge = layoutDirection == .rightToLeft ? .right : .left
        if recognizer.edges != edge {
            recognizer.edges = edge
        }
    }

    @objc private func didSwipe(_ recognizer: UIScreenEdgePanGestureRecognizer) {
        guard let view = recognizer.view else { return }
        handleSwipe(
            state: recognizer.state,
            translationX: recognizer.translation(in: view).x,
            velocityX: recognizer.velocity(in: view).x,
            width: view.bounds.width
        )
    }

    func handleSwipe(state: UIGestureRecognizer.State, translationX: CGFloat, velocityX: CGFloat, width: CGFloat) {
        guard state == .ended, width > 0 else { return }
        let inwardSign: CGFloat = recognizer.edges == .right ? -1 : 1
        let inwardDistance = translationX * inwardSign
        let inwardVelocity = velocityX * inwardSign
        // Commit after a deliberate drag or flick. Releasing toward the edge cancels the swipe.
        guard inwardDistance >= 24, inwardVelocity >= 0,
              inwardDistance >= width / 3 || inwardVelocity >= 500,
              canBegin() else { return }
        onBack?()
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let boundsView = touchBoundsView ?? gestureRecognizer.view else { return false }
        return boundsView.bounds.contains(touch.location(in: boundsView))
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        canBegin()
    }

    // Keep the host's interactive transition when available. Inside a thread, going back
    // belongs to the chat, so the host's pop must wait for the edge gesture to fail.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRequireFailureOf other: UIGestureRecognizer) -> Bool {
        isNativePop(other, from: gestureRecognizer.view) && !takesPrecedenceOverNativePop()
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        isNativePop(other, from: gestureRecognizer.view) && takesPrecedenceOverNativePop()
    }

    // A false result leaves the chat's edge swipe enabled. The SDK only sets
    // priority against UIKit's own pop recognizers. If a host's custom gesture
    // claims the same swipe first, the chat's Back action may not fire.
    private func isNativePop(_ recognizer: UIGestureRecognizer, from view: UIView?) -> Bool {
        let controller = Self.viewController(containing: view)
        guard let navigationController = (controller as? UINavigationController) ?? controller?.navigationController else { return false }
        if recognizer === navigationController.interactivePopGestureRecognizer { return true }
        if #available(iOS 26, *) {
            return recognizer === navigationController.interactiveContentPopGestureRecognizer
        }
        return false
    }

    static func viewController(containing view: UIView?) -> UIViewController? {
        var responder: UIResponder? = view
        while let current = responder {
            if let controller = current as? UIViewController { return controller }
            responder = current.next
        }
        return nil
    }
}

// The marker allows the recognizer to receive touches from all chat content, including
// the composer and error screen, without putting an interactive overlay above them.
@available(iOS 16, *)
struct MMChatBackSwipeHost: UIViewRepresentable {
    let isEnabled: () -> Bool
    let takesPrecedenceOverNativePop: () -> Bool
    let onBack: () -> Void

    func makeUIView(context: Context) -> AttachmentView {
        let view = AttachmentView()
        view.isUserInteractionEnabled = false
        view.backSwipe.touchBoundsView = view
        return view
    }

    func updateUIView(_ view: AttachmentView, context: Context) {
        view.backSwipe.setLayoutDirection(context.environment.layoutDirection)
        view.backSwipe.canBegin = { [weak view] in
            guard isEnabled(), let view, view.window != nil else { return false }
            return MMChatBackSwipe.viewController(containing: view)?.transitionCoordinator == nil
        }
        view.backSwipe.takesPrecedenceOverNativePop = { isEnabled() && takesPrecedenceOverNativePop() }
        view.backSwipe.onBack = onBack
    }

    static func dismantleUIView(_ view: AttachmentView, coordinator: ()) {
        view.backSwipe.attach(to: nil)
    }

    final class AttachmentView: UIView {
        // The recognizer's target is not retained. Dismantling the representable or
        // leaving the window must detach the recognizer before this owner releases it.
        let backSwipe = MMChatBackSwipe()

        override func didMoveToWindow() {
            super.didMoveToWindow()
            let hostView = window == nil ? nil : MMChatBackSwipe.viewController(containing: self)?.viewIfLoaded
            backSwipe.attach(to: hostView)
        }
    }
}
