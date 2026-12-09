import AppKit
@preconcurrency import ApplicationServices
import Carbon.HIToolbox

/// An exact, opaque focus snapshot. No field text is read or retained.
@MainActor
final class InsertionTarget {
    fileprivate let application: NSRunningApplication
    fileprivate let window: AXUIElement
    fileprivate let element: AXUIElement
    fileprivate let method: Method
    private var observer: AXObserver?
    private var appActivation: (any NSObjectProtocol)?
    private var valid = true

    fileprivate enum Method: Equatable {
        case selectedText, paste, terminalPaste
    }

    private init(_ snapshot: Snapshot) {
        application = snapshot.application
        window = snapshot.window
        element = snapshot.element
        method = snapshot.method
    }

    isolated deinit { cancelObservation() }

    static func capture() -> InsertionTarget? {
        guard let snapshot = focusedSnapshot() else { return nil }
        let target = InsertionTarget(snapshot)
        guard target.beginObservation(), target.stillFocused() else { return nil }
        return target
    }

    /// Invalidates the snapshot immediately and releases its notifications.
    func cancelObservation() {
        valid = false
        if let observer {
            CFRunLoopSourceInvalidate(AXObserverGetRunLoopSource(observer))
            self.observer = nil
        }
        if let appActivation {
            NSWorkspace.shared.notificationCenter.removeObserver(appActivation)
            self.appActivation = nil
        }
    }

    private struct Snapshot {
        let application: NSRunningApplication
        let window: AXUIElement
        let element: AXUIElement
        let method: Method
    }

    private static func focusedSnapshot() -> Snapshot? {
        guard AXIsProcessTrusted(), !IsSecureEventInputEnabled(),
              let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return nil }

        let system = AXUIElementCreateSystemWide()
        // AX calls cross process boundaries. Use a short timeout so a hung app
        // cannot hold up the shortcut handler indefinitely.
        AXUIElementSetMessagingTimeout(system, 0.05)
        let root = AXUIElementCreateApplication(app.processIdentifier)
        guard let window = root.element(kAXFocusedWindowAttribute),
              let focus = root.element(kAXFocusedUIElementAttribute),
              window.belongs(to: app), focus.belongs(to: app),
              focus.attribute(kAXFocusedAttribute) as? Bool == true,
              let owningWindow = focus.element(kAXWindowAttribute), CFEqual(window, owningWindow),
              let method = method(for: focus, app: app),
              app == NSWorkspace.shared.frontmostApplication,
              !IsSecureEventInputEnabled() else { return nil }

        return Snapshot(application: app, window: window, element: focus, method: method)
    }

    private func beginObservation() -> Bool {
        let pid = application.processIdentifier
        var value: AXObserver?
        guard AXObserverCreate(pid, Self.focusChanged, &value) == .success, let value else { return false }
        let root = AXUIElementCreateApplication(pid)
        let context = Unmanaged.passUnretained(self).toOpaque()
        // Both subscriptions are required. For an app that cannot report them,
        // a fresh match at insertion time cannot rule out leaving and returning.
        for event in [kAXFocusedUIElementChangedNotification, kAXFocusedWindowChangedNotification] {
            guard AXObserverAddNotification(value, root, event as CFString, context) == .success else {
                return false
            }
        }
        observer = value
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(value), .commonModes)
        appActivation = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] notification in
            let activatedPID = (notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier
            if activatedPID != pid { MainActor.assumeIsolated { self?.cancelObservation() } }
        }
        return true
    }

    private nonisolated static let focusChanged: AXObserverCallback = { _, _, _, context in
        guard let context else { return }
        let target = Unmanaged<InsertionTarget>.fromOpaque(context).takeUnretainedValue()
        MainActor.assumeIsolated { target.cancelObservation() }
    }

    fileprivate func stillFocused() -> Bool {
        guard valid, !application.isTerminated, let current = Self.focusedSnapshot(), valid else { return false }
        // A window title, process ID, or AX role alone cannot distinguish a new
        // document or another Ghostty pane. Compare the actual AX identities.
        return application == current.application && method == current.method &&
            CFEqual(window, current.window) && CFEqual(element, current.element)
    }

    private static func method(for focus: AXUIElement, app: NSRunningApplication) -> Method? {
        guard let role = focus.attribute(kAXRoleAttribute) as? String,
              role == kAXTextFieldRole || role == kAXTextAreaRole else { return nil }

        var subrole: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(focus, kAXSubroleAttribute as CFString, &subrole)
        switch status {
        case .success:
            guard let name = subrole as? String, name != kAXSecureTextFieldSubrole else { return nil }
        case .noValue, .attributeUnsupported: break
        default: return nil
        }

        var enabled: CFTypeRef?
        switch AXUIElementCopyAttributeValue(focus, kAXEnabledAttribute as CFString, &enabled) {
        case .success: guard enabled as? Bool == true else { return nil }
        // NSTextView and Ghostty surfaces may omit AXEnabled. Ordinary editors
        // still need a settable text attribute to qualify below.
        case .noValue, .attributeUnsupported: break
        default: return nil
        }
        // Ghostty exposes each surface as AXTextArea. It implements clipboard
        // paste, but not an AX setter for typing into the focused terminal.
        if app.bundleIdentifier == "com.mitchellh.ghostty", role == kAXTextAreaRole,
           focus.attribute(kAXHelpAttribute) as? String == "Terminal content area" {
            return .terminalPaste
        }
        if focus.isSettable(kAXSelectedTextAttribute) { return .selectedText }
        // Don't send a paste to an arbitrary read-only text area or a non-text
        // control that might handle it as an application shortcut.
        return focus.isSettable(kAXValueAttribute) ? .paste : nil
    }
}

@MainActor
private extension AXUIElement {
    func attribute(_ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(self, name as CFString, &value) == .success else { return nil }
        return value
    }

    func element(_ name: String) -> AXUIElement? {
        guard let value = attribute(name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    func belongs(to app: NSRunningApplication) -> Bool {
        var pid: pid_t = 0
        return AXUIElementGetPid(self, &pid) == .success && pid == app.processIdentifier
    }

    func isSettable(_ name: String) -> Bool {
        var writable = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(self, name as CFString, &writable) == .success && writable.boolValue
    }
}

@MainActor
enum TextInsertion {
    static var accessibilityAuthorized: Bool { AXIsProcessTrusted() }

    static func requestAccessibility() {
        // The SDK imports this constant as an unmanaged CFString.
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    /// Returns false if the result should remain in memory for an explicit action.
    /// A posted paste doesn't have an acknowledgement in macOS.
    static func insert(_ text: String, target: InsertionTarget) async -> Bool {
        defer { target.cancelObservation() }
        guard !text.isEmpty, !Task.isCancelled, target.stillFocused() else { return false }
        switch target.method {
        case .selectedText:
            // Never retry an attempted AX write via paste; an app may have acted
            // on it even when AX reports a failure or times out.
            return AXUIElementSetAttributeValue(target.element, kAXSelectedTextAttribute as CFString,
                text as CFString) == .success
        case .paste, .terminalPaste:
            guard target.method != .terminalPaste || isSingleLineTerminalText(text),
                  CGPreflightPostEventAccess(),
                  let source = CGEventSource(stateID: .privateState),
                  let keyDown = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true),
                  let keyUp = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false)
            else { return false }
            keyDown.flags = .maskCommand
            keyUp.flags = .maskCommand
            return await ClipboardPaste.perform(text, on: .general, verify: target.stillFocused) {
                keyDown.postToPid(target.application.processIdentifier)
                keyUp.postToPid(target.application.processIdentifier)
            }
        }
    }

    /// A pasted newline/control sequence can run input in an interactive program even
    /// with no synthetic Return. Leave such terminal dictation in memory unchanged.
    static func isSingleLineTerminalText(_ text: String) -> Bool {
        !text.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0) }
    }

    static func explicitCopy(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }
}
