import Foundation
import UniformTypeIdentifiers

struct FileEntry: Identifiable, Sendable, Equatable, Hashable {
    var id: String {
        isParentLink ? "..::\(url.standardizedFileURL.path)" : url.standardizedFileURL.path
    }

    let url: URL
    let name: String
    let ext: String
    let size: Int64?
    let createdAt: Date?
    let modifiedAt: Date?
    let isDirectory: Bool
    let isHidden: Bool
    let isArchive: Bool
    let isParentLink: Bool
    let isSymlink: Bool
    let contentType: UTType?
    let archiveEntryPath: String?

    init(
        url: URL,
        name: String,
        ext: String,
        size: Int64?,
        createdAt: Date?,
        modifiedAt: Date?,
        isDirectory: Bool,
        isHidden: Bool,
        isArchive: Bool,
        isParentLink: Bool,
        isSymlink: Bool,
        contentType: UTType?,
        archiveEntryPath: String? = nil
    ) {
        self.url = url
        self.name = name
        self.ext = ext
        self.size = size
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
        self.isDirectory = isDirectory
        self.isHidden = isHidden
        self.isArchive = isArchive
        self.isParentLink = isParentLink
        self.isSymlink = isSymlink
        self.contentType = contentType
        self.archiveEntryPath = archiveEntryPath
    }

    static func archiveEntry(
        archiveURL: URL,
        entryPath: String,
        name: String,
        size: Int64,
        modifiedAt: Date?,
        isDirectory: Bool
    ) -> FileEntry {
        let standardizedArchive = archiveURL.standardizedFileURL
        let normalizedPath = ArchiveLocation.normalize(entryPath)
        let syntheticURL = standardizedArchive.appendingPathComponent(normalizedPath).standardizedFileURL
        let ext = isDirectory ? "" : (name as NSString).pathExtension
        let isHidden = name.hasPrefix(".")
        let contentType: UTType? = isDirectory ? .folder : (ext.isEmpty ? .data : UTType(filenameExtension: ext))

        return FileEntry(
            url: syntheticURL,
            name: name,
            ext: ext,
            size: isDirectory ? nil : size,
            createdAt: nil,
            modifiedAt: modifiedAt,
            isDirectory: isDirectory,
            isHidden: isHidden,
            isArchive: false,
            isParentLink: false,
            isSymlink: false,
            contentType: contentType,
            archiveEntryPath: normalizedPath
        )
    }

    static let coreResourceKeySet: Set<URLResourceKey> = [
        .nameKey,
        .isDirectoryKey,
        .isPackageKey,
        .isSymbolicLinkKey,
        .isHiddenKey,
        .fileSizeKey,
        .creationDateKey,
        .contentModificationDateKey
    ]

    static let resourceKeySet: Set<URLResourceKey> = coreResourceKeySet.union([
        .contentTypeKey,
        .effectiveIconKey
    ])

    static let preloadedResourceKeys: [URLResourceKey] = Array(resourceKeySet)

    static func parentLink(to parentURL: URL) -> FileEntry {
        FileEntry(
            url: parentURL.standardizedFileURL,
            name: "..",
            ext: "",
            size: nil,
            createdAt: nil,
            modifiedAt: nil,
            isDirectory: true,
            isHidden: false,
            isArchive: false,
            isParentLink: true,
            isSymlink: false,
            contentType: .folder
        )
    }

    static func from(url: URL) -> FileEntry {
        let standardizedURL = url.standardizedFileURL
        // Fetch core filesystem metadata separately from LaunchServices keys (.contentTypeKey / .effectiveIconKey),
        // because LaunchServices can throw kLSDataUnavailableErr (-10813) and abort the whole resourceValues lookup.
        let values = try? url.resourceValues(forKeys: coreResourceKeySet)
        let contentType = try? url.resourceValues(forKeys: [.contentTypeKey]).contentType
        let name = url.lastPathComponent
        let isSymlink = values?.isSymbolicLink ?? false
        let isPackage = values?.isPackage ?? false

        var isDirectory = values?.isDirectory ?? false
        if !isDirectory && isSymlink {
            let resolvedValues = try? url.resolvingSymlinksInPath().resourceValues(forKeys: [.isDirectoryKey])
            isDirectory = resolvedValues?.isDirectory ?? false
        }

        let ext = extractExtension(from: url, isDirectory: isDirectory, isPackage: isPackage)
        let isHidden = (values?.isHidden ?? false) || name.hasPrefix(".")
        let isArchive = !isDirectory && ArchiveFormat.detect(for: url) != nil
        let size = isDirectory ? nil : values?.fileSize.map(Int64.init)

        return FileEntry(
            url: standardizedURL,
            name: name,
            ext: ext,
            size: size,
            createdAt: values?.creationDate,
            modifiedAt: values?.contentModificationDate,
            isDirectory: isDirectory,
            isHidden: isHidden,
            isArchive: isArchive,
            isParentLink: false,
            isSymlink: isSymlink,
            contentType: contentType
        )
    }

    static func extractExtension(from url: URL, isDirectory: Bool, isPackage: Bool) -> String {
        if isDirectory && !isPackage {
            return ""
        }
        if !isDirectory && url.lastPathComponent.lowercased().hasSuffix(".tar.gz") {
            return "tar.gz"
        }
        return url.pathExtension
    }
}

enum FileFormatters {
    private static let kb: Double = 1024.0
    private static let mb: Double = 1024.0 * 1024.0
    private static let gb: Double = 1024.0 * 1024.0 * 1024.0

    @MainActor
    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter
    }()

    static func formatSize(_ bytes: Int64?, isDirectory: Bool, isParentLink: Bool) -> String {
        if isParentLink {
            return ""
        }
        if isDirectory {
            return "<DIR>"
        }
        guard let bytes else {
            return "—"
        }
        if bytes < 1024 {
            return "\(bytes) B"
        }
        let value = Double(bytes)
        if value < mb {
            return String(format: "%.1f KB", value / kb)
        }
        if value < gb {
            return String(format: "%.1f MB", value / mb)
        }
        return String(format: "%.2f GB", value / gb)
    }

    static func formatAvailableSpace(_ bytes: Int64?) -> String {
        guard let bytes else {
            return "—"
        }
        let value = Double(bytes)
        if value >= gb {
            if value >= 100 * gb {
                return String(format: "%.0f GB", value / gb)
            }
            return String(format: "%.1f GB", value / gb)
        }
        if value >= mb {
            return String(format: "%.0f MB", value / mb)
        }
        return formatSize(bytes, isDirectory: false, isParentLink: false)
    }

    @MainActor
    static func formatDate(_ date: Date?) -> String {
        guard let date else {
            return ""
        }
        return dateFormatter.string(from: date)
    }
}
