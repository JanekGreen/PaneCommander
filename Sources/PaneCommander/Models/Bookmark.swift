import Foundation

struct Bookmark: Identifiable, Codable, Equatable, Hashable, Sendable {
    let id: UUID
    var label: String
    var path: String

    init(id: UUID = UUID(), label: String, path: String) {
        self.id = id
        self.label = label
        self.path = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL.path
    }

    var url: URL {
        URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
    }
}

struct RecentFolder: Identifiable, Codable, Equatable, Hashable, Sendable {
    var id: String { path }
    var label: String
    var path: String
    var lastVisitedAt: Date

    init(label: String, path: String, lastVisitedAt: Date = Date()) {
        self.label = label
        self.path = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL.path
        self.lastVisitedAt = lastVisitedAt
    }

    var url: URL {
        URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
    }
}

struct BookmarksSnapshot: Codable, Equatable, Sendable {
    var bookmarks: [Bookmark]
    var recentFolders: [RecentFolder]
}

enum BookmarksPopoverTab: String, Equatable, Sendable {
    case search
    case organize
}

enum BookmarkTabBadge: Equatable, Sendable {
    case activeTab
    case openTab(number: Int)

    var title: String {
        switch self {
        case .activeTab:
            return L10n.text("bookmarks.badge.active")
        case .openTab(let number):
            return L10n.format("bookmarks.badge.tab", number)
        }
    }
}

enum BookmarkRowKind: String, Equatable, Sendable {
    case bookmark
    case volume
    case recent
}

struct BookmarkDisplayItem: Identifiable, Equatable, Sendable {
    let id: String
    let kind: BookmarkRowKind
    let label: String
    let path: String
    let shortPath: String
    let lastVisitedAt: Date?
    let openTabIndex: Int?
    let badge: BookmarkTabBadge?
    var isEjectable: Bool = false
    var availableBytes: Int64? = nil
    var isNetworkVolume: Bool = false
}

struct FilteredBookmarkItems: Equatable, Sendable {
    let favorites: [BookmarkDisplayItem]
    let volumes: [BookmarkDisplayItem]
    let recents: [BookmarkDisplayItem]

    func selectable(includeRecents: Bool) -> [BookmarkDisplayItem] {
        includeRecents ? favorites + volumes + recents : favorites + volumes
    }
}

enum BookmarkOpenOutcome: Equatable, Sendable {
    case switchedToExistingTab(index: Int)
    case openedInCurrentTab
    case openedInNewTab(index: Int)
    case pathUnavailable(String)
}

enum BookmarkFormatting {
    static func shortPath(
        _ path: String,
        homePath: String = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
    ) -> String {
        let standardized = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL.path
        if standardized == homePath {
            return "~"
        }
        if standardized.hasPrefix(homePath + "/") {
            return "~" + standardized.dropFirst(homePath.count)
        }
        return standardized
    }

    static func defaultLabel(
        for url: URL,
        homePath: String = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
    ) -> String {
        let standardized = url.standardizedFileURL.path
        if standardized == homePath {
            return "Home (~)"
        }
        if standardized == "/" {
            return "/"
        }
        return url.lastPathComponent
    }

    static func relativeTime(from date: Date, now: Date = Date()) -> String {
        let elapsed = max(0, Int(now.timeIntervalSince(date)))
        if elapsed < 60 {
            return L10n.text("time.just_now")
        }
        let minutes = elapsed / 60
        if minutes < 60 {
            return L10n.format("time.minutes_ago", minutes)
        }
        let hours = minutes / 60
        if hours < 24 {
            return L10n.format("time.hours_ago", hours)
        }
        let days = hours / 24
        return L10n.format("time.days_ago", days)
    }
}
