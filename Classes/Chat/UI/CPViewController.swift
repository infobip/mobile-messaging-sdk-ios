// 
//  CPViewController.swift
//  MobileMessaging
//
//  Copyright (c) 2016-2025 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

import UIKit

enum CPBackButtonType {
	case back
	case dismiss
    case custom
}

open class MMModalDismissableViewController: UIViewController {
	var isModal: Bool = false

	public override func viewWillAppear(_ animated: Bool) {
		if isBeingPresented {
			isModal = true
		} else if isMovingToParent {
			isModal = false
		}
	}
	
	public required init(coder aDecoder: NSCoder) {
		super.init(coder: aDecoder)!
	}

	init(type: CPBackButtonType, image: UIImage? = nil) {
		super.init(nibName: nil, bundle: nil)
        self.setupType(type, image: image)
	}

	override init(nibName nibNameOrNil: String?, bundle nibBundleOrNil: Bundle?) {
		super.init(nibName: nibNameOrNil, bundle: nibBundleOrNil)
	}
	
    func setupType(_ type: CPBackButtonType, image: UIImage? = nil) {
		switch type {
		case .back:
			self.navigationItem.backBarButtonItem = UIBarButtonItem(title: "", style: UIBarButtonItem.Style.plain, target: self, action: nil)
			self.navigationItem.backBarButtonItem?.title = ""
		case .dismiss:
			let dismissBarBtn = UIBarButtonItem(barButtonSystemItem: .stop, target: self, action: #selector(MMModalDismissableViewController.closeVC))
			self.navigationItem.rightBarButtonItem = dismissBarBtn;
        case .custom:
            let dismissBarBtn = UIBarButtonItem(image: image?.withRenderingMode(.alwaysTemplate), style: .plain, target: self, action: #selector(MMModalDismissableViewController.closeVC))
            dismissBarBtn.accessibilityLabel = ChatLocalization.localizedString(forKey: "mm_button_back")
            self.navigationItem.leftBarButtonItem = dismissBarBtn;
		}
	}
	
	public override func viewDidLoad() {
		super.viewDidLoad()
		self.edgesForExtendedLayout = UIRectEdge()
        self.view.backgroundColor = MMChatSettings.sharedInstance.backgroundColor ?? .white
		self.navigationItem.backBarButtonItem = UIBarButtonItem(title:"", style:UIBarButtonItem.Style.plain, target:nil, action:nil)
		self.navigationItem.backBarButtonItem?.title = ""
	}
	
	@objc func closeVC() {
		self.dismiss(animated: true, completion: nil)
	}
}
