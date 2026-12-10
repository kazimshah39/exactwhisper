import AppKit

/// One short-lived clipboard transaction per pasteboard. Never copy on failure.
@MainActor
enum ClipboardPaste {
    private static var active: Set<NSPasteboard.Name> = []

    static func perform(_ text: String, on pasteboard: NSPasteboard, settle: Duration = .milliseconds(250),
                        verify: () -> Bool, post: () -> Bool) async -> Bool {
        guard active.insert(pasteboard.name).inserted else { return false }
        defer { active.remove(pasteboard.name) }

        let originalCount = pasteboard.changeCount
        guard let savedItems = snapshot(pasteboard), !Task.isCancelled, verify(),
              originalCount == pasteboard.changeCount else { return false }

        let payload = NSPasteboardItem()
        guard payload.setString(text, forType: .string), originalCount == pasteboard.changeCount else { return false }
        let stagedCount = pasteboard.prepareForNewContents(with: .currentHostOnly)
        let restore: @MainActor () -> Void = {
            // Public NSPasteboard has no atomic compare-and-swap operation.
            guard pasteboard.changeCount == stagedCount else { return }
            let restoreCount = pasteboard.prepareForNewContents(with: .currentHostOnly)
            if !savedItems.isEmpty, pasteboard.changeCount == restoreCount {
                _ = pasteboard.writeObjects(savedItems)
            }
        }
        defer { restore() }
        guard stagedCount == pasteboard.changeCount, pasteboard.writeObjects([payload]),
              stagedCount == pasteboard.changeCount, !Task.isCancelled, verify(),
              stagedCount == pasteboard.changeCount else { return false }
        let deadline = ContinuousClock.now + settle
        let restoreOnQuit: @MainActor () -> Void = {
            guard pasteboard.changeCount == stagedCount else { return }
            // The paste event went to another process. Let it finish reading
            // before restoring, even while this app is quitting normally.
            let remaining = ContinuousClock.now.duration(to: deadline)
            if remaining > .zero {
                let parts = remaining.components
                Thread.sleep(forTimeInterval: Double(parts.seconds) + Double(parts.attoseconds) / 1e18)
            }
            restore()
        }
        let termination = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { _ in MainActor.assumeIsolated { restoreOnQuit() } }
        defer { NotificationCenter.default.removeObserver(termination) }
        guard post() else { return false }

        // A posted event can outlive its caller. Give the target a chance to read
        // before restoring even if the task that requested it is cancelled.
        let hold = Task.detached { try? await Task.sleep(until: deadline, clock: .continuous) }
        await hold.value
        return true
    }

    private static func snapshot(_ pasteboard: NSPasteboard) -> [NSPasteboardItem]? {
        guard pasteboard.accessBehavior != .alwaysDeny, let items = pasteboard.pasteboardItems else { return nil }
        var saved: [NSPasteboardItem] = []
        saved.reserveCapacity(items.count)
        for item in items {
            let copy = NSPasteboardItem()
            let types = item.types
            // File promises depend on their original writer. Leave concealed
            // clipboard contents (which may be passwords) unread and untouched.
            guard !types.isEmpty, !types.contains(where: {
                $0.rawValue.localizedCaseInsensitiveContains("promise") || $0.rawValue == "org.nspasteboard.ConcealedType"
            }) else { return nil }
            for type in types {
                guard let bytes = item.data(forType: type), copy.setData(bytes, forType: type) else { return nil }
            }
            saved.append(copy)
        }
        return saved
    }
}
