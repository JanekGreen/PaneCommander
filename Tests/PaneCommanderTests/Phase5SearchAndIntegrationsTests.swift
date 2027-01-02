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

    // MARK: - Feed to Listbox (⌥F7)

    @MainActor
    @Test("Inline disk search finds nested and hidden files even when showHidden is false, supports wildcards, sorting, and marking")
    func inlineDiskSearchIncludesHiddenAndSupportsMarking() async throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let subA = root.appendingPathComponent("alpha", isDirectory: true)
        let hiddenDir = root.appendingPathComponent(".hidden", isDirectory: true)
        try FileManager.default.createDirectory(at: subA, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: hiddenDir, withIntermediateDirectories: true)

        let fileA = subA.appendingPathComponent("note_a.txt")
        let fileB = hiddenDir.appendingPathComponent("note_b.txt")
        let dotFile = root.appendingPathComponent(".secret_note")
        try Data("aaaa".utf8).write(to: fileA)
        try Data("bbbbbb".utf8).write(to: fileB)
        try Data("cc".utf8).write(to: dotFile)

        // Direct API check
        let direct = SpotlightSearchSession.scanDiskFileEntries(in: root, query: "*note*")
        #expect(!direct.isSearching)
        #expect(!direct.reachedLimit)
        #expect(Set(direct.entries.map(\.name)) == Set(["note_a.txt", "note_b.txt", ".secret_note"]))

        // TabState inline search with showHidden == false
        let appState = AppState(
            leftInitialURL: root,
            rightInitialURL: root,
            watcherFactory: { nil },
            bookmarksStore: NullBookmarksStore(),
            autoLoad: false
        )
        #expect(!appState.showHidden)

        appState.beginInlineSearchInActivePane()
        let tab = appState.leftPane.activeTab
        #expect(tab.isSearchBarVisible)
        #expect(appState.leftPane.isSearchFieldFocused)

        await tab.runInlineSearchNow(query: "*note*")
        #expect(tab.hasActiveSearchQuery)
        #expect(tab.isSearchResultsMode)
        #expect(tab.displayTitle == "⌕ *note*")
        #expect(tab.searchResultsState?.isSearching == false)
        // ".." at index 0 pointing to rootURL, cursor placed on first match at index 1
        #expect(tab.visibleEntries.first?.isParentLink == true)
        #expect(tab.visibleEntries.first?.url == root)
        #expect(tab.visibleEntries.count == 4)
        #expect(tab.cursorIndex == 1)

        // Sorting works in search results mode
        tab.setSort(FileSortDescriptor(column: .size, direction: .descending))
        #expect(tab.visibleEntries[1].name == "note_b.txt")

        // Marking hidden search results updates markedCount and markedTotalBytes even when showHidden == false
        tab.selectAllVisible()
        #expect(tab.markedCount == 3)
        #expect(tab.markedTotalBytes == 12)
    }

    @MainActor
    @Test("Option A navigation: ⌘Enter reveals item and enables showHidden, Enter on folder exits and enters, Esc/Backspace exit")
    func inlineSearchNavigationOptionA() async throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let hiddenDir = root.appendingPathComponent(".git", isDirectory: true)
        let normalDir = root.appendingPathComponent("docs", isDirectory: true)
        try FileManager.default.createDirectory(at: hiddenDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: normalDir, withIntermediateDirectories: true)

        let hiddenConfig = hiddenDir.appendingPathComponent("config")
        try Data("core".utf8).write(to: hiddenConfig)
        try Data("ok".utf8).write(to: normalDir.appendingPathComponent("guide.md"))

        let appState = AppState(
            leftInitialURL: root,
            rightInitialURL: root,
            watcherFactory: { nil },
            bookmarksStore: NullBookmarksStore(),
            autoLoad: false
        )
        let tab = appState.leftPane.activeTab

        // 1. ⌘Enter on file inside hidden directory auto-enables showHidden and reveals it
        appState.beginInlineSearchInActivePane()
        await tab.runInlineSearchNow(query: "config")
        #expect(tab.currentEntry?.url == hiddenConfig)
        #expect(!appState.showHidden)

        appState.revealCurrentSearchResultInFolder(in: .left)
        #expect(!tab.isSearchBarVisible)
        #expect(!tab.hasActiveSearchQuery)
        #expect(appState.showHidden)
        #expect(tab.currentURL == hiddenDir)
        await tab.loadNow(selectingChildURL: hiddenConfig)
        #expect(tab.currentEntry?.url == hiddenConfig)

        // 2. Enter on folder exits search mode and enters folder
        tab.currentURL = root
        appState.beginInlineSearchInActivePane()
        await tab.runInlineSearchNow(query: "docs")
        #expect(tab.currentEntry?.url == normalDir)
        appState.activateCurrentItem(in: .left)
        #expect(!tab.isSearchBarVisible)
        #expect(tab.currentURL == normalDir)

        // 3. Enter on ".." exits search mode back to rootURL
        tab.currentURL = root
        appState.beginInlineSearchInActivePane()
        await tab.runInlineSearchNow(query: "guide")
        tab.cursorIndex = 0 // ".."
        appState.activateCurrentItem(in: .left)
        #expect(!tab.isSearchBarVisible)
        #expect(tab.currentURL == root)

        // 4. Esc (cancelInlineSearch) and Backspace exit search mode cleanly
        appState.beginInlineSearchInActivePane()
        await tab.runInlineSearchNow(query: "guide")
        appState.cancelInlineSearch(in: .left)
        #expect(!tab.isSearchBarVisible)
        #expect(tab.currentURL == root)

        appState.beginInlineSearchInActivePane()
        await tab.runInlineSearchNow(query: "guide")
        #expect(tab.handleBackspace())
        #expect(!tab.isSearchBarVisible)
        #expect(tab.currentURL == root)
    }

    @MainActor
    @Test("Search mode guards archive search, new item, transfer destination, supports in-place rename and reload pruning")
    func inlineSearchGuardsAndMutations() async throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let sub = root.appendingPathComponent("sub", isDirectory: true)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        let f1 = sub.appendingPathComponent("first.txt")
        let f2 = sub.appendingPathComponent("second.txt")
        try Data("1".utf8).write(to: f1)
        try Data("2".utf8).write(to: f2)

        let appState = AppState(
            leftInitialURL: root,
            rightInitialURL: root,
            watcherFactory: { nil },
            bookmarksStore: NullBookmarksStore(),
            autoLoad: false
        )

        // Blocked inside archive
        appState.leftPane.activeTab.archiveLocation = ArchiveLocation(
            archiveURL: root.appendingPathComponent("a.zip"),
            innerPath: ""
        )
        appState.beginInlineSearchInActivePane()
        #expect(!appState.leftPane.activeTab.isSearchBarVisible)
        #expect(appState.toastMessage != nil)
        appState.leftPane.activeTab.archiveLocation = nil

        // Enter search mode on left pane
        let leftTab = appState.leftPane.activeTab
        appState.beginInlineSearchInActivePane()
        await leftTab.runInlineSearchNow(query: ".txt")
        #expect(leftTab.visibleEntries.count == 3) // .. + 2 files

        // New item blocked in search mode
        appState.requestNewItem(isFile: false)
        #expect(appState.newItemPrompt == nil)
        #expect(appState.toastMessage != nil)

        // Transfer into search results pane blocked
        appState.setActivePane(.right)
        await appState.rightPane.activeTab.loadNow()
        appState.rightPane.activeTab.cursorIndex = 1 // sub/
        appState.toastMessage = nil
        appState.requestTransfer(kind: .copy)
        #expect(appState.toastMessage == L10n.text("toast.dest_is_search_results"))

        // In-place inline rename stays in search results mode
        let renamedURL = sub.appendingPathComponent("first_renamed.txt")
        appState.setActivePane(.left)
        appState.commitInlineRename(in: .left, originalURL: f1, newName: "first_renamed.txt")
        #expect(leftTab.hasActiveSearchQuery)
        #expect(leftTab.visibleEntries.contains { $0.url == renamedURL })
        #expect(!leftTab.visibleEntries.contains { $0.url == f1 })

        // Reload prunes deleted entries without clearing search mode
        try FileManager.default.removeItem(at: f2)
        leftTab.reload(preservingFocus: true)
        #expect(leftTab.hasActiveSearchQuery)
        #expect(leftTab.visibleEntries.contains { $0.url == renamedURL })
        #expect(!leftTab.visibleEntries.contains { $0.url == f2 })

        // Move from subfolder search result to rootURL in opposite pane is allowed (doesn't trip same-directory guard)
        appState.setActivePane(.left)
        leftTab.cursorIndex = leftTab.visibleEntries.firstIndex { $0.url == renamedURL }!
        appState.toastMessage = nil
        appState.requestTransfer(kind: .move)
        #expect(appState.toastMessage != L10n.text("toast.same_directory"))
        try await Task.sleep(for: .milliseconds(150))
    }

    @Test("ArchiveService.packToZip packs entries from different subdirectories using common ancestor")
    func packToZipMultipleSubdirectories() async throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let dirA = root.appendingPathComponent("dirA", isDirectory: true)
        let dirB = root.appendingPathComponent("dirB", isDirectory: true)
        try FileManager.default.createDirectory(at: dirA, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dirB, withIntermediateDirectories: true)

        let fileA = dirA.appendingPathComponent("one.txt")
        let fileB = dirB.appendingPathComponent("two.txt")
        try Data("one".utf8).write(to: fileA)
        try Data("two".utf8).write(to: fileB)

        let zipURL = root.appendingPathComponent("multi.zip")
        try await ArchiveService.packToZip(sources: [fileA, fileB], destinationZipURL: zipURL)

        let entries = try ArchiveService.listAllEntries(in: zipURL)
        #expect(Set(entries.map(\.path)) == Set(["dirA/one.txt", "dirB/two.txt"]))
    }

    @MainActor
    @Test("feedSearchPaletteResultsToActivePane closes palette and displays results in active pane")
    func feedSearchPaletteResults() throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let file = root.appendingPathComponent("report.pdf")
        try Data("pdf".utf8).write(to: file)

        let appState = AppState(
            leftInitialURL: root,
            rightInitialURL: root,
            watcherFactory: { nil },
            bookmarksStore: NullBookmarksStore(),
            autoLoad: false
        )
        appState.isSearchPalettePresented = true

        let item = SearchResultItem(
            url: file,
            name: "report.pdf",
            parentURL: root,
            relativeDirectory: ".",
            isDirectory: false,
            isHidden: false,
            size: 3
        )
        appState.feedSearchPaletteResultsToActivePane(
            rootURL: root,
            query: "report",
            items: [item],
            reachedLimit: false
        )

        #expect(!appState.isSearchPalettePresented)
        let tab = appState.leftPane.activeTab
        #expect(tab.hasActiveSearchQuery)
        #expect(tab.displayTitle == "⌕ report")
        #expect(tab.visibleEntries.count == 2) // .. + report.pdf
        #expect(tab.cursorIndex == 1)
        #expect(tab.currentEntry?.url == file)
    }

    @MainActor
    @Test("relativeItemPath and sortByPath handle nested, root, hidden, and slash paths accurately")
    func relativeItemPathAndPathSorting() async throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let dirA = root.appendingPathComponent("alpha", isDirectory: true)
        let dirZ = root.appendingPathComponent("zeta", isDirectory: true)
        let hiddenDir = root.appendingPathComponent(".config", isDirectory: true)
        try FileManager.default.createDirectory(at: dirA, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dirZ, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: hiddenDir, withIntermediateDirectories: true)

        let rootFile = root.appendingPathComponent("item_root.txt")
        let alphaFile = dirA.appendingPathComponent("item_z.txt")
        let zetaFile = dirZ.appendingPathComponent("item_a.txt")
        let hiddenFile = hiddenDir.appendingPathComponent("item.conf")
        try Data("r".utf8).write(to: rootFile)
        try Data("a".utf8).write(to: alphaFile)
        try Data("z".utf8).write(to: zetaFile)
        try Data("h".utf8).write(to: hiddenFile)

        // relativeItemPath cases
        #expect(SpotlightSearchSession.relativeItemPath(of: rootFile, relativeTo: root) == "item_root.txt")
        #expect(SpotlightSearchSession.relativeItemPath(of: alphaFile, relativeTo: root) == "alpha/item_z.txt")
        #expect(SpotlightSearchSession.relativeItemPath(of: hiddenFile, relativeTo: root) == ".config/item.conf")
        #expect(
            SpotlightSearchSession.relativeItemPath(
                of: URL(fileURLWithPath: "/usr/bin/env"),
                relativeTo: URL(fileURLWithPath: "/")
            ) == "usr/bin/env"
        )

        // sortByPath ascending/descending with parent link and directory pinned first
        let parentLink = FileEntry.parentLink(to: root)
        let entries = [
            FileEntry.from(url: zetaFile),
            FileEntry.from(url: rootFile),
            FileEntry.from(url: dirA),
            FileEntry.from(url: alphaFile),
            parentLink
        ]
        let asc = FileSortDescriptor.sortByPath(entries, relativeTo: root, direction: .ascending)
        #expect(asc.map(\.name) == ["..", "alpha", "item_z.txt", "item_root.txt", "item_a.txt"])

        let desc = FileSortDescriptor.sortByPath(entries, relativeTo: root, direction: .descending)
        #expect(desc.map(\.name) == ["..", "alpha", "item_a.txt", "item_root.txt", "item_z.txt"])

        // TabState.runInlineSearchNow sorts by relative path when sortDescriptor.column == .name
        let appState = AppState(
            leftInitialURL: root,
            rightInitialURL: root,
            watcherFactory: { nil },
            bookmarksStore: NullBookmarksStore(),
            autoLoad: false
        )
        let tab = appState.leftPane.activeTab
        appState.beginInlineSearchInActivePane()
        await tab.runInlineSearchNow(query: "item")
        let ascPaths = tab.visibleEntries.dropFirst().map {
            SpotlightSearchSession.relativeItemPath(of: $0.url, relativeTo: root)
        }
        #expect(ascPaths == [".config/item.conf", "alpha/item_z.txt", "item_root.txt", "zeta/item_a.txt"])

        tab.toggleSort(column: .name)
        let descPaths = tab.visibleEntries.dropFirst().map {
            SpotlightSearchSession.relativeItemPath(of: $0.url, relativeTo: root)
        }
        #expect(descPaths == ["zeta/item_a.txt", "item_root.txt", "alpha/item_z.txt", ".config/item.conf"])
    }

    @MainActor
    @Test("Inline search immediately clears stale results on query change and skips redundant restarts on Enter")
    func inlineSearchClearsStaleResultsOnQueryChange() async throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        try Data("a".utf8).write(to: root.appendingPathComponent("apple.txt"))
        try Data("p".utf8).write(to: root.appendingPathComponent("piomi_website.txt"))

        let appState = AppState(
            leftInitialURL: root,
            rightInitialURL: root,
            watcherFactory: { nil },
            bookmarksStore: NullBookmarksStore(),
            autoLoad: false
        )
        let tab = appState.leftPane.activeTab
        await tab.loadNow()

        // Run broad prefix query
        appState.beginInlineSearchInActivePane()
        await tab.runInlineSearchNow(query: "p")
        #expect(tab.totalItemCount == 2)

        // Updating query immediately clears stale entries before debounce fires
        tab.updateInlineSearchQuery("piomi_website", immediate: false)
        #expect(tab.totalItemCount == 0)
        #expect(tab.visibleEntries.count == 1)
        #expect(tab.visibleEntries[0].isParentLink)
        #expect(tab.searchResultsState?.isSearching == true)

        // Run full query
        await tab.runInlineSearchNow(query: "piomi_website")
        #expect(tab.totalItemCount == 1)
        #expect(tab.visibleEntries[1].name == "piomi_website.txt")
        #expect(tab.searchResultsState?.isSearching == false)

        // Pressing Enter on the already-completed query keeps results intact without restarting
        tab.updateInlineSearchQuery("piomi_website", immediate: true)
        #expect(tab.totalItemCount == 1)
        #expect(tab.visibleEntries[1].name == "piomi_website.txt")
        #expect(tab.searchResultsState?.isSearching == false)
    }

    @MainActor
    @Test("KeyboardShortcutCatalog has unique localized entries and AppState toggles F1 shortcuts sheet cleanly")
    func keyboardShortcutsCatalogAndToggle() {
        let sections = KeyboardShortcutCatalog.sections
        #expect(sections.count == 4)

        let allItems = sections.flatMap(\.items)
        let ids = allItems.map(\.id)
        #expect(Set(ids).count == ids.count)
        #expect(allItems.count == KeyboardShortcutCatalog.totalShortcutCount)
        #expect(allItems.allSatisfy { !$0.keys.isEmpty && !$0.description.isEmpty && $0.description != $0.descriptionKey })

        let allKeys = Set(allItems.map(\.keys))
        for expected in ["F1", "⌥F7", "⌘F", "⌘D", "⌘A", "⌘=", "F5", "⌥F5", "⌥F9"] {
            #expect(allKeys.contains(expected))
        }

        // Filtering by key and by description
        let byKey = KeyboardShortcutCatalog.filteredSections(matching: "⌥F7").flatMap(\.items)
        #expect(byKey.contains { $0.keys == "⌥F7" })
        let byEmpty = KeyboardShortcutCatalog.filteredSections(matching: "   ")
        #expect(byEmpty.count == sections.count)
        let byNone = KeyboardShortcutCatalog.filteredSections(matching: "nonexistent_xyz_123")
        #expect(byNone.isEmpty)

        // AppState toggle closes other popovers and updates isAnyModalOpen
        let appState = AppState(
            leftInitialURL: FileManager.default.homeDirectoryForCurrentUser,
            rightInitialURL: FileManager.default.homeDirectoryForCurrentUser,
            watcherFactory: { nil },
            bookmarksStore: NullBookmarksStore(),
            autoLoad: false
        )
        appState.isBookmarksPopoverPresented = true
        appState.isSearchPalettePresented = true
        #expect(!appState.isShortcutsSheetPresented)

        appState.toggleShortcutsSheet()
        #expect(appState.isShortcutsSheetPresented)
        #expect(appState.isAnyModalOpen)
        #expect(!appState.isBookmarksPopoverPresented)
        #expect(!appState.isSearchPalettePresented)

        appState.toggleShortcutsSheet()
        #expect(!appState.isShortcutsSheetPresented)
        #expect(!appState.isAnyModalOpen)
    }

    @MainActor
    @Test("Inline search via debounce and immediate paths completes without self-cancellation and matches NFC/NFD")
    func inlineSearchViaDebounceAndImmediateCompletesWithoutSelfCancellation() async throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let wataha = root.appendingPathComponent("wataha_s01.mkv")
        let nfdName = "zażółć.txt".decomposedStringWithCanonicalMapping
        let unicodeFile = root.appendingPathComponent(nfdName)
        try Data("video".utf8).write(to: wataha)
        try Data("pl".utf8).write(to: unicodeFile)

        let appState = AppState(
            leftInitialURL: root,
            rightInitialURL: root,
            watcherFactory: { nil },
            bookmarksStore: NullBookmarksStore(),
            autoLoad: false
        )
        let tab = appState.leftPane.activeTab
        await tab.loadNow()

        // 1. Debounced path (same as typing into InlineSearchTextField)
        appState.beginInlineSearchInActivePane()
        tab.updateInlineSearchQuery("wataha", immediate: false)
        var finished = false
        for _ in 0..<60 {
            if tab.searchResultsState?.isSearching == false {
                finished = true
                break
            }
            try await Task.sleep(for: .milliseconds(25))
        }
        #expect(finished)
        #expect(tab.totalItemCount == 1)
        #expect(tab.visibleEntries[1].name == "wataha_s01.mkv")

        // 2. Immediate path with NFC query matching NFD filename on disk
        tab.updateInlineSearchQuery("zażółć", immediate: true)
        finished = false
        for _ in 0..<60 {
            if tab.searchResultsState?.isSearching == false {
                finished = true
                break
            }
            try await Task.sleep(for: .milliseconds(25))
        }
        #expect(finished)
        #expect(tab.totalItemCount == 1)
        #expect(tab.visibleEntries[1].name.precomposedStringWithCanonicalMapping == "zażółć.txt")
    }
}
