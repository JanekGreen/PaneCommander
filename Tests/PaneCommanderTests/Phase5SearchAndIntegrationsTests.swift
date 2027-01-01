import Foundation
import Testing
@testable import PaneCommander

private final class MockTerminalLauncher: TerminalLaunching, @unchecked Sendable {
    var openedURLs: [URL] = []
    var errorToThrow: Error?

    func openTerminal(at directoryURL: URL) throws {
        if let errorToThrow {
            throw errorToThrow
        }
        openedURLs.append(directoryURL.standardizedFileURL)
    }
}

@Suite("Phase5SearchAndIntegrationsTests")
struct Phase5SearchAndIntegrationsTests {
    private static func makeTempDirectory() throws -> URL {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("PaneCommanderPhase5-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.standardizedFileURL
    }

    @Test("SpotlightSearchService.scanDisk finds nested, hidden, wildcard matches, and respects limit")
    func diskScanSearchFeatures() async throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let src = root.appendingPathComponent("Sources", isDirectory: true)
        let gitDir = root.appendingPathComponent(".git", isDirectory: true)
        try FileManager.default.createDirectory(at: src, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: gitDir, withIntermediateDirectories: true)

        try Data("swift".utf8).write(to: src.appendingPathComponent("AppMain.swift"))
        try Data("swift2".utf8).write(to: src.appendingPathComponent("Helper.swift"))
        try Data("md".utf8).write(to: root.appendingPathComponent("README.md"))
        try Data("secret".utf8).write(to: root.appendingPathComponent(".env"))
        try Data("cfg".utf8).write(to: gitDir.appendingPathComponent("config"))

        // Case-insensitive substring
        let mainSnap = await SpotlightSearchSession.scanDisk(in: root, query: "appmain")
        #expect(!mainSnap.isSearching)
        #expect(!mainSnap.reachedLimit)
        #expect(mainSnap.items.map(\.name) == ["AppMain.swift"])
        #expect(mainSnap.items[0].relativeDirectory == "Sources")

        // Hidden file and file inside hidden folder
        let envSnap = await SpotlightSearchSession.scanDisk(in: root, query: ".env")
        #expect(envSnap.items.map(\.name) == [".env"])
        #expect(envSnap.items[0].isHidden)

        let gitCfgSnap = await SpotlightSearchSession.scanDisk(in: root, query: "config")
        #expect(gitCfgSnap.items.map(\.name) == ["config"])
        #expect(gitCfgSnap.items[0].relativeDirectory == ".git")

        // Wildcard matching
        let swiftSnap = await SpotlightSearchSession.scanDisk(in: root, query: "*.swift")
        #expect(Set(swiftSnap.items.map(\.name)) == Set(["AppMain.swift", "Helper.swift"]))

        // Limit enforcement
        let limitedSnap = await SpotlightSearchSession.scanDisk(in: root, query: "*.swift", maxResults: 1)
        #expect(limitedSnap.items.count == 1)
        #expect(limitedSnap.reachedLimit)

        // Empty query returns empty snapshot
        let emptySnap = await SpotlightSearchSession.scanDisk(in: root, query: "   ")
        #expect(emptySnap.items.isEmpty)
        #expect(!emptySnap.isSearching)
    }

    @Test("Spotlight predicate builder selects CONTAINS vs LIKE appropriately")
    func spotlightPredicateBuilder() {
        let plain = SpotlightSearchSession.buildSpotlightPredicate(for: "notes")
        #expect(plain.predicateFormat.contains("CONTAINS[cd]"))

        let wildcard = SpotlightSearchSession.buildSpotlightPredicate(for: "*.swift")
        #expect(wildcard.predicateFormat.contains("LIKE[cd]"))
    }

    @Test("Disk scan respects Task cancellation cleanly")
    func diskScanCancellation() async throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        for i in 0..<25 {
            try Data("x".utf8).write(to: root.appendingPathComponent("item_\(i).txt"))
        }

        let task = Task {
            await SpotlightSearchSession.scanDisk(in: root, query: "item")
        }
        task.cancel()
        let result = await task.value
        #expect(!result.isSearching)
    }

    @MainActor
    @Test("AppState revealSearchResult navigates, focuses item, and enables showHidden for hidden results")
    func revealSearchResult() async throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let sub = root.appendingPathComponent("Docs", isDirectory: true)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        let hiddenFile = sub.appendingPathComponent(".secret.md")
        try Data("hidden".utf8).write(to: hiddenFile)
        try Data("alpha".utf8).write(to: sub.appendingPathComponent("alpha.md"))

        let appState = AppState(
            leftInitialURL: root,
            rightInitialURL: root,
            watcherFactory: { nil },
            bookmarksStore: NullBookmarksStore(),
            autoLoad: false
        )
        appState.isSearchPalettePresented = true
        #expect(!appState.showHidden)

        let item = SearchResultItem(
            url: hiddenFile,
            name: ".secret.md",
            parentURL: sub,
            relativeDirectory: "Docs",
            isDirectory: false,
            isHidden: true,
            size: 6
        )

        appState.revealSearchResult(item)
        #expect(!appState.isSearchPalettePresented)
        #expect(appState.showHidden)
        #expect(appState.leftPane.activeTab.currentURL == sub)

        await appState.leftPane.activeTab.loadNow(selectingChildURL: hiddenFile)
        #expect(appState.leftPane.activeTab.currentEntry?.name == ".secret.md")
    }

    @MainActor
    @Test("TerminalLauncher resolves Terminal.app and AppState delegates errors to toast")
    func terminalLauncherIntegration() throws {
        #expect(TerminalLauncher.resolveTerminalApplicationURL() != nil)

        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let mock = MockTerminalLauncher()
        let appState = AppState(
            leftInitialURL: root,
            rightInitialURL: root,
            watcherFactory: { nil },
            bookmarksStore: NullBookmarksStore(),
            terminalLauncher: mock,
            autoLoad: false
        )

        appState.openTerminalInActivePane()
        #expect(mock.openedURLs == [root])

        mock.errorToThrow = TerminalLauncherError.terminalAppNotFound
        appState.openTerminalInActivePane()
        #expect(appState.toastMessage != nil)
    }

    @MainActor
    @Test("AppState.quickLookTargetURL returns nil for parent link and URL for regular entries")
    func quickLookTargetURLBehavior() async throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let sample = root.appendingPathComponent("sample.txt")
        try Data("preview".utf8).write(to: sample)

        let appState = AppState(
            leftInitialURL: root,
            rightInitialURL: root,
            watcherFactory: { nil },
            bookmarksStore: NullBookmarksStore(),
            autoLoad: false
        )
        await appState.leftPane.activeTab.loadNow()

        appState.leftPane.activeTab.cursorIndex = 0 // ".."
        #expect(appState.quickLookTargetURL() == nil)

        appState.leftPane.activeTab.cursorIndex = 1 // sample.txt
        #expect(appState.quickLookTargetURL() == sample)
    }
}
