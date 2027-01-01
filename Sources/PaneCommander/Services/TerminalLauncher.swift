import AppKit
import Foundation

protocol TerminalLaunching: Sendable {
    func openTerminal(at directoryURL: URL) throws
}

enum TerminalLauncherError: LocalizedError, Sendable, Equatable {
    case directoryNotFound(String)
    case terminalAppNotFound

    var errorDescription: String? {
        switch self {
        case .directoryNotFound(let path):
            return L10n.format("error.terminal.dir_not_found", path)
        case .terminalAppNotFound:
            return L10n.text("error.terminal.not_found")
        }
    }
}

struct TerminalLauncher: TerminalLaunching, Sendable {
    static func resolveTerminalApplicationURL() -> URL? {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") {
            return url
        }
        let fallback = URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app", isDirectory: true)
        return FileManager.default.fileExists(atPath: fallback.path) ? fallback : nil
    }

    func openTerminal(at directoryURL: URL) throws {
        let standardized = directoryURL.standardizedFileURL
        guard FileSystemService.isExistingDirectory(at: standardized) else {
            throw TerminalLauncherError.directoryNotFound(standardized.path)
        }
        guard let terminalURL = Self.resolveTerminalApplicationURL() else {
            throw TerminalLauncherError.terminalAppNotFound
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.open([standardized], withApplicationAt: terminalURL, configuration: config)
    }
}
