import Foundation

@main @MainActor
struct DictationHistoryChecks {
    static func main() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("exactwhisper-history-\(UUID())", isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        let folder = root.appendingPathComponent("History", isDirectory: true)
        let file = folder.appendingPathComponent("History.json")
        let now = Date.now
        let old = now.addingTimeInterval(-2 * 86_400)
        let history = DictationHistory(folder: folder)
        history.refresh(now: old)
        precondition(history.retention == .week && history.entries.isEmpty && history.message == nil)
        precondition(!fm.fileExists(atPath: file.path))
        history.record("", now: old)
        precondition(!fm.fileExists(atPath: file.path))
        history.record("Two days ago", now: old)
        history.record("Exact text\nwith a second line.", engine: "Apple Speech · Standard", now: now)
        precondition(history.message == nil)
        let info = try folder.resourceValues(forKeys: [.isExcludedFromBackupKey])
        precondition(info.isExcludedFromBackup == true)
        let permissions = try fm.attributesOfItem(atPath: folder.path)[.posixPermissions] as? NSNumber
        precondition(permissions?.intValue == 0o700)

        let reopened = DictationHistory(folder: folder)
        reopened.refresh(now: now)
        precondition(reopened.entries == history.entries)
        precondition(reopened.entries.map(\.engine) == ["Apple Speech · Standard", nil])
        reopened.setRetention(.day, now: now)
        precondition(reopened.retention == .day && reopened.entries.map(\.text) == ["Exact text\nwith a second line."])
        reopened.setRetention(.month, now: now)
        precondition(reopened.entries.count == 1)
        for index in 1...21 { reopened.record("Dictation \(index)", now: now) }
        precondition(reopened.entries.map(\.text) == (2...21).reversed().map { "Dictation \($0)" })
        reopened.delete(reopened.entries[0].id, now: now)
        let afterDelete = DictationHistory(folder: folder)
        afterDelete.refresh(now: now)
        precondition(afterDelete.retention == .month && afterDelete.entries == reopened.entries)
        precondition(afterDelete.entries.count == 19 && afterDelete.entries.first?.text == "Dictation 20")
        afterDelete.clear(now: now)
        let afterClear = DictationHistory(folder: folder)
        afterClear.refresh(now: now)
        precondition(afterClear.entries.isEmpty && afterClear.retention == .month)

        afterClear.record("Expires in 30 days", now: now)
        let cutoff = now.addingTimeInterval(30 * 86_400)
        let atExpiry = DictationHistory(folder: folder)
        atExpiry.refresh(now: cutoff)
        precondition(atExpiry.entries.isEmpty && atExpiry.message == nil)
        let afterExpiry = DictationHistory(folder: folder)
        afterExpiry.refresh(now: now)
        precondition(afterExpiry.entries.isEmpty, "Expiry must remove the text from disk")

        let invalid = Data("invalid json".utf8)
        try invalid.write(to: file, options: .atomic)
        let corrupt = DictationHistory(folder: folder)
        corrupt.refresh(now: now)
        corrupt.record("Don’t overwrite unreadable data", now: now)
        let unchanged = try Data(contentsOf: file)
        precondition(corrupt.message != nil && corrupt.entries.isEmpty && unchanged == invalid)

        let blockedFolder = root.appendingPathComponent("Blocked", isDirectory: true)
        let blocked = DictationHistory(folder: blockedFolder)
        blocked.refresh(now: now)
        try invalid.write(to: blockedFolder)
        blocked.record("Can’t write", now: now)
        precondition(blocked.message != nil && blocked.entries.isEmpty)
        let liveFolder = root.appendingPathComponent("Live", isDirectory: true)
        let live = DictationHistory(folder: liveFolder)
        live.setRetention(.day)
        let almostOneDay = Date.now.addingTimeInterval(-86_400 + 0.4)
        live.record("Expires while running", now: almostOneDay)
        live.refresh()
        precondition(live.entries.count == 1)
        for _ in 0..<40 where !live.entries.isEmpty {
            try await Task.sleep(for: .milliseconds(50))
        }
        precondition(live.entries.isEmpty && live.message == nil)
        print("History checks passed: restart, retention, expiry on launch and while running, limit, deletion, local storage, and failed writes.")
    }
}
