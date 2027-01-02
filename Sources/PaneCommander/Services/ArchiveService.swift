import Foundation

struct ArchiveEntry: Sendable, Equatable, Hashable {
    let path: String
    let isDirectory: Bool
    let uncompressedSize: Int64
    let modifiedAt: Date?
}

enum ArchiveBackend: Sendable {
    case automatic
    case unar
    case bsdtar
}

enum ArchiveError: LocalizedError, Sendable, Equatable {
    case unreadableArchive(String)
    case invalidArchiveFormat(String)
    case processFailed(tool: String, message: String)
    case invalidArchiveEntryPath(String)
    case emptySelection
    case notASupportedArchive(String)
    case passwordProtectedArchive(String)

    var errorDescription: String? {
        switch self {
        case .unreadableArchive(let path):
            return L10n.format("error.archive.unreadable", path)
        case .invalidArchiveFormat(let reason):
            return L10n.format("error.archive.invalid_format", reason)
        case .processFailed(let tool, let message):
            let detail = message.trimmingCharacters(in: .whitespacesAndNewlines)
            return detail.isEmpty
                ? L10n.format("error.archive.process_failed_empty", tool)
                : L10n.format("error.archive.process_failed", tool, detail)
        case .invalidArchiveEntryPath(let path):
            return L10n.format("error.archive.unsafe_path", path)
        case .emptySelection:
            return L10n.text("error.archive.empty_selection")
        case .notASupportedArchive(let name):
            return L10n.format("error.archive.unsupported", name)
        case .passwordProtectedArchive(let name):
            return L10n.format("error.archive.password_protected", name)
        }
    }
}

enum ArchiveService {
    private static let eocdSignature: UInt32 = 0x06054b50
    private static let zip64LocatorSignature: UInt32 = 0x07064b50
    private static let zip64EOCDSignature: UInt32 = 0x06064b50
    private static let centralDirSignature: UInt32 = 0x02014b50
    private static let maxEOCDSearchBytes: UInt64 = 65_557 // 22 + 65535

    private static let zipToolURL = URL(fileURLWithPath: "/usr/bin/zip")
    private static let unzipToolURL = URL(fileURLWithPath: "/usr/bin/unzip")
    private static let dittoToolURL = URL(fileURLWithPath: "/usr/bin/ditto")
    private static let bsdtarToolURL = URL(fileURLWithPath: "/usr/bin/bsdtar")

    // MARK: - Tool Resolution

    static func resolveTool(named name: String) -> URL? {
        let fm = FileManager.default
        var candidates: [URL] = []

        if let mainURL = Bundle.main.url(forResource: name, withExtension: nil, subdirectory: "bin") {
            candidates.append(mainURL)
        }
        if let moduleURL = Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "bin") {
            candidates.append(moduleURL)
        }
        candidates.append(URL(fileURLWithPath: "/opt/homebrew/bin/\(name)"))
        candidates.append(URL(fileURLWithPath: "/usr/local/bin/\(name)"))

        for candidate in candidates {
            if fm.isExecutableFile(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }

    // MARK: - Unified Archive Listing

    static func listAllEntries(
        in archiveURL: URL,
        backend: ArchiveBackend = .automatic
    ) throws -> [ArchiveEntry] {
        let standardized = archiveURL.standardizedFileURL
        guard let format = ArchiveFormat.detect(for: standardized) else {
            throw ArchiveError.notASupportedArchive(standardized.lastPathComponent)
        }

        switch format {
        case .zip:
            return try listAllZipEntries(in: standardized)
        case .rar, .sevenZip, .tarGz:
            return try listAllExternalEntries(in: standardized, format: format, backend: backend).map(\.entry)
        }
    }

    static func listDirectory(
        in archiveURL: URL,
        innerPath: String,
        backend: ArchiveBackend = .automatic
    ) throws -> [FileEntry] {
        let allEntries = try listAllEntries(in: archiveURL, backend: backend)
        let normalizedPrefix = ArchiveLocation.normalize(innerPath)
        let prefixWithSlash = normalizedPrefix.isEmpty ? "" : "\(normalizedPrefix)/"

        var resultByName: [String: FileEntry] = [:]

        for entry in allEntries {
            let relative: String
            if prefixWithSlash.isEmpty {
                relative = entry.path
            } else {
                guard entry.path.hasPrefix(prefixWithSlash) else { continue }
                relative = String(entry.path.dropFirst(prefixWithSlash.count))
            }

            guard !relative.isEmpty else { continue }
            if let slashIdx = relative.firstIndex(of: "/") {
                let childDirName = String(relative[..<slashIdx])
                guard !childDirName.isEmpty else { continue }
                let childPath = prefixWithSlash.isEmpty ? childDirName : "\(prefixWithSlash)\(childDirName)"
                if resultByName[childDirName] == nil {
                    resultByName[childDirName] = FileEntry.archiveEntry(
                        archiveURL: archiveURL,
                        entryPath: childPath,
                        name: childDirName,
                        size: 0,
                        modifiedAt: entry.modifiedAt,
                        isDirectory: true
                    )
                }
            } else {
                let childPath = prefixWithSlash.isEmpty ? relative : "\(prefixWithSlash)\(relative)"
                // Prefer explicit directory entry if both exist.
                if let existing = resultByName[relative], existing.isDirectory && !entry.isDirectory {
                    continue
                }
                resultByName[relative] = FileEntry.archiveEntry(
                    archiveURL: archiveURL,
                    entryPath: childPath,
                    name: relative,
                    size: entry.uncompressedSize,
                    modifiedAt: entry.modifiedAt,
                    isDirectory: entry.isDirectory
                )
            }
        }

        return Array(resultByName.values)
    }

    // MARK: - External Archive Metadata Helpers (lsar JSON & bsdtar)

    private struct ExternalEntryRecord: Sendable {
        let entry: ArchiveEntry
        let rawPath: String
        let index: Int?
        let isEncrypted: Bool
    }

    private static func shouldPreferUnar(for format: ArchiveFormat, backend: ArchiveBackend) -> Bool {
        switch backend {
        case .bsdtar:
            return false
        case .unar:
            return true
        case .automatic:
            return format == .rar || format == .sevenZip
        }
    }

    private static func listAllExternalEntries(
        in archiveURL: URL,
        format: ArchiveFormat,
        backend: ArchiveBackend
    ) throws -> [ExternalEntryRecord] {
        guard FileManager.default.fileExists(atPath: archiveURL.path) else {
            throw ArchiveError.unreadableArchive(archiveURL.lastPathComponent)
        }

        if shouldPreferUnar(for: format, backend: backend), let lsarURL = resolveTool(named: "lsar") {
            return try listEntriesWithLsar(lsarURL: lsarURL, archiveURL: archiveURL)
        }
        return try listEntriesWithBsdtar(archiveURL: archiveURL)
    }

    private static func listEntriesWithLsar(
        lsarURL: URL,
        archiveURL: URL
    ) throws -> [ExternalEntryRecord] {
        let result = try runProcessSync(
            executableURL: lsarURL,
            arguments: ["-json", "-jss", archiveURL.path],
            currentDirectoryURL: nil
        )

        if result.exitCode != 0 {
            let errText = decodeUTF8OrLatin1(result.stderr.isEmpty ? result.stdout : result.stderr)
            if isPasswordErrorMessage(errText) {
                throw ArchiveError.passwordProtectedArchive(archiveURL.lastPathComponent)
            }
            throw ArchiveError.processFailed(tool: "lsar", message: errText)
        }

        guard let jsonObject = try? JSONSerialization.jsonObject(with: result.stdout) as? [String: Any],
              let contents = jsonObject["lsarContents"] as? [[String: Any]] else {
            let fallbackText = decodeUTF8OrLatin1(result.stderr.isEmpty ? result.stdout : result.stderr)
            if isPasswordErrorMessage(fallbackText) {
                throw ArchiveError.passwordProtectedArchive(archiveURL.lastPathComponent)
            }
            throw ArchiveError.invalidArchiveFormat(L10n.text("error.archive.lsar_parse"))
        }

        var records: [ExternalEntryRecord] = []
        records.reserveCapacity(contents.count)

        for item in contents {
            if parseJSONBool(item["XADIsResourceFork"]) {
                continue
            }
            guard let rawName = item["XADFileName"] as? String else { continue }
            let slashNormalizedRaw = rawName.replacingOccurrences(of: "\\", with: "/")
            let isDirFlag = parseJSONBool(item["XADIsDirectory"])
            let isDirectory = isDirFlag || slashNormalizedRaw.hasSuffix("/")
            let normalized = ArchiveLocation.normalize(slashNormalizedRaw).precomposedStringWithCanonicalMapping
            guard !normalized.isEmpty else { continue }
            guard !isUnsafeRelativePath(normalized) else { continue }
            if normalized == "__MACOSX" || normalized.hasPrefix("__MACOSX/") {
                continue
            }

            let fileSize = parseJSONInt64(item["XADFileSize"]) ?? 0
            let modDate = (item["XADLastModificationDate"] as? String).flatMap(parseLsarDate)
            let index = parseJSONInt(item["XADIndex"])
            let isEncrypted = parseJSONBool(item["XADIsEncrypted"])

            records.append(
                ExternalEntryRecord(
                    entry: ArchiveEntry(
                        path: normalized,
                        isDirectory: isDirectory,
                        uncompressedSize: isDirectory ? 0 : max(0, fileSize),
                        modifiedAt: modDate
                    ),
                    rawPath: rawName,
                    index: index,
                    isEncrypted: isEncrypted
                )
            )
        }

        return records
    }

    private static func listEntriesWithBsdtar(archiveURL: URL) throws -> [ExternalEntryRecord] {
        let result = try runProcessSync(
            executableURL: bsdtarToolURL,
            arguments: ["-tvf", archiveURL.path],
            currentDirectoryURL: nil
        )

        if result.exitCode != 0 {
            let errText = decodeUTF8OrLatin1(result.stderr.isEmpty ? result.stdout : result.stderr)
            if isPasswordErrorMessage(errText) {
                throw ArchiveError.passwordProtectedArchive(archiveURL.lastPathComponent)
            }
            throw ArchiveError.processFailed(tool: "bsdtar", message: errText)
        }

        let outputText = decodeUTF8OrLatin1(result.stdout)
        let lines = outputText.split(whereSeparator: \.isNewline)
        var records: [ExternalEntryRecord] = []
        records.reserveCapacity(lines.count)

        for line in lines {
            if let record = parseBsdtarVerboseLine(String(line)) {
                records.append(record)
            }
        }

        return records
    }

    private static func parseBsdtarVerboseLine(_ line: String) -> ExternalEntryRecord? {
        // Format examples:
        // drwxr-xr-x  0 0      0           0 Jan  1 18:35 Podkatalog/
        // -rw-r--r--  0 0      0          14 Jan  1  2027 zażółć.txt
        // -rw-r--r--  0 user   staff     128 01 Jan 18:35 raport [2027].txt
        let pattern = #"^([dlbcps\-][rwxstST\-]{9}[+@.]?)\s+\d+\s+\S+\s+\S+\s+(\d+)\s+([A-Za-z]{3}\s+\d{1,2}\s+(?:\d{4}|\d{1,2}:\d{2})|\d{1,2}\s+[A-Za-z]{3}\s+(?:\d{4}|\d{1,2}:\d{2}))\s+(.+)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              let modeRange = Range(match.range(at: 1), in: line),
              let sizeRange = Range(match.range(at: 2), in: line),
              let dateRange = Range(match.range(at: 3), in: line),
              let pathRange = Range(match.range(at: 4), in: line) else {
            return nil
        }

        let mode = String(line[modeRange])
        let size = Int64(line[sizeRange]) ?? 0
        let dateStr = String(line[dateRange])
        var rawPath = String(line[pathRange])
        if mode.hasPrefix("l"), let arrowRange = rawPath.range(of: " -> ") {
            rawPath = String(rawPath[..<arrowRange.lowerBound])
        }
        let slashNormalizedRaw = rawPath.replacingOccurrences(of: "\\", with: "/")
        let isDirectory = mode.hasPrefix("d") || slashNormalizedRaw.hasSuffix("/")
        let normalized = ArchiveLocation.normalize(slashNormalizedRaw).precomposedStringWithCanonicalMapping
        guard !normalized.isEmpty else { return nil }
        guard !isUnsafeRelativePath(normalized) else { return nil }
        if normalized == "__MACOSX" || normalized.hasPrefix("__MACOSX/") {
            return nil
        }

        let modDate = parseBsdtarDate(dateStr)

        return ExternalEntryRecord(
            entry: ArchiveEntry(
                path: normalized,
                isDirectory: isDirectory,
                uncompressedSize: isDirectory ? 0 : max(0, size),
                modifiedAt: modDate
            ),
            rawPath: rawPath,
            index: nil,
            isEncrypted: false
        )
    }

    // MARK: - ZIP Central Directory Reader (Pure Swift, ZIP + ZIP64 + UTF-8)

    private static func listAllZipEntries(in archiveURL: URL) throws -> [ArchiveEntry] {
        guard let handle = try? FileHandle(forReadingFrom: archiveURL) else {
            throw ArchiveError.unreadableArchive(archiveURL.lastPathComponent)
        }
        defer { try? handle.close() }

        let fileSize = try handle.seekToEnd()
        guard fileSize >= 22 else {
            throw ArchiveError.invalidArchiveFormat(L10n.text("error.archive.too_small"))
        }

        let tailLength = min(fileSize, maxEOCDSearchBytes)
        let tailOffset = fileSize - tailLength
        try handle.seek(toOffset: tailOffset)
        guard let tailData = try handle.read(upToCount: Int(tailLength)), tailData.count >= 22 else {
            throw ArchiveError.unreadableArchive(archiveURL.lastPathComponent)
        }

        // Scan backwards for EOCD signature.
        var eocdIndex: Int?
        var cursor = tailData.count - 22
        while cursor >= 0 {
            if readUInt32LE(tailData, at: cursor) == eocdSignature {
                let commentLength = Int(readUInt16LE(tailData, at: cursor + 20))
                if cursor + 22 + commentLength == tailData.count {
                    eocdIndex = cursor
                    break
                }
            }
            if cursor == 0 { break }
            cursor -= 1
        }

        guard let eocdIndex else {
            throw ArchiveError.invalidArchiveFormat(L10n.text("error.archive.no_eocd"))
        }

        var totalEntries = UInt64(readUInt16LE(tailData, at: eocdIndex + 10))
        var cdSize = UInt64(readUInt32LE(tailData, at: eocdIndex + 12))
        var cdOffset = UInt64(readUInt32LE(tailData, at: eocdIndex + 16))

        // Check for ZIP64 EOCD Locator (20 bytes before EOCD).
        let needsZip64 = totalEntries == 0xFFFF || cdSize == 0xFFFF_FFFF || cdOffset == 0xFFFF_FFFF
        if needsZip64 {
            let eocdAbsOffset = tailOffset + UInt64(eocdIndex)
            if eocdAbsOffset >= 20 {
                try handle.seek(toOffset: eocdAbsOffset - 20)
                if let locator = try handle.read(upToCount: 20),
                   locator.count == 20,
                   readUInt32LE(locator, at: 0) == zip64LocatorSignature {
                    let zip64EOCDOffset = readUInt64LE(locator, at: 8)
                    try handle.seek(toOffset: zip64EOCDOffset)
                    if let record = try handle.read(upToCount: 56),
                       record.count == 56,
                       readUInt32LE(record, at: 0) == zip64EOCDSignature {
                        totalEntries = readUInt64LE(record, at: 32)
                        cdSize = readUInt64LE(record, at: 40)
                        cdOffset = readUInt64LE(record, at: 48)
                    }
                }
            }
        }

        if totalEntries == 0 || cdSize == 0 {
            return []
        }

        guard cdOffset <= fileSize, cdSize <= fileSize - cdOffset else {
            throw ArchiveError.invalidArchiveFormat(L10n.text("error.archive.corrupt_cd"))
        }

        try handle.seek(toOffset: cdOffset)
        guard let cdData = try handle.read(upToCount: Int(cdSize)) else {
            throw ArchiveError.unreadableArchive(archiveURL.lastPathComponent)
        }

        var entries: [ArchiveEntry] = []
        entries.reserveCapacity(Int(min(totalEntries, 50_000)))
        var pos = 0

        while pos + 46 <= cdData.count && UInt64(entries.count) < totalEntries {
            guard readUInt32LE(cdData, at: pos) == centralDirSignature else {
                break
            }

            let flags = readUInt16LE(cdData, at: pos + 8)
            let modTime = readUInt16LE(cdData, at: pos + 12)
            let modDate = readUInt16LE(cdData, at: pos + 14)
            let rawCompSize = readUInt32LE(cdData, at: pos + 20)
            let rawUncompSize = readUInt32LE(cdData, at: pos + 24)
            let nameLen = Int(readUInt16LE(cdData, at: pos + 28))
            let extraLen = Int(readUInt16LE(cdData, at: pos + 30))
            let commentLen = Int(readUInt16LE(cdData, at: pos + 32))
            let rawLocalOffset = readUInt32LE(cdData, at: pos + 42)

            let nameStart = pos + 46
            let extraStart = nameStart + nameLen
            let nextHeader = extraStart + extraLen + commentLen
            guard nextHeader <= cdData.count else { break }

            let nameSlice = cdData.subdata(in: nameStart..<extraStart)
            let isUTF8 = (flags & 0x0800) != 0
            let rawName = decodeEntryName(nameSlice, isUTF8: isUTF8)

            var uncompSize = Int64(rawUncompSize)
            if rawUncompSize == 0xFFFF_FFFF && extraLen > 0 {
                let extraSlice = cdData.subdata(in: extraStart..<(extraStart + extraLen))
                if let zip64Size = parseZip64UncompressedSize(
                    from: extraSlice,
                    needsUncomp: rawUncompSize == 0xFFFF_FFFF,
                    needsComp: rawCompSize == 0xFFFF_FFFF,
                    needsOffset: rawLocalOffset == 0xFFFF_FFFF
                ) {
                    uncompSize = Int64(min(zip64Size, UInt64(Int64.max)))
                }
            }

            pos = nextHeader

            let isDirectory = rawName.hasSuffix("/")
            let normalized = ArchiveLocation.normalize(rawName)
            guard !normalized.isEmpty else { continue }
            guard !isUnsafeRelativePath(normalized) else { continue }
            if normalized == "__MACOSX" || normalized.hasPrefix("__MACOSX/") {
                continue
            }

            entries.append(
                ArchiveEntry(
                    path: normalized,
                    isDirectory: isDirectory,
                    uncompressedSize: isDirectory ? 0 : uncompSize,
                    modifiedAt: parseDOSDate(date: modDate, time: modTime)
                )
            )
        }

        return entries
    }

    // MARK: - Pack / Unpack / Extract

    static func packToZip(sources: [URL], destinationZipURL: URL) async throws {
        let fm = FileManager.default
        let standardizedSources = sources.map(\.standardizedFileURL)
        guard !standardizedSources.isEmpty else {
            throw ArchiveError.emptySelection
        }

        let destURL = destinationZipURL.standardizedFileURL
        let destParent = destURL.deletingLastPathComponent()
        try fm.createDirectory(at: destParent, withIntermediateDirectories: true)

        let parentComponentsList = standardizedSources.map {
            $0.deletingLastPathComponent().standardizedFileURL.pathComponents
        }
        var commonComponents = parentComponentsList[0]
        for components in parentComponentsList.dropFirst() {
            let limit = min(commonComponents.count, components.count)
            var matched = 0
            while matched < limit && commonComponents[matched] == components[matched] {
                matched += 1
            }
            commonComponents = Array(commonComponents.prefix(matched))
        }
        let baseDir = (commonComponents.isEmpty ? URL(fileURLWithPath: "/", isDirectory: true) : NSURL.fileURL(withPathComponents: commonComponents)!)
            .standardizedFileURL
        let basePath = baseDir.path
        let basePrefix = basePath == "/" ? "/" : basePath + "/"
        let relativeNames = standardizedSources.map { source -> String in
            let path = source.path
            if path.hasPrefix(basePrefix) {
                return String(path.dropFirst(basePrefix.count))
            }
            return source.lastPathComponent
        }
        let tempZipURL = destParent
            .appendingPathComponent(".panecommander-\(UUID().uuidString).zip")
            .standardizedFileURL
        defer {
            try? fm.removeItem(at: tempZipURL)
        }

        let args = ["-r", "-y", "-q", tempZipURL.path, "--"] + relativeNames
        do {
            try await runProcess(
                executableURL: zipToolURL,
                arguments: args,
                currentDirectoryURL: baseDir,
                toolName: "zip"
            )
            try Task.checkCancellation()
            if fm.fileExists(atPath: destURL.path) {
                try fm.removeItem(at: destURL)
            }
            try fm.moveItem(at: tempZipURL, to: destURL)
        } catch {
            try? fm.removeItem(at: tempZipURL)
            throw error
        }
    }

    static func extractArchive(
        _ archiveURL: URL,
        to destinationDirectory: URL,
        backend: ArchiveBackend = .automatic
    ) async throws {
        let fm = FileManager.default
        let standardizedArchive = archiveURL.standardizedFileURL
        guard fm.fileExists(atPath: standardizedArchive.path) else {
            throw ArchiveError.unreadableArchive(standardizedArchive.lastPathComponent)
        }
        guard let format = ArchiveFormat.detect(for: standardizedArchive) else {
            throw ArchiveError.notASupportedArchive(standardizedArchive.lastPathComponent)
        }

        let destDir = destinationDirectory.standardizedFileURL
        try fm.createDirectory(at: destDir, withIntermediateDirectories: true)

        switch format {
        case .zip:
            try await runProcess(
                executableURL: dittoToolURL,
                arguments: ["-x", "-k", standardizedArchive.path, destDir.path],
                currentDirectoryURL: nil,
                toolName: "ditto"
            )

        case .rar, .sevenZip, .tarGz:
            if shouldPreferUnar(for: format, backend: backend), let unarURL = resolveTool(named: "unar") {
                if let lsarURL = resolveTool(named: "lsar") {
                    let records = try listEntriesWithLsar(lsarURL: lsarURL, archiveURL: standardizedArchive)
                    if records.contains(where: \.isEncrypted) {
                        throw ArchiveError.passwordProtectedArchive(standardizedArchive.lastPathComponent)
                    }
                }
                do {
                    try await runProcess(
                        executableURL: unarURL,
                        arguments: [
                            "-force-overwrite",
                            "-no-directory",
                            "-quiet",
                            "-password", "",
                            "-output-directory", destDir.path,
                            standardizedArchive.path
                        ],
                        currentDirectoryURL: nil,
                        toolName: "unar"
                    )
                } catch ArchiveError.processFailed(_, let message) where isPasswordErrorMessage(message) {
                    throw ArchiveError.passwordProtectedArchive(standardizedArchive.lastPathComponent)
                }
            } else {
                do {
                    try await runProcess(
                        executableURL: bsdtarToolURL,
                        arguments: ["-xf", standardizedArchive.path, "-C", destDir.path],
                        currentDirectoryURL: nil,
                        toolName: "bsdtar"
                    )
                } catch ArchiveError.processFailed(_, let message) where isPasswordErrorMessage(message) {
                    throw ArchiveError.passwordProtectedArchive(standardizedArchive.lastPathComponent)
                }
            }
        }
    }

    static func extractEntries(
        _ entryPaths: [String],
        from archiveURL: URL,
        to destinationDirectory: URL,
        conflictResolution: NameConflictResolution,
        backend: ArchiveBackend = .automatic
    ) async throws {
        let fm = FileManager.default
        let standardizedArchive = archiveURL.standardizedFileURL
        guard let format = ArchiveFormat.detect(for: standardizedArchive) else {
            throw ArchiveError.notASupportedArchive(standardizedArchive.lastPathComponent)
        }

        let destDir = destinationDirectory.standardizedFileURL
        try fm.createDirectory(at: destDir, withIntermediateDirectories: true)

        let normalizedTargets = try entryPaths.map { raw -> String in
            let normalized = ArchiveLocation.normalize(raw)
            guard !normalized.isEmpty, !isUnsafeRelativePath(normalized) else {
                throw ArchiveError.invalidArchiveEntryPath(raw)
            }
            return normalized
        }
        guard !normalizedTargets.isEmpty else {
            throw ArchiveError.emptySelection
        }

        let stagingDir = fm.temporaryDirectory
            .appendingPathComponent("PaneCommanderArchiveExtract-\(UUID().uuidString)", isDirectory: true)
            .standardizedFileURL
        try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        defer {
            try? fm.removeItem(at: stagingDir)
        }

        var expectedVirtualDirs: [String] = []

        switch format {
        case .zip:
            let allEntries = try listAllZipEntries(in: standardizedArchive)
            var patterns: [String] = []

            for target in normalizedTargets {
                let prefix = "\(target)/"
                let matchingChildren = allEntries.filter { $0.path == target || $0.path.hasPrefix(prefix) }
                let hasSubtree = matchingChildren.contains { $0.path.hasPrefix(prefix) }
                if hasSubtree {
                    expectedVirtualDirs.append(target)
                    for match in matchingChildren {
                        patterns.append(escapeUnzipPattern(match.path + (match.isDirectory ? "/" : "")))
                    }
                } else if let exact = matchingChildren.first(where: { $0.path == target }) {
                    if exact.isDirectory {
                        expectedVirtualDirs.append(target)
                    }
                    patterns.append(escapeUnzipPattern(exact.path + (exact.isDirectory ? "/" : "")))
                } else {
                    expectedVirtualDirs.append(target)
                    patterns.append(escapeUnzipPattern(target))
                }
            }

            if !patterns.isEmpty {
                let uniquePatterns = Array(Set(patterns)).sorted()
                try await runProcess(
                    executableURL: unzipToolURL,
                    arguments: ["-qq", "-o", standardizedArchive.path] + uniquePatterns + ["-d", stagingDir.path],
                    currentDirectoryURL: nil,
                    toolName: "unzip",
                    allowedExitCodes: [0, 11] // 11 = warning/caution when optional dir marker absent
                )
            }

        case .rar, .sevenZip, .tarGz:
            let useUnar = shouldPreferUnar(for: format, backend: backend)
                && resolveTool(named: "unar") != nil
                && resolveTool(named: "lsar") != nil

            if useUnar, let unarURL = resolveTool(named: "unar"), let lsarURL = resolveTool(named: "lsar") {
                let allRecords = try listEntriesWithLsar(lsarURL: lsarURL, archiveURL: standardizedArchive)
                var matchedIndices: [Int] = []
                var seenIndices: Set<Int> = []

                for target in normalizedTargets {
                    let prefix = "\(target)/"
                    let matches = allRecords.filter { $0.entry.path == target || $0.entry.path.hasPrefix(prefix) }
                    if matches.contains(where: \.isEncrypted) {
                        throw ArchiveError.passwordProtectedArchive(standardizedArchive.lastPathComponent)
                    }
                    let hasSubtree = matches.contains { $0.entry.path.hasPrefix(prefix) }
                    if hasSubtree || matches.first(where: { $0.entry.path == target })?.entry.isDirectory == true {
                        expectedVirtualDirs.append(target)
                    }
                    for match in matches {
                        if let idx = match.index, seenIndices.insert(idx).inserted {
                            matchedIndices.append(idx)
                        }
                    }
                }

                if !matchedIndices.isEmpty {
                    let indexArgs = matchedIndices.sorted().map(String.init)
                    do {
                        try await runProcess(
                            executableURL: unarURL,
                            arguments: [
                                "-indexes",
                                "-force-overwrite",
                                "-no-directory",
                                "-quiet",
                                "-password", "",
                                "-output-directory", stagingDir.path,
                                standardizedArchive.path
                            ] + indexArgs,
                            currentDirectoryURL: nil,
                            toolName: "unar"
                        )
                    } catch ArchiveError.processFailed(_, let message) where isPasswordErrorMessage(message) {
                        throw ArchiveError.passwordProtectedArchive(standardizedArchive.lastPathComponent)
                    }
                }
            } else {
                let allRecords = try listEntriesWithBsdtar(archiveURL: standardizedArchive)
                var matchedRawPaths: [String] = []
                var seenRawPaths: Set<String> = []

                for target in normalizedTargets {
                    let prefix = "\(target)/"
                    let matches = allRecords.filter { $0.entry.path == target || $0.entry.path.hasPrefix(prefix) }
                    let hasSubtree = matches.contains { $0.entry.path.hasPrefix(prefix) }
                    if hasSubtree || matches.first(where: { $0.entry.path == target })?.entry.isDirectory == true {
                        expectedVirtualDirs.append(target)
                    }
                    for match in matches {
                        if seenRawPaths.insert(match.rawPath).inserted {
                            matchedRawPaths.append(match.rawPath)
                        }
                    }
                }

                if !matchedRawPaths.isEmpty {
                    do {
                        try await runProcess(
                            executableURL: bsdtarToolURL,
                            arguments: ["-xf", standardizedArchive.path, "-C", stagingDir.path, "--"] + matchedRawPaths.map(escapeUnzipPattern),
                            currentDirectoryURL: nil,
                            toolName: "bsdtar"
                        )
                    } catch ArchiveError.processFailed(_, let message) where isPasswordErrorMessage(message) {
                        throw ArchiveError.passwordProtectedArchive(standardizedArchive.lastPathComponent)
                    }
                }
            }
        }

        try moveStagedEntries(
            normalizedTargets: normalizedTargets,
            expectedVirtualDirs: expectedVirtualDirs,
            stagingDir: stagingDir,
            destinationDirectory: destDir,
            conflictResolution: conflictResolution
        )
    }

    private static func moveStagedEntries(
        normalizedTargets: [String],
        expectedVirtualDirs: [String],
        stagingDir: URL,
        destinationDirectory: URL,
        conflictResolution: NameConflictResolution
    ) throws {
        let fm = FileManager.default

        for dirPath in expectedVirtualDirs {
            let dirURL = stagingDir.appendingPathComponent(dirPath, isDirectory: true)
            if !fm.fileExists(atPath: dirURL.path) {
                try fm.createDirectory(at: dirURL, withIntermediateDirectories: true)
            }
        }

        for target in normalizedTargets {
            try Task.checkCancellation()
            let stagedURL = stagingDir.appendingPathComponent(target).standardizedFileURL
            guard fm.fileExists(atPath: stagedURL.path) else { continue }

            let name = stagedURL.lastPathComponent
            var destURL = destinationDirectory.appendingPathComponent(name).standardizedFileURL

            if fm.fileExists(atPath: destURL.path) {
                switch conflictResolution {
                case .skip:
                    continue
                case .keepBoth:
                    destURL = FileOperationHelpers.uniqueDestinationURL(for: destURL)
                case .overwrite:
                    try fm.removeItem(at: destURL)
                }
            }

            try fm.moveItem(at: stagedURL, to: destURL)
        }
    }

    // MARK: - Subprocess Helpers (Deadlock-Free Pipe Draining + Cancellation)

    private struct ProcessOutput: Sendable {
        let stdout: Data
        let stderr: Data
        let exitCode: Int32
    }

    private final class ProcessBox: @unchecked Sendable {
        private let lock = NSLock()
        private var process: Process?

        func set(_ process: Process?) {
            lock.lock()
            self.process = process
            lock.unlock()
        }

        func terminateIfRunning() {
            lock.lock()
            let active = process
            lock.unlock()
            if let active, active.isRunning {
                active.terminate()
            }
        }
    }

    private final class DataBox: @unchecked Sendable {
        var data = Data()
    }

    private static func runProcessSync(
        executableURL: URL,
        arguments: [String],
        currentDirectoryURL: URL?,
        box: ProcessBox? = nil,
        checkCancellation: Bool = false
    ) throws -> ProcessOutput {
        let process = Process()
        process.executableURL = executableURL
        process.arguments = arguments
        process.currentDirectoryURL = currentDirectoryURL
        process.standardInput = FileHandle.nullDevice

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        box?.set(process)
        defer { box?.set(nil) }

        try process.run()
        if checkCancellation && Task.isCancelled {
            process.terminate()
        }

        let stderrBox = DataBox()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            stderrBox.data = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }

        let stdoutData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        group.wait()
        process.waitUntilExit()

        return ProcessOutput(
            stdout: stdoutData,
            stderr: stderrBox.data,
            exitCode: process.terminationStatus
        )
    }

    private static func runProcess(
        executableURL: URL,
        arguments: [String],
        currentDirectoryURL: URL?,
        toolName: String,
        allowedExitCodes: Set<Int32> = [0]
    ) async throws {
        try Task.checkCancellation()
        let box = ProcessBox()

        try await withTaskCancellationHandler {
            try await Task.detached(priority: .userInitiated) {
                let output = try runProcessSync(
                    executableURL: executableURL,
                    arguments: arguments,
                    currentDirectoryURL: currentDirectoryURL,
                    box: box,
                    checkCancellation: true
                )

                if Task.isCancelled {
                    throw CancellationError()
                }

                let code = output.exitCode
                if !allowedExitCodes.contains(code) {
                    let messageData = output.stderr.isEmpty ? output.stdout : output.stderr
                    let errText = decodeUTF8OrLatin1(messageData)
                    let fallback = errText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? L10n.format("error.exit_code", Int(code))
                        : errText
                    throw ArchiveError.processFailed(tool: toolName, message: fallback)
                }
            }.value
        } onCancel: {
            box.terminateIfRunning()
        }
    }

    // MARK: - Parsing & Binary Helpers

    static func escapeUnzipPattern(_ path: String) -> String {
        var escaped = ""
        escaped.reserveCapacity(path.count)
        for char in path {
            if char == "[" || char == "]" || char == "*" || char == "?" || char == "\\" {
                escaped.append("\\")
            }
            escaped.append(char)
        }
        return escaped
    }

    static func isUnsafeRelativePath(_ normalizedPath: String) -> Bool {
        if normalizedPath.hasPrefix("/") {
            return true
        }
        return normalizedPath.split(separator: "/").contains { $0 == ".." }
    }

    private static func isPasswordErrorMessage(_ text: String) -> Bool {
        let lower = text.lowercased()
        return lower.contains("password")
            || lower.contains("passphrase")
            || lower.contains("encrypted")
            || lower.contains("wrong password")
    }

    private static func decodeUTF8OrLatin1(_ data: Data) -> String {
        String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
    }

    private static func parseJSONBool(_ value: Any?) -> Bool {
        if let boolVal = value as? Bool {
            return boolVal
        }
        if let numVal = value as? NSNumber {
            return numVal.boolValue
        }
        return false
    }

    private static func parseJSONInt64(_ value: Any?) -> Int64? {
        if let int64Val = value as? Int64 {
            return int64Val
        }
        if let intVal = value as? Int {
            return Int64(intVal)
        }
        if let numVal = value as? NSNumber {
            return numVal.int64Value
        }
        return nil
    }

    private static func parseJSONInt(_ value: Any?) -> Int? {
        if let intVal = value as? Int {
            return intVal
        }
        if let numVal = value as? NSNumber {
            return numVal.intValue
        }
        return nil
    }

    private static func parseLsarDate(_ raw: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        if let date = formatter.date(from: raw) {
            return date
        }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: raw) {
            return date
        }
        iso.formatOptions = [.withInternetDateTime]
        return iso.date(from: raw)
    }

    private static func parseBsdtarDate(_ raw: String) -> Date? {
        let normalized = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let formats = [
            "MMM d yyyy",
            "MMM d HH:mm",
            "d MMM yyyy",
            "d MMM HH:mm"
        ]
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        let calendar = Calendar.current
        let currentYear = calendar.component(.year, from: Date())

        for format in formats {
            formatter.dateFormat = format
            if let date = formatter.date(from: normalized) {
                if format.contains("yyyy") {
                    return date
                }
                var comps = calendar.dateComponents([.month, .day, .hour, .minute], from: date)
                comps.year = currentYear
                return calendar.date(from: comps)
            }
        }
        return nil
    }

    private static func decodeEntryName(_ data: Data, isUTF8: Bool) -> String {
        if isUTF8, let utf8 = String(data: data, encoding: .utf8) {
            return utf8
        }
        if let utf8 = String(data: data, encoding: .utf8) {
            return utf8
        }
        return String(data: data, encoding: .isoLatin1) ?? ""
    }

    private static func parseZip64UncompressedSize(
        from extra: Data,
        needsUncomp: Bool,
        needsComp: Bool,
        needsOffset: Bool
    ) -> UInt64? {
        var pos = 0
        while pos + 4 <= extra.count {
            let headerID = readUInt16LE(extra, at: pos)
            let dataSize = Int(readUInt16LE(extra, at: pos + 2))
            let fieldStart = pos + 4
            guard fieldStart + dataSize <= extra.count else { break }

            if headerID == 0x0001 {
                if needsUncomp && dataSize >= 8 {
                    return readUInt64LE(extra, at: fieldStart)
                }
                return nil
            }
            pos = fieldStart + dataSize
        }
        return nil
    }

    private static func parseDOSDate(date: UInt16, time: UInt16) -> Date? {
        let day = Int(date & 0x1F)
        let month = Int((date >> 5) & 0x0F)
        let year = Int((date >> 9) & 0x7F) + 1980
        let second = Int((time & 0x1F) * 2)
        let minute = Int((time >> 5) & 0x3F)
        let hour = Int((time >> 11) & 0x1F)
        guard day >= 1, month >= 1, month <= 12 else { return nil }

        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        components.minute = minute
        components.second = second
        return Calendar.current.date(from: components)
    }

    private static func readUInt16LE(_ data: Data, at offset: Int) -> UInt16 {
        let b0 = UInt16(data[data.startIndex + offset])
        let b1 = UInt16(data[data.startIndex + offset + 1])
        return b0 | (b1 << 8)
    }

    private static func readUInt32LE(_ data: Data, at offset: Int) -> UInt32 {
        let b0 = UInt32(data[data.startIndex + offset])
        let b1 = UInt32(data[data.startIndex + offset + 1])
        let b2 = UInt32(data[data.startIndex + offset + 2])
        let b3 = UInt32(data[data.startIndex + offset + 3])
        return b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)
    }

    private static func readUInt64LE(_ data: Data, at offset: Int) -> UInt64 {
        let lo = UInt64(readUInt32LE(data, at: offset))
        let hi = UInt64(readUInt32LE(data, at: offset + 4))
        return lo | (hi << 32)
    }
}
