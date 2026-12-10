import AppKit
import Carbon.HIToolbox
import CoreGraphics
import SwiftUI

/// Captures shortcuts only while this control is listening in Settings.
struct ShortcutRecorder: View {
    @Binding var key: ShortcutKey?
    let controller: DictationController
    @State private var monitor: Any?
    @State private var candidateModifier: PhysicalModifier?
    @State private var blockedModifierGesture = false
    @State private var candidateKey: ShortcutKey?
    @State private var pendingBareKey: ShortcutKey?
    @State private var inputError: String?

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            HStack {
                Button(monitor != nil ? "Press a key or combination…" : (key?.label ?? "Set Shortcut…")) {
                    if monitor != nil { stop() } else { begin() }
                }
                .monospaced()
                .disabled(controller.recording)
                if key != nil {
                    Button("Clear") { stop(); pendingBareKey = nil; inputError = nil; key = nil }
                        .controlSize(.small)
                        .disabled(controller.recording)
                }
            }
            if monitor != nil {
                Text("Press Escape to cancel.").font(.caption).foregroundStyle(.secondary)
            }
            if let pendingBareKey {
                Text("\(pendingBareKey.keyLabel) alone will trigger this shortcut instead of working normally in other apps. Add a modifier to keep its normal use.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Cancel") { self.pendingBareKey = nil }
                    Button("Use \(pendingBareKey.keyLabel) Alone") { key = pendingBareKey; self.pendingBareKey = nil }
                }
                .controlSize(.small)
                .disabled(controller.recording)
            }
            if let inputError { Text(inputError).font(.caption).foregroundStyle(.red) }
            if let key, HotkeyRegistry.requiresMonitoring(key) {
                Text(PhysicalModifier(rawValue: key.keyCode) == .function
                     ? "Fn / Globe needs Input Monitoring and may also run a macOS action."
                     : "Modifier-only shortcuts need Input Monitoring. Tap alone for Press Start/Stop or hold briefly for Hold to Talk.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in stop() }
        .onDisappear(perform: stop)
    }

    private func begin() {
        guard !controller.recording else { return }
        pendingBareKey = nil
        inputError = nil
        blockedModifierGesture = !CGEventSource.flagsState(.combinedSessionState).intersection(PhysicalModifier.shortcutFlags).isEmpty
        controller.editingKey = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { event in
            let type = event.type
            let code = UInt32(event.keyCode)
            let flags = CGEventFlags(rawValue: UInt64(event.modifierFlags.rawValue))
            let repeated = type == .keyDown && event.isARepeat
            let characters = type == .keyDown && !repeated ? event.charactersIgnoringModifiers : nil
            let handled = MainActor.assumeIsolated {
                self.capture(type, code: code, flags: flags, repeated: repeated, characters: characters)
            }
            return handled ? nil : event
        }
        if monitor == nil {
            controller.editingKey = false
            inputError = "Couldn’t listen for a shortcut. Try again."
        }
    }

    private func stop() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
        candidateModifier = nil
        candidateKey = nil
        controller.editingKey = false
    }

    private func capture(_ type: NSEvent.EventType, code: UInt32, flags: CGEventFlags, repeated: Bool,
        characters: String?) -> Bool {
        guard monitor != nil else { return false }
        if type == .keyDown, code == UInt32(kVK_Escape), flags.intersection(PhysicalModifier.shortcutFlags).isEmpty {
            inputError = nil
            stop()
            return true
        }
        if let candidateKey {
            if type == .keyUp, candidateKey.keyCode == code {
                self.candidateKey = nil
                accept(candidateKey)
            }
            return true
        }
        if type == .flagsChanged {
            let noModifiers = flags.intersection(PhysicalModifier.shortcutFlags).isEmpty
            if blockedModifierGesture {
                if noModifiers { blockedModifierGesture = false }
                return true
            }
            if code == UInt32(kVK_CapsLock) {
                candidateModifier = nil
                inputError = HotkeyRegistry.keyProblem(keyCode: code, modifiers: 0)
                return true
            }
            guard let modifier = PhysicalModifier(rawValue: code) else {
                candidateModifier = nil
                return false
            }
            if let candidateModifier {
                if candidateModifier != modifier {
                    self.candidateModifier = nil
                    blockedModifierGesture = !noModifiers
                } else if !modifier.isDown(in: flags) {
                    self.candidateModifier = nil
                    blockedModifierGesture = !noModifiers
                    if noModifiers { accept(ShortcutKey(keyCode: code, modifiers: 0, keyLabel: modifier.label)) }
                }
            } else if modifier.isIsolated(in: flags) {
                candidateModifier = modifier
            }
            return true
        }

        candidateModifier = nil
        if !flags.intersection(PhysicalModifier.shortcutFlags).isEmpty { blockedModifierGesture = true }
        guard type == .keyDown, !repeated else { return true }
        var modifiers: UInt32 = 0
        if flags.contains(.maskCommand) { modifiers |= UInt32(cmdKey) }
        if flags.contains(.maskAlternate) { modifiers |= UInt32(optionKey) }
        if flags.contains(.maskControl) { modifiers |= UInt32(controlKey) }
        if flags.contains(.maskShift) { modifiers |= UInt32(shiftKey) }
        if flags.contains(.maskSecondaryFn), Self.functionKeys[code] == nil,
            // macOS marks nonprinting special keys with the function flag as well.
            !(characters?.unicodeScalars.contains { (0xF700...0xF8FF).contains($0.value) } ?? false) {
            inputError = "Use Fn / Globe alone or choose a combination without it."
            return true
        }
        // Don't re-register a shortcut until the setup press is released.
        candidateKey = ShortcutKey(keyCode: code, modifiers: modifiers, keyLabel: Self.label(code, characters: characters))
        return true
    }

    private func accept(_ shortcut: ShortcutKey) {
        if let problem = HotkeyRegistry.keyProblem(keyCode: shortcut.keyCode, modifiers: shortcut.modifiers) ??
            HotkeyRegistry.reservedKeyProblem(keyCode: shortcut.keyCode, modifiers: shortcut.modifiers) {
            inputError = problem
            return
        }
        inputError = nil
        if shortcut.isStandalone && Self.functionKeys[shortcut.keyCode] == nil && !HotkeyRegistry.requiresMonitoring(shortcut) {
            pendingBareKey = shortcut
            stop()
        } else {
            key = shortcut
            stop()
        }
    }

    private static let functionKeys = Dictionary(uniqueKeysWithValues: [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20
    ].enumerated().map { (UInt32($0.element), "F\($0.offset + 1)") })

    private static func label(_ keyCode: UInt32, characters: String?) -> String {
        if let function = functionKeys[keyCode] { return function }
        switch Int(keyCode) {
        case kVK_Escape: return "Escape"
        case kVK_Space: return "Space"
        case kVK_Return: return "Return"
        case kVK_Tab: return "Tab"
        case kVK_Delete: return "Delete"
        case kVK_ForwardDelete: return "Forward Delete"
        case kVK_Home: return "Home"
        case kVK_End: return "End"
        case kVK_PageUp: return "Page Up"
        case kVK_PageDown: return "Page Down"
        case kVK_LeftArrow: return "←"
        case kVK_RightArrow: return "→"
        case kVK_UpArrow: return "↑"
        case kVK_DownArrow: return "↓"
        default:
            if let text = characters?.uppercased(), !text.isEmpty,
                !text.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) || (0xF700...0xF8FF).contains($0.value) }) {
                return text
            }
            return "Key \(keyCode)"
        }
    }
}
