import AppKit
import ApplicationServices
import Carbon.HIToolbox

// Opt-in desktop test: compile with Syllaroute/System/{ClipboardPaste,InsertionTarget}.swift.
// Runs against separate app instances and private test data, without posting Return.
@main
@MainActor
struct NativeInsertionChecks {
    static func main() async {
        do { try await run() } catch {
            FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
            exit(EXIT_FAILURE)
        }
    }

    static func run() async throws {
        guard CommandLine.arguments.contains("--desktop"), TextInsertion.accessibilityAuthorized,
              CGPreflightPostEventAccess() else {
            print("Skipped: pass --desktop with Accessibility and keystroke access already granted.")
            return
        }
        let original = NSWorkspace.shared.frontmostApplication
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700])
        defer {
            _ = original?.activate()
            try? FileManager.default.removeItem(at: directory)
        }
        _ = NSApplication.shared
        try await checkTextEdit(directory: directory)
        try await checkGhostty(directory: directory)
    }

    static func checkTextEdit(directory: URL) async throws {
        let url = directory.appendingPathComponent("Syllaroute System QA.txt")
        try Data("".utf8).write(to: url)
        let editor = try await open("/System/Applications/TextEdit.app", documents: [url])
        defer { _ = editor.forceTerminate() }
        guard let target = await waitForTarget(in: editor) else { throw CheckError("TextEdit target unavailable: \(focusStatus(editor))") }
        let count = NSPasteboard.general.changeCount
        let marker = "Syllaroute TextEdit QA Türkçe"
        guard await TextInsertion.insert(marker, target: target), await waitForText(marker, in: editor),
              NSPasteboard.general.changeCount == count else {
            throw CheckError("TextEdit did not insert directly without changing the clipboard")
        }
        guard let stale = await waitForTarget(in: editor) else { throw CheckError("Original TextEdit window unavailable") }
        press(kVK_ANSI_N, to: editor)
        try? await Task.sleep(for: .milliseconds(500))
        guard let _ = await waitForTarget(in: editor), !currentText(in: editor).contains(marker) else {
            throw CheckError("TextEdit test window did not change")
        }
        press(kVK_ANSI_W, to: editor)
        guard await waitForText(marker, in: editor),
              !(await TextInsertion.insert("Wrong window", target: stale)),
              NSPasteboard.general.changeCount == count else {
            throw CheckError("Target accepted after leaving and returning to the same TextEdit window")
        }
        print("TextEdit: direct insertion and away-and-back focus rejection passed.")
    }

    static func checkGhostty(directory: URL) async throws {
        let test = directory.appendingPathComponent("terminal-qa")
        try Data("#!/bin/sh\nprintf 'Syllaroute-ready\\n'\nIFS= read -r reply\nprintf 'Unexpected submit: %s\\n' \"$reply\"\n/bin/sleep 60\n".utf8).write(to: test)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: test.path)
        let terminal = try await open("/Applications/Ghostty.app", arguments: [
            "--config-default-files=false", "--window-save-state=never", "--working-directory=\(directory.path)",
            "--title=Syllaroute System QA", "-e", test.path
        ])
        defer { _ = terminal.forceTerminate() }
        guard await waitForText("Syllaroute-ready", in: terminal), let target = await waitForTarget(in: terminal) else {
            throw CheckError("Ghostty test pane did not open")
        }
        let count = NSPasteboard.general.changeCount
        guard !(await TextInsertion.insert("No\nsubmit", target: target)), NSPasteboard.general.changeCount == count else {
            throw CheckError("Ghostty accepted text that could submit terminal input")
        }
        let marker = "Syllaroute-Ghostty-QA"
        guard let fresh = await waitForTarget(in: terminal),
              await TextInsertion.insert(marker, target: fresh), await waitForText(marker, in: terminal),
              !currentText(in: terminal).contains("Unexpected submit:"),
              NSPasteboard.general.string(forType: .string) != marker else {
            throw CheckError("Ghostty did not paste the marker without submitting")
        }
        guard let stale = await waitForTarget(in: terminal) else { throw CheckError("Original Ghostty pane unavailable") }
        press(kVK_ANSI_D, to: terminal)
        try? await Task.sleep(for: .milliseconds(600))
        guard let _ = await waitForTarget(in: terminal), !currentText(in: terminal).contains(marker) else {
            throw CheckError("Ghostty test pane did not change")
        }
        press(kVK_ANSI_LeftBracket, to: terminal)
        guard await waitForText(marker, in: terminal),
              !(await TextInsertion.insert("Wrong pane", target: stale)) else {
            throw CheckError("Target accepted after leaving and returning to the same Ghostty pane")
        }
        print("Ghostty: guarded paste, no submission, multiline and away-and-back pane rejection passed.")
    }

    static func open(_ path: String, documents: [URL] = [], arguments: [String] = []) async throws -> NSRunningApplication {
        let url = URL(filePath: path)
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        config.createsNewApplicationInstance = true
        config.arguments = arguments
        let oldPIDs = Set(NSWorkspace.shared.runningApplications.map(\.processIdentifier))
        let app: NSRunningApplication
        if documents.isEmpty {
            app = try await NSWorkspace.shared.openApplication(at: url, configuration: config)
        } else {
            app = try await NSWorkspace.shared.open(documents, withApplicationAt: url, configuration: config)
        }
        guard !oldPIDs.contains(app.processIdentifier) else { throw CheckError("Refusing to use or close an existing app instance") }
        return app
    }

    static func waitForTarget(in app: NSRunningApplication) async -> InsertionTarget? {
        for _ in 0..<35 {
            if NSWorkspace.shared.frontmostApplication == app, let target = InsertionTarget.capture() { return target }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return nil
    }

    static func waitForText(_ text: String, in app: NSRunningApplication) async -> Bool {
        for _ in 0..<35 {
            if currentText(in: app).contains(text) { return true }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return false
    }

    static func focusStatus(_ app: NSRunningApplication) -> String {
        let root = AXUIElementCreateApplication(app.processIdentifier)
        var focus: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(root, kAXFocusedUIElementAttribute as CFString, &focus)
        var status = "front=\(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "none") focus=\(result.rawValue)"
        if let focus, CFGetTypeID(focus) == AXUIElementGetTypeID() {
            let element = focus as! AXUIElement
            for key in [kAXRoleAttribute, kAXEnabledAttribute, kAXFocusedAttribute, kAXSubroleAttribute] {
                var value: CFTypeRef?
                let code = AXUIElementCopyAttributeValue(element, key as CFString, &value)
                status += " \(key)=\(value.map { String(describing: $0) } ?? "nil")/\(code.rawValue)"
            }
        }
        return status
    }

    static func currentText(in app: NSRunningApplication) -> String {
        let root = AXUIElementCreateApplication(app.processIdentifier)
        var focus: CFTypeRef?
        guard AXUIElementCopyAttributeValue(root, kAXFocusedUIElementAttribute as CFString, &focus) == .success,
              let focus, CFGetTypeID(focus) == AXUIElementGetTypeID() else { return "" }
        var value: CFTypeRef?
        _ = AXUIElementCopyAttributeValue(focus as! AXUIElement, kAXValueAttribute as CFString, &value)
        return value as? String ?? ""
    }

    static func press(_ key: Int, to app: NSRunningApplication) {
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(key), keyDown: down)
            event?.flags = .maskCommand
            event?.postToPid(app.processIdentifier)
        }
    }

    struct CheckError: LocalizedError {
        let message: String
        init(_ message: String) { self.message = message }
        var errorDescription: String? { message }
    }
}
