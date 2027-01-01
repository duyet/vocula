import AppKit

/// What the sandboxed app still waits for, shown by `SetupView`.
struct Setup {
    var running: Bool
    var folder: Bool
    var problem: String?
}

/// Access to the engine's data folder from the App Sandbox, which the TestFlight build runs in.
/// The person allows the folder once in an open panel; a bookmark keeps that across launches.
enum DataFolder {
    static let sandboxed = ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil
    /// The real home folder: inside the sandbox, `~` is the app's container.
    static let userHome = getpwuid(getuid()).map { String(cString: $0.pointee.pw_dir) } ?? NSHomeDirectory()

    private(set) static var granted: URL?
    private(set) static var problem: String?
    private static let key = "dataFolder"

    /// Whether the token can be read, reopening the folder from its bookmark when needed.
    static func open() -> Bool {
        if hasToken(Engine.home) { return true }
        close()
        guard let bookmark = UserDefaults.standard.data(forKey: key) else { return hasToken(Engine.home) }
        var stale = false
        guard let url = try? URL(
            resolvingBookmarkData: bookmark, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &stale),
            url.startAccessingSecurityScopedResource()
        else {
            problem = "The data folder was moved or deleted. Allow it again."
            return false
        }
        granted = url
        guard hasToken(url) else {
            close()
            problem = "The data folder is empty or was replaced. Allow it again."
            return false
        }
        if stale { remember(url) }
        return true
    }

    static func choose() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.directoryURL = URL(fileURLWithPath: "\(userHome)/Library/Application Support/Vocula")
        panel.message = "Vocula's data folder is already open here. Press Allow."
        panel.prompt = "Allow"
        if panel.runModal() == .OK, let url = panel.url { use(url) }
    }

    static func use(_ url: URL) {
        guard hasToken(url) else {
            problem = "“\(url.lastPathComponent)” is not the data folder of Vocula's engine."
            return
        }
        close()
        granted = url
        problem = nil
        remember(url)
    }

    private static func remember(_ url: URL) {
        do {
            let bookmark = try url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess])
            UserDefaults.standard.set(bookmark, forKey: key)
        } catch {
            problem = "Vocula will ask for the folder again next time: \(error.localizedDescription)"
        }
    }

    private static func close() {
        granted?.stopAccessingSecurityScopedResource()
        granted = nil
    }

    private static func hasToken(_ folder: URL) -> Bool {
        (try? Data(contentsOf: folder.appendingPathComponent("token")))?.isEmpty == false
    }
}
