import Foundation

struct DirectoryListing: Sendable {
    let directoryURL: URL
    let entries: [FileEntry]
    let volumeAvailableBytes: Int64?
}

protocol FileSystemProviding: Sendable {
    func readDirectory(at url: URL) async throws -> DirectoryListing
}

struct FileSystemService: FileSystemProviding, Sendable {
    func readDirectory(at url: URL) async throws -> DirectoryListing {
        let dirURL = url.standardizedFileURL
        return try await Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            let urls = try FileManager.default.contentsOfDirectory(
                at: dirURL,
                includingPropertiesForKeys: FileEntry.preloadedResourceKeys,
                options: []
            )
            try Task.checkCancellation()
            let entries = urls.map { FileEntry.from(url: $0) }
            let volumeValues = try? dirURL.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            let availableBytes = volumeValues?.volumeAvailableCapacityForImportantUsage
            return DirectoryListing(
                directoryURL: dirURL,
                entries: entries,
                volumeAvailableBytes: availableBytes
            )
        }.value
    }

    static func parentURL(of url: URL) -> URL? {
        let standardized = url.standardizedFileURL
        if standardized.path == "/" {
            return nil
        }
        let parent = standardized.deletingLastPathComponent().standardizedFileURL
        return parent.path == standardized.path ? nil : parent
    }

    static func isExistingDirectory(at url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
        return exists && isDirectory.boolValue
    }
}
