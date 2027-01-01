import AppKit
import Foundation
import Testing
@testable import PaneCommander

@Suite("Phase7PerformanceAndPackagingTests")
struct Phase7PerformanceAndPackagingTests {
    private static func makeTempDirectory() throws -> URL {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("PaneCommanderPhase7-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.standardizedFileURL
    }

    @MainActor
    @Test("Large directory (5,500 files) loads, sorts all 5 columns, filters, and maintains O(1) mark counters accurately")
    func largeDirectoryPerformanceAndVersioning() async throws {
        let dir = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let fileCount = 5_500
        let fm = FileManager.default
        let exts = ["txt", "swift", "md"]
        let payload = Data("x".utf8)
        for i in 0..<fileCount {
            let name: String
            if i % 50 == 0 {
                name = ".hidden_\(i)"
            } else {
                name = "file_\(i).\(exts[i % exts.count])"
            }
            let fileURL = dir.appendingPathComponent(name)
            fm.createFile(atPath: fileURL.path, contents: payload)
        }

        final class HiddenFlagBox {
            var value = true
        }
        let hiddenFlag = HiddenFlagBox()
        let tab = TabState(
            initialURL: dir,
            watcher: nil,
            showHiddenProvider: { hiddenFlag.value }
        )

        let clock = ContinuousClock()
        let start = clock.now

        await tab.loadNow()
        #expect(tab.unfilteredItemCount == fileCount)
        #expect(tab.totalItemCount == fileCount)
        let versionAfterLoad = tab.visibleEntriesVersion

        // Cursor-only change must NOT bump visibleEntriesVersion
        tab.cursorIndex = min(10, tab.visibleEntries.count - 1)
        #expect(tab.visibleEntriesVersion == versionAfterLoad)

        // Sort across all 5 columns
        for column in SortColumn.allCases {
            let before = tab.visibleEntriesVersion
            tab.toggleSort(column: column)
            #expect(tab.visibleEntriesVersion == before &+ 1)
            #expect(tab.totalItemCount == fileCount)
        }

        // O(1) marking metrics
        tab.cursorIndex = 1 // first non-parent entry
        let firstMarkedSize = tab.currentEntry?.size ?? 0
        tab.toggleMarkAtCursorAndAdvance()
        let secondMarkedSize = tab.currentEntry?.size ?? 0
        tab.toggleMarkAtCursorAndAdvance()
        #expect(tab.markedCount == 2)
        #expect(tab.markedTotalBytes == firstMarkedSize + secondMarkedSize)
        #expect(tab.visibleEntriesVersion == versionAfterLoad &+ UInt64(SortColumn.allCases.count))

        // Quick filter reduces totalItemCount while keeping unfilteredItemCount == 5500
        let versionBeforeFilter = tab.visibleEntriesVersion
        tab.appendQuickFilter("file_549")
        #expect(tab.visibleEntriesVersion == versionBeforeFilter &+ 1)
        #expect(tab.unfilteredItemCount == fileCount)
        #expect(tab.totalItemCount > 0)
        #expect(tab.totalItemCount < 50)

        tab.clearQuickFilter()
        #expect(tab.totalItemCount == fileCount)

        // Toggling hidden recalculates counts cleanly
        hiddenFlag.value = false
        tab.recomputeVisibleEntries(preservingCurrentFocus: true)
        #expect(tab.unfilteredItemCount == fileCount - (fileCount / 50))
        #expect(tab.totalItemCount == fileCount - (fileCount / 50))

        tab.clearMarks()
        #expect(tab.markedCount == 0)
        #expect(tab.markedTotalBytes == 0)

        let elapsed = start.duration(to: clock.now)
        #expect(elapsed < .seconds(5))
    }

    @Test("Bundled AppIcon.icns exists, has icns magic bytes, and loads via NSImage")
    func bundledAppIconIsValid() throws {
        let iconURL = try #require(Bundle.module.url(forResource: "AppIcon", withExtension: "icns"))
        let data = try Data(contentsOf: iconURL)
        #expect(data.count > 1024)
        #expect(Array(data.prefix(4)) == [0x69, 0x63, 0x6E, 0x73]) // "icns"

        let image = try #require(NSImage(contentsOf: iconURL))
        #expect(image.size.width > 0)
        #expect(image.size.height > 0)
    }

    @MainActor
    @Test("Default AppState opens both panes in the user's home directory")
    func defaultPanesOpenHomeDirectory() {
        let homeURL = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL
        let appState = AppState(
            watcherFactory: { nil },
            bookmarksStore: NullBookmarksStore(),
            autoLoad: false
        )
        #expect(appState.leftPane.activeTab.currentURL == homeURL)
        #expect(appState.rightPane.activeTab.currentURL == homeURL)
    }
}
