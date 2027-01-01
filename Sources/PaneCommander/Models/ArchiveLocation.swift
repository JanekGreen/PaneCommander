import Foundation

enum ArchiveFormat: String, Sendable, Equatable, Hashable {
    case zip
    case rar
    case sevenZip = "7z"
    case tarGz = "tar.gz"

    var badgeLabel: String {
        switch self {
        case .zip: return "ZIP"
        case .rar: return "RAR"
        case .sevenZip: return "7Z"
        case .tarGz: return "TAR.GZ"
        }
    }

    var fileExtension: String { rawValue }

    static func detect(for url: URL) -> ArchiveFormat? {
        let lowerName = url.lastPathComponent.lowercased()
        if lowerName.hasSuffix(".tar.gz") || lowerName.hasSuffix(".tgz") {
            return .tarGz
        }
        switch url.pathExtension.lowercased() {
        case "zip": return .zip
        case "rar": return .rar
        case "7z": return .sevenZip
        default: return nil
        }
    }

    static func archiveStem(for url: URL) -> String {
        let name = url.lastPathComponent
        if name.lowercased().hasSuffix(".tar.gz") {
            return String(name.dropLast(".tar.gz".count))
        }
        return url.deletingPathExtension().lastPathComponent
    }
}

struct ArchiveLocation: Equatable, Hashable, Sendable {
    let archiveURL: URL
    let innerPath: String

    var format: ArchiveFormat {
        ArchiveFormat.detect(for: archiveURL) ?? .zip
    }

    init(archiveURL: URL, innerPath: String = "") {
        self.archiveURL = archiveURL.standardizedFileURL
        self.innerPath = Self.normalize(innerPath)
    }

    var isArchiveRoot: Bool {
        innerPath.isEmpty
    }

    var innerComponents: [String] {
        guard !innerPath.isEmpty else { return [] }
        return innerPath.split(separator: "/").map(String.init)
    }

    var displayTitle: String {
        innerComponents.last ?? archiveURL.lastPathComponent
    }

    func appending(_ component: String) -> ArchiveLocation {
        let trimmed = component.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !trimmed.isEmpty else { return self }
        let next = innerPath.isEmpty ? trimmed : "\(innerPath)/\(trimmed)"
        return ArchiveLocation(archiveURL: archiveURL, innerPath: next)
    }

    var parentLocation: ArchiveLocation? {
        guard !isArchiveRoot else { return nil }
        let parts = innerComponents
        if parts.count <= 1 {
            return ArchiveLocation(archiveURL: archiveURL, innerPath: "")
        }
        return ArchiveLocation(archiveURL: archiveURL, innerPath: parts.dropLast().joined(separator: "/"))
    }

    static func normalize(_ raw: String) -> String {
        raw.split(separator: "/")
            .filter { !$0.isEmpty && $0 != "." }
            .joined(separator: "/")
    }
}

struct PackArchivePrompt: Identifiable {
    let id = UUID()
    let sourceURLs: [URL]
    let sourceDirectory: URL
    let oppositeDirectory: URL
    let defaultArchiveName: String
    let sourceSide: PaneSide
}

struct UnpackArchivePrompt: Identifiable {
    let id = UUID()
    let archiveURL: URL
    let destinationDirectory: URL
    let defaultSubfolderName: String
    let sourceSide: PaneSide

    var format: ArchiveFormat {
        ArchiveFormat.detect(for: archiveURL) ?? .zip
    }
}
