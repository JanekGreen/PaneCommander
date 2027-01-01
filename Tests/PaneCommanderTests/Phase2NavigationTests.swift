import Foundation
import Testing
@testable import PaneCommander

@Suite("Phase2NavigationTests")
struct Phase2NavigationTests {
    private static func makeTempDirectory() throws -> URL {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("PaneCommanderPhase2-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.standardizedFileURL
    }

    // MARK: - PathResolver

    @Test("PathResolver builds clickable breadcrumb segments for root and nested paths")
    func breadcrumbSegments() {
        let rootSegments = PathResolver.segments(for: URL(fileURLWithPath: "/"))
        #expect(rootSegments.count == 1)
        #expect(rootSegments[0].title == "/")
        #expect(rootSegments[0].url.path == "/")

        let nested = PathResolver.segments(for: URL(fileURLWithPath: "/Users/test/Projects/App"))
        #expect(nested.map(\.title) == ["/", "Users", "test", "Projects", "App"])
        #expect(nested.map { $0.url.path } == [
            "/",
            "/Users",
            "/Users/test",
            "/Users/test/Projects",
            "/Users/test/Projects/App"
        ])
    }

    @Test("PathResolver resolves tilde, trailing slashes, relative paths, and validates errors")
    func pathResolutionAndValidation() throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let fakeHome = root.appendingPathComponent("home", isDirectory: true)
        let subA = fakeHome.appendingPathComponent("SubA", isDirectory: true)
        let subB = fakeHome.appendingPathComponent("SubB", isDirectory: true)
        let plainFile = fakeHome.appendingPathComponent("note.txt")

        try FileManager.default.createDirectory(at: subA, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: subB, withIntermediateDirectories: true)
        try Data("hi".utf8).write(to: plainFile)

        #expect(PathResolver.resolve("~", relativeTo: subA, homeDirectory: fakeHome) == .success(fakeHome))
        #expect(PathResolver.resolve("~/SubA", relativeTo: subB, homeDirectory: fakeHome) == .success(subA))
        #expect(PathResolver.resolve("\(subA.path)/", relativeTo: fakeHome, homeDirectory: fakeHome) == .success(subA))
        #expect(PathResolver.resolve("../SubB", relativeTo: subA, homeDirectory: fakeHome) == .success(subB))

        #expect(PathResolver.resolve("   ", relativeTo: fakeHome, homeDirectory: fakeHome) == .failure(.empty))

        let missingPath = fakeHome.appendingPathComponent("Missing").standardizedFileURL.path
        #expect(PathResolver.resolve("~/Missing", relativeTo: fakeHome, homeDirectory: fakeHome) == .failure(.doesNotExist(missingPath)))

        #expect(PathResolver.resolve("~/note.txt", relativeTo: fakeHome, homeDirectory: fakeHome) == .failure(.notADirectory(plainFile.standardizedFileURL.path)))
    }

    // MARK: - Tabs

    @MainActor
    @Test("Tab management inherits state, keeps independent sorting, cycles, and refuses closing last tab")
    func tabManagement() throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let appState = AppState(
            leftInitialURL: root,
            rightInitialURL: root,
            watcherFactory: { nil },
            autoLoad: false
        )
        let pane = appState.leftPane
        #expect(pane.tabs.count == 1)
        #expect(appState.closeTab(in: .left, at: 0) == false)

        pane.activeTab.setSort(FileSortDescriptor(column: .size, direction: .descending))

        let secondTab = appState.addTab(in: .left)
        #expect(pane.tabs.count == 2)
        #expect(pane.activeTabIndex == 1)
        #expect(secondTab.currentURL == root)
        #expect(secondTab.sortDescriptor == FileSortDescriptor(column: .size, direction: .descending))

        // Sort independently in second tab
        secondTab.setSort(FileSortDescriptor(column: .created, direction: .ascending))
        #expect(pane.tabs[0].sortDescriptor == FileSortDescriptor(column: .size, direction: .descending))
        #expect(pane.tabs[1].sortDescriptor == FileSortDescriptor(column: .created, direction: .ascending))

        let thirdTab = appState.addTab(in: .left)
        #expect(pane.tabs.count == 3)
        #expect(pane.activeTabIndex == 2)
        #expect(pane.activeTab.id == thirdTab.id)

        // Cycling wraps around
        appState.cycleTabInActivePane(forward: true)
        #expect(pane.activeTabIndex == 0)
        appState.cycleTabInActivePane(forward: false)
        #expect(pane.activeTabIndex == 2)

        // Close tab before active adjusts activeTabIndex down by 1
        appState.selectTab(in: .left, at: 2)
        #expect(appState.closeTab(in: .left, at: 0) == true)
        #expect(pane.tabs.count == 2)
        #expect(pane.activeTabIndex == 1)

        // Close active last tab clamps activeTabIndex to last remaining tab
        #expect(appState.closeTab(in: .left, at: 1) == true)
        #expect(pane.tabs.count == 1)
        #expect(pane.activeTabIndex == 0)
        #expect(appState.closeTab(in: .left, at: 0) == false)
    }

    // MARK: - Quick Filter

    @MainActor
    @Test("Quick filter narrows list, skips parent for focus, preserves marks, and Backspace shrinks before navigating up")
    func quickFilterBehavior() async throws {
        let root = try Self.makeTempDirectory()
        let child = root.appendingPathComponent("Child", isDirectory: true)
        try FileManager.default.createDirectory(at: child, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        try Data(repeating: 1, count: 10).write(to: child.appendingPathComponent("AlphaReport.pdf"))
        try Data(repeating: 2, count: 20).write(to: child.appendingPathComponent("BetaNotes.md"))
        try Data(repeating: 3, count: 40).write(to: child.appendingPathComponent("alpha_code.swift"))

        let tab = TabState(initialURL: child, watcher: nil)
        await tab.loadNow()
        #expect(tab.visibleEntries.map(\.name) == ["..", "alpha_code.swift", "AlphaReport.pdf", "BetaNotes.md"])

        // Mark BetaNotes.md (index 3)
        tab.cursorIndex = 3
        tab.toggleMarkAtCursorAndAdvance()
        #expect(tab.markedCount == 1)
        #expect(tab.markedTotalBytes == 20)

        // Typing "alp" filters case-insensitively and focuses first non-parent match
        tab.cursorIndex = 0
        tab.appendQuickFilter("a")
        tab.appendQuickFilter("l")
        tab.appendQuickFilter("p")
        #expect(tab.quickFilter == "alp")
        #expect(tab.visibleEntries.map(\.name) == ["..", "alpha_code.swift", "AlphaReport.pdf"])
        #expect(tab.totalItemCount == 2)
        #expect(tab.unfilteredItemCount == 3)
        #expect(tab.currentEntry?.name == "alpha_code.swift")

        // Marked file remains tracked in status bar even while filtered out
        #expect(tab.markedCount == 1)
        #expect(tab.markedTotalBytes == 20)

        // Backspace shrinks filter first without leaving directory
        tab.handleBackspace()
        #expect(tab.quickFilter == "al")
        #expect(tab.currentURL == child)

        // Clear restores full list and keeps focus on alpha_code.swift
        tab.clearQuickFilter()
        #expect(tab.quickFilter == "")
        #expect(tab.totalItemCount == 3)
        #expect(tab.currentEntry?.name == "alpha_code.swift")

        // Now Backspace with empty filter navigates to parent
        #expect(tab.handleBackspace() == true)
        #expect(tab.currentURL == root)
        tab.stopWatching()
    }

    // MARK: - Path Editing

    @MainActor
    @Test("PaneState submitPathEdit validates path and toggles editing mode")
    func pathEditingFlow() throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let target = root.appendingPathComponent("Target", isDirectory: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)

        let tab = TabState(initialURL: root, watcher: nil)
        let pane = PaneState(side: .left, initialTab: tab)

        pane.beginEditingPath()
        #expect(pane.isEditingPath)
        #expect(pane.pathDraft == root.path)
        #expect(pane.pathValidationError == nil)

        // Invalid path keeps edit mode open and reports error
        let invalidOK = pane.submitPathEdit(root.appendingPathComponent("NoSuchDir").path, homeDirectory: root, autoLoad: false)
        #expect(!invalidOK)
        #expect(pane.isEditingPath)
        #expect(pane.pathValidationError != nil)

        // Valid relative path exits edit mode, clears error, and updates URL
        let validOK = pane.submitPathEdit("Target", homeDirectory: root, autoLoad: false)
        #expect(validOK)
        #expect(!pane.isEditingPath)
        #expect(pane.pathValidationError == nil)
        #expect(tab.currentURL == target)
    }

    // MARK: - DirectoryWatcher

    @MainActor
    @Test("DirectoryWatcher automatically refreshes TabState on file creation and deletion")
    func directoryWatcherAutoRefresh() async throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let watcher = DirectoryWatcher(debounceInterval: 0.05)
        let tab = TabState(initialURL: root, watcher: watcher)
        defer { tab.stopWatching() }

        await tab.loadNow()
        #expect(tab.totalItemCount == 0)

        let newFile = root.appendingPathComponent("created-by-test.txt")
        try Data("hello".utf8).write(to: newFile)

        var sawCreated = false
        for _ in 0..<80 {
            if tab.visibleEntries.contains(where: { $0.name == "created-by-test.txt" }) {
                sawCreated = true
                break
            }
            try await Task.sleep(for: .milliseconds(25))
        }
        #expect(sawCreated)

        try FileManager.default.removeItem(at: newFile)

        var sawDeleted = false
        for _ in 0..<80 {
            if !tab.visibleEntries.contains(where: { $0.name == "created-by-test.txt" }) {
                sawDeleted = true
                break
            }
            try await Task.sleep(for: .milliseconds(25))
        }
        #expect(sawDeleted)
    }

    @MainActor
    @Test("matchOppositePaneToActive (⌘=) syncs disk paths and archive locations without switching active pane")
    func matchOppositePaneToActiveTest() throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let dirLeft = root.appendingPathComponent("LeftDir", isDirectory: true)
        let dirRight = root.appendingPathComponent("RightDir", isDirectory: true)
        try FileManager.default.createDirectory(at: dirLeft, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dirRight, withIntermediateDirectories: true)

        let appState = AppState(
            leftInitialURL: dirLeft,
            rightInitialURL: dirRight,
            watcherFactory: { nil },
            bookmarksStore: NullBookmarksStore(),
            autoLoad: false
        )

        // Left active -> right matches left, focus stays left
        appState.matchOppositePaneToActive()
        #expect(appState.activePane == .left)
        #expect(appState.rightPane.activeTab.currentURL == dirLeft)

        // Right active -> left matches right, focus stays right
        appState.rightPane.activeTab.currentURL = dirRight
        appState.setActivePane(.right)
        appState.matchOppositePaneToActive()
        #expect(appState.activePane == .right)
        #expect(appState.leftPane.activeTab.currentURL == dirRight)

        // Sync archive location from right to left
        let archiveLoc = ArchiveLocation(
            archiveURL: dirRight.appendingPathComponent("bundle.zip"),
            innerPath: "Sub"
        )
        appState.rightPane.activeTab.archiveLocation = archiveLoc
        appState.matchOppositePaneToActive()
        #expect(appState.leftPane.activeTab.archiveLocation == archiveLoc)
        #expect(appState.activePane == .right)

        // Syncing back from disk clears archiveLocation in opposite pane
        appState.setActivePane(.right)
        appState.rightPane.activeTab.archiveLocation = nil
        appState.rightPane.activeTab.currentURL = dirLeft
        appState.matchOppositePaneToActive()
        #expect(appState.leftPane.activeTab.archiveLocation == nil)
        #expect(appState.leftPane.activeTab.currentURL == dirLeft)
    }
}
