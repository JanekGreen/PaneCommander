import AppKit
import Foundation
import Observation

enum PaneSide: String, Sendable, CaseIterable {
    case left
    case right

    var opposite: PaneSide {
        switch self {
        case .left: return .right
        case .right: return .left
        }
    }
}

struct SearchResultsState: Equatable, Sendable {
    let rootURL: URL
    var query: String
    var isSearching: Bool
    var reachedLimit: Bool
    var maxResults: Int
}

@MainActor
@Observable
final class TabState: Identifiable {
    let id: UUID
    var currentURL: URL
    var rawEntries: [FileEntry] = []
    var visibleEntries: [FileEntry] = []
    var visibleEntriesVersion: UInt64 = 0
    private(set) var unfilteredItemCount: Int = 0
    private(set) var totalItemCount: Int = 0
    private(set) var markedCount: Int = 0
    private(set) var markedTotalBytes: Int64 = 0
    var volumeAvailableBytes: Int64?
    var errorMessage: String?
    var isLoading: Bool = false
    var sortDescriptor: FileSortDescriptor
    var cursorIndex: Int = 0
    var markedURLs: Set<URL> = []
    var quickFilter: String = ""
    var archiveLocation: ArchiveLocation?
    var searchResultsState: SearchResultsState?
    var searchBarFocusToken: UInt64 = 0

    var isInsideArchive: Bool {
        archiveLocation != nil
    }

    var isSearchBarVisible: Bool {
        searchResultsState != nil
    }

    var hasActiveSearchQuery: Bool {
        guard let q = searchResultsState?.query.trimmingCharacters(in: .whitespacesAndNewlines) else {
            return false
        }
        return !q.isEmpty
    }

    var isSearchResultsMode: Bool {
        hasActiveSearchQuery
    }

    @ObservationIgnored
    var onNavigate: (@MainActor (URL) -> Void)?
    @ObservationIgnored
    private let fileSystem: any FileSystemProviding
    @ObservationIgnored
    private var showHiddenProvider: @MainActor () -> Bool
    @ObservationIgnored
    private let watcher: (any DirectoryWatching)?
    @ObservationIgnored
    private var loadTask: Task<Void, Never>?
    @ObservationIgnored
    private var watcherReloadTask: Task<Void, Never>?
    @ObservationIgnored
    private var loadGeneration: UInt64 = 0
    @ObservationIgnored
    private var inlineSearchScanTask: Task<InlineDiskSearchSnapshot, Never>?
    @ObservationIgnored
    private var inlineSearchRunnerTask: Task<Void, Never>?
    @ObservationIgnored
    private var inlineSearchDebounceTask: Task<Void, Never>?
    @ObservationIgnored
    private var inlineSearchGeneration: UInt64 = 0
    @ObservationIgnored
    private var lastLaunchedSearchQuery: String?
    @ObservationIgnored
    private var savedPreSearchEntries: [FileEntry]?

    init(
        id: UUID = UUID(),
        initialURL: URL,
        sortDescriptor: FileSortDescriptor = .default,
        fileSystem: any FileSystemProviding = FileSystemService(),
        watcher: (any DirectoryWatching)? = DirectoryWatcher(),
        showHiddenProvider: @escaping @MainActor () -> Bool = { false }
    ) {
        self.id = id
        self.currentURL = initialURL.standardizedFileURL
        self.sortDescriptor = sortDescriptor
        self.fileSystem = fileSystem
        self.watcher = watcher
        self.showHiddenProvider = showHiddenProvider
        self.visibleEntries = Self.buildInitialEntries(for: initialURL.standardizedFileURL)
    }

    func setShowHiddenProvider(_ provider: @escaping @MainActor () -> Bool) {
        self.showHiddenProvider = provider
    }

    var displayTitle: String {
        if let search = searchResultsState {
            let trimmed = search.query.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return "⌕ \(trimmed)"
            }
        }
        if let archiveLocation {
            return archiveLocation.displayTitle
        }
        let standardized = currentURL.standardizedFileURL.path
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        if standardized == home {
            return "~"
        }
        if standardized == "/" {
            return "/"
        }
        return currentURL.lastPathComponent
    }

    func clearMarks() {
        markedURLs.removeAll()
        markedCount = 0
        markedTotalBytes = 0
    }

    func recomputeMarkMetrics() {
        guard !markedURLs.isEmpty else {
            markedCount = 0
            markedTotalBytes = 0
            return
        }
        let includeHidden = hasActiveSearchQuery || showHiddenProvider()
        var count = 0
        var total: Int64 = 0
        for entry in rawEntries where includeHidden || !entry.isHidden {
            if markedURLs.contains(entry.url) {
                count += 1
                total += entry.size ?? 0
            }
        }
        markedCount = count
        markedTotalBytes = total
    }

    var currentEntry: FileEntry? {
        guard cursorIndex >= 0, cursorIndex < visibleEntries.count else {
            return nil
        }
        return visibleEntries[cursorIndex]
    }

    func startWatching() {
        watcher?.watch(url: currentURL) { [weak self] in
            self?.reloadFromWatcher()
        }
    }

    func stopWatching() {
        loadTask?.cancel()
        loadTask = nil
        watcherReloadTask?.cancel()
        watcherReloadTask = nil
        cancelInlineSearchTasks()
        lastLaunchedSearchQuery = nil
        searchResultsState = nil
        savedPreSearchEntries = nil
        watcher?.stop()
    }

    func navigate(to url: URL, selectingChildURL: URL? = nil) {
        let targetURL = url.standardizedFileURL
        let wasInsideArchive = archiveLocation != nil
        let wasInSearchMode = searchResultsState != nil
        archiveLocation = nil
        cancelInlineSearchTasks()
        lastLaunchedSearchQuery = nil
        searchResultsState = nil
        savedPreSearchEntries = nil
        let changedDirectory = targetURL != currentURL || wasInsideArchive || wasInSearchMode
        if changedDirectory {
            clearMarks()
            quickFilter = ""
        }
        currentURL = targetURL
        loadTask?.cancel()
        watcherReloadTask?.cancel()
        loadGeneration &+= 1
        let generation = loadGeneration
        isLoading = true
        startWatching()

        if changedDirectory {
            onNavigate?(targetURL)
        }

        loadTask = Task { [weak self] in
            await self?.performLoad(
                url: targetURL,
                generation: generation,
                selectingChildURL: selectingChildURL
            )
        }
    }

    func enterArchive(at archiveURL: URL, innerPath: String = "", selectingEntryName: String? = nil) {
        let targetLocation = ArchiveLocation(archiveURL: archiveURL, innerPath: innerPath)
        cancelInlineSearchTasks()
        lastLaunchedSearchQuery = nil
        searchResultsState = nil
        savedPreSearchEntries = nil
        archiveLocation = targetLocation
        currentURL = targetLocation.archiveURL.deletingLastPathComponent().standardizedFileURL
        clearMarks()
        quickFilter = ""
        errorMessage = nil

        loadTask?.cancel()
        watcherReloadTask?.cancel()
        watcher?.stop()
        loadGeneration &+= 1
        let generation = loadGeneration
        isLoading = true

        loadTask = Task { [weak self] in
            await self?.performArchiveLoad(
                location: targetLocation,
                generation: generation,
                selectingEntryName: selectingEntryName
            )
        }
    }

    func loadArchiveNow(at archiveURL: URL, innerPath: String = "", selectingEntryName: String? = nil) async {
        let targetLocation = ArchiveLocation(archiveURL: archiveURL, innerPath: innerPath)
        cancelInlineSearchTasks()
        lastLaunchedSearchQuery = nil
        searchResultsState = nil
        savedPreSearchEntries = nil
        archiveLocation = targetLocation
        currentURL = targetLocation.archiveURL.deletingLastPathComponent().standardizedFileURL
        clearMarks()
        quickFilter = ""
        errorMessage = nil

        loadTask?.cancel()
        watcherReloadTask?.cancel()
        watcher?.stop()
        loadGeneration &+= 1
        let generation = loadGeneration
        isLoading = true

        await performArchiveLoad(
            location: targetLocation,
            generation: generation,
            selectingEntryName: selectingEntryName
        )
    }

    private func performArchiveLoad(
        location: ArchiveLocation,
        generation: UInt64,
        selectingEntryName: String?
    ) async {
        do {
            let entries = try await Task.detached(priority: .userInitiated) {
                try ArchiveService.listDirectory(in: location.archiveURL, innerPath: location.innerPath)
            }.value
            guard !Task.isCancelled, generation == loadGeneration else { return }
            rawEntries = entries
            errorMessage = nil
            isLoading = false
            let focusURL = selectingEntryName.map { name in
                location.archiveURL
                    .appendingPathComponent(location.appending(name).innerPath)
                    .standardizedFileURL
            }
            recomputeVisibleEntries(preferredFocusURL: focusURL, preservingCurrentFocus: false)
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled, generation == loadGeneration else { return }
            rawEntries = []
            errorMessage = error.localizedDescription
            isLoading = false
            recomputeVisibleEntries(preferredFocusURL: nil, preservingCurrentFocus: false)
        }
    }

    func reload(preservingFocus: Bool = true) {
        if hasActiveSearchQuery {
            let fm = FileManager.default
            rawEntries = rawEntries.filter { fm.fileExists(atPath: $0.url.path) }
            let remaining = Set(rawEntries.map { $0.url.standardizedFileURL })
            markedURLs.formIntersection(remaining)
            recomputeVisibleEntries(preservingCurrentFocus: preservingFocus)
            return
        }

        if let archiveLocation {
            let focusName = preservingFocus ? currentEntry?.name : nil
            loadTask?.cancel()
            watcherReloadTask?.cancel()
            loadGeneration &+= 1
            let generation = loadGeneration
            isLoading = true
            loadTask = Task { [weak self] in
                await self?.performArchiveLoad(
                    location: archiveLocation,
                    generation: generation,
                    selectingEntryName: focusName == ".." ? nil : focusName
                )
            }
            return
        }

        let focusURL = preservingFocus ? currentEntry?.url.standardizedFileURL : nil
        loadTask?.cancel()
        watcherReloadTask?.cancel()
        loadGeneration &+= 1
        let generation = loadGeneration
        let targetURL = currentURL
        isLoading = true
        startWatching()

        loadTask = Task { [weak self] in
            await self?.performLoad(
                url: targetURL,
                generation: generation,
                selectingChildURL: focusURL
            )
        }
    }

    func loadNow(selectingChildURL: URL? = nil) async {
        loadTask?.cancel()
        watcherReloadTask?.cancel()
        loadGeneration &+= 1
        let generation = loadGeneration
        isLoading = true
        startWatching()
        await performLoad(
            url: currentURL,
            generation: generation,
            selectingChildURL: selectingChildURL
        )
    }

    private func reloadFromWatcher() {
        guard !isLoading, !isInsideArchive, !hasActiveSearchQuery else { return }
        watcherReloadTask?.cancel()
        let generation = loadGeneration
        let targetURL = currentURL

        watcherReloadTask = Task { [weak self] in
            guard let self else { return }
            do {
                let listing = try await self.fileSystem.readDirectory(at: targetURL)
                guard !Task.isCancelled, generation == self.loadGeneration, self.currentURL == targetURL else {
                    return
                }
                if listing.entries == self.rawEntries
                    && listing.volumeAvailableBytes == self.volumeAvailableBytes
                    && self.errorMessage == nil {
                    return
                }
                self.rawEntries = listing.entries
                self.volumeAvailableBytes = listing.volumeAvailableBytes
                self.errorMessage = nil
                let existingURLs = Set(listing.entries.map { $0.url.standardizedFileURL })
                self.markedURLs.formIntersection(existingURLs)
                self.recomputeVisibleEntries(preservingCurrentFocus: true)
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, generation == self.loadGeneration, self.currentURL == targetURL else {
                    return
                }
                self.rawEntries = []
                self.errorMessage = error.localizedDescription
                self.clearMarks()
                self.recomputeVisibleEntries(preservingCurrentFocus: false)
            }
        }
    }

    private func performLoad(
        url targetURL: URL,
        generation: UInt64,
        selectingChildURL: URL?
    ) async {
        do {
            let listing = try await fileSystem.readDirectory(at: targetURL)
            guard !Task.isCancelled, generation == loadGeneration else { return }
            rawEntries = listing.entries
            volumeAvailableBytes = listing.volumeAvailableBytes
            errorMessage = nil
            let existingURLs = Set(listing.entries.map { $0.url.standardizedFileURL })
            markedURLs.formIntersection(existingURLs)
            isLoading = false
            recomputeVisibleEntries(
                preferredFocusURL: selectingChildURL?.standardizedFileURL,
                preservingCurrentFocus: false
            )
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled, generation == loadGeneration else { return }
            rawEntries = []
            errorMessage = error.localizedDescription
            clearMarks()
            isLoading = false
            recomputeVisibleEntries(preferredFocusURL: nil, preservingCurrentFocus: false)
        }
    }

    func recomputeVisibleEntries(
        preferredFocusURL: URL? = nil,
        preservingCurrentFocus: Bool = false,
        preferFirstMatchWhenFiltering: Bool = false
    ) {
        let previousEntry = preservingCurrentFocus ? currentEntry : nil
        let previousFocusURL: URL? = (previousEntry?.isParentLink == false)
            ? previousEntry?.url.standardizedFileURL
            : nil
        let targetFocusURL = preferredFocusURL?.standardizedFileURL ?? previousFocusURL

        let inSearchMode = hasActiveSearchQuery
        let includeHidden = inSearchMode || showHiddenProvider()
        let trimmedFilter = inSearchMode ? "" : quickFilter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        var unfilteredCount = 0
        var filtered: [FileEntry] = []
        filtered.reserveCapacity(rawEntries.count)
        for entry in rawEntries {
            guard includeHidden || !entry.isHidden else { continue }
            unfilteredCount += 1
            if trimmedFilter.isEmpty || entry.name.lowercased().contains(trimmedFilter) {
                filtered.append(entry)
            }
        }

        let sorted: [FileEntry]
        if inSearchMode, sortDescriptor.column == .name, let searchRoot = searchResultsState?.rootURL {
            sorted = FileSortDescriptor.sortByPath(filtered, relativeTo: searchRoot, direction: sortDescriptor.direction)
        } else {
            sorted = FileSortDescriptor.sort(filtered, by: sortDescriptor)
        }

        var result: [FileEntry] = []
        if inSearchMode, let searchRoot = searchResultsState?.rootURL {
            result.reserveCapacity(sorted.count + 1)
            result.append(FileEntry.parentLink(to: searchRoot))
        } else if let archiveLocation {
            let parentTarget = archiveLocation.parentLocation.map { loc in
                loc.innerPath.isEmpty ? loc.archiveURL : loc.archiveURL.appendingPathComponent(loc.innerPath)
            } ?? archiveLocation.archiveURL.deletingLastPathComponent()
            result.reserveCapacity(sorted.count + 1)
            result.append(FileEntry.parentLink(to: parentTarget))
        } else if let parentURL = FileSystemService.parentURL(of: currentURL) {
            result.reserveCapacity(sorted.count + 1)
            result.append(FileEntry.parentLink(to: parentURL))
        }
        result.append(contentsOf: sorted)
        visibleEntries = result
        visibleEntriesVersion &+= 1
        unfilteredItemCount = unfilteredCount
        totalItemCount = sorted.count
        recomputeMarkMetrics()

        if result.isEmpty {
            cursorIndex = 0
        } else if !trimmedFilter.isEmpty && preferFirstMatchWhenFiltering {
            if let targetFocusURL,
               let matchedIndex = result.firstIndex(where: { !$0.isParentLink && $0.url.standardizedFileURL == targetFocusURL }) {
                cursorIndex = matchedIndex
            } else if let firstMatch = result.firstIndex(where: { !$0.isParentLink }) {
                cursorIndex = firstMatch
            } else {
                cursorIndex = 0
            }
        } else if let targetFocusURL,
                  let matchedIndex = result.firstIndex(where: { !$0.isParentLink && $0.url.standardizedFileURL == targetFocusURL }) {
            cursorIndex = matchedIndex
        } else {
            cursorIndex = max(0, min(cursorIndex, result.count - 1))
            if preferredFocusURL == nil && !preservingCurrentFocus {
                cursorIndex = (inSearchMode && result.count > 1) ? 1 : 0
            }
        }
    }

    // MARK: - Quick Filter

    func appendQuickFilter(_ text: String) {
        guard !text.isEmpty else { return }
        quickFilter.append(text)
        recomputeVisibleEntries(preservingCurrentFocus: true, preferFirstMatchWhenFiltering: true)
    }

    func backspaceQuickFilter() {
        guard !quickFilter.isEmpty else { return }
        quickFilter.removeLast()
        recomputeVisibleEntries(
            preservingCurrentFocus: true,
            preferFirstMatchWhenFiltering: !quickFilter.isEmpty
        )
    }

    func clearQuickFilter() {
        guard !quickFilter.isEmpty else { return }
        quickFilter = ""
        recomputeVisibleEntries(preservingCurrentFocus: true)
    }

    @discardableResult
    func handleBackspace() -> Bool {
        if !quickFilter.isEmpty {
            backspaceQuickFilter()
            return true
        }
        return navigateToParent()
    }

    // MARK: - Sorting & Marking

    func toggleSort(column: SortColumn) {
        sortDescriptor = sortDescriptor.togglingOrSelecting(column)
        recomputeVisibleEntries(preservingCurrentFocus: true)
    }

    func setSort(_ descriptor: FileSortDescriptor) {
        guard sortDescriptor != descriptor else { return }
        sortDescriptor = descriptor
        recomputeVisibleEntries(preservingCurrentFocus: true)
    }

    func selectAllVisible() {
        for entry in visibleEntries where !entry.isParentLink {
            markedURLs.insert(entry.url)
        }
        recomputeMarkMetrics()
    }

    func toggleMarkAtCursorAndAdvance() {
        guard cursorIndex >= 0, cursorIndex < visibleEntries.count else { return }
        let entry = visibleEntries[cursorIndex]
        if !entry.isParentLink {
            let standardized = entry.url.standardizedFileURL
            let deltaBytes = entry.size ?? 0
            if markedURLs.contains(standardized) {
                markedURLs.remove(standardized)
                markedCount = max(0, markedCount - 1)
                markedTotalBytes = max(0, markedTotalBytes - deltaBytes)
            } else {
                markedURLs.insert(standardized)
                markedCount += 1
                markedTotalBytes += deltaBytes
            }
        }
        if cursorIndex + 1 < visibleEntries.count {
            cursorIndex += 1
        }
    }

    // MARK: - Inline Search (Feed to Listbox)

    private func cancelInlineSearchTasks() {
        inlineSearchDebounceTask?.cancel()
        inlineSearchDebounceTask = nil
        inlineSearchRunnerTask?.cancel()
        inlineSearchRunnerTask = nil
        inlineSearchScanTask?.cancel()
        inlineSearchScanTask = nil
        inlineSearchGeneration &+= 1
    }

    func beginInlineSearch() {
        guard !isInsideArchive else { return }
        quickFilter = ""
        if searchResultsState == nil {
            searchResultsState = SearchResultsState(
                rootURL: currentURL.standardizedFileURL,
                query: "",
                isSearching: false,
                reachedLimit: false,
                maxResults: SpotlightSearchSession.defaultInlineMaxResults
            )
        }
        searchBarFocusToken &+= 1
    }

    func updateInlineSearchQuery(_ rawQuery: String, immediate: Bool = false) {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)

        if !immediate && searchResultsState?.query == rawQuery {
            return
        }
        if immediate && !trimmed.isEmpty && lastLaunchedSearchQuery == trimmed && inlineSearchDebounceTask == nil {
            return
        }

        if searchResultsState == nil {
            searchResultsState = SearchResultsState(
                rootURL: currentURL.standardizedFileURL,
                query: rawQuery,
                isSearching: false,
                reachedLimit: false,
                maxResults: SpotlightSearchSession.defaultInlineMaxResults
            )
        } else {
            searchResultsState?.query = rawQuery
        }

        cancelInlineSearchTasks()

        guard !trimmed.isEmpty else {
            lastLaunchedSearchQuery = nil
            searchResultsState?.isSearching = false
            searchResultsState?.reachedLimit = false
            clearMarks()
            if let saved = savedPreSearchEntries {
                rawEntries = saved
                savedPreSearchEntries = nil
            }
            recomputeVisibleEntries(preservingCurrentFocus: false)
            return
        }

        if savedPreSearchEntries == nil {
            savedPreSearchEntries = rawEntries
        }
        lastLaunchedSearchQuery = nil
        rawEntries = []
        clearMarks()
        searchResultsState?.isSearching = true
        searchResultsState?.reachedLimit = false
        recomputeVisibleEntries(preservingCurrentFocus: false)

        if immediate {
            inlineSearchRunnerTask = Task { @MainActor [weak self] in
                guard !Task.isCancelled, let self else { return }
                self.inlineSearchRunnerTask = nil
                await self.runInlineSearchNow(query: trimmed)
            }
        } else {
            inlineSearchDebounceTask = Task { @MainActor [weak self] in
                do {
                    try await Task.sleep(for: .milliseconds(220))
                } catch {
                    return
                }
                guard !Task.isCancelled, let self else { return }
                self.inlineSearchDebounceTask = nil
                await self.runInlineSearchNow(query: trimmed)
            }
        }
    }

    func runInlineSearchNow(query rawQuery: String) async {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if searchResultsState == nil {
            searchResultsState = SearchResultsState(
                rootURL: currentURL.standardizedFileURL,
                query: rawQuery,
                isSearching: true,
                reachedLimit: false,
                maxResults: SpotlightSearchSession.defaultInlineMaxResults
            )
        }
        if savedPreSearchEntries == nil {
            savedPreSearchEntries = rawEntries
        }

        cancelInlineSearchTasks()
        let gen = inlineSearchGeneration

        lastLaunchedSearchQuery = trimmed
        searchResultsState?.query = rawQuery
        searchResultsState?.isSearching = true
        searchResultsState?.reachedLimit = false
        watcher?.stop()
        clearMarks()
        rawEntries = []
        recomputeVisibleEntries(preservingCurrentFocus: false)

        let rootURL = searchResultsState!.rootURL
        let maxResults = searchResultsState!.maxResults

        let onBatch: @Sendable ([FileEntry]) -> Void = { [weak self] partialEntries in
            guard let self else { return }
            Task { @MainActor in
                guard self.inlineSearchGeneration == gen else { return }
                self.rawEntries = partialEntries
                self.recomputeVisibleEntries(preservingCurrentFocus: self.cursorIndex > 0)
            }
        }

        let scanTask = Task.detached(priority: .userInitiated) {
            SpotlightSearchSession.scanDiskFileEntries(
                in: rootURL,
                query: trimmed,
                maxResults: maxResults,
                onBatch: onBatch
            )
        }
        inlineSearchScanTask = scanTask

        let snapshot = await scanTask.value
        guard !Task.isCancelled, inlineSearchGeneration == gen else { return }
        inlineSearchScanTask = nil
        rawEntries = snapshot.entries
        searchResultsState?.isSearching = false
        searchResultsState?.reachedLimit = snapshot.reachedLimit
        recomputeVisibleEntries(preservingCurrentFocus: cursorIndex > 0)
    }

    func refreshInlineSearch() {
        guard let query = searchResultsState?.query.trimmingCharacters(in: .whitespacesAndNewlines),
              !query.isEmpty else {
            reload(preservingFocus: true)
            return
        }
        lastLaunchedSearchQuery = nil
        updateInlineSearchQuery(query, immediate: true)
    }

    func applyExternalSearchResults(
        rootURL: URL,
        query: String,
        entries: [FileEntry],
        reachedLimit: Bool
    ) {
        cancelInlineSearchTasks()
        watcher?.stop()

        if savedPreSearchEntries == nil && !hasActiveSearchQuery {
            savedPreSearchEntries = rawEntries
        }
        let standardizedRoot = rootURL.standardizedFileURL
        archiveLocation = nil
        quickFilter = ""
        clearMarks()
        errorMessage = nil
        isLoading = false
        currentURL = standardizedRoot
        lastLaunchedSearchQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        searchResultsState = SearchResultsState(
            rootURL: standardizedRoot,
            query: query,
            isSearching: false,
            reachedLimit: reachedLimit,
            maxResults: max(entries.count, SpotlightSearchSession.defaultMaxResults)
        )
        rawEntries = entries
        recomputeVisibleEntries(preservingCurrentFocus: false)
    }

    func exitSearchResults(selectingChildURL: URL? = nil, autoLoad: Bool = true) {
        guard let rootURL = searchResultsState?.rootURL else { return }
        cancelInlineSearchTasks()
        lastLaunchedSearchQuery = nil
        searchResultsState = nil
        clearMarks()
        quickFilter = ""

        if autoLoad {
            savedPreSearchEntries = nil
            navigate(to: rootURL, selectingChildURL: selectingChildURL)
        } else {
            rawEntries = savedPreSearchEntries ?? []
            savedPreSearchEntries = nil
            currentURL = rootURL
            recomputeVisibleEntries(preferredFocusURL: selectingChildURL, preservingCurrentFocus: false)
        }
    }

    func clearSearchStateOnly() {
        cancelInlineSearchTasks()
        lastLaunchedSearchQuery = nil
        searchResultsState = nil
        savedPreSearchEntries = nil
        clearMarks()
        quickFilter = ""
    }

    @discardableResult
    func navigateToParent() -> Bool {
        if searchResultsState != nil {
            exitSearchResults(autoLoad: true)
            return true
        }
        if let archiveLocation {
            if let parentLoc = archiveLocation.parentLocation {
                enterArchive(
                    at: parentLoc.archiveURL,
                    innerPath: parentLoc.innerPath,
                    selectingEntryName: archiveLocation.innerComponents.last
                )
            } else {
                navigate(
                    to: archiveLocation.archiveURL.deletingLastPathComponent(),
                    selectingChildURL: archiveLocation.archiveURL
                )
            }
            return true
        }
        guard let parentURL = FileSystemService.parentURL(of: currentURL) else {
            return false
        }
        let previousChildURL = currentURL
        navigate(to: parentURL, selectingChildURL: previousChildURL)
        return true
    }

    func navigateToParentNow() async -> Bool {
        if let rootURL = searchResultsState?.rootURL {
            clearSearchStateOnly()
            currentURL = rootURL
            await loadNow()
            return true
        }
        if let archiveLocation {
            if let parentLoc = archiveLocation.parentLocation {
                await loadArchiveNow(
                    at: parentLoc.archiveURL,
                    innerPath: parentLoc.innerPath,
                    selectingEntryName: archiveLocation.innerComponents.last
                )
            } else {
                let archiveURL = archiveLocation.archiveURL
                let parentDir = archiveURL.deletingLastPathComponent().standardizedFileURL
                self.archiveLocation = nil
                clearMarks()
                quickFilter = ""
                currentURL = parentDir
                onNavigate?(parentDir)
                await loadNow(selectingChildURL: archiveURL)
            }
            return true
        }
        guard let parentURL = FileSystemService.parentURL(of: currentURL) else {
            return false
        }
        let previousChildURL = currentURL
        clearMarks()
        quickFilter = ""
        currentURL = parentURL
        onNavigate?(parentURL)
        await loadNow(selectingChildURL: previousChildURL)
        return true
    }

    private static func buildInitialEntries(for url: URL) -> [FileEntry] {
        if let parentURL = FileSystemService.parentURL(of: url) {
            return [FileEntry.parentLink(to: parentURL)]
        }
        return []
    }
}

@MainActor
@Observable
final class PaneState {
    let side: PaneSide
    var tabs: [TabState]
    var activeTabIndex: Int = 0
    var isEditingPath: Bool = false
    var pathDraft: String = ""
    var pathValidationError: String?
    var renamingURL: URL?
    var isSearchFieldFocused: Bool = false
    var focusRequestID: UInt64 = 0

    init(side: PaneSide, initialTab: TabState) {
        self.side = side
        self.tabs = [initialTab]
    }

    var activeTab: TabState {
        tabs[activeTabIndex]
    }

    func requestTableFocus() {
        focusRequestID &+= 1
    }

    func selectTab(at index: Int) {
        guard index >= 0, index < tabs.count else { return }
        cancelEditingPath(focusTable: false)
        isSearchFieldFocused = false
        activeTabIndex = index
        requestTableFocus()
    }

    func selectNextTab() {
        guard tabs.count > 1 else { return }
        selectTab(at: (activeTabIndex + 1) % tabs.count)
    }

    func selectPreviousTab() {
        guard tabs.count > 1 else { return }
        selectTab(at: (activeTabIndex - 1 + tabs.count) % tabs.count)
    }

    @discardableResult
    func addTab(
        initialURL: URL? = nil,
        fileSystem: any FileSystemProviding,
        showHiddenProvider: @escaping @MainActor () -> Bool,
        watcherFactory: () -> (any DirectoryWatching)?,
        onNavigate: (@MainActor (URL) -> Void)? = nil,
        autoLoad: Bool = true
    ) -> TabState {
        let sourceTab = activeTab
        let targetURL = (initialURL ?? sourceTab.currentURL).standardizedFileURL
        let newTab = TabState(
            initialURL: targetURL,
            sortDescriptor: sourceTab.sortDescriptor,
            fileSystem: fileSystem,
            watcher: watcherFactory(),
            showHiddenProvider: showHiddenProvider
        )
        newTab.onNavigate = onNavigate
        tabs.append(newTab)
        cancelEditingPath(focusTable: false)
        isSearchFieldFocused = false
        activeTabIndex = tabs.count - 1
        if autoLoad {
            newTab.navigate(to: targetURL)
        }
        requestTableFocus()
        return newTab
    }

    @discardableResult
    func closeTab(at index: Int) -> Bool {
        guard tabs.count > 1, index >= 0, index < tabs.count else {
            return false
        }
        let closingActive = index == activeTabIndex
        tabs[index].stopWatching()
        tabs.remove(at: index)
        if index < activeTabIndex {
            activeTabIndex -= 1
        } else {
            activeTabIndex = min(activeTabIndex, tabs.count - 1)
        }
        if closingActive {
            cancelEditingPath(focusTable: false)
            isSearchFieldFocused = false
        }
        requestTableFocus()
        return true
    }

    func beginEditingPath() {
        isSearchFieldFocused = false
        pathDraft = activeTab.currentURL.path
        pathValidationError = nil
        isEditingPath = true
    }

    func cancelEditingPath(focusTable: Bool = true) {
        isEditingPath = false
        pathValidationError = nil
        if focusTable {
            requestTableFocus()
        }
    }

    func beginInlineRename() {
        guard let entry = activeTab.currentEntry, !entry.isParentLink else {
            return
        }
        isSearchFieldFocused = false
        cancelEditingPath(focusTable: false)
        renamingURL = entry.url.standardizedFileURL
    }

    func cancelInlineRename(focusTable: Bool = true) {
        renamingURL = nil
        if focusTable {
            requestTableFocus()
        }
    }

    @discardableResult
    func submitPathEdit(
        _ rawInput: String,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        autoLoad: Bool = true
    ) -> Bool {
        switch PathResolver.resolve(rawInput, relativeTo: activeTab.currentURL, homeDirectory: homeDirectory) {
        case .success(let url):
            isEditingPath = false
            pathValidationError = nil
            if autoLoad {
                activeTab.navigate(to: url)
            } else {
                activeTab.currentURL = url
            }
            requestTableFocus()
            return true
        case .failure(.empty):
            cancelEditingPath(focusTable: true)
            return false
        case .failure(let error):
            pathDraft = rawInput
            pathValidationError = error.localizedDescription
            return false
        }
    }
}

@MainActor
@Observable
final class AppState {
    static let maxRecentFolders = 10

    var activePane: PaneSide = .left
    var showHidden: Bool = false

    // Bookmarks, Volumes & Recent Folders (Phase 3 + External Volumes)
    var bookmarks: [Bookmark]
    var recentFolders: [RecentFolder]
    var mountedVolumes: [MountedVolume] = []
    var ejectingVolumePaths: Set<String> = []
    var isBookmarksPopoverPresented: Bool = false
    var bookmarksPopoverTab: BookmarksPopoverTab = .search
    var bookmarksFeedbackMessage: String?

    // File Operations & Background Queue (Phase 4)
    let operationQueue: FileOperationQueue
    var operationJobs: [FileOperationJob] = []
    var isQueuePopoverPresented: Bool = false
    var isShiftPressed: Bool = false
    var isOptionPressed: Bool = false
    var newItemPrompt: NewItemPrompt?
    var deletePrompt: DeletePrompt?
    var transferConflictPrompt: TransferConflictPrompt?
    var packArchivePrompt: PackArchivePrompt?
    var unpackArchivePrompt: UnpackArchivePrompt?
    var toastMessage: String?

    // QuickLook, Terminal & Search (Phase 5)
    var isSearchPalettePresented: Bool = false
    var searchMode: SearchMode = .spotlight
    var isShortcutsSheetPresented: Bool = false

    let leftPane: PaneState
    let rightPane: PaneState

    @ObservationIgnored
    private let fileSystem: any FileSystemProviding
    @ObservationIgnored
    private let watcherFactory: @MainActor () -> (any DirectoryWatching)?
    @ObservationIgnored
    private let bookmarksStore: any BookmarksPersisting
    @ObservationIgnored
    private let volumesService: any VolumesProviding
    @ObservationIgnored
    private let terminalLauncher: any TerminalLaunching
    @ObservationIgnored
    private let autoLoadTabs: Bool
    @ObservationIgnored
    private var queueObserverTask: Task<Void, Never>?
    @ObservationIgnored
    private var lastFinishedJobIDs: Set<UUID> = []
    @ObservationIgnored
    private var toastTask: Task<Void, Never>?
    @ObservationIgnored
    nonisolated(unsafe) private var volumeObservers: [NSObjectProtocol] = []

    var visibleOperationJobs: [FileOperationJob] {
        operationJobs.filter(\.visibleInUI)
    }

    var activeOperationJobs: [FileOperationJob] {
        operationJobs.filter { $0.status.isActive }
    }

    var isAnyModalOpen: Bool {
        isBookmarksPopoverPresented
            || isQueuePopoverPresented
            || isSearchPalettePresented
            || isShortcutsSheetPresented
            || newItemPrompt != nil
            || deletePrompt != nil
            || transferConflictPrompt != nil
            || packArchivePrompt != nil
            || unpackArchivePrompt != nil
    }

    init(
        leftInitialURL: URL? = nil,
        rightInitialURL: URL? = nil,
        fileSystem: any FileSystemProviding = FileSystemService(),
        watcherFactory: @escaping @MainActor () -> (any DirectoryWatching)? = { DirectoryWatcher() },
        bookmarksStore: any BookmarksPersisting = BookmarksStore(),
        volumesService: any VolumesProviding = VolumesService(),
        operationQueue: FileOperationQueue = FileOperationQueue(),
        terminalLauncher: any TerminalLaunching = TerminalLauncher(),
        autoLoad: Bool = true
    ) {
        self.fileSystem = fileSystem
        self.watcherFactory = watcherFactory
        self.bookmarksStore = bookmarksStore
        self.volumesService = volumesService
        self.operationQueue = operationQueue
        self.terminalLauncher = terminalLauncher
        self.autoLoadTabs = autoLoad

        if let snapshot = bookmarksStore.load() {
            self.bookmarks = snapshot.bookmarks
            self.recentFolders = snapshot.recentFolders
        } else {
            self.bookmarks = BookmarksStore.defaultBookmarks()
            self.recentFolders = []
        }

        let homeURL = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL
        let defaultLeft = leftInitialURL?.standardizedFileURL ?? homeURL
        let defaultRight = rightInitialURL?.standardizedFileURL ?? homeURL

        let leftTab = TabState(
            initialURL: defaultLeft,
            fileSystem: fileSystem,
            watcher: watcherFactory()
        )
        let rightTab = TabState(
            initialURL: defaultRight,
            fileSystem: fileSystem,
            watcher: watcherFactory()
        )

        self.leftPane = PaneState(side: .left, initialTab: leftTab)
        self.rightPane = PaneState(side: .right, initialTab: rightTab)

        let hiddenProvider: @MainActor () -> Bool = { [weak self] in
            self?.showHidden ?? false
        }
        let navigateHook: @MainActor (URL) -> Void = { [weak self] url in
            self?.recordRecentFolder(url)
        }
        leftTab.setShowHiddenProvider(hiddenProvider)
        rightTab.setShowHiddenProvider(hiddenProvider)
        leftTab.onNavigate = navigateHook
        rightTab.onNavigate = navigateHook

        if autoLoad {
            leftTab.navigate(to: defaultLeft)
            rightTab.navigate(to: defaultRight)
        }

        self.mountedVolumes = volumesService.mountedVolumes()
        registerVolumeObservers()

        queueObserverTask = Task { [weak self] in
            guard let queue = self?.operationQueue else { return }
            let stream = await queue.updates()
            for await jobs in stream {
                guard !Task.isCancelled, let self else { break }
                self.handleOperationJobsUpdate(jobs)
            }
        }
    }

    deinit {
        let center = NSWorkspace.shared.notificationCenter
        for observer in volumeObservers {
            center.removeObserver(observer)
        }
    }

    private func registerVolumeObservers() {
        let center = NSWorkspace.shared.notificationCenter
        let names: [Notification.Name] = [
            NSWorkspace.didMountNotification,
            NSWorkspace.didUnmountNotification,
            NSWorkspace.didRenameVolumeNotification
        ]
        volumeObservers = names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.refreshMountedVolumes()
                }
            }
        }
    }

    func refreshMountedVolumes() {
        mountedVolumes = volumesService.mountedVolumes()
    }

    private func handleOperationJobsUpdate(_ jobs: [FileOperationJob]) {
        operationJobs = jobs
        let finishedNow = jobs.filter { $0.status.isFinished && !lastFinishedJobIDs.contains($0.id) }
        guard !finishedNow.isEmpty else { return }
        for job in finishedNow {
            lastFinishedJobIDs.insert(job.id)
            if case .failed(let message) = job.status {
                showToast(L10n.format("toast.error", message))
            }
        }
        leftPane.activeTab.reload(preservingFocus: true)
        rightPane.activeTab.reload(preservingFocus: true)
    }

    private func showHiddenProvider() -> @MainActor () -> Bool {
        { [weak self] in
            self?.showHidden ?? false
        }
    }

    private func navigateCallback() -> @MainActor (URL) -> Void {
        { [weak self] url in
            self?.recordRecentFolder(url)
        }
    }

    func pane(_ side: PaneSide) -> PaneState {
        switch side {
        case .left: return leftPane
        case .right: return rightPane
        }
    }

    func switchActivePane() {
        let current = pane(activePane)
        if current.isEditingPath {
            current.cancelEditingPath(focusTable: false)
        }
        current.isSearchFieldFocused = false
        activePane = activePane.opposite
        pane(activePane).requestTableFocus()
        syncQuickLookIfVisible()
    }

    func selectAllInActivePane() {
        pane(activePane).activeTab.selectAllVisible()
    }

    func deselectAllInActivePane() {
        pane(activePane).activeTab.clearMarks()
    }

    func matchOppositePaneToActive() {
        let srcTab = pane(activePane).activeTab
        let dstTab = pane(activePane.opposite).activeTab

        if let archiveLoc = srcTab.archiveLocation {
            if autoLoadTabs {
                dstTab.enterArchive(at: archiveLoc.archiveURL, innerPath: archiveLoc.innerPath)
            } else {
                dstTab.archiveLocation = archiveLoc
                dstTab.currentURL = archiveLoc.archiveURL.deletingLastPathComponent().standardizedFileURL
            }
        } else {
            let targetURL = srcTab.currentURL.standardizedFileURL
            if autoLoadTabs {
                dstTab.navigate(to: targetURL)
            } else {
                dstTab.archiveLocation = nil
                dstTab.currentURL = targetURL
            }
        }

        pane(activePane).requestTableFocus()
    }

    func setActivePane(_ side: PaneSide) {
        if activePane != side {
            activePane = side
        }
    }

    // MARK: - Tabs

    @discardableResult
    func addTab(in side: PaneSide, initialURL: URL? = nil) -> TabState {
        setActivePane(side)
        return pane(side).addTab(
            initialURL: initialURL,
            fileSystem: fileSystem,
            showHiddenProvider: showHiddenProvider(),
            watcherFactory: watcherFactory,
            onNavigate: navigateCallback(),
            autoLoad: autoLoadTabs
        )
    }

    @discardableResult
    func addTabInActivePane() -> TabState {
        addTab(in: activePane)
    }

    @discardableResult
    func closeTab(in side: PaneSide, at index: Int) -> Bool {
        setActivePane(side)
        return pane(side).closeTab(at: index)
    }

    @discardableResult
    func closeActiveTab() -> Bool {
        let targetPane = pane(activePane)
        return targetPane.closeTab(at: targetPane.activeTabIndex)
    }

    func selectTab(in side: PaneSide, at index: Int) {
        setActivePane(side)
        pane(side).selectTab(at: index)
    }

    func cycleTabInActivePane(forward: Bool) {
        let targetPane = pane(activePane)
        if forward {
            targetPane.selectNextTab()
        } else {
            targetPane.selectPreviousTab()
        }
    }

    // MARK: - Path Editing

    func beginEditingPath(in side: PaneSide) {
        setActivePane(side)
        pane(side).beginEditingPath()
    }

    func beginEditingPathInActivePane() {
        pane(activePane).beginEditingPath()
    }

    func cancelEditingPath(in side: PaneSide) {
        pane(side).cancelEditingPath(focusTable: activePane == side)
    }

    @discardableResult
    func submitPathEdit(in side: PaneSide, rawInput: String) -> Bool {
        setActivePane(side)
        return pane(side).submitPathEdit(rawInput, autoLoad: autoLoadTabs)
    }

    // MARK: - Bookmarks (⌘D)

    func toggleBookmarksPopover() {
        if isBookmarksPopoverPresented {
            closeBookmarksPopover()
        } else {
            isQueuePopoverPresented = false
            bookmarksFeedbackMessage = nil
            bookmarksPopoverTab = .search
            refreshMountedVolumes()
            isBookmarksPopoverPresented = true
        }
    }

    func toggleQueuePopover() {
        if isQueuePopoverPresented {
            isQueuePopoverPresented = false
            pane(activePane).requestTableFocus()
        } else {
            isBookmarksPopoverPresented = false
            isQueuePopoverPresented = true
        }
    }

    func closeBookmarksPopover() {
        isBookmarksPopoverPresented = false
        bookmarksFeedbackMessage = nil
        pane(activePane).requestTableFocus()
    }

    func recordRecentFolder(_ url: URL, visitedAt: Date = Date()) {
        let standardized = url.standardizedFileURL
        let path = standardized.path
        recentFolders.removeAll { $0.path == path }
        let entry = RecentFolder(
            label: BookmarkFormatting.defaultLabel(for: standardized),
            path: path,
            lastVisitedAt: visitedAt
        )
        recentFolders.insert(entry, at: 0)
        if recentFolders.count > Self.maxRecentFolders {
            recentFolders = Array(recentFolders.prefix(Self.maxRecentFolders))
        }
        persistBookmarks()
    }

    func filteredBookmarkItems(query: String) -> FilteredBookmarkItems {
        let normalizedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let activePaneState = pane(activePane)
        let bookmarkPaths = Set(bookmarks.map(\.path))

        func badgeInfo(for path: String) -> (Int?, BookmarkTabBadge?) {
            let idx = activePaneState.tabs.firstIndex {
                $0.currentURL.standardizedFileURL.path == path
            }
            guard let idx else { return (nil, nil) }
            let badge: BookmarkTabBadge = (idx == activePaneState.activeTabIndex)
                ? .activeTab
                : .openTab(number: idx + 1)
            return (idx, badge)
        }

        func matches(_ label: String, _ path: String, _ shortPath: String) -> Bool {
            guard !normalizedQuery.isEmpty else { return true }
            return label.lowercased().contains(normalizedQuery)
                || path.lowercased().contains(normalizedQuery)
                || shortPath.lowercased().contains(normalizedQuery)
        }

        let favorites: [BookmarkDisplayItem] = bookmarks.compactMap { bookmark in
            let short = BookmarkFormatting.shortPath(bookmark.path)
            guard matches(bookmark.label, bookmark.path, short) else { return nil }
            let (openIdx, badge) = badgeInfo(for: bookmark.path)
            return BookmarkDisplayItem(
                id: "bm::\(bookmark.id.uuidString)",
                kind: .bookmark,
                label: bookmark.label,
                path: bookmark.path,
                shortPath: short,
                lastVisitedAt: nil,
                openTabIndex: openIdx,
                badge: badge
            )
        }

        let volumePaths = Set(mountedVolumes.map(\.id))

        let volumes: [BookmarkDisplayItem] = mountedVolumes.compactMap { volume in
            let path = volume.url.standardizedFileURL.path
            let short = BookmarkFormatting.shortPath(path)
            guard matches(volume.name, path, short) else { return nil }
            let (openIdx, badge) = badgeInfo(for: path)
            return BookmarkDisplayItem(
                id: "vol::\(path)",
                kind: .volume,
                label: volume.name,
                path: path,
                shortPath: short,
                lastVisitedAt: nil,
                openTabIndex: openIdx,
                badge: badge,
                isEjectable: volume.canEject,
                availableBytes: volume.availableBytes,
                isNetworkVolume: volume.isNetwork
            )
        }

        let recents: [BookmarkDisplayItem] = recentFolders.compactMap { recent in
            guard !bookmarkPaths.contains(recent.path), !volumePaths.contains(recent.path) else { return nil }
            let short = BookmarkFormatting.shortPath(recent.path)
            guard matches(recent.label, recent.path, short) else { return nil }
            let (openIdx, badge) = badgeInfo(for: recent.path)
            return BookmarkDisplayItem(
                id: "recent::\(recent.path)",
                kind: .recent,
                label: recent.label,
                path: recent.path,
                shortPath: short,
                lastVisitedAt: recent.lastVisitedAt,
                openTabIndex: openIdx,
                badge: badge
            )
        }

        return FilteredBookmarkItems(favorites: favorites, volumes: volumes, recents: recents)
    }

    func requestEjectVolume(path: String, name: String) {
        Task { @MainActor in
            await ejectVolume(at: path, name: name)
        }
    }

    func ejectVolume(at rawPath: String, name: String) async {
        let volumeURL = URL(fileURLWithPath: rawPath, isDirectory: true).standardizedFileURL
        let volPath = volumeURL.path
        guard !ejectingVolumePaths.contains(volPath) else { return }
        ejectingVolumePaths.insert(volPath)
        defer { ejectingVolumePaths.remove(volPath) }

        // Release any DirectoryWatcher file descriptors and tabs pointing inside this volume.
        let homeURL = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL
        func isInsideVolume(_ url: URL) -> Bool {
            let path = url.standardizedFileURL.path
            return path == volPath || path.hasPrefix(volPath + "/")
        }
        for tab in leftPane.tabs + rightPane.tabs {
            let insideDisk = isInsideVolume(tab.currentURL)
            let insideArchive = tab.archiveLocation.map { isInsideVolume($0.archiveURL) } ?? false
            if insideDisk || insideArchive {
                tab.stopWatching()
                if autoLoadTabs {
                    tab.navigate(to: homeURL)
                } else {
                    tab.archiveLocation = nil
                    tab.currentURL = homeURL
                }
            }
        }

        do {
            try await volumesService.eject(volumeURL: volumeURL)
            refreshMountedVolumes()
            bookmarksFeedbackMessage = nil
            showToast(L10n.format("toast.volume_ejected", name))
        } catch {
            let message = L10n.format("toast.volume_eject_failed", name, error.localizedDescription)
            bookmarksFeedbackMessage = message
            showToast(message)
        }
    }

    @discardableResult
    func openBookmarkPath(_ rawPath: String, forceNewTab: Bool = false) -> BookmarkOpenOutcome {
        let url = URL(fileURLWithPath: rawPath, isDirectory: true).standardizedFileURL
        guard FileSystemService.isExistingDirectory(at: url) else {
            bookmarksFeedbackMessage = L10n.format("bookmarks.feedback.missing", BookmarkFormatting.shortPath(url.path))
            return .pathUnavailable(url.path)
        }

        let activePaneState = pane(activePane)
        let existingIndex = activePaneState.tabs.firstIndex {
            $0.currentURL.standardizedFileURL.path == url.path
        }

        if !forceNewTab, let existingIndex {
            activePaneState.selectTab(at: existingIndex)
            closeBookmarksPopover()
            return .switchedToExistingTab(index: existingIndex)
        }

        if forceNewTab {
            addTab(in: activePane, initialURL: url)
            recordRecentFolder(url)
            closeBookmarksPopover()
            return .openedInNewTab(index: activePaneState.activeTabIndex)
        }

        if autoLoadTabs {
            activePaneState.activeTab.navigate(to: url)
        } else {
            activePaneState.activeTab.currentURL = url
        }
        recordRecentFolder(url)
        closeBookmarksPopover()
        return .openedInCurrentTab
    }

    @discardableResult
    func addCurrentDirectoryToBookmarks(showToastFeedback: Bool = false) -> Bool {
        let activeTab = pane(activePane).activeTab
        if activeTab.isInsideArchive {
            let message = L10n.text("bookmarks.feedback.inside_archive")
            bookmarksFeedbackMessage = message
            if showToastFeedback { showToast(message) }
            return false
        }
        let currentURL = activeTab.currentURL.standardizedFileURL
        guard FileSystemService.isExistingDirectory(at: currentURL) else {
            let message = L10n.format("bookmarks.feedback.missing", BookmarkFormatting.shortPath(currentURL.path))
            bookmarksFeedbackMessage = message
            if showToastFeedback { showToast(message) }
            return false
        }
        let path = currentURL.path
        if bookmarks.contains(where: { $0.path == path }) {
            let message = L10n.text("bookmarks.feedback.duplicate")
            bookmarksFeedbackMessage = message
            if showToastFeedback { showToast(message) }
            return false
        }
        let bookmark = Bookmark(
            label: BookmarkFormatting.defaultLabel(for: currentURL),
            path: path
        )
        bookmarks.insert(bookmark, at: 0)
        bookmarksFeedbackMessage = nil
        persistBookmarks()
        if showToastFeedback {
            showToast(L10n.format("toast.bookmark_added", bookmark.label))
        }
        return true
    }

    @discardableResult
    func bookmarkCurrentDirectory() -> Bool {
        addCurrentDirectoryToBookmarks(showToastFeedback: true)
    }

    func moveBookmark(at index: Int, offset: Int) {
        let target = index + offset
        guard index >= 0, index < bookmarks.count,
              target >= 0, target < bookmarks.count,
              index != target else {
            return
        }
        bookmarks.swapAt(index, target)
        bookmarksFeedbackMessage = nil
        persistBookmarks()
    }

    func removeBookmark(at index: Int) {
        guard index >= 0, index < bookmarks.count else { return }
        bookmarks.remove(at: index)
        bookmarksFeedbackMessage = nil
        persistBookmarks()
    }

    private func persistBookmarks() {
        let snapshot = BookmarksSnapshot(bookmarks: bookmarks, recentFolders: recentFolders)
        try? bookmarksStore.save(snapshot)
    }

    // MARK: - File Operations (Phase 4)

    func actionTargets(in side: PaneSide) -> [FileEntry] {
        let tab = pane(side).activeTab
        if !tab.markedURLs.isEmpty {
            return tab.rawEntries.filter { entry in
                !entry.isParentLink && tab.markedURLs.contains(entry.url.standardizedFileURL)
            }
        }
        guard let current = tab.currentEntry, !current.isParentLink else {
            return []
        }
        return [current]
    }

    func requestTransfer(kind: FileOperationKind) {
        guard kind.isTransfer else { return }
        let srcSide = activePane
        let dstSide = srcSide.opposite
        let srcTab = pane(srcSide).activeTab
        let dstTab = pane(dstSide).activeTab
        let dstURL = dstTab.currentURL.standardizedFileURL
        let targets = actionTargets(in: srcSide)

        guard !targets.isEmpty else {
            showToast(L10n.text("toast.select_for_operation"))
            return
        }

        if dstTab.isInsideArchive {
            showToast(L10n.text("toast.dest_inside_archive"))
            return
        }

        if dstTab.hasActiveSearchQuery {
            showToast(L10n.text("toast.dest_is_search_results"))
            return
        }

        // Copying from inside an archive extracts selected entries directly to the opposite pane.
        if let archiveLoc = srcTab.archiveLocation {
            if kind == .move {
                showToast(L10n.format("toast.archive_read_only", archiveLoc.format.badgeLabel))
                return
            }
            let entryPaths = targets.compactMap(\.archiveEntryPath)
            guard !entryPaths.isEmpty else {
                showToast(L10n.text("toast.archive_entry_paths_failed"))
                return
            }
            let fakeSources = targets.map { URL(fileURLWithPath: $0.name) }
            let conflicts = FileOperationHelpers.detectConflicts(sources: fakeSources, destinationDirectory: dstURL)
            if !conflicts.isEmpty {
                transferConflictPrompt = TransferConflictPrompt(
                    kind: .extractArchiveEntries,
                    sourceURLs: [archiveLoc.archiveURL],
                    destinationDirectory: dstURL,
                    conflictingNames: conflicts,
                    sourceSide: srcSide,
                    archiveURL: archiveLoc.archiveURL,
                    archiveExtractionEntries: entryPaths
                )
                return
            }
            srcTab.clearMarks()
            let queue = operationQueue
            Task {
                await queue.enqueueExtractArchiveEntries(
                    archiveURL: archiveLoc.archiveURL,
                    entryPaths: entryPaths,
                    destinationDirectory: dstURL,
                    conflictResolution: .overwrite
                )
            }
            return
        }

        if kind == .move {
            let isSameDir = srcTab.hasActiveSearchQuery
                ? targets.allSatisfy { $0.url.deletingLastPathComponent().standardizedFileURL == dstURL }
                : (srcTab.currentURL.standardizedFileURL == dstURL)
            if isSameDir {
                showToast(L10n.text("toast.same_directory"))
                return
            }
        }

        let sourceURLs = targets.map(\.url)
        let conflicts = FileOperationHelpers.detectConflicts(sources: sourceURLs, destinationDirectory: dstURL)
        if !conflicts.isEmpty {
            transferConflictPrompt = TransferConflictPrompt(
                kind: kind,
                sourceURLs: sourceURLs,
                destinationDirectory: dstURL,
                conflictingNames: conflicts,
                sourceSide: srcSide
            )
            return
        }

        enqueueTransfer(
            kind: kind,
            sourceURLs: sourceURLs,
            destinationDirectory: dstURL,
            resolution: .overwrite,
            sourceSide: srcSide
        )
    }

    func confirmTransferWithResolution(_ resolution: NameConflictResolution) {
        guard let prompt = transferConflictPrompt else { return }
        transferConflictPrompt = nil
        if prompt.isArchiveExtraction,
           let archiveURL = prompt.archiveURL,
           let entryPaths = prompt.archiveExtractionEntries {
            if let sourceSide = prompt.sourceSide {
                pane(sourceSide).activeTab.clearMarks()
            }
            let queue = operationQueue
            Task {
                await queue.enqueueExtractArchiveEntries(
                    archiveURL: archiveURL,
                    entryPaths: entryPaths,
                    destinationDirectory: prompt.destinationDirectory,
                    conflictResolution: resolution
                )
            }
        } else {
            enqueueTransfer(
                kind: prompt.kind,
                sourceURLs: prompt.sourceURLs,
                destinationDirectory: prompt.destinationDirectory,
                resolution: resolution,
                sourceSide: prompt.sourceSide
            )
        }
        pane(activePane).requestTableFocus()
    }

    func cancelTransferConflictPrompt() {
        transferConflictPrompt = nil
        pane(activePane).requestTableFocus()
    }

    @discardableResult
    func requestDropTransfer(
        sourceURLs: [URL],
        destinationDirectory: URL,
        kind: FileOperationKind,
        sourceSide: PaneSide?,
        destinationSide: PaneSide
    ) -> Bool {
        guard kind.isTransfer, !sourceURLs.isEmpty else { return false }
        let dstTab = pane(destinationSide).activeTab
        guard !dstTab.isInsideArchive, !dstTab.hasActiveSearchQuery else { return false }

        let sources = sourceURLs.map(\.standardizedFileURL)
        let destDir = destinationDirectory.standardizedFileURL

        for src in sources where FileOperationHelpers.isDirectoryWithoutFollowingSymlink(src) {
            if FileOperationHelpers.isDescendantOrSelf(destDir, of: src) {
                return false
            }
        }

        if kind == .move && sources.allSatisfy({ $0.deletingLastPathComponent().standardizedFileURL == destDir }) {
            return false
        }

        let conflicts = FileOperationHelpers.detectConflicts(sources: sources, destinationDirectory: destDir)
        if !conflicts.isEmpty {
            transferConflictPrompt = TransferConflictPrompt(
                kind: kind,
                sourceURLs: sources,
                destinationDirectory: destDir,
                conflictingNames: conflicts,
                sourceSide: sourceSide
            )
            return true
        }

        enqueueTransfer(
            kind: kind,
            sourceURLs: sources,
            destinationDirectory: destDir,
            resolution: .overwrite,
            sourceSide: sourceSide
        )
        return true
    }

    func handleExternalDragEnded(in side: PaneSide, operation: NSDragOperation) {
        guard operation == .move || operation == .delete else { return }
        let tab = pane(side).activeTab
        tab.clearMarks()
        tab.reload(preservingFocus: true)
    }

    private func enqueueTransfer(
        kind: FileOperationKind,
        sourceURLs: [URL],
        destinationDirectory: URL,
        resolution: NameConflictResolution,
        sourceSide: PaneSide?
    ) {
        if let sourceSide {
            pane(sourceSide).activeTab.clearMarks()
        }
        let queue = operationQueue
        Task {
            await queue.enqueue(
                kind: kind,
                sourceURLs: sourceURLs,
                destinationDirectory: destinationDirectory,
                conflictResolution: resolution
            )
        }
    }

    func requestNewItem(isFile: Bool) {
        let side = activePane
        let tab = pane(side).activeTab
        if let archiveLoc = tab.archiveLocation {
            showToast(L10n.format("toast.archive_read_only", archiveLoc.format.badgeLabel))
            return
        }
        if tab.hasActiveSearchQuery {
            showToast(L10n.text("toast.new_item_not_in_search"))
            return
        }
        let dirURL = tab.currentURL.standardizedFileURL
        newItemPrompt = NewItemPrompt(directoryURL: dirURL, isFile: isFile, paneSide: side)
    }

    func confirmNewItem(name: String) -> String? {
        guard let prompt = newItemPrompt else { return nil }
        do {
            let createdURL = prompt.isFile
                ? try FileOperationHelpers.createEmptyFile(named: name, in: prompt.directoryURL)
                : try FileOperationHelpers.createDirectory(named: name, in: prompt.directoryURL)
            newItemPrompt = nil
            let tab = pane(prompt.paneSide).activeTab
            tab.navigate(to: prompt.directoryURL, selectingChildURL: createdURL)
            showToast(prompt.isFile
                ? L10n.format("toast.created_file", createdURL.lastPathComponent)
                : L10n.format("toast.created_folder", createdURL.lastPathComponent))
            pane(prompt.paneSide).requestTableFocus()
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    func cancelNewItemPrompt() {
        newItemPrompt = nil
        pane(activePane).requestTableFocus()
    }

    func requestInlineRename() {
        let targetPane = pane(activePane)
        if let archiveLoc = targetPane.activeTab.archiveLocation {
            showToast(L10n.format("toast.archive_read_only", archiveLoc.format.badgeLabel))
            return
        }
        guard let entry = targetPane.activeTab.currentEntry, !entry.isParentLink else {
            showToast(L10n.text("toast.select_to_rename"))
            return
        }
        targetPane.beginInlineRename()
    }

    func commitInlineRename(in side: PaneSide, originalURL: URL, newName: String) {
        let targetPane = pane(side)
        targetPane.renamingURL = nil
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed == originalURL.lastPathComponent || trimmed.isEmpty {
            targetPane.requestTableFocus()
            return
        }
        do {
            let renamedURL = try FileOperationHelpers.renameItem(at: originalURL, to: trimmed)
            let tab = targetPane.activeTab
            let stdOld = originalURL.standardizedFileURL
            let stdNew = renamedURL.standardizedFileURL
            if tab.markedURLs.remove(stdOld) != nil {
                tab.markedURLs.insert(stdNew)
                tab.recomputeMarkMetrics()
            }
            if tab.hasActiveSearchQuery {
                if let idx = tab.rawEntries.firstIndex(where: { $0.url.standardizedFileURL == stdOld }) {
                    tab.rawEntries[idx] = FileEntry.from(url: stdNew)
                }
                tab.recomputeVisibleEntries(preferredFocusURL: stdNew, preservingCurrentFocus: false)
            } else {
                tab.navigate(to: tab.currentURL, selectingChildURL: renamedURL)
            }
            showToast(L10n.format("toast.renamed", renamedURL.lastPathComponent))
        } catch {
            showToast(L10n.format("toast.rename_error", error.localizedDescription))
        }
        targetPane.requestTableFocus()
    }

    func requestDelete(permanentOnly: Bool) {
        let side = activePane
        if let archiveLoc = pane(side).activeTab.archiveLocation {
            showToast(L10n.format("toast.archive_read_only", archiveLoc.format.badgeLabel))
            return
        }
        let targets = actionTargets(in: side)
        guard !targets.isEmpty else {
            showToast(L10n.text("toast.select_to_delete"))
            return
        }
        deletePrompt = DeletePrompt(targets: targets, permanentOnly: permanentOnly, paneSide: side)
    }

    // MARK: - Archives (Phase 6: ⌥F5 / ⌥F9)

    func requestPackZip() {
        let srcSide = activePane
        let srcTab = pane(srcSide).activeTab
        if let archiveLoc = srcTab.archiveLocation {
            showToast(L10n.format("toast.cannot_pack_from_archive", archiveLoc.format.badgeLabel))
            return
        }
        let targets = actionTargets(in: srcSide)
        guard !targets.isEmpty else {
            showToast(L10n.text("toast.select_to_pack"))
            return
        }

        let dstTab = pane(srcSide.opposite).activeTab
        let oppositeDir = (dstTab.isInsideArchive || dstTab.hasActiveSearchQuery) ? srcTab.currentURL : dstTab.currentURL
        let defaultName: String
        if targets.count == 1 {
            let item = targets[0]
            let stem = item.isDirectory ? item.name : item.url.deletingPathExtension().lastPathComponent
            defaultName = "\(stem.isEmpty ? item.name : stem).zip"
        } else if srcTab.hasActiveSearchQuery {
            let rootName = srcTab.searchResultsState?.rootURL.lastPathComponent ?? ""
            let safeRoot = (rootName.isEmpty || rootName == "/") ? "archive" : rootName
            defaultName = "\(safeRoot).zip"
        } else {
            defaultName = "\(srcTab.displayTitle == "~" ? "archive" : srcTab.displayTitle).zip"
        }

        packArchivePrompt = PackArchivePrompt(
            sourceURLs: targets.map(\.url),
            sourceDirectory: srcTab.currentURL.standardizedFileURL,
            oppositeDirectory: oppositeDir.standardizedFileURL,
            defaultArchiveName: defaultName,
            sourceSide: srcSide
        )
    }

    func confirmPackZip(archiveName rawName: String, useOppositePane: Bool) -> String? {
        guard let prompt = packArchivePrompt else { return nil }
        var trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return L10n.text("toast.archive_name_empty")
        }
        if !trimmed.lowercased().hasSuffix(".zip") {
            trimmed += ".zip"
        }
        if case .failure(let error) = FileOperationHelpers.validateItemName(trimmed) {
            return error.localizedDescription
        }

        let targetDir = useOppositePane ? prompt.oppositeDirectory : prompt.sourceDirectory
        let destZipURL = targetDir.appendingPathComponent(trimmed).standardizedFileURL
        packArchivePrompt = nil
        pane(prompt.sourceSide).activeTab.clearMarks()

        let queue = operationQueue
        Task {
            await queue.enqueuePackZip(
                sourceURLs: prompt.sourceURLs,
                destinationZipURL: destZipURL,
                conflictResolution: .overwrite
            )
        }
        pane(activePane).requestTableFocus()
        return nil
    }

    func cancelPackArchivePrompt() {
        packArchivePrompt = nil
        pane(activePane).requestTableFocus()
    }

    func requestUnpackArchive() {
        let srcSide = activePane
        let srcTab = pane(srcSide).activeTab
        if srcTab.isInsideArchive {
            showToast(L10n.text("toast.unpack_use_f5"))
            return
        }
        guard let entry = srcTab.currentEntry, !entry.isParentLink else {
            showToast(L10n.text("toast.select_archive_to_unpack"))
            return
        }
        guard entry.isArchive else {
            showToast(L10n.format("toast.not_supported_archive", entry.name))
            return
        }

        let dstTab = pane(srcSide.opposite).activeTab
        let destDir = (dstTab.isInsideArchive || dstTab.hasActiveSearchQuery) ? srcTab.currentURL : dstTab.currentURL
        let stem = ArchiveFormat.archiveStem(for: entry.url)
        unpackArchivePrompt = UnpackArchivePrompt(
            archiveURL: entry.url.standardizedFileURL,
            destinationDirectory: destDir.standardizedFileURL,
            defaultSubfolderName: stem.isEmpty ? L10n.text("archive.default_subfolder") : stem,
            sourceSide: srcSide
        )
    }

    func confirmUnpackArchive(intoSubfolder: Bool) {
        guard let prompt = unpackArchivePrompt else { return }
        unpackArchivePrompt = nil
        let targetDir = intoSubfolder
            ? prompt.destinationDirectory.appendingPathComponent(prompt.defaultSubfolderName, isDirectory: true).standardizedFileURL
            : prompt.destinationDirectory.standardizedFileURL
        let queue = operationQueue
        Task {
            await queue.enqueueUnpackArchive(archiveURL: prompt.archiveURL, destinationDirectory: targetDir)
        }
        pane(activePane).requestTableFocus()
    }

    func cancelUnpackArchivePrompt() {
        unpackArchivePrompt = nil
        pane(activePane).requestTableFocus()
    }

    func confirmDelete(permanent: Bool) {
        guard let prompt = deletePrompt else { return }
        deletePrompt = nil
        let urls = prompt.targets.map(\.url)
        pane(prompt.paneSide).activeTab.clearMarks()
        let kind: FileOperationKind = permanent ? .deletePermanently : .trash
        let queue = operationQueue
        Task {
            await queue.enqueue(kind: kind, sourceURLs: urls)
        }
        pane(activePane).requestTableFocus()
    }

    func cancelDeletePrompt() {
        deletePrompt = nil
        pane(activePane).requestTableFocus()
    }

    func cancelOperation(id: UUID) {
        let queue = operationQueue
        Task {
            await queue.cancelJob(id: id)
        }
    }

    func clearFinishedOperations() {
        let queue = operationQueue
        Task {
            await queue.clearFinishedJobs()
        }
        if visibleOperationJobs.allSatisfy({ $0.status.isFinished }) {
            isQueuePopoverPresented = false
        }
    }

    func showToast(_ message: String) {
        toastMessage = message
        toastTask?.cancel()
        toastTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: .seconds(2.6))
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            self?.toastMessage = nil
        }
    }

    // MARK: - QuickLook, Terminal & Search (Phase 5)

    func quickLookTargetURL() -> URL? {
        let tab = pane(activePane).activeTab
        guard !tab.isInsideArchive,
              let entry = tab.currentEntry,
              !entry.isParentLink else {
            return nil
        }
        return entry.url.standardizedFileURL
    }

    func toggleQuickLook() {
        let controller = QuickLookController.shared
        controller.onMoveSelection = { [weak self] delta in
            self?.moveActiveSelection(by: delta)
        }
        if !controller.isVisible && quickLookTargetURL() == nil {
            showToast(L10n.text("toast.select_to_preview"))
            return
        }
        controller.toggle(url: quickLookTargetURL())
    }

    func syncQuickLookIfVisible() {
        guard QuickLookController.shared.isVisible else { return }
        QuickLookController.shared.updatePreview(url: quickLookTargetURL())
    }

    private func moveActiveSelection(by delta: Int) {
        let tab = pane(activePane).activeTab
        guard !tab.visibleEntries.isEmpty else { return }
        let nextIndex = max(0, min(tab.visibleEntries.count - 1, tab.cursorIndex + delta))
        if nextIndex != tab.cursorIndex {
            tab.cursorIndex = nextIndex
            syncQuickLookIfVisible()
        }
    }

    func openTerminalInActivePane() {
        let dirURL = pane(activePane).activeTab.currentURL.standardizedFileURL
        do {
            try terminalLauncher.openTerminal(at: dirURL)
        } catch {
            showToast(error.localizedDescription)
        }
    }

    func openSearchPalette() {
        isBookmarksPopoverPresented = false
        isQueuePopoverPresented = false
        isSearchPalettePresented = true
    }

    func closeSearchPalette() {
        isSearchPalettePresented = false
        pane(activePane).requestTableFocus()
    }

    func toggleShortcutsSheet() {
        if isShortcutsSheetPresented {
            closeShortcutsSheet()
        } else {
            isBookmarksPopoverPresented = false
            isQueuePopoverPresented = false
            isSearchPalettePresented = false
            isShortcutsSheetPresented = true
        }
    }

    func closeShortcutsSheet() {
        isShortcutsSheetPresented = false
        pane(activePane).requestTableFocus()
    }

    func revealSearchResult(_ item: SearchResultItem) {
        isSearchPalettePresented = false
        let hasHiddenParent = item.relativeDirectory
            .split(separator: "/")
            .contains { $0.hasPrefix(".") }
        if (item.isHidden || hasHiddenParent) && !showHidden {
            toggleShowHidden()
        }

        let targetPane = pane(activePane)
        let tab = targetPane.activeTab
        let parentURL = item.parentURL.standardizedFileURL
        let itemURL = item.url.standardizedFileURL

        if autoLoadTabs {
            tab.navigate(to: parentURL, selectingChildURL: itemURL)
        } else {
            tab.currentURL = parentURL
            tab.recomputeVisibleEntries(preferredFocusURL: itemURL)
        }
        targetPane.requestTableFocus()
    }

    // MARK: - Inline Search / Feed to Listbox (⌥F7)

    func beginInlineSearchInActivePane() {
        let targetPane = pane(activePane)
        let tab = targetPane.activeTab
        if tab.isInsideArchive {
            showToast(L10n.text("toast.search_not_in_archive"))
            return
        }
        if targetPane.isEditingPath {
            targetPane.cancelEditingPath(focusTable: false)
        }
        if targetPane.renamingURL != nil {
            targetPane.cancelInlineRename(focusTable: false)
        }
        tab.beginInlineSearch()
        targetPane.isSearchFieldFocused = true
    }

    func focusSearchResultsList(in side: PaneSide) {
        setActivePane(side)
        let targetPane = pane(side)
        let tab = targetPane.activeTab
        targetPane.isSearchFieldFocused = false
        if tab.cursorIndex == 0 && tab.visibleEntries.count > 1 {
            tab.cursorIndex = 1
        }
        targetPane.requestTableFocus()
    }

    func cancelInlineSearch(in side: PaneSide) {
        setActivePane(side)
        let targetPane = pane(side)
        targetPane.isSearchFieldFocused = false
        targetPane.activeTab.exitSearchResults(autoLoad: autoLoadTabs)
        targetPane.requestTableFocus()
    }

    func revealCurrentSearchResultInFolder(in side: PaneSide) {
        setActivePane(side)
        let targetPane = pane(side)
        let tab = targetPane.activeTab
        guard tab.hasActiveSearchQuery,
              let entry = tab.currentEntry,
              !entry.isParentLink else {
            return
        }
        let itemURL = entry.url.standardizedFileURL
        let parentURL = itemURL.deletingLastPathComponent().standardizedFileURL
        let rootURL = tab.searchResultsState?.rootURL ?? parentURL
        let relDir = SpotlightSearchSession.relativeDirectoryPath(of: parentURL, relativeTo: rootURL)
        let hasHiddenAncestor = relDir.split(separator: "/").contains { $0.hasPrefix(".") }
        if (entry.isHidden || hasHiddenAncestor) && !showHidden {
            toggleShowHidden()
        }
        targetPane.isSearchFieldFocused = false
        if autoLoadTabs {
            tab.navigate(to: parentURL, selectingChildURL: itemURL)
        } else {
            tab.clearSearchStateOnly()
            tab.currentURL = parentURL
            tab.recomputeVisibleEntries(preferredFocusURL: itemURL)
        }
        targetPane.requestTableFocus()
    }

    func feedSearchPaletteResultsToActivePane(
        rootURL: URL,
        query: String,
        items: [SearchResultItem],
        reachedLimit: Bool
    ) {
        isSearchPalettePresented = false
        let entries = items.map { FileEntry.from(url: $0.url) }
        let targetPane = pane(activePane)
        targetPane.isSearchFieldFocused = false
        targetPane.activeTab.applyExternalSearchResults(
            rootURL: rootURL,
            query: query,
            entries: entries,
            reachedLimit: reachedLimit
        )
        targetPane.requestTableFocus()
    }

    // MARK: - View & Navigation

    func toggleShowHidden() {
        showHidden.toggle()
        for tab in leftPane.tabs {
            tab.recomputeVisibleEntries(preservingCurrentFocus: true)
        }
        for tab in rightPane.tabs {
            tab.recomputeVisibleEntries(preservingCurrentFocus: true)
        }
    }

    func refreshActivePane() {
        let tab = pane(activePane).activeTab
        if tab.hasActiveSearchQuery {
            tab.refreshInlineSearch()
        } else {
            tab.reload(preservingFocus: true)
        }
    }

    func handleBackspaceInActivePane() {
        pane(activePane).activeTab.handleBackspace()
    }

    func activateCurrentItem(in side: PaneSide) {
        setActivePane(side)
        let tab = pane(side).activeTab
        guard let entry = tab.currentEntry else { return }

        if tab.hasActiveSearchQuery {
            if entry.isParentLink {
                cancelInlineSearch(in: side)
            } else if entry.isArchive {
                pane(side).isSearchFieldFocused = false
                tab.enterArchive(at: entry.url)
            } else if entry.isDirectory {
                pane(side).isSearchFieldFocused = false
                tab.navigate(to: entry.url)
            } else {
                NSWorkspace.shared.open(entry.url)
            }
            return
        }

        if entry.isParentLink {
            tab.navigateToParent()
        } else if let archiveLoc = tab.archiveLocation {
            if entry.isDirectory {
                let nextLoc = archiveLoc.appending(entry.name)
                tab.enterArchive(at: nextLoc.archiveURL, innerPath: nextLoc.innerPath)
            } else {
                showToast(L10n.format("toast.archive_file_read_only", archiveLoc.format.badgeLabel))
            }
        } else if entry.isArchive {
            tab.enterArchive(at: entry.url)
        } else if entry.isDirectory {
            tab.navigate(to: entry.url)
        } else {
            NSWorkspace.shared.open(entry.url)
        }
    }
}
