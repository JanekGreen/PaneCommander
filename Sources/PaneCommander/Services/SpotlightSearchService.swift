import Foundation

enum SearchMode: String, CaseIterable, Sendable, Equatable {
    case spotlight
    case diskScan

    var title: String {
        switch self {
        case .spotlight: return L10n.text("search.mode.spotlight")
        case .diskScan: return L10n.text("search.mode.disk_scan")
        }
    }
}

struct SearchResultItem: Identifiable, Sendable, Equatable, Hashable {
    var id: String { url.standardizedFileURL.path }
    let url: URL
    let name: String
    let parentURL: URL
    let relativeDirectory: String
    let isDirectory: Bool
    let isHidden: Bool
    let size: Int64?
}

struct SearchProgressSnapshot: Sendable, Equatable {
    let items: [SearchResultItem]
    let isSearching: Bool
    let reachedLimit: Bool

    static let empty = SearchProgressSnapshot(items: [], isSearching: false, reachedLimit: false)
}

struct InlineDiskSearchSnapshot: Sendable {
    let entries: [FileEntry]
    let isSearching: Bool
    let reachedLimit: Bool

    static let empty = InlineDiskSearchSnapshot(entries: [], isSearching: false, reachedLimit: false)
}

@MainActor
final class SpotlightSearchSession {
    nonisolated static let defaultMaxResults = 200
    nonisolated static let defaultInlineMaxResults = 2_000

    nonisolated(unsafe) private var metadataQuery: NSMetadataQuery?
    nonisolated(unsafe) private var metadataObservers: [NSObjectProtocol] = []
    private var diskScanTask: Task<Void, Never>?
    private var generation: UInt64 = 0
    private var activeRootURL: URL?
    private var activeMaxResults: Int = SpotlightSearchSession.defaultMaxResults
    private var onUpdateHandler: ((SearchProgressSnapshot) -> Void)?

    deinit {
        for observer in metadataObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        metadataQuery?.stop()
    }

    func start(
        in rootURL: URL,
        query rawQuery: String,
        mode: SearchMode,
        maxResults: Int = SpotlightSearchSession.defaultMaxResults,
        onUpdate: @escaping @MainActor (SearchProgressSnapshot) -> Void
    ) {
        cancel()
        generation &+= 1
        let currentGen = generation

        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            onUpdate(.empty)
            return
        }

        let standardizedRoot = rootURL.standardizedFileURL
        activeRootURL = standardizedRoot
        activeMaxResults = maxResults
        onUpdateHandler = onUpdate

        onUpdate(SearchProgressSnapshot(items: [], isSearching: true, reachedLimit: false))

        switch mode {
        case .spotlight:
            startSpotlightQuery(rootURL: standardizedRoot, query: trimmed, generation: currentGen)
        case .diskScan:
            startDiskScan(rootURL: standardizedRoot, query: trimmed, maxResults: maxResults, generation: currentGen)
        }
    }

    func cancel() {
        generation &+= 1
        diskScanTask?.cancel()
        diskScanTask = nil

        for observer in metadataObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        metadataObservers.removeAll()

        if let metadataQuery {
            metadataQuery.stop()
            self.metadataQuery = nil
        }

        activeRootURL = nil
        onUpdateHandler = nil
    }

    // MARK: - Spotlight (NSMetadataQuery)

    private func startSpotlightQuery(rootURL: URL, query: String, generation: UInt64) {
        let mdQuery = NSMetadataQuery()
        mdQuery.searchScopes = [rootURL]
        mdQuery.predicate = Self.buildSpotlightPredicate(for: query)
        mdQuery.notificationBatchingInterval = 0.1

        let center = NotificationCenter.default
        let finishedObserver = center.addObserver(
            forName: .NSMetadataQueryDidFinishGathering,
            object: mdQuery,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.collectSpotlightResults(generation: generation, isFinished: true)
            }
        }
        let updateObserver = center.addObserver(
            forName: .NSMetadataQueryDidUpdate,
            object: mdQuery,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.collectSpotlightResults(generation: generation, isFinished: false)
            }
        }

        metadataObservers = [finishedObserver, updateObserver]
        metadataQuery = mdQuery
        mdQuery.start()
    }

    private func collectSpotlightResults(generation: UInt64, isFinished: Bool) {
        guard generation == self.generation,
              let mdQuery = metadataQuery,
              let rootURL = activeRootURL else {
            return
        }

        mdQuery.disableUpdates()
        let totalCount = mdQuery.resultCount
        var items: [SearchResultItem] = []
        items.reserveCapacity(min(totalCount, activeMaxResults))
        var reachedLimit = false

        for index in 0..<totalCount {
            if items.count >= activeMaxResults {
                reachedLimit = true
                break
            }
            guard let metadataItem = mdQuery.result(at: index) as? NSMetadataItem,
                  let path = metadataItem.value(forAttribute: NSMetadataItemPathKey) as? String else {
                continue
            }
            let url = URL(fileURLWithPath: path).standardizedFileURL
            if url == rootURL {
                continue
            }
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isHiddenKey, .fileSizeKey])
            let name = url.lastPathComponent
            let parentURL = url.deletingLastPathComponent().standardizedFileURL
            let relativeDir = Self.relativeDirectoryPath(of: parentURL, relativeTo: rootURL)
            let isDirectory = values?.isDirectory ?? false
            let isHidden = (values?.isHidden ?? false) || name.hasPrefix(".")
            let size = isDirectory ? nil : values?.fileSize.map(Int64.init)
            items.append(
                SearchResultItem(
                    url: url,
                    name: name,
                    parentURL: parentURL,
                    relativeDirectory: relativeDir,
                    isDirectory: isDirectory,
                    isHidden: isHidden,
                    size: size
                )
            )
        }
        mdQuery.enableUpdates()

        if isFinished || reachedLimit {
            mdQuery.stop()
        }

        onUpdateHandler?(
            SearchProgressSnapshot(
                items: items,
                isSearching: !isFinished && !reachedLimit,
                reachedLimit: reachedLimit
            )
        )
    }

    // MARK: - Disk Scan (FileManager.enumerator)

    private func startDiskScan(rootURL: URL, query: String, maxResults: Int, generation: UInt64) {
        let onBatch: @Sendable ([SearchResultItem]) -> Void = { [weak self] partialItems in
            guard let session = self else { return }
            Task { @MainActor in
                guard session.generation == generation else { return }
                session.onUpdateHandler?(
                    SearchProgressSnapshot(items: partialItems, isSearching: true, reachedLimit: false)
                )
            }
        }

        diskScanTask = Task.detached(priority: .userInitiated) { [weak self] in
            let snapshot = Self.enumerateDiskSync(
                in: rootURL,
                query: query,
                maxResults: maxResults,
                onBatch: onBatch
            )

            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self, self.generation == generation else { return }
                self.onUpdateHandler?(snapshot)
            }
        }
    }

    nonisolated static func scanDisk(
        in rootURL: URL,
        query: String,
        maxResults: Int = defaultMaxResults
    ) async -> SearchProgressSnapshot {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .empty
        }
        let standardizedRoot = rootURL.standardizedFileURL
        return await Task.detached(priority: .userInitiated) {
            enumerateDiskSync(in: standardizedRoot, query: trimmed, maxResults: maxResults, onBatch: nil)
        }.value
    }

    nonisolated private static func enumerateDiskSync(
        in rootURL: URL,
        query: String,
        maxResults: Int,
        onBatch: (@Sendable ([SearchResultItem]) -> Void)?
    ) -> SearchProgressSnapshot {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isHiddenKey, .fileSizeKey]
        guard let enumerator = FileManager.default.enumerator(
            at: rootURL,
            includingPropertiesForKeys: keys,
            options: [.skipsPackageDescendants]
        ) else {
            return SearchProgressSnapshot(items: [], isSearching: false, reachedLimit: false)
        }

        var results: [SearchResultItem] = []
        var reachedLimit = false
        var lastBatchCount = 0
        var lastBatchTime = Date()
        let matcher = makeMatcher(for: query)

        for case let candidateURL as URL in enumerator {
            if Task.isCancelled {
                return SearchProgressSnapshot(items: results, isSearching: false, reachedLimit: reachedLimit)
            }
            let url = candidateURL.standardizedFileURL
            let name = url.lastPathComponent
            guard matches(name: name, with: matcher) else {
                continue
            }

            let values = try? url.resourceValues(forKeys: Set(keys))
            let parentURL = url.deletingLastPathComponent().standardizedFileURL
            let relativeDir = relativeDirectoryPath(of: parentURL, relativeTo: rootURL)
            let isDirectory = values?.isDirectory ?? false
            let isHidden = (values?.isHidden ?? false) || name.hasPrefix(".")
            let size = isDirectory ? nil : values?.fileSize.map(Int64.init)

            results.append(
                SearchResultItem(
                    url: url,
                    name: name,
                    parentURL: parentURL,
                    relativeDirectory: relativeDir,
                    isDirectory: isDirectory,
                    isHidden: isHidden,
                    size: size
                )
            )

            if results.count >= maxResults {
                reachedLimit = true
                break
            }

            if let onBatch {
                let now = Date()
                if results.count - lastBatchCount >= 20 || now.timeIntervalSince(lastBatchTime) >= 0.12 {
                    lastBatchCount = results.count
                    lastBatchTime = now
                    onBatch(results)
                }
            }
        }

        return SearchProgressSnapshot(items: results, isSearching: false, reachedLimit: reachedLimit)
    }

    nonisolated static func scanDiskFileEntries(
        in rootURL: URL,
        query rawQuery: String,
        maxResults: Int = defaultInlineMaxResults,
        onBatch: (@Sendable ([FileEntry]) -> Void)? = nil
    ) -> InlineDiskSearchSnapshot {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .empty
        }
        let standardizedRoot = rootURL.standardizedFileURL
        guard let enumerator = FileManager.default.enumerator(
            at: standardizedRoot,
            includingPropertiesForKeys: FileEntry.preloadedResourceKeys,
            options: [.skipsPackageDescendants]
        ) else {
            return InlineDiskSearchSnapshot(entries: [], isSearching: false, reachedLimit: false)
        }

        var results: [FileEntry] = []
        var reachedLimit = false
        var lastBatchCount = 0
        var lastBatchTime = Date()
        let matcher = makeMatcher(for: trimmed)

        for case let candidateURL as URL in enumerator {
            if Task.isCancelled {
                return InlineDiskSearchSnapshot(entries: results, isSearching: false, reachedLimit: reachedLimit)
            }
            let name = candidateURL.lastPathComponent
            guard matches(name: name, with: matcher) else {
                continue
            }

            results.append(FileEntry.from(url: candidateURL))

            if results.count >= maxResults {
                reachedLimit = true
                break
            }

            if let onBatch {
                let now = Date()
                if results.count - lastBatchCount >= 25 || now.timeIntervalSince(lastBatchTime) >= 0.12 {
                    lastBatchCount = results.count
                    lastBatchTime = now
                    onBatch(results)
                }
            }
        }

        return InlineDiskSearchSnapshot(entries: results, isSearching: false, reachedLimit: reachedLimit)
    }

    // MARK: - Helpers

    nonisolated static func buildSpotlightPredicate(for rawQuery: String) -> NSPredicate {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.contains("*") || trimmed.contains("?") {
            return NSPredicate(format: "kMDItemFSName LIKE[cd] %@", trimmed)
        }
        return NSPredicate(format: "kMDItemFSName CONTAINS[cd] %@", trimmed)
    }

    nonisolated static func matchesQuery(name: String, query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return matches(name: name, with: makeMatcher(for: trimmed))
    }

    private enum QueryMatcher {
        case substring(String)
        case regex(NSRegularExpression)
    }

    nonisolated private static func makeMatcher(for query: String) -> QueryMatcher {
        let normalizedQuery = query.precomposedStringWithCanonicalMapping
        if normalizedQuery.contains("*") || normalizedQuery.contains("?") {
            var pattern = "^"
            for char in normalizedQuery {
                switch char {
                case "*":
                    pattern += ".*"
                case "?":
                    pattern += "."
                default:
                    pattern += NSRegularExpression.escapedPattern(for: String(char))
                }
            }
            pattern += "$"
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                return .regex(regex)
            }
        }
        return .substring(normalizedQuery.lowercased())
    }

    nonisolated private static func matches(name: String, with matcher: QueryMatcher) -> Bool {
        let normalizedName = name.precomposedStringWithCanonicalMapping
        switch matcher {
        case .substring(let lowerNeedle):
            return normalizedName.lowercased().contains(lowerNeedle)
        case .regex(let regex):
            let range = NSRange(normalizedName.startIndex..<normalizedName.endIndex, in: normalizedName)
            return regex.firstMatch(in: normalizedName, options: [], range: range) != nil
        }
    }

    nonisolated static func relativeDirectoryPath(of parentURL: URL, relativeTo rootURL: URL) -> String {
        let parentPath = parentURL.standardizedFileURL.path
        let rootPath = rootURL.standardizedFileURL.path
        if parentPath == rootPath {
            return "."
        }
        if parentPath.hasPrefix(rootPath + "/") {
            return String(parentPath.dropFirst(rootPath.count + 1))
        }
        return BookmarkFormatting.shortPath(parentPath)
    }

    nonisolated static func relativeItemPath(of itemURL: URL, relativeTo rootURL: URL) -> String {
        let itemPath = itemURL.standardizedFileURL.path
        let rootPath = rootURL.standardizedFileURL.path
        if rootPath == "/" {
            if itemPath.hasPrefix("/") && itemPath.count > 1 {
                return String(itemPath.dropFirst())
            }
            return itemPath
        }
        if itemPath.hasPrefix(rootPath + "/") {
            return String(itemPath.dropFirst(rootPath.count + 1))
        }
        return BookmarkFormatting.shortPath(itemPath)
    }
}
