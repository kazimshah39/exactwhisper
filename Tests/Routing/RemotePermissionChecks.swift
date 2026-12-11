import Foundation

@main
struct RemotePermissionChecks {
    static func main() throws {
        let route = ModelChoice(connectionID: UUID(), model: "test-model")
        let otherWorkflowRoute = ModelChoice(connectionID: UUID(), model: route.model)
        let otherModel = ModelChoice(connectionID: route.connectionID, model: "other-model")
        let destination = "https://speech.example.test/transcribe"
        let changedDestination = destination + "/changed"
        let approval = RemotePermission(route: route, destination: destination)

        precondition(RemotePermission.permits(nil, route: .apple, destination: nil))
        precondition(!RemotePermission.permits(nil, route: route, destination: destination))
        precondition(RemotePermission.permits(approval, route: route, destination: destination))
        precondition(!RemotePermission.permits(approval, route: otherWorkflowRoute, destination: destination))
        precondition(!RemotePermission.permits(approval, route: otherModel, destination: destination))
        precondition(!RemotePermission.permits(approval, route: route, destination: changedDestination))

        precondition(RemotePermission.permitsRetry(nil, current: nil, route: .apple, destination: nil))
        precondition(RemotePermission.permitsRetry(approval, current: approval, route: route, destination: destination))
        precondition(!RemotePermission.permitsRetry(approval, current: nil, route: route, destination: destination))
        precondition(!RemotePermission.permitsRetry(nil, current: approval, route: route, destination: destination))
        precondition(!RemotePermission.permitsRetry(approval, current: approval, route: route, destination: changedDestination))

        var shortcut = DictationShortcut(primary: route)
        let original = try JSONDecoder().decode(DictationShortcut.self, from: JSONEncoder().encode(shortcut))
        precondition(original.primaryPermission == nil)
        shortcut.primaryPermission = approval
        let saved = try JSONDecoder().decode(DictationShortcut.self, from: JSONEncoder().encode(shortcut))
        precondition(saved.primaryPermission == approval && saved.backupPermission == nil)
        precondition(RemotePermission.recoveryPermission(for: route, destination: destination, original: shortcut, current: shortcut) == approval)
        precondition(RemotePermission.recoveryPermission(for: otherModel, destination: destination, original: shortcut, current: shortcut) == nil)
        precondition(RemotePermission.recoveryPermission(for: route, destination: changedDestination, original: shortcut, current: shortcut) == nil)
        precondition(RemotePermission.recoveryPermission(for: route, destination: destination, original: shortcut, current: original) == nil)
        precondition(RemotePermission.recoveryPermission(for: route, destination: destination, original: shortcut, current: nil) == nil)
        print("Routing checks passed: local consent-free, exact remote approval, revoked and changed destinations, and Recovery approval scope.")
    }
}
