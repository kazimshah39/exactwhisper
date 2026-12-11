import ApplicationServices
import Carbon.HIToolbox

// Headless checks: no pasted keys, Accessibility prompt, or general clipboard access.
@main @MainActor
struct InsertionPolicyChecks {
    static func main() {
        typealias Target = InsertionTarget
        precondition(Target.chooseMethod(role: kAXTextFieldRole, exactField: true, selectedTextWritable: true,
                                         surface: .native, visible: true) == .selectedText)
        precondition(Target.chooseMethod(role: kAXTextAreaRole, editable: true, exactField: true, valueWritable: true,
                                         surface: .native, visible: true) == .paste)
        precondition(Target.chooseMethod(role: kAXTextAreaRole, exactField: true, valueWritable: true,
                                         surface: .native, visible: true) == .paste)
        // Chromium can accept an AX write and leave the editor unchanged.
        precondition(Target.chooseMethod(role: kAXTextAreaRole, editable: true, exactField: true, selectedTextWritable: true,
                                         valueWritable: true, surface: .web, visible: true) == .fallbackPaste)
        precondition(Target.chooseMethod(role: kAXTextAreaRole, exactField: true, selectedTextWritable: true,
                                         surface: .web, visible: true) == .fallbackPaste)
        precondition(Target.chooseMethod(role: kAXTextAreaRole, editable: true, exactField: true,
                                         surface: .web, visible: false) == .fallbackPaste)
        precondition(Target.chooseMethod(role: kAXTextAreaRole, editable: true, exactField: false,
                                         surface: .web, visible: true) == .fallbackPaste)
        precondition(Target.chooseMethod(role: kAXTextAreaRole, editable: true, exactField: true,
                                         surface: .web, visible: true, terminal: true) == .terminalPaste)
        precondition(Target.chooseMethod(role: kAXTextFieldRole, subrole: kAXSecureTextFieldSubrole, editable: true,
                                         exactField: true, surface: .web, visible: true) == nil)
        precondition(Target.chooseMethod(role: kAXTextAreaRole, editable: true, exactField: true, selectedTextWritable: true,
                                         surface: .unknown, visible: true) == .fallbackPaste)
        precondition(Target.chooseMethod(role: kAXTextAreaRole, exactField: true, selectedTextWritable: true,
                                         surface: .native, visible: false) == .fallbackPaste)
        precondition(Target.chooseMethod(role: kAXTextFieldRole, selectedTextWritable: true,
                                         surface: .native, visible: true) == .fallbackPaste)
        for role in [nil, kAXWindowRole, kAXGroupRole, "AXWebArea", kAXCellRole, kAXTextAreaRole] {
            precondition(Target.chooseMethod(role: role) == .fallbackPaste)
        }
        for role in [kAXButtonRole, kAXMenuItemRole, kAXStaticTextRole, kAXSecureTextFieldSubrole] {
            precondition(Target.chooseMethod(role: role, exactField: true, valueWritable: true) == nil)
        }
        precondition(Target.chooseMethod(role: kAXTextFieldRole, subrole: kAXSecureTextFieldSubrole) == nil)
        precondition(Target.chooseMethod(role: kAXTextAreaRole, enabled: false) == nil)
        precondition(Target.chooseMethod(role: kAXTextAreaRole, editable: false) == nil)
        precondition(Target.chooseMethod(role: kAXTextAreaRole, editable: false, exactField: true, terminal: true) == .terminalPaste)
        precondition(Target.Method.terminalPaste.requiresSingleLine && Target.Method.fallbackPaste.requiresSingleLine)
        precondition(!Target.Method.selectedText.requiresSingleLine && !Target.Method.paste.requiresSingleLine)

        func fallback(_ purpose: Target.Purpose, window: Bool = true, child: Bool = false, element: Bool = false,
                      marker: Bool = false, modal: Bool = false) -> Bool {
            Target.allowsFallback(purpose, hasWindow: window, hasFocusedChild: child, hasFocusedElement: element,
                                  hasWindowMarker: marker, modal: modal)
        }
        precondition(fallback(.automatic, child: true, element: true) && fallback(.automatic, marker: true))
        precondition(!fallback(.automatic) && !fallback(.automatic, window: false, child: true, element: true))
        precondition(fallback(.explicit) && fallback(.explicit, window: false, child: true, element: true))
        precondition(!fallback(.explicit, window: false))
        precondition(!fallback(.automatic, marker: true, modal: true) && !fallback(.explicit, modal: true))
        let ghostty = "com.mitchellh.ghostty"
        precondition(!Target.allowsDestination(.automatic, bundleID: ghostty, terminal: false))
        precondition(!Target.allowsDestination(.automatic, bundleID: nil, terminal: true))
        precondition(Target.allowsDestination(.explicit, bundleID: ghostty, terminal: true))
        precondition(Target.allowsDestination(.automatic, bundleID: "com.apple.TextEdit", terminal: false))

        func late(_ waiting: Bool = true, active: Bool = true, app: Bool = true, window: Bool = true,
                  document: Bool = true, editable: Bool = true, modal: Bool = false) -> Bool {
            Target.allowsLateFocus(waiting: waiting, windowStayedActive: active, sameApp: app, sameWindow: window,
                                   sameDocument: document, editableFocus: editable, modal: modal)
        }
        precondition(late())
        precondition(!late(false) && !late(active: false) && !late(app: false) && !late(window: false))
        precondition(!late(document: false) && !late(editable: false) && !late(modal: true))

        let start = InsertionTarget.Interaction(keys: 40, clicks: [2, 5, 7])
        let stopped = InsertionTarget.Interaction(keys: 41, clicks: [2, 5, 7])
        let switched = InsertionTarget.Interaction(keys: 42, clicks: [2, 5, 7])
        precondition(start.matches(start) && !start.matches(stopped) && start.matches(stopped, allowingKeyDowns: 1))
        precondition(!start.matches(switched, allowingKeyDowns: 1) && !stopped.matches(switched))
        for button in 0..<3 {
            var clicks = start.clicks
            clicks[button] += 1
            precondition(!start.matches(.init(keys: 41, clicks: clicks), allowingKeyDowns: 1))
        }
        precondition(InsertionTarget.Interaction(keys: .max, clicks: []).matches(.init(keys: 0, clicks: []), allowingKeyDowns: 1))
        precondition(TextInsertion.isSingleLineTerminalText("Rune: ü"))
        for unsafe in ["a\nb", "a\rb", "a\u{2028}b", "a\u{1B}b", "a\tb"] {
            precondition(!TextInsertion.isSingleLineTerminalText(unsafe))
        }
        let key = CGKeyCode(kVK_ANSI_V)
        precondition(TextInsertion.isStandardPasteChord(keyCode: UInt32(key), modifiers: UInt32(cmdKey), pasteKey: key))
        precondition(!TextInsertion.isStandardPasteChord(keyCode: UInt32(key), modifiers: UInt32(cmdKey | shiftKey), pasteKey: key))
        precondition(!TextInsertion.isStandardPasteChord(keyCode: UInt32(key), modifiers: UInt32(cmdKey), pasteKey: 1))
        guard let events = TextInsertion.makePasteEvents(keyCode: key), events.map(\.type) == [.keyDown, .keyUp] else {
            preconditionFailure("Expected one paste key pair")
        }
        for event in events {
            precondition(event.flags.rawValue == CGEventFlags.maskCommand.rawValue | 0x0008)
            precondition(event.getIntegerValueField(.keyboardEventKeycode) == Int64(key))
        }
        print("Insertion policy passed: native, browser and opaque editors; Command–V reservation; automatic vs. explicit targets; protected controls; focus during dictation; input changes; paste events.")
    }
}
