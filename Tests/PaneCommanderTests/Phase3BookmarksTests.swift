import Foundation
import Testing
@testable import PaneCommander

@Suite("Phase3BookmarksTests")
struct Phase3BookmarksTests {
    private static func makeTempDirectory() throws -> URL {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("PaneCommanderPhase3-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.standardizedFileURL
    }

    // MARK: - Persistence

    @Test("BookmarksStore saves and loads JSON snapshot faithfully")
    func persistenceRoundTrip() throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let fileURL = root.appendingPathComponent("Sub/bookmarks.json")
        let store = BookmarksStore(fileURL: fileURL)
        #expect(store.load() == nil)

        let timestamp = Date(timeIntervalSince1970: 1_798_000_000)
        let snapshot = BookmarksSnapshot(
            bookmarks: [
                Bookmark(label: "Projects", path: "/Users/test/Projects"),
                Bookmark(label: "Downloads", path: "/Users/test/Downloads")
            ],
            recentFolders: [
                RecentFolder(label: "Docs", path: "/Users/test/Projects/Docs", lastVisitedAt: timestamp)
            ]
        )

        try store.save(snapshot)
        let loaded = try #require(store.load())
        #expect(loaded == snapshot)
    }

    // MARK: - Filtering, Badges, Deduplication of Recents

    @MainActor
    @Test("filteredBookmarkItems computes active-pane tab badges, deduplicates recents, and filters case-insensitively")
    func filteringAndBadges() throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let dirA = root.appendingPathComponent("Alpha", isDirectory: true)
        let dirB = root.appendingPathComponent("Beta", isDirectory: true)
        let dirC = root.appendingPathComponent("Gamma", isDirectory: true)
        let dirRecent = root.appendingPathComponent("RecentOnly", isDirectory: true)
        for dir in [dirA, dirB, dirC, dirRecent] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }

        let storeURL = root.appendingPathComponent("bookmarks.json")
        let store = BookmarksStore(fileURL: storeURL)
        try store.save(BookmarksSnapshot(
            bookmarks: [
                Bookmark(label: "Alpha", path: dirA.path),
                Bookmark(label: "Beta", path: dirB.path),
                Bookmark(label: "Gamma", path: dirC.path)
            ],
            recentFolders: [
                RecentFolder(label: "Alpha", path: dirA.path),
                RecentFolder(label: "RecentOnly", path: dirRecent.path)
            ]
        ))

        let appState = AppState(
            leftInitialURL: dirA,
            rightInitialURL: dirC,
            watcherFactory: { nil },
            bookmarksStore: store,
            volumesService: StubVolumesService(),
            autoLoad: false
        )
        // Open Beta in tab #2 of left pane, keep Alpha active on tab #1
        appState.addTab(in: .left, initialURL: dirB)
        appState.selectTab(in: .left, at: 0)

        let all = appState.filteredBookmarkItems(query: "")
        #expect(all.favorites.count == 3)
        #expect(all.favorites[0].badge == .activeTab)
        #expect(all.favorites[0].badge?.title == L10n.text("bookmarks.badge.active"))
        #expect(all.favorites[1].badge == .openTab(number: 2))
        #expect(all.favorites[1].badge?.title == L10n.format("bookmarks.badge.tab", 2))
        // Gamma is open only in the inactive right pane, so it must NOT receive a badge
        #expect(all.favorites[2].badge == nil)

        // Alpha is already in favorites, so it must not duplicate in recents
        #expect(all.recents.map(\.label) == ["RecentOnly"])

        // Case-insensitive filtering by label or path
        let filtered = appState.filteredBookmarkItems(query: "recent")
        #expect(filtered.favorites.isEmpty)
        #expect(filtered.recents.map(\.label) == ["RecentOnly"])

        let betaOnly = appState.filteredBookmarkItems(query: "BeT")
        #expect(betaOnly.favorites.map(\.label) == ["Beta"])
        #expect(betaOnly.recents.isEmpty)
    }

    // MARK: - Open Deduplication

    @MainActor
    @Test("openBookmarkPath switches to existing tab, opens in current tab, supports forceNewTab, and handles missing paths")
    func openDeduplicationOutcomes() throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let dirA = root.appendingPathComponent("Alpha", isDirectory: true)
        let dirB = root.appendingPathComponent("Beta", isDirectory: true)
        let dirC = root.appendingPathComponent("Gamma", isDirectory: true)
        for dir in [dirA, dirB, dirC] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }

        let appState = AppState(
            leftInitialURL: dirA,
            rightInitialURL: dirA,
            watcherFactory: { nil },
            bookmarksStore: NullBookmarksStore(),
            volumesService: StubVolumesService(),
            autoLoad: false
        )
        appState.addTab(in: .left, initialURL: dirB)
        appState.selectTab(in: .left, at: 0)
        #expect(appState.leftPane.tabs.count == 2)
        #expect(appState.leftPane.activeTabIndex == 0)

        // Already open in tab #2 -> switches without creating duplicate tab
        appState.isBookmarksPopoverPresented = true
        let switched = appState.openBookmarkPath(dirB.path, forceNewTab: false)
        #expect(switched == .switchedToExistingTab(index: 1))
        #expect(appState.leftPane.tabs.count == 2)
        #expect(appState.leftPane.activeTabIndex == 1)
        #expect(!appState.isBookmarksPopoverPresented)

        // Not open in active pane -> opens in current tab
        appState.isBookmarksPopoverPresented = true
        let openedCurrent = appState.openBookmarkPath(dirC.path, forceNewTab: false)
        #expect(openedCurrent == .openedInCurrentTab)
        #expect(appState.leftPane.tabs.count == 2)
        #expect(appState.leftPane.activeTab.currentURL == dirC)
        #expect(!appState.isBookmarksPopoverPresented)

        // forceNewTab (⌘Enter) always creates a new tab even if already open
        appState.isBookmarksPopoverPresented = true
        let forced = appState.openBookmarkPath(dirA.path, forceNewTab: true)
        #expect(forced == .openedInNewTab(index: 2))
        #expect(appState.leftPane.tabs.count == 3)
        #expect(appState.leftPane.activeTabIndex == 2)
        #expect(appState.leftPane.activeTab.currentURL == dirA)
        #expect(!appState.isBookmarksPopoverPresented)

        // Missing folder reports feedback and leaves popover open
        let missingPath = root.appendingPathComponent("DoesNotExist").path
        appState.isBookmarksPopoverPresented = true
        let missingOutcome = appState.openBookmarkPath(missingPath, forceNewTab: false)
        #expect(missingOutcome == .pathUnavailable(missingPath))
        #expect(appState.isBookmarksPopoverPresented)
        #expect(appState.bookmarksFeedbackMessage != nil)
    }

    // MARK: - Organize & Recents

    @MainActor
    @Test("Organize actions add, reject duplicate, reorder, remove, and persist recents")
    func organizeAndRecents() throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let dir1 = root.appendingPathComponent("One", isDirectory: true)
        let dir2 = root.appendingPathComponent("Two", isDirectory: true)
        try FileManager.default.createDirectory(at: dir1, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dir2, withIntermediateDirectories: true)

        let store = BookmarksStore(fileURL: root.appendingPathComponent("bookmarks.json"))
        let appState = AppState(
            leftInitialURL: dir1,
            rightInitialURL: dir2,
            watcherFactory: { nil },
            bookmarksStore: store,
            volumesService: StubVolumesService(),
            autoLoad: false
        )
        appState.bookmarks = []

        // Add current directory
        #expect(appState.addCurrentDirectoryToBookmarks() == true)
        #expect(appState.bookmarks.map(\.label) == ["One"])
        // Reject duplicate
        #expect(appState.addCurrentDirectoryToBookmarks() == false)
        #expect(appState.bookmarksFeedbackMessage != nil)

        // Switch pane and add second directory (prepended)
        appState.setActivePane(.right)
        #expect(appState.addCurrentDirectoryToBookmarks() == true)
        #expect(appState.bookmarks.map(\.label) == ["Two", "One"])

        // Reorder down
        appState.moveBookmark(at: 0, offset: 1)
        #expect(appState.bookmarks.map(\.label) == ["One", "Two"])

        // Record recents with deduplication and most-recent-first order
        let t1 = Date(timeIntervalSince1970: 100)
        let t2 = Date(timeIntervalSince1970: 200)
        appState.recordRecentFolder(dir1, visitedAt: t1)
        appState.recordRecentFolder(dir2, visitedAt: t1)
        appState.recordRecentFolder(dir1, visitedAt: t2)
        #expect(appState.recentFolders.map(\.path) == [dir1.path, dir2.path])
        #expect(appState.recentFolders.first?.lastVisitedAt == t2)

        // Remove bookmark and confirm persistence
        appState.removeBookmark(at: 0)
        #expect(appState.bookmarks.map(\.label) == ["Two"])

        let persisted = try #require(store.load())
        #expect(persisted.bookmarks.map(\.label) == ["Two"])
        #expect(persisted.recentFolders.map(\.path) == [dir1.path, dir2.path])
    }

    @MainActor
    @Test("bookmarkCurrentDirectory (⌘⇧D) adds new folder, rejects duplicates, missing folders, and archive interiors")
    func bookmarkCurrentDirectoryGuards() throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let dir1 = root.appendingPathComponent("Projects", isDirectory: true)
        let missingDir = root.appendingPathComponent("Gone", isDirectory: true)
        try FileManager.default.createDirectory(at: dir1, withIntermediateDirectories: true)

        let store = BookmarksStore(fileURL: root.appendingPathComponent("bookmarks.json"))
        let appState = AppState(
            leftInitialURL: dir1,
            rightInitialURL: missingDir,
            watcherFactory: { nil },
            bookmarksStore: store,
            volumesService: StubVolumesService(),
            autoLoad: false
        )
        appState.bookmarks = []

        // Adds existing folder not yet in bookmarks and shows toast
        #expect(appState.bookmarkCurrentDirectory() == true)
        #expect(appState.bookmarks.map(\.label) == ["Projects"])
        #expect(appState.toastMessage == L10n.format("toast.bookmark_added", "Projects"))

        // Rejects duplicate without adding a second time and shows toast
        appState.toastMessage = nil
        #expect(appState.bookmarkCurrentDirectory() == false)
        #expect(appState.bookmarks.count == 1)
        #expect(appState.toastMessage == L10n.text("bookmarks.feedback.duplicate"))

        // Rejects non-existent folder
        appState.setActivePane(.right)
        appState.toastMessage = nil
        #expect(appState.bookmarkCurrentDirectory() == false)
        #expect(appState.bookmarks.count == 1)
        #expect(appState.toastMessage == L10n.format("bookmarks.feedback.missing", BookmarkFormatting.shortPath(missingDir.path)))

        // Rejects inside archive
        appState.setActivePane(.left)
        appState.leftPane.activeTab.archiveLocation = ArchiveLocation(
            archiveURL: root.appendingPathComponent("sample.zip"),
            innerPath: "inner"
        )
        appState.toastMessage = nil
        #expect(appState.bookmarkCurrentDirectory() == false)
        #expect(appState.bookmarks.count == 1)
        #expect(appState.toastMessage == L10n.text("bookmarks.feedback.inside_archive"))
    }

    // MARK: - Dynamic Mounted Volumes & Eject

    @MainActor
    @Test("Mounted volumes appear dynamically, filter, show tab badges, deduplicate recents, and evacuate tabs on eject")
    func mountedVolumesAndSafeEject() async throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let usbURL = root.appendingPathComponent("USBDrive", isDirectory: true)
        let subOnUSB = usbURL.appendingPathComponent("Photos", isDirectory: true)
        let normalDir = root.appendingPathComponent("LocalFolder", isDirectory: true)
        try FileManager.default.createDirectory(at: subOnUSB, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: normalDir, withIntermediateDirectories: true)

        let usbVolume = MountedVolume(
            name: "MyUSB",
            url: usbURL,
            availableBytes: 8 * 1024 * 1024 * 1024,
            isRemovable: true,
            isEjectable: true,
            isInternal: false,
            isLocal: true
        )
        let stubVolumes = StubVolumesService(initialVolumes: [usbVolume])

        let appState = AppState(
            leftInitialURL: subOnUSB,
            rightInitialURL: usbURL,
            watcherFactory: { nil },
            bookmarksStore: NullBookmarksStore(),
            volumesService: stubVolumes,
            autoLoad: false
        )
        appState.bookmarks = [Bookmark(label: "Local", path: normalDir.path)]
        appState.recordRecentFolder(usbURL)
        appState.recordRecentFolder(normalDir)

        // Volume appears in filtered results, deduplicates recents, and shows tab badge
        appState.setActivePane(.right)
        let all = appState.filteredBookmarkItems(query: "")
        #expect(all.volumes.count == 1)
        #expect(all.volumes[0].label == "MyUSB")
        #expect(all.volumes[0].kind == .volume)
        #expect(all.volumes[0].isEjectable == true)
        #expect(all.volumes[0].badge == .activeTab)
        #expect(all.recents.isEmpty)
        #expect(all.selectable(includeRecents: true).map(\.kind) == [.bookmark, .volume])

        // Filtering narrows volumes
        let filteredOut = appState.filteredBookmarkItems(query: "local")
        #expect(filteredOut.volumes.isEmpty)
        #expect(filteredOut.favorites.count == 1)

        // Also place an archive inside USB volume in left pane
        appState.leftPane.activeTab.archiveLocation = ArchiveLocation(
            archiveURL: subOnUSB.appendingPathComponent("pics.zip"),
            innerPath: "album"
        )

        // Eject evacuates both tabs inside volume to home, calls eject, refreshes list, and shows toast
        let homeURL = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL
        await appState.ejectVolume(at: usbURL.path, name: "MyUSB")
        #expect(stubVolumes.ejectedURLs == [usbURL.standardizedFileURL])
        #expect(appState.leftPane.activeTab.currentURL == homeURL)
        #expect(appState.leftPane.activeTab.archiveLocation == nil)
        #expect(appState.rightPane.activeTab.currentURL == homeURL)
        #expect(appState.mountedVolumes.isEmpty)
        #expect(appState.filteredBookmarkItems(query: "").volumes.isEmpty)
        #expect(appState.toastMessage == L10n.format("toast.volume_ejected", "MyUSB"))
    }

    @MainActor
    @Test("Eject failure surfaces localized error in feedback and toast")
    func ejectVolumeFailureSurfacesError() async throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let usbURL = root.appendingPathComponent("BusyUSB", isDirectory: true)
        try FileManager.default.createDirectory(at: usbURL, withIntermediateDirectories: true)

        enum FakeError: LocalizedError {
            case busy
            var errorDescription: String? { "Volume is busy" }
        }

        let usbVolume = MountedVolume(
            name: "BusyUSB",
            url: usbURL,
            availableBytes: nil,
            isRemovable: true,
            isEjectable: true,
            isInternal: false,
            isLocal: true
        )
        let stubVolumes = StubVolumesService(initialVolumes: [usbVolume], ejectError: FakeError.busy)
        let appState = AppState(
            leftInitialURL: root,
            rightInitialURL: root,
            watcherFactory: { nil },
            bookmarksStore: NullBookmarksStore(),
            volumesService: stubVolumes,
            autoLoad: false
        )

        await appState.ejectVolume(at: usbURL.path, name: "BusyUSB")
        let expected = L10n.format("toast.volume_eject_failed", "BusyUSB", "Volume is busy")
        #expect(appState.bookmarksFeedbackMessage == expected)
        #expect(appState.toastMessage == expected)
        #expect(appState.ejectingVolumePaths.isEmpty)
        #expect(appState.mountedVolumes.count == 1)
    }
}

private final class StubVolumesService: VolumesProviding, @unchecked Sendable {
    private let lock = NSLock()
    private var volumes: [MountedVolume]
    private var ejectError: (any Error)?
    private(set) var ejectedURLs: [URL] = []

    init(initialVolumes: [MountedVolume] = [], ejectError: (any Error)? = nil) {
        self.volumes = initialVolumes
        self.ejectError = ejectError
    }

    func mountedVolumes() -> [MountedVolume] {
        lock.withLock { volumes }
    }

    func eject(volumeURL: URL) async throws {
        try lock.withLock {
            if let ejectError {
                throw ejectError
            }
            let standardized = volumeURL.standardizedFileURL
            ejectedURLs.append(standardized)
            volumes.removeAll { $0.url.standardizedFileURL == standardized }
        }
    }
}
