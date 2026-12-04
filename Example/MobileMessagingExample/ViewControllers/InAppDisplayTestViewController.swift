//
//  Example/MobileMessagingExample/ViewControllers/InAppDisplayTestViewController.swift
//  MobileMessagingExample
//
//  Copyright (c) 2016-2025 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

import UIKit
import UserNotifications
import MobileMessaging

// MARK: - Startup settings

/// Settings applied when the SDK starts (see `AppDelegate.startMobileMessaging()`). Change them, then kill and relaunch the app.
enum InAppDisplayStartupSettings {
    private static let startDisabledKey = "com.infobip.example.inAppDisplay.startDisabled"
    private static let autoEnableDelayKey = "com.infobip.example.inAppDisplay.autoEnableDelay"
    
    static let autoEnableDelayOptions: [Int] = [0, 10, 30, 60]
    
    /// Passed to `withFullFeaturedInAppDisplayEnabled(_:)`.
    static var startDisabled: Bool {
        get { UserDefaults.standard.bool(forKey: startDisabledKey) }
        set { UserDefaults.standard.set(newValue, forKey: startDisabledKey) }
    }
    
    /// Seconds after the SDK start after which the display gets enabled, simulating a login. 0 means off.
    static var autoEnableDelay: Int {
        get { UserDefaults.standard.integer(forKey: autoEnableDelayKey) }
        set { UserDefaults.standard.set(newValue, forKey: autoEnableDelayKey) }
    }
}

// MARK: - Monitor

/// Logs what happens around in-app notifications and runs the timed scenarios, so they keep working when the test screen is
/// closed or the app is in the background.
final class InAppDisplayMonitor: NSObject, MMMessageHandlingDelegate {
    static let shared = InAppDisplayMonitor()
    
    struct Event {
        let date: Date
        let text: String
    }
    
    struct ScheduledChange {
        let enabled: Bool
        let fireDate: Date
        let reason: String
        let workItem: DispatchWorkItem
    }
    
    // All state is accessed on the main thread.
    private(set) var events: [Event] = []
    private(set) var lastInAppMessage: MM_MTMessage?
    /// Any other push (i.e. mirror push notifications).
    private(set) var lastPushMessage: MM_MTMessage?
    /// Popups and fullscreens only, the SDK doesn't ask the app before presenting a banner.
    private(set) var lastPresentedMessage: MM_MTMessage?
    private(set) var scheduledChange: ScheduledChange?
    /// When set, the display gets disabled this many seconds after the next in-app notification is received.
    var pauseDelayAfterNextInApp: TimeInterval?
    var onChange: (() -> Void)?
    
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    private static let maxEvents = 100
    
    private override init() {
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(handleMessageReceived(_:)),
                                               name: NSNotification.Name(rawValue: MMNotificationMessageReceived), object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleDidBecomeActive),
                                               name: UIApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleDidEnterBackground),
                                               name: UIApplication.didEnterBackgroundNotification, object: nil)
    }
    
    // MARK: Display permission
    
    var isDisplayEnabled: Bool { MobileMessaging.isFullFeaturedInAppDisplayEnabled }
    
    func setDisplayEnabled(_ enabled: Bool, reason: String) {
        MobileMessaging.setFullFeaturedInAppDisplayEnabled(enabled)
        log("Display \(enabled ? "ENABLED" : "DISABLED") (\(reason))")
    }
    
    /// Changes the permission after a delay. Keeps running in the background for a while so it can be tested while the app is
    /// backgrounded.
    func scheduleDisplayEnabled(_ enabled: Bool, after seconds: TimeInterval, reason: String) {
        cancelScheduledChange(silently: true)
        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.scheduledChange = nil
            self.setDisplayEnabled(enabled, reason: reason)
            self.endBackgroundTask()
        }
        scheduledChange = ScheduledChange(enabled: enabled, fireDate: Date().addingTimeInterval(seconds), reason: reason, workItem: workItem)
        beginBackgroundTask()
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: workItem)
        log("Scheduled: display \(enabled ? "enabled" : "disabled") in \(Int(seconds)) s")
    }
    
    func cancelScheduledChange(silently: Bool = false) {
        guard let scheduledChange else { return }
        scheduledChange.workItem.cancel()
        self.scheduledChange = nil
        endBackgroundTask()
        if !silently {
            log("Scheduled change cancelled")
        }
    }
    
    // MARK: Log
    
    func log(_ text: String) {
        let append = {
            self.events.insert(Event(date: Date(), text: text), at: 0)
            if self.events.count > InAppDisplayMonitor.maxEvents {
                self.events.removeLast()
            }
            NSLog("[InAppDisplayTest] %@", text)
            self.onChange?()
        }
        Thread.isMainThread ? append() : DispatchQueue.main.async(execute: append)
    }
    
    func clearLog() {
        events.removeAll()
        onChange?()
    }
    
    // MARK: Observers
    
    @objc private func handleMessageReceived(_ notification: Notification) {
        guard let message = notification.userInfo?[MMNotificationKeyMessage] as? MM_MTMessage else { return }
        DispatchQueue.main.async {
            let isInApp = message.isInAppNotification
            self.log("Received \(isInApp ? "in-app" : "push") \(message.shortDescription)")
            guard isInApp else {
                self.lastPushMessage = message
                self.onChange?()
                return
            }
            self.lastInAppMessage = message
            if let delay = self.pauseDelayAfterNextInApp {
                self.pauseDelayAfterNextInApp = nil
                if delay == 0 {
                    // Right away: the in-app is queued or starts loading at this point, nothing is visible yet.
                    self.setDisplayEnabled(false, reason: "right after receiving \(message.shortId), while it's queued/loading")
                } else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                        self.setDisplayEnabled(false, reason: "\(delay) s after receiving \(message.shortId)")
                    }
                }
            }
        }
    }
    
    @objc private func handleDidBecomeActive() {
        log("App became active")
    }
    
    @objc private func handleDidEnterBackground() {
        log("App entered background")
    }
    
    // MARK: MMMessageHandlingDelegate
    
    func shouldShowModalInAppNotification(for message: MM_MTMessage) -> Bool {
        log("Eligibility check for \(message.shortId) (message received)")
        return true
    }
    
    func inAppPresentingViewController(for message: MM_MTMessage) -> UIViewController? {
        // Asked right before a popup or fullscreen in-app is shown. Returning nil keeps the default presenter.
        DispatchQueue.main.async {
            self.lastPresentedMessage = message
            self.log("About to present \(message.shortId)")
        }
        return nil
    }
    
#if targetEnvironment(simulator)
    /// Simulator only: content-available pushes don't reach `application(_:didReceiveRemoteNotification:fetchCompletionHandler:)`
    /// on the simulator, so pushes received in foreground are handed to the SDK here, through the same public entry point.
    /// On a device the app delegate receives them and the SDK ignores the duplicate.
    func willPresentInForeground(message: MM_MTMessage?, notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        let userInfo = notification.request.content.userInfo
        if MM_MTMessage.isCorrectPayload(userInfo) {
            MobileMessaging.didReceiveRemoteNotification(userInfo) { _ in }
        }
        // Same as the SDK default: no system banner for in-apps and modal mirror pushes.
        if message?.isInAppNotification == true || message?.inAppStyle == .Modal {
            completionHandler([])
        } else {
            completionHandler([.banner, .list, .sound])
        }
    }
#endif
    
    // MARK: Background task
    
    private func beginBackgroundTask() {
        guard backgroundTask == .invalid else { return }
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "InAppDisplayScheduledChange") { [weak self] in
            self?.endBackgroundTask()
        }
    }
    
    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }
}

private extension MM_MTMessage {
    var isInAppNotification: Bool {
        internalData?["inAppDetails"] != nil
    }
    
    var shortId: String {
        String(messageId.prefix(8))
    }
    
    var isInAppExpired: Bool {
        inAppExpiryDateTime.map { Date().timeIntervalSince1970 > $0 } ?? false
    }
    
    var shortDescription: String {
        var description = "\(shortId) \"\(text ?? "")\""
        if let expiry = inAppExpiryDateTime {
            let date = Date(timeIntervalSince1970: expiry)
            description += isInAppExpired ? " (expired)" : " (expires \(DateFormatter.localizedString(from: date, dateStyle: Calendar.current.isDateInToday(date) ? .none : .short, timeStyle: .medium)))"
        }
        return description
    }
}

// MARK: - Test screen

/// Scenarios for testing `withFullFeaturedInAppDisplayEnabled(_:)` and `setFullFeaturedInAppDisplayEnabled(_:)`.
/// Send in-app notifications from the portal while running them and watch the event log.
final class InAppDisplayTestViewController: UITableViewController {
    private enum Section: Int, CaseIterable {
        case status, runtime, startup, log
    }
    
    private enum StatusRow: Int, CaseIterable {
        case display, scheduled, lastInApp, lastPresented, lastPush
    }
    
    private enum RuntimeRow: Int, CaseIterable {
        case pauseAndResume, resumeInBackground, pauseWhileLoading, pauseWhileVisible, lockApp, showManually, depersonalize, restartSDK, restartSDKLater
        
        var title: String {
            switch self {
            case .pauseAndResume: return "Pause now, resume in 30 s"
            case .resumeInBackground: return "Pause now, resume in 15 s (go to background)"
            case .pauseWhileLoading: return "Pause as soon as next in-app arrives"
            case .pauseWhileVisible: return "Pause 5 s after next in-app arrives"
            case .lockApp: return "Lock app (paused until unlocked)"
            case .showManually: return "Show last in-app manually"
            case .depersonalize: return "Depersonalize now"
            case .restartSDK: return "Restart SDK (stop + start)"
            case .restartSDKLater: return "Restart SDK in 10 s"
            }
        }
        
        var subtitle: String {
            switch self {
            case .pauseAndResume: return "Send A, B, C within 30 s. Expected: nothing shows, then only C (if not expired)."
            case .resumeInBackground: return "Send an in-app, background the app before the timer fires. Expected: it shows only once you come back."
            case .pauseWhileLoading: return "Send an in-app. Expected: it doesn't appear. Enabling the display shows it."
            case .pauseWhileVisible: return "Send an in-app, don't close it. Expected: it stays visible after the display gets paused."
            case .lockApp: return "Send in-apps while locked. Expected: the latest one shows after unlocking."
            case .showManually: return "Calls showModalInAppNotification. Expected: shows only when display is enabled, otherwise pending."
            case .depersonalize: return "Works for anonymous and personalized users. Expected: pending in-app is dropped, display permission stays as it is."
            case .restartSDK: return "Expected: display goes back to the startup value, pending in-app is dropped."
            case .restartSDKLater: return "Send an in-app and keep it open. Expected: no crash, the in-app can still be closed, new in-apps work."
            }
        }
    }
    
    private enum StartupRow: Int, CaseIterable {
        case startDisabled, autoEnable
    }
    
    private var refreshTimer: Timer?
    private let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()
    
    init() {
        super.init(style: .insetGrouped)
        title = "In-App Display"
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        InAppDisplayMonitor.shared.onChange = { [weak self] in self?.tableView.reloadData() }
        // Refreshes the countdown of the scheduled change.
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard InAppDisplayMonitor.shared.scheduledChange != nil else { return }
            self?.tableView.reloadRows(at: [IndexPath(row: StatusRow.scheduled.rawValue, section: Section.status.rawValue)], with: .none)
        }
        tableView.reloadData()
    }
    
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        refreshTimer?.invalidate()
        refreshTimer = nil
        InAppDisplayMonitor.shared.onChange = nil
    }
    
    // MARK: - Table view
    
    override func numberOfSections(in tableView: UITableView) -> Int {
        Section.allCases.count
    }
    
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch Section(rawValue: section)! {
        case .status: return StatusRow.allCases.count
        case .runtime: return RuntimeRow.allCases.count
        case .startup: return StartupRow.allCases.count
        case .log: return InAppDisplayMonitor.shared.events.count + 1
        }
    }
    
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch Section(rawValue: section)! {
        case .status: return "Status"
        case .runtime: return "Runtime scenarios"
        case .startup: return "Startup (kill and relaunch the app to apply)"
        case .log: return "Event log"
        }
    }
    
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        switch Section(rawValue: section)! {
        case .status:
            return "Display is enabled by default. Native in-apps and mirror push notifications are never affected."
        case .startup:
            return "With display disabled at start, in-apps received before it gets enabled aren't shown. Only the latest of them shows once the display is enabled, if it hasn't expired."
        case .runtime, .log:
            return nil
        }
    }
    
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        var content = cell.defaultContentConfiguration()
        content.secondaryTextProperties.color = .secondaryLabel
        content.secondaryTextProperties.numberOfLines = 0
        let monitor = InAppDisplayMonitor.shared
        
        switch Section(rawValue: indexPath.section)! {
        case .status:
            let statusRow = StatusRow(rawValue: indexPath.row)!
            cell.accessibilityIdentifier = "status.\(statusRow)"
            switch statusRow {
            case .display:
                content.text = "In-app display"
                content.secondaryText = monitor.isDisplayEnabled ? "Enabled" : "Disabled (paused)"
                let toggle = UISwitch()
                toggle.isOn = monitor.isDisplayEnabled
                toggle.addTarget(self, action: #selector(displaySwitchChanged(_:)), for: .valueChanged)
                cell.accessoryView = toggle
                cell.selectionStyle = .none
            case .scheduled:
                content.text = "Scheduled change"
                if let change = monitor.scheduledChange {
                    let seconds = max(0, Int(change.fireDate.timeIntervalSinceNow.rounded()))
                    content.secondaryText = "\(change.enabled ? "Enable" : "Disable") in \(seconds) s. Tap to cancel."
                } else {
                    content.secondaryText = "None"
                    cell.selectionStyle = .none
                }
            case .lastInApp:
                content.text = "Last received in-app"
                content.secondaryText = monitor.lastInAppMessage?.shortDescription ?? "None since app launch"
                cell.selectionStyle = .none
            case .lastPresented:
                content.text = "Last presented in-app (popup/fullscreen)"
                content.secondaryText = monitor.lastPresentedMessage?.shortDescription ?? "None since app launch"
                cell.selectionStyle = .none
            case .lastPush:
                content.text = "Last received push (mirror and others)"
                content.secondaryText = monitor.lastPushMessage?.shortDescription ?? "None since app launch"
                cell.selectionStyle = .none
            }
        case .runtime:
            let row = RuntimeRow(rawValue: indexPath.row)!
            content.text = row.title
            content.textProperties.color = customBarColor
            content.secondaryText = row.subtitle
            if let delay = monitor.pauseDelayAfterNextInApp, (row == .pauseWhileLoading && delay == 0) || (row == .pauseWhileVisible && delay >= 1) {
                content.secondaryText = "Armed: waiting for the next in-app. Tap to disarm."
            }
        case .startup:
            let startupRow = StartupRow(rawValue: indexPath.row)!
            cell.accessibilityIdentifier = startupRow == .startDisabled ? "startup.disabled" : "startup.autoEnable"
            switch startupRow {
            case .startDisabled:
                content.text = "Start with display disabled"
                content.secondaryText = "withFullFeaturedInAppDisplayEnabled(false)"
                let toggle = UISwitch()
                toggle.isOn = InAppDisplayStartupSettings.startDisabled
                toggle.addTarget(self, action: #selector(startDisabledSwitchChanged(_:)), for: .valueChanged)
                cell.accessoryView = toggle
                cell.selectionStyle = .none
            case .autoEnable:
                let delay = InAppDisplayStartupSettings.autoEnableDelay
                content.text = "Enable after start (simulated login)"
                content.secondaryText = delay == 0 ? "Off. Tap to change." : "\(delay) s after SDK start. Tap to change."
            }
        case .log:
            if indexPath.row == 0 {
                content.text = "Clear log"
                content.textProperties.color = .systemRed
            } else {
                let event = monitor.events[indexPath.row - 1]
                content.text = event.text
                content.textProperties.font = .preferredFont(forTextStyle: .footnote)
                content.textProperties.numberOfLines = 0
                content.secondaryText = timeFormatter.string(from: event.date)
                cell.selectionStyle = .none
            }
        }
        cell.contentConfiguration = content
        return cell
    }
    
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let monitor = InAppDisplayMonitor.shared
        
        switch Section(rawValue: indexPath.section)! {
        case .status:
            if StatusRow(rawValue: indexPath.row) == .scheduled {
                monitor.cancelScheduledChange()
            }
        case .runtime:
            runScenario(RuntimeRow(rawValue: indexPath.row)!)
        case .startup:
            if StartupRow(rawValue: indexPath.row) == .autoEnable {
                let options = InAppDisplayStartupSettings.autoEnableDelayOptions
                let index = options.firstIndex(of: InAppDisplayStartupSettings.autoEnableDelay) ?? 0
                InAppDisplayStartupSettings.autoEnableDelay = options[(index + 1) % options.count]
            }
        case .log:
            if indexPath.row == 0 {
                monitor.clearLog()
            }
        }
        tableView.reloadData()
    }
    
    // MARK: - Actions
    
    @objc private func displaySwitchChanged(_ sender: UISwitch) {
        InAppDisplayMonitor.shared.cancelScheduledChange(silently: true)
        InAppDisplayMonitor.shared.setDisplayEnabled(sender.isOn, reason: "switch")
    }
    
    @objc private func startDisabledSwitchChanged(_ sender: UISwitch) {
        InAppDisplayStartupSettings.startDisabled = sender.isOn
        tableView.reloadData()
    }
    
    private func runScenario(_ scenario: RuntimeRow) {
        let monitor = InAppDisplayMonitor.shared
        switch scenario {
        case .pauseAndResume:
            monitor.setDisplayEnabled(false, reason: scenario.title)
            monitor.scheduleDisplayEnabled(true, after: 30, reason: "30 s timer")
        case .resumeInBackground:
            monitor.setDisplayEnabled(false, reason: scenario.title)
            monitor.scheduleDisplayEnabled(true, after: 15, reason: "15 s timer")
        case .pauseWhileLoading, .pauseWhileVisible:
            let delay: TimeInterval = scenario == .pauseWhileLoading ? 0 : 5
            if monitor.pauseDelayAfterNextInApp == delay {
                monitor.pauseDelayAfterNextInApp = nil
                monitor.log("Disarmed: pause after the next in-app")
            } else {
                monitor.pauseDelayAfterNextInApp = delay
                monitor.log("Armed: pause \(delay) s after the next in-app arrives")
            }
        case .lockApp:
            monitor.cancelScheduledChange(silently: true)
            let lockScreen = LockScreenViewController()
            // Pause before the lock screen appears, enable again only after it's gone (UI ready).
            monitor.setDisplayEnabled(false, reason: "app locked")
            present(lockScreen, animated: true)
        case .showManually:
            guard let message = monitor.lastInAppMessage else {
                showAlert(title: "No in-app yet", message: "Send an in-app notification first.")
                return
            }
            monitor.log("showModalInAppNotification(\(message.shortId)), display \(monitor.isDisplayEnabled ? "enabled" : "disabled")")
            MobileMessaging.showModalInAppNotification(forMessage: message)
        case .depersonalize:
            monitor.log("Depersonalizing...")
            MobileMessaging.depersonalize { status, error in
                let result = error.map { "failed: \($0.localizedDescription)" } ?? "status \(status.rawValue == 0 ? "undefined" : status.rawValue == 1 ? "pending" : "success")"
                monitor.log("Depersonalize finished, \(result)")
                self.showAlert(title: "Depersonalize finished", message: result)
            }
        case .restartSDK:
            monitor.cancelScheduledChange(silently: true)
            InAppDisplayTestViewController.restartSDK()
        case .restartSDKLater:
            monitor.log("SDK restart in 10 s")
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) {
                InAppDisplayTestViewController.restartSDK()
            }
        }
    }
    
    static func restartSDK() {
        InAppDisplayMonitor.shared.log("Stopping SDK...")
        MobileMessaging.stop {
            DispatchQueue.main.async {
                (UIApplication.shared.delegate as? AppDelegate)?.startMobileMessaging()
            }
        }
    }
    
    private func showAlert(title: String, message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }
}

// MARK: - Lock screen

/// Simulates an app lock screen. The display is paused while it's visible and enabled once it's dismissed.
final class LockScreenViewController: UIViewController {
    init() {
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
        isModalInPresentation = true
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = customBarColor
        
        let icon = UIImageView(image: UIImage(systemName: "lock.fill"))
        icon.tintColor = .white
        icon.contentMode = .scaleAspectFit
        icon.heightAnchor.constraint(equalToConstant: 64).isActive = true
        
        let label = UILabel()
        label.text = "App locked\nIn-app display is paused.\nSend some in-apps, then unlock."
        label.textColor = .white
        label.numberOfLines = 0
        label.textAlignment = .center
        label.font = .preferredFont(forTextStyle: .headline)
        
        var configuration = UIButton.Configuration.filled()
        configuration.title = "Unlock"
        configuration.baseBackgroundColor = .white
        configuration.baseForegroundColor = customBarColor
        configuration.cornerStyle = .capsule
        let unlockButton = UIButton(configuration: configuration, primaryAction: UIAction { [weak self] _ in
            self?.unlock()
        })
        
        let stack = UIStackView(arrangedSubviews: [icon, label, unlockButton])
        stack.axis = .vertical
        stack.spacing = 24
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 24)
        ])
    }
    
    private func unlock() {
        dismiss(animated: true) {
            InAppDisplayMonitor.shared.setDisplayEnabled(true, reason: "app unlocked")
        }
    }
}
