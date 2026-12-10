import AppKit

// Standalone check: compile with ExactWhisper/System/{ClipboardPaste,InsertionTarget}.swift.
// All clipboard mutations use a disposable pasteboard, not the user's clipboard.
@main
@MainActor
struct ClipboardPasteChecks {
    static func main() async {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let rich = NSPasteboardItem()
        rich.setString("Original", forType: .string)
        rich.setString("{\\rtf1\\ansi Original}", forType: .rtf)
        let attachment = NSPasteboardItem()
        attachment.setString("file:///tmp/exactwhisper-clipboard-test", forType: .fileURL)
        precondition(board.writeObjects([rich, attachment]))
        let before = contents(board)
        precondition(before.count == 2 && before[0][.string] != nil && before[0][.rtf] != nil && before[1][.fileURL] != nil)

        var posted = 0
        let pasted = await ClipboardPaste.perform("Temporary", on: board, settle: .zero, verify: { true }) {
            precondition(board.string(forType: .string) == "Temporary")
            posted += 1
            return true
        }
        precondition(pasted && posted == 1 && contents(board) == before)

        let startCount = board.changeCount
        let rejected = await ClipboardPaste.perform("Refuse", on: board, settle: .zero, verify: { false }) {
            preconditionFailure("Posted without a verified target")
        }
        precondition(!rejected && board.changeCount == startCount)

        var checks = 0
        let moved = await ClipboardPaste.perform("Refuse", on: board, settle: .zero, verify: {
            checks += 1
            return checks == 1
        }) {
            preconditionFailure("Posted after target focus changed")
        }
        precondition(!moved && checks == 2 && contents(board) == before)

        let lastMomentRejection = await ClipboardPaste.perform("Refuse", on: board, settle: .zero, verify: { true }) {
            precondition(board.string(forType: .string) == "Refuse")
            return false
        }
        precondition(!lastMomentRejection && contents(board) == before)

        let newCopy = await ClipboardPaste.perform("Temporary", on: board, settle: .zero, verify: { true }) {
            board.clearContents()
            precondition(board.setString("User copy", forType: .string))
            return true
        }
        precondition(newCopy && board.string(forType: .string) == "User copy")

        let onQuit = await ClipboardPaste.perform("Temporary", on: board, settle: .milliseconds(5), verify: { true }) {
            NotificationCenter.default.post(name: NSApplication.willTerminateNotification, object: nil)
            precondition(board.string(forType: .string) == "User copy")
            return true
        }
        precondition(onQuit && board.string(forType: .string) == "User copy")

        let item = NSPasteboardItem()
        item.setString("Promise", forType: .init("com.apple.pasteboard.promised-file-content-type"))
        board.clearContents()
        precondition(board.writeObjects([item]))
        let promiseCount = board.changeCount
        let unsupported = await ClipboardPaste.perform("Temporary", on: board, settle: .zero, verify: { true }) {
            preconditionFailure("Posted without a safe clipboard snapshot")
        }
        precondition(!unsupported && board.changeCount == promiseCount)

        board.clearContents()
        let empty = await ClipboardPaste.perform("Temporary", on: board, settle: .zero, verify: { true }) {
            precondition(board.string(forType: .string) == "Temporary")
            return true
        }
        precondition(empty && board.pasteboardItems?.isEmpty == true)

        precondition(TextInsertion.isSingleLineTerminalText("ExactWhisper – Türkçe"))
        for unsafe in ["one\ntwo", "one\rtwo", "one\ttwo", "one\u{0085}two", "one\u{2028}two", "\u{001B}[200~"] {
            precondition(!TextInsertion.isSingleLineTerminalText(unsafe))
        }
        print("Clipboard transaction and terminal text checks passed.")
    }

    private static func contents(_ board: NSPasteboard) -> [[NSPasteboard.PasteboardType: Data]] {
        (board.pasteboardItems ?? []).map { item in
            Dictionary(uniqueKeysWithValues: item.types.map { ($0, item.data(forType: $0)!) })
        }
    }
}
