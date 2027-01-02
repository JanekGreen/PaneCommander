import Foundation
import Testing
@testable import PaneCommander

@Suite("FileSystemAndStateTests")
struct FileSystemAndStateTests {
    private static func makeTempDirectory() throws -> URL {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("PaneCommanderTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.standardizedFileURL
    }

    @Test("FileSystemService reads directory metadata accurately")
    func readDirectoryMetadata() async throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let subDir = root.appendingPathComponent("SubFolder", isDirectory: true)
        try FileManager.default.createDirectory(at: subDir, withIntermediateDirectories: true)

        let textFile = root.appendingPathComponent("notes.txt")
        let textData = Data("hello world!".utf8)
        try textData.write(to: textFile)

        let hiddenFile = root.appendingPathComponent(".secret")
        try Data("hidden".utf8).write(to: hiddenFile)

        let archiveFile = root.appendingPathComponent("bundle.zip")
        try Data(repeating: 0x41, count: 128).write(to: archiveFile)

        let service = FileSystemService()
        let listing = try await service.readDirectory(at: root)

        #expect(listing.directoryURL == root)
        #expect(listing.entries.count == 4)
        #expect(listing.volumeAvailableBytes != nil)

        let byName = Dictionary(uniqueKeysWithValues: listing.entries.map { ($0.name, $0) })

        let dirEntry = try #require(byName["SubFolder"])
        #expect(dirEntry.isDirectory)
        #expect(!dirEntry.isHidden)
        #expect(!dirEntry.isArchive)
        #expect(dirEntry.size == nil)
        #expect(dirEntry.ext == "")
        #expect(dirEntry.createdAt != nil)
        #expect(dirEntry.modifiedAt != nil)

        let fileEntry = try #require(byName["notes.txt"])
        #expect(!fileEntry.isDirectory)
        #expect(!fileEntry.isHidden)
        #expect(!fileEntry.isArchive)
        #expect(fileEntry.size == Int64(textData.count))
        #expect(fileEntry.ext == "txt")
        #expect(fileEntry.createdAt != nil)
        #expect(fileEntry.modifiedAt != nil)

        let dotEntry = try #require(byName[".secret"])
        #expect(dotEntry.isHidden)
        #expect(dotEntry.ext == "")

        let zipEntry = try #require(byName["bundle.zip"])
        #expect(zipEntry.isArchive)
        #expect(!zipEntry.isDirectory)
        #expect(zipEntry.ext == "zip")
        #expect(zipEntry.size == 128)
    }

    @MainActor
    @Test("AppState toggles hidden files and switches active pane")
    func appStateToggleHiddenAndSwitchPane() async throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        try Data("a".utf8).write(to: root.appendingPathComponent("visible.txt"))
        try Data("b".utf8).write(to: root.appendingPathComponent(".hidden"))

        let appState = AppState(leftInitialURL: root, rightInitialURL: root, autoLoad: false)
        await appState.leftPane.activeTab.loadNow()
        await appState.rightPane.activeTab.loadNow()

        #expect(appState.activePane == .left)
        appState.switchActivePane()
        #expect(appState.activePane == .right)
        appState.switchActivePane()
        #expect(appState.activePane == .left)

        #expect(appState.leftPane.activeTab.visibleEntries.map(\.name) == ["..", "visible.txt"])
        #expect(appState.rightPane.activeTab.visibleEntries.map(\.name) == ["..", "visible.txt"])

        appState.toggleShowHidden()
        #expect(appState.showHidden)
        #expect(appState.leftPane.activeTab.visibleEntries.map(\.name) == ["..", ".hidden", "visible.txt"])
        #expect(appState.rightPane.activeTab.visibleEntries.map(\.name) == ["..", ".hidden", "visible.txt"])
    }

    @MainActor
    @Test("TabState Space marking skips parent link, toggles files, and advances cursor")
    func spaceMarkingBehavior() async throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        try Data(repeating: 1, count: 10).write(to: root.appendingPathComponent("a.txt"))
        try Data(repeating: 2, count: 25).write(to: root.appendingPathComponent("b.txt"))

        let tab = TabState(initialURL: root)
        await tab.loadNow()
        #expect(tab.visibleEntries.map(\.name) == ["..", "a.txt", "b.txt"])
        #expect(tab.cursorIndex == 0)

        // Pressing Space on ".." must not mark it, only advance cursor.
        tab.toggleMarkAtCursorAndAdvance()
        #expect(tab.markedCount == 0)
        #expect(tab.markedTotalBytes == 0)
        #expect(tab.cursorIndex == 1)

        // Pressing Space on "a.txt" marks it and advances to "b.txt".
        tab.toggleMarkAtCursorAndAdvance()
        #expect(tab.markedCount == 1)
        #expect(tab.markedTotalBytes == 10)
        #expect(tab.cursorIndex == 2)

        // Pressing Space on "b.txt" marks it and stays on last row.
        tab.toggleMarkAtCursorAndAdvance()
        #expect(tab.markedCount == 2)
        #expect(tab.markedTotalBytes == 35)
        #expect(tab.cursorIndex == 2)

        // Pressing Space again on "b.txt" unmarks it.
        tab.toggleMarkAtCursorAndAdvance()
        #expect(tab.markedCount == 1)
        #expect(tab.markedTotalBytes == 10)
    }

    @MainActor
    @Test("selectAllInActivePane (⌘A) respects parent link, hidden files, and quick filter; deselectAll clears all")
    func selectAllAndDeselectAllBehavior() async throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        try Data(repeating: 1, count: 12).write(to: root.appendingPathComponent("alpha.txt"))
        try Data(repeating: 2, count: 20).write(to: root.appendingPathComponent("beta.md"))
        try Data(repeating: 3, count: 5).write(to: root.appendingPathComponent(".secret"))

        let appState = AppState(
            leftInitialURL: root,
            rightInitialURL: root,
            watcherFactory: { nil },
            bookmarksStore: NullBookmarksStore(),
            autoLoad: false
        )
        let tab = appState.leftPane.activeTab
        await tab.loadNow()

        // Hidden file is hidden by default -> only alpha.txt and beta.md are marked, ".." is skipped
        appState.selectAllInActivePane()
        #expect(tab.markedCount == 2)
        #expect(tab.markedTotalBytes == 32)
        #expect(!tab.markedURLs.contains(root.appendingPathComponent(".secret").standardizedFileURL))

        // Deselect all clears marks and counters
        appState.deselectAllInActivePane()
        #expect(tab.markedCount == 0)
        #expect(tab.markedTotalBytes == 0)
        #expect(tab.markedURLs.isEmpty)

        // With Quick Filter active, selectAll only marks filtered visible entries
        tab.appendQuickFilter("alpha")
        appState.selectAllInActivePane()
        #expect(tab.markedCount == 1)
        #expect(tab.markedTotalBytes == 12)
        #expect(tab.markedURLs == Set([root.appendingPathComponent("alpha.txt").standardizedFileURL]))

        // Clearing filter and enabling hidden files allows selecting all 3 files
        tab.clearQuickFilter()
        appState.toggleShowHidden()
        appState.selectAllInActivePane()
        #expect(tab.markedCount == 3)
        #expect(tab.markedTotalBytes == 37)

        appState.deselectAllInActivePane()
        #expect(tab.markedCount == 0)
        #expect(tab.markedTotalBytes == 0)
    }

    @MainActor
    @Test("Navigating to parent places cursor on previously visited child directory")
    func navigateToParentSelectsChild() async throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let alpha = root.appendingPathComponent("Alpha", isDirectory: true)
        let target = root.appendingPathComponent("TargetDir", isDirectory: true)
        let zeta = root.appendingPathComponent("Zeta", isDirectory: true)
        try FileManager.default.createDirectory(at: alpha, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: zeta, withIntermediateDirectories: true)

        let tab = TabState(initialURL: target)
        await tab.loadNow()
        let moved = await tab.navigateToParentNow()

        #expect(moved)
        #expect(tab.currentURL == root)
        #expect(tab.currentEntry?.name == "TargetDir")
    }

    @MainActor
    @Test("Unreadable directory still exposes parent link entry")
    func errorDirectoryKeepsParentLink() async throws {
        let missing = FileManager.default.temporaryDirectory
            .appendingPathComponent("PaneCommander-DoesNotExist-\(UUID().uuidString)")
            .standardizedFileURL

        let tab = TabState(initialURL: missing)
        await tab.loadNow()

        #expect(tab.errorMessage != nil)
        #expect(tab.visibleEntries.count == 1)
        #expect(tab.visibleEntries.first?.isParentLink == true)
    }

    @Test("FileFormatters formats sizes cleanly across units")
    func formatSizes() {
        #expect(FileFormatters.formatSize(nil, isDirectory: true, isParentLink: true) == "")
        #expect(FileFormatters.formatSize(nil, isDirectory: true, isParentLink: false) == "<DIR>")
        #expect(FileFormatters.formatSize(nil, isDirectory: false, isParentLink: false) == "—")
        #expect(FileFormatters.formatSize(512, isDirectory: false, isParentLink: false) == "512 B")
        #expect(FileFormatters.formatSize(2048, isDirectory: false, isParentLink: false) == "2.0 KB")
        #expect(FileFormatters.formatSize(3 * 1024 * 1024, isDirectory: false, isParentLink: false) == "3.0 MB")
        #expect(FileFormatters.formatSize(2 * 1024 * 1024 * 1024, isDirectory: false, isParentLink: false) == "2.00 GB")
    }
}
