import AppKit
@preconcurrency import ApplicationServices
import Carbon.HIToolbox

/// A focus snapshot for one insertion. No field text is read or retained.
@MainActor
final class InsertionTarget {
    enum Method: Equatable {
        case selectedText, paste, fallbackPaste, terminalPaste

        var requiresSingleLine: Bool { self == .fallbackPaste || self == .terminalPaste }
    }

    enum Purpose { case automatic, explicit }
    enum Surface { case native, web, unknown }

    private struct Snapshot {
        let application: NSRunningApplication
        let window: AXUIElement?
        let element: AXUIElement?
        let method: Method?
        let role: String?
        let document: String?
        let title: String?
        let webArea: AXUIElement?
        let webURL: URL?
        let editableFocus: Bool
        let focusConfirmed: Bool
        let modal: Bool
        let protectedFocus: Bool
        let terminal: Bool

        var hasWindowMarker: Bool { document?.isEmpty == false || title?.isEmpty == false || webArea != nil }
        var canWaitForEditor: Bool { window != nil && hasWindowMarker && !focusConfirmed && !modal && !protectedFocus }
    }

    private let snapshot: Snapshot
    private let purpose: Purpose
    private let expectsStopKey: Bool
    private let tracksDocument: Bool
    private let waitsForEditor: Bool
    fileprivate var application: NSRunningApplication { snapshot.application }
    fileprivate var method: Method? { snapshot.method }
    fileprivate var element: AXUIElement? { snapshot.element }
    private var interaction: Interaction?
    private var observer: AXObserver?
    private var appActivation: (any NSObjectProtocol)?
    private var valid = true
    private var windowUnchanged = true
    private var watchesWindow = false

    private init(_ snapshot: Snapshot, purpose: Purpose, expectsStopKey: Bool, tracksDocument: Bool = false,
                 waitsForEditor: Bool = false) {
        self.snapshot = snapshot
        self.purpose = purpose
        self.expectsStopKey = expectsStopKey
        self.tracksDocument = tracksDocument
        self.waitsForEditor = waitsForEditor
    }

    isolated deinit { cancelObservation() }

    static func capture(purpose: Purpose = .explicit) -> InsertionTarget? {
        let interaction = Interaction.current()
        guard let snapshot = focusedSnapshot(for: purpose), snapshot.method != nil else { return nil }
        return makeTarget(snapshot, purpose: purpose, interaction: interaction)
    }

    static func captureRecording(expectsStopKey: Bool) -> InsertionTarget? {
        let interaction = Interaction.current()
        guard let snapshot = focusedSnapshot(for: .automatic, tracksDocument: true) else { return nil }
        let waits = snapshot.canWaitForEditor
        guard waits || snapshot.method != nil else { return nil }
        return makeTarget(snapshot, purpose: .automatic, interaction: interaction, expectsStopKey: expectsStopKey,
                          tracksDocument: true, waitsForEditor: waits)
    }

    private static func makeTarget(_ snapshot: Snapshot, purpose: Purpose, interaction: Interaction,
                                   expectsStopKey: Bool = false, tracksDocument: Bool = false,
                                   waitsForEditor: Bool = false, pinInteraction: Bool = false) -> InsertionTarget? {
        let target = InsertionTarget(snapshot, purpose: purpose, expectsStopKey: expectsStopKey,
                                     tracksDocument: tracksDocument, waitsForEditor: waitsForEditor)
        if pinInteraction || snapshot.method == .fallbackPaste || (purpose == .explicit && snapshot.method != .selectedText) {
            target.interaction = interaction
        }
        guard target.beginObservation(), target.stillFocused() else { return nil }
        return target
    }

    /// Select once, at key release/second press, not when transcription finishes.
    func targetAtStop() -> InsertionTarget? {
        let now = Interaction.current()
        if waitsForEditor, watchesWindow, windowUnchanged,
           let current = Self.focusedSnapshot(for: .automatic, tracksDocument: true),
           Self.allowsLateFocus(waiting: waitsForEditor, windowStayedActive: windowUnchanged,
             sameApp: application == current.application, sameWindow: Self.same(snapshot.window, current.window),
             sameDocument: sameDocument(as: current, allowingNewWebArea: true),
             editableFocus: current.editableFocus && current.method != nil && !current.terminal, modal: current.modal) {
            cancelObservation()
            return Self.makeTarget(current, purpose: .automatic, interaction: now, tracksDocument: true, pinInteraction: true)
        }
        // Opaque editors can still take the original paste if focus and input stayed put.
        // Allow the configured stop chord's key-down, but no other intervening input.
        guard valid, method != nil,
              interaction?.matches(now, allowingKeyDowns: expectsStopKey ? 1 : 0) ?? true else {
            cancelObservation()
            return nil
        }
        if interaction != nil { interaction = now }
        return self
    }

    static func allowsLateFocus(waiting: Bool, windowStayedActive: Bool, sameApp: Bool, sameWindow: Bool,
                                sameDocument: Bool, editableFocus: Bool, modal: Bool) -> Bool {
        waiting && windowStayedActive && sameApp && sameWindow && sameDocument && editableFocus && !modal
    }

    /// Invalidates the snapshot immediately and releases its notifications.
    func cancelObservation() {
        valid = false
        windowUnchanged = false
        if let observer {
            CFRunLoopSourceInvalidate(AXObserverGetRunLoopSource(observer))
            self.observer = nil
        }
        if let appActivation {
            NSWorkspace.shared.notificationCenter.removeObserver(appActivation)
            self.appActivation = nil
        }
    }

    struct Interaction {
        let keys: UInt32
        let clicks: [UInt32]

        static func current() -> Self {
            let buttons: [CGEventType] = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
            return .init(keys: CGEventSource.counterForEventType(.hidSystemState, eventType: .keyDown),
                         clicks: buttons.map { CGEventSource.counterForEventType(.hidSystemState, eventType: $0) })
        }

        func matches(_ other: Self, allowingKeyDowns: UInt32 = 0) -> Bool {
            clicks == other.clicks && other.keys &- keys <= allowingKeyDowns
        }
    }

    // Custom editors and browsers can expose only a container (or no AX field).
    // Reject known controls rather than requiring all apps to expose a text role.
    private static let nonTextRoles: Set<String> = [
        kAXButtonRole, kAXCheckBoxRole, kAXRadioButtonRole, kAXPopUpButtonRole, kAXMenuButtonRole,
        kAXMenuItemRole, kAXMenuRole, kAXMenuBarRole, kAXMenuBarItemRole, kAXStaticTextRole,
        kAXImageRole, "AXLink", kAXDisclosureTriangleRole, kAXScrollBarRole, kAXSliderRole,
        kAXIncrementorRole, kAXTabGroupRole, kAXToolbarRole, kAXSplitterRole, "AXDockItem"
    ]
    private static let textRoles: Set<String> = [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole]

    static func chooseMethod(role: String?, subrole: String? = nil, enabled: Bool? = nil, editable: Bool? = nil,
                             exactField: Bool = false, selectedTextWritable: Bool = false, valueWritable: Bool = false,
                             surface: Surface = .unknown, visible: Bool = false, terminal: Bool = false) -> Method? {
        guard enabled != false, subrole != kAXSecureTextFieldSubrole, role != kAXSecureTextFieldSubrole,
              role.map({ !nonTextRoles.contains($0) }) ?? true else { return nil }
        if terminal { return exactField ? .terminalPaste : .fallbackPaste }
        guard editable != false else { return nil }
        // Browsers can report that AXSelectedText is writable without applying the edit.
        // A hidden native text proxy can do the same. Use the app's paste action instead.
        if exactField, visible, let role, textRoles.contains(role) {
            if surface == .native, selectedTextWritable { return .selectedText }
            if surface == .native, valueWritable || editable == true { return .paste }
        }
        return .fallbackPaste
    }

    static func allowsFallback(_ purpose: Purpose, hasWindow: Bool, hasFocusedChild: Bool,
                               hasFocusedElement: Bool, hasWindowMarker: Bool, modal: Bool) -> Bool {
        guard !modal else { return false }
        switch purpose {
        case .automatic: return hasWindow && (hasFocusedChild || hasWindowMarker)
        case .explicit: return hasWindow || hasFocusedElement
        }
    }

    static func allowsDestination(_ purpose: Purpose, bundleID: String?, terminal: Bool) -> Bool {
        // A terminal can switch panes without changing its window, title, or AX field.
        // The explicit Paste Last shortcut can still use the terminal's current pane.
        purpose == .explicit || (!terminal && bundleID != "com.mitchellh.ghostty")
    }

    private static func focusedSnapshot(for purpose: Purpose, tracksDocument: Bool = false) -> Snapshot? {
        guard AXIsProcessTrusted(), !IsSecureEventInputEnabled(),
              let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return nil }

        // Missing AX information is different from a failed or timed-out query.
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.05)
        let root = AXUIElementCreateApplication(app.processIdentifier)
        guard let reportedWindow = root.optionalElement(kAXFocusedWindowAttribute),
              let reportedFocus = root.optionalElement(kAXFocusedUIElementAttribute) else { return nil }
        let focus = reportedFocus ?? system.optionalElement(kAXFocusedUIElementAttribute).flatMap { $0 }
        guard focus.map({ $0.belongs(to: app) }) ?? true else { return nil }
        var window = reportedWindow
        guard window.map({ $0.belongs(to: app) }) ?? true else { return nil }

        var role: String?
        var subrole: String?
        var enabled: Bool?
        var editable: Bool?
        var exact = false
        var focused = false
        var terminal = false
        if let focus {
            AXUIElementSetMessagingTimeout(focus, 0.05)
            guard let focusRole = focus.optionalAttribute(kAXRoleAttribute, as: String.self),
                  let focusSubrole = focus.optionalAttribute(kAXSubroleAttribute, as: String.self),
                  let focusEnabled = focus.optionalAttribute(kAXEnabledAttribute, as: Bool.self),
                  let owner = focus.optionalElement(kAXWindowAttribute) else { return nil }
            if let owner {
                guard owner.belongs(to: app), window.map({ CFEqual(owner, $0) }) ?? true else { return nil }
                window = window ?? owner
            }
            role = focusRole
            subrole = focusSubrole
            enabled = focusEnabled
            // For containers, AXEditable=false can describe a wrapper around an editor.
            if let role, textRoles.contains(role) || role == "AXDocument" {
                guard let editability = focus.optionalAttribute("AXEditable", as: Bool.self) else { return nil }
                editable = editability
            } else if tracksDocument && (role == "AXWebArea" || role == kAXGroupRole) {
                // Missing editability for a wrapper is not evidence of a text editor.
                editable = focus.optionalAttribute("AXEditable", as: Bool.self).flatMap { $0 }
            }
            focused = focus.attribute(kAXFocusedAttribute) as? Bool == true
            exact = owner != nil && reportedWindow != nil && focused
            // Ghostty reports its terminal as an AXTextArea. Preserve the terminal guard.
            terminal = role == "AXTerminal" || (app.bundleIdentifier == "com.mitchellh.ghostty" &&
                role == kAXTextAreaRole && focus.attribute(kAXHelpAttribute) as? String == "Terminal content area")
        }
        var surface = Surface.unknown
        var visible = false
        var selectedTextWritable = false
        var valueWritable = false
        var webArea: AXUIElement?
        if let focus, (exact && role.map({ textRoles.contains($0) }) == true) || tracksDocument {
            (surface, webArea) = fieldSurface(focus, role: role, in: app)
        }
        if let focus, exact, !terminal, enabled != false, editable != false, subrole != kAXSecureTextFieldSubrole,
           role.map({ textRoles.contains($0) }) == true {
            visible = surface == .native && focus.hasTextArea
            if surface == .native, visible {
                selectedTextWritable = focus.isSettable(kAXSelectedTextAttribute)
                valueWritable = !selectedTextWritable && editable != true && focus.isSettable(kAXValueAttribute)
            }
        }
        // Compare only the active web area's address, never its text or selection.
        // Without a valid address, keep using the stricter title check.
        let webURL = (webArea?.attribute(kAXURLAttribute) as? URL).flatMap { $0.scheme != nil ? $0 : nil }
        let protectedFocus = role == kAXSecureTextFieldSubrole || subrole == kAXSecureTextFieldSubrole
        var method = chooseMethod(role: role, subrole: subrole, enabled: enabled,
                                  editable: role == kAXGroupRole || role == "AXWebArea" ? nil : editable,
                                  exactField: exact, selectedTextWritable: selectedTextWritable, valueWritable: valueWritable,
                                  surface: surface, visible: visible, terminal: terminal)
        let hasEditorRole = role.map { textRoles.contains($0) } == true
        let editorKind = hasEditorRole || role == "AXDocument" || role == "AXWebArea" || role == kAXGroupRole
        let focusConfirmed = terminal || ((hasEditorRole || (editorKind && editable == true)) &&
            window != nil && (focused || reportedFocus != nil))
        let editableFocus = focusConfirmed && !protectedFocus && enabled != false && editable != false
        var document: String?
        var title: String?
        var modal = role == kAXSheetRole
        if let window, tracksDocument || method == .fallbackPaste {
            if let windowSubrole = window.optionalAttribute(kAXSubroleAttribute, as: String.self),
               let isModal = window.optionalAttribute(kAXModalAttribute, as: Bool.self),
               let sheets = window.optionalAttribute("AXSheets", as: [AXUIElement].self) {
                modal = modal || windowSubrole == kAXDialogSubrole || windowSubrole == kAXSystemDialogSubrole ||
                    isModal == true || sheets?.isEmpty == false
            } else {
                // Failed reads cannot authorize a late target or opaque paste. Do not
                // newly block an already verified native field for that reason alone.
                modal = true
            }
            document = window.attribute(kAXDocumentAttribute) as? String
            title = window.attribute(kAXTitleAttribute) as? String
        }
        if method == .fallbackPaste {
            let focusedChild = focus != nil && role != nil && role != kAXWindowRole && role != kAXApplicationRole && role != kAXUnknownRole
            if !allowsFallback(purpose, hasWindow: window != nil, hasFocusedChild: focusedChild,
                               hasFocusedElement: focus != nil,
                               hasWindowMarker: document?.isEmpty == false || title?.isEmpty == false || webURL != nil,
                               modal: modal) { method = nil }
        }
        guard allowsDestination(purpose, bundleID: app.bundleIdentifier, terminal: terminal),
              app == NSWorkspace.shared.frontmostApplication, !IsSecureEventInputEnabled() else { return nil }
        return Snapshot(application: app, window: window, element: focus, method: method, role: role,
                        document: document, title: title, webArea: webArea, webURL: webURL, editableFocus: editableFocus,
                        focusConfirmed: focusConfirmed, modal: modal, protectedFocus: protectedFocus, terminal: terminal)
    }

    /// An incomplete ancestry is never enough evidence for a direct write.
    private static func fieldSurface(_ field: AXUIElement, role: String?, in app: NSRunningApplication) -> (Surface, AXUIElement?) {
        if role == "AXWebArea" { return (.web, field) }
        let deadline = ContinuousClock.now + .milliseconds(100)
        var visited: Set<AXUIElement> = [field]
        var child = field
        for _ in 0..<16 {
            guard ContinuousClock.now < deadline,
                  let parent = child.optionalElement(kAXParentAttribute).flatMap({ $0 }),
                  parent.belongs(to: app), visited.insert(parent).inserted else { return (.unknown, nil) }
            AXUIElementSetMessagingTimeout(parent, 0.05)
            switch parent.attribute(kAXRoleAttribute) as? String {
            case "AXWebArea": return (.web, parent)
            case kAXWindowRole, kAXApplicationRole: return (.native, nil)
            case nil: return (.unknown, nil)
            default: child = parent
            }
        }
        return (.unknown, nil)
    }

    private func beginObservation() -> Bool {
        let pid = application.processIdentifier
        let requireAXObservers = purpose == .automatic && method != nil && method != .fallbackPaste
        var value: AXObserver?
        if AXObserverCreate(pid, Self.focusChanged, &value) == .success, let value {
            let root = AXUIElementCreateApplication(pid)
            let context = Unmanaged.passUnretained(self).toOpaque()
            for event in [kAXFocusedUIElementChangedNotification, kAXFocusedWindowChangedNotification] {
                let result = AXObserverAddNotification(value, root, event as CFString, context)
                guard result == .success || !requireAXObservers else { return false }
                if event == kAXFocusedWindowChangedNotification { watchesWindow = result == .success }
            }
            if (tracksDocument || method == .fallbackPaste), let window = snapshot.window {
                _ = AXObserverAddNotification(value, window, kAXTitleChangedNotification as CFString, context)
            }
            observer = value
            CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(value), .commonModes)
        } else if requireAXObservers {
            return false
        }
        appActivation = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] notification in
            let activatedPID = (notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier
            if activatedPID != pid { MainActor.assumeIsolated { self?.cancelObservation() } }
        }
        return true
    }

    private nonisolated static let focusChanged: AXObserverCallback = { _, _, notification, context in
        guard let context else { return }
        let target = Unmanaged<InsertionTarget>.fromOpaque(context).takeUnretainedValue()
        let kind = notification as String
        MainActor.assumeIsolated {
            if kind == kAXTitleChangedNotification, target.snapshot.webURL != nil { return }
            if target.waitsForEditor && kind == kAXFocusedUIElementChangedNotification { target.valid = false }
            else { target.cancelObservation() }
        }
    }

    fileprivate func stillFocused() -> Bool {
        guard valid, !application.isTerminated, let current = Self.focusedSnapshot(for: purpose, tracksDocument: tracksDocument), valid,
              application == current.application, method == current.method, snapshot.role == current.role,
              Self.same(snapshot.window, current.window), Self.same(snapshot.element, current.element),
              sameDocument(as: current) else { return false }
        // Some apps cannot report pane changes. Also reject intervening user
        // input without monitoring its contents or installing a new event tap.
        return interaction?.matches(.current()) ?? true
    }

    private func sameDocument(as current: Snapshot, allowingNewWebArea: Bool = false) -> Bool {
        guard snapshot.document == current.document else { return false }
        if let url = snapshot.webURL {
            // A page can change its title without moving focus (for example, unread counts).
            // Keep the web area and URL pinned rather than treating the title as identity.
            return url == current.webURL && Self.same(snapshot.webArea, current.webArea)
        }
        return snapshot.title == current.title &&
            ((allowingNewWebArea && snapshot.webArea == nil) || Self.same(snapshot.webArea, current.webArea))
    }

    private static func same(_ original: AXUIElement?, _ current: AXUIElement?) -> Bool {
        switch (original, current) {
        case let (a?, b?): CFEqual(a, b)
        case (nil, nil): true
        default: false
        }
    }
}

@MainActor
private extension AXUIElement {
    func attribute(_ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(self, name as CFString, &value) == .success else { return nil }
        return value
    }

    // Outer nil means the query failed, not that the attribute is absent.
    func optionalAttribute<T>(_ name: String, as _: T.Type) -> T?? {
        var value: CFTypeRef?
        switch AXUIElementCopyAttributeValue(self, name as CFString, &value) {
        case .success: return (value as? T).map { .some($0) }
        case .noValue, .attributeUnsupported, .notImplemented: return .some(nil)
        default: return nil
        }
    }

    func optionalElement(_ name: String) -> AXUIElement?? {
        guard let result = optionalAttribute(name, as: CFTypeRef.self) else { return nil }
        guard let result else { return .some(nil) }
        guard CFGetTypeID(result) == AXUIElementGetTypeID() else { return nil }
        return .some((result as! AXUIElement))
    }

    func belongs(to app: NSRunningApplication) -> Bool {
        var pid: pid_t = 0
        return AXUIElementGetPid(self, &pid) == .success && pid == app.processIdentifier
    }

    var hasTextArea: Bool {
        guard let value = attribute(kAXSizeAttribute), CFGetTypeID(value) == AXValueGetTypeID() else { return false }
        var size = CGSize.zero
        return AXValueGetValue(value as! AXValue, .cgSize, &size) && size.width > 0 && size.height > 0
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
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    static func allows(_ text: String, in target: InsertionTarget) -> Bool {
        guard let method = target.method else { return false }
        return !method.requiresSingleLine || isSingleLineTerminalText(text)
    }

    /// Returns false if the result should remain in memory for an explicit action.
    /// A posted paste doesn't have an acknowledgement in macOS.
    static func insert(_ text: String, target: InsertionTarget,
                       canPostPaste: (CGKeyCode) -> Bool = { _ in true }) async -> Bool {
        defer { target.cancelObservation() }
        guard !text.isEmpty, let method = target.method, allows(text, in: target), !Task.isCancelled else { return false }
        switch method {
        case .selectedText:
            guard let element = target.element, target.stillFocused() else { return false }
            // Never retry an attempted AX write via paste; an app may have acted
            // on it even when AX reports a failure or times out.
            return AXUIElementSetAttributeValue(element, kAXSelectedTextAttribute as CFString,
                text as CFString) == .success
        case .paste, .terminalPaste, .fallbackPaste:
            let pasteKey = pasteKeyCode()
            guard CGPreflightPostEventAccess(), canPostPaste(pasteKey), await waitForPasteKeys(pasteKey),
                  !Task.isCancelled, let events = makePasteEvents(keyCode: pasteKey) else { return false }
            // Browser editors can read the clipboard on another run loop or process.
            let settle: Duration = target.method == .paste ? .milliseconds(250) : .milliseconds(750)
            let protection = PasteShortcutGuard(key: pasteKey)
            protection.tag(events)
            return await ClipboardPaste.perform(text, on: .general, settle: settle,
                                                protectWith: protection, verify: target.stillFocused) {
                // No suspension between this last foreground check and posting the one chord.
                guard pasteKeysReleased(pasteKey), pasteKey == pasteKeyCode(), canPostPaste(pasteKey),
                      !IsSecureEventInputEnabled(), NSWorkspace.shared.frontmostApplication == target.application else { return false }
                for event in events { event.post(tap: .cgSessionEventTap) }
                return true
            }
        }
    }

    static func makePasteEvents(keyCode: CGKeyCode) -> [CGEvent]? {
        guard let source = CGEventSource(stateID: .privateState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) else { return nil }
        // Match a normal left Command chord without changing physical modifier state.
        for event in [down, up] { event.flags = [.maskCommand, CGEventFlags(rawValue: 0x0008)] }
        return [down, up]
    }

    nonisolated static func isStandardPasteChord(keyCode: UInt32, modifiers: UInt32, pasteKey: CGKeyCode) -> Bool {
        modifiers == UInt32(cmdKey) && keyCode == UInt32(pasteKey)
    }

    nonisolated static func pasteKeyCode() -> CGKeyCode {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData),
              let bytes = CFDataGetBytePtr(Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue()) else {
            return CGKeyCode(kVK_ANSI_V)
        }
        let layout = UnsafeRawPointer(bytes).assumingMemoryBound(to: UCKeyboardLayout.self)
        let keyboard = UInt32(LMGetKbdType())
        // Dvorak-QWERTY Command and similar layouts translate with Command held.
        for key in UInt16(0)...127 {
            var deadKey: UInt32 = 0
            var count = 0
            var output = [UniChar](repeating: 0, count: 4)
            if UCKeyTranslate(layout, key, UInt16(kUCKeyActionDown), UInt32(cmdKey >> 8), keyboard,
                              UInt32(kUCKeyTranslateNoDeadKeysMask), &deadKey, output.count, &count, &output) == noErr,
               count == 1, output[0] == 118 { return key } // U+0076, "v"
        }
        return CGKeyCode(kVK_ANSI_V)
    }

    private static func pasteKeysReleased(_ pasteKey: CGKeyCode) -> Bool {
        let flags: CGEventFlags = [.maskCommand, .maskShift, .maskAlternate, .maskControl, .maskSecondaryFn]
        return CGEventSource.flagsState(.hidSystemState).intersection(flags).isEmpty &&
            !CGEventSource.keyState(.hidSystemState, key: pasteKey)
    }

    private static func waitForPasteKeys(_ pasteKey: CGKeyCode) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(1)
        while !pasteKeysReleased(pasteKey) {
            guard ContinuousClock.now < deadline else { return false }
            do { try await Task.sleep(for: .milliseconds(15)) } catch { return false }
        }
        return !Task.isCancelled
    }

    /// An opaque target might be a terminal where newlines or controls can submit input.
    static func isSingleLineTerminalText(_ text: String) -> Bool {
        !text.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0) }
    }

    static func explicitCopy(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }
}
