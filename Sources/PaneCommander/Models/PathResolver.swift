import Foundation

struct BreadcrumbSegment: Identifiable, Sendable, Equatable, Hashable {
    var id: String { url.standardizedFileURL.path }
    let title: String
    let url: URL
}

enum PathValidationError: LocalizedError, Sendable, Equatable {
    case empty
    case doesNotExist(String)
    case notADirectory(String)

    var errorDescription: String? {
        switch self {
        case .empty:
            return "Ścieżka nie może być pusta."
        case .doesNotExist(let path):
            return "Ścieżka nie istnieje: \(path)"
        case .notADirectory(let path):
            return "Ścieżka nie jest katalogiem: \(path)"
        }
    }
}

enum PathResolver {
    static func segments(for url: URL) -> [BreadcrumbSegment] {
        let standardized = url.standardizedFileURL
        let rootURL = URL(fileURLWithPath: "/", isDirectory: true)
        if standardized.path == "/" {
            return [BreadcrumbSegment(title: "/", url: rootURL)]
        }

        let components = standardized.pathComponents.filter { $0 != "/" }
        var result: [BreadcrumbSegment] = [BreadcrumbSegment(title: "/", url: rootURL)]
        result.reserveCapacity(components.count + 1)

        var current = rootURL
        for component in components {
            current = current.appendingPathComponent(component, isDirectory: true).standardizedFileURL
            result.append(BreadcrumbSegment(title: component, url: current))
        }
        return result
    }

    static func resolve(
        _ rawInput: String,
        relativeTo baseURL: URL,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> Result<URL, PathValidationError> {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .failure(.empty)
        }

        let homeURL = homeDirectory.standardizedFileURL
        let candidate: URL

        if trimmed == "~" {
            candidate = homeURL
        } else if trimmed.hasPrefix("~/") {
            let suffix = String(trimmed.dropFirst(2))
            candidate = suffix.isEmpty
                ? homeURL
                : URL(fileURLWithPath: suffix, relativeTo: homeURL).standardizedFileURL
        } else if trimmed.hasPrefix("/") {
            candidate = URL(fileURLWithPath: trimmed).standardizedFileURL
        } else {
            candidate = URL(fileURLWithPath: trimmed, relativeTo: baseURL.standardizedFileURL).standardizedFileURL
        }

        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: candidate.path, isDirectory: &isDirectory) else {
            return .failure(.doesNotExist(candidate.path))
        }
        guard isDirectory.boolValue else {
            return .failure(.notADirectory(candidate.path))
        }
        return .success(candidate)
    }
}
