import Foundation

protocol BookmarksPersisting: Sendable {
    func load() -> BookmarksSnapshot?
    func save(_ snapshot: BookmarksSnapshot) throws
}

struct BookmarksStore: BookmarksPersisting, Sendable {
    let fileURL: URL

    init(fileURL: URL = BookmarksStore.defaultFileURL()) {
        self.fileURL = fileURL
    }

    static func defaultFileURL() -> URL {
        let appSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("PaneCommander", isDirectory: true)
            .appendingPathComponent("bookmarks.json")
    }

    func load() -> BookmarksSnapshot? {
        guard let data = try? Data(contentsOf: fileURL) else {
            return nil
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(BookmarksSnapshot.self, from: data)
    }

    func save(_ snapshot: BookmarksSnapshot) throws {
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(snapshot)
        try data.write(to: fileURL, options: .atomic)
    }

    static func defaultBookmarks(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> [Bookmark] {
        let homeURL = homeDirectory.standardizedFileURL
        let candidates: [(String, URL)] = [
            ("Home (~)", homeURL),
            ("Desktop", homeURL.appendingPathComponent("Desktop", isDirectory: true)),
            ("Documents", homeURL.appendingPathComponent("Documents", isDirectory: true)),
            ("Downloads", homeURL.appendingPathComponent("Downloads", isDirectory: true))
        ]
        return candidates.compactMap { label, url in
            guard FileSystemService.isExistingDirectory(at: url) else {
                return nil
            }
            return Bookmark(label: label, path: url.path)
        }
    }
}

struct NullBookmarksStore: BookmarksPersisting, Sendable {
    func load() -> BookmarksSnapshot? { nil }
    func save(_ snapshot: BookmarksSnapshot) throws {}
}
