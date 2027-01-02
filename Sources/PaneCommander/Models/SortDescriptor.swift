import Foundation

enum SortColumn: String, CaseIterable, Sendable, Codable, Equatable, Hashable {
    case name
    case ext
    case size
    case created
    case modified

    var title: String {
        switch self {
        case .name: return L10n.text("column.name")
        case .ext: return L10n.text("column.ext")
        case .size: return L10n.text("column.size")
        case .created: return L10n.text("column.created")
        case .modified: return L10n.text("column.modified")
        }
    }

    var isRightAligned: Bool {
        switch self {
        case .size, .created, .modified:
            return true
        case .name, .ext:
            return false
        }
    }
}

enum SortDirection: String, Sendable, Codable, Equatable, Hashable {
    case ascending
    case descending

    var toggled: SortDirection {
        switch self {
        case .ascending: return .descending
        case .descending: return .ascending
        }
    }
}

struct FileSortDescriptor: Sendable, Codable, Equatable, Hashable {
    var column: SortColumn
    var direction: SortDirection

    static let `default` = FileSortDescriptor(column: .name, direction: .ascending)

    func togglingOrSelecting(_ clickedColumn: SortColumn) -> FileSortDescriptor {
        if column == clickedColumn {
            return FileSortDescriptor(column: column, direction: direction.toggled)
        }
        return FileSortDescriptor(column: clickedColumn, direction: .ascending)
    }

    static func sort(_ entries: [FileEntry], by descriptor: FileSortDescriptor) -> [FileEntry] {
        entries.sorted { a, b in
            if a.isParentLink != b.isParentLink {
                return a.isParentLink
            }
            if a.isDirectory != b.isDirectory {
                return a.isDirectory
            }

            let comparison: ComparisonResult
            switch descriptor.column {
            case .name:
                comparison = compareNames(a.name, b.name)
            case .ext:
                let extComparison = a.ext.localizedStandardCompare(b.ext)
                if extComparison == .orderedSame {
                    return compareNames(a.name, b.name) == .orderedAscending
                }
                comparison = extComparison
            case .size:
                let sizeA = a.size ?? 0
                let sizeB = b.size ?? 0
                if sizeA == sizeB {
                    return compareNames(a.name, b.name) == .orderedAscending
                }
                comparison = sizeA < sizeB ? .orderedAscending : .orderedDescending
            case .created:
                let dateA = a.createdAt ?? .distantPast
                let dateB = b.createdAt ?? .distantPast
                if dateA == dateB {
                    return compareNames(a.name, b.name) == .orderedAscending
                }
                comparison = dateA < dateB ? .orderedAscending : .orderedDescending
            case .modified:
                let dateA = a.modifiedAt ?? .distantPast
                let dateB = b.modifiedAt ?? .distantPast
                if dateA == dateB {
                    return compareNames(a.name, b.name) == .orderedAscending
                }
                comparison = dateA < dateB ? .orderedAscending : .orderedDescending
            }

            if comparison == .orderedSame {
                return a.url.path < b.url.path
            }

            switch descriptor.direction {
            case .ascending:
                return comparison == .orderedAscending
            case .descending:
                return comparison == .orderedDescending
            }
        }
    }

    static func sortByPath(
        _ entries: [FileEntry],
        relativeTo rootURL: URL,
        direction: SortDirection
    ) -> [FileEntry] {
        entries.sorted { a, b in
            if a.isParentLink != b.isParentLink {
                return a.isParentLink
            }
            if a.isDirectory != b.isDirectory {
                return a.isDirectory
            }
            let pathA = SpotlightSearchSession.relativeItemPath(of: a.url, relativeTo: rootURL)
            let pathB = SpotlightSearchSession.relativeItemPath(of: b.url, relativeTo: rootURL)
            let comparison = compareNames(pathA, pathB)
            if comparison == .orderedSame {
                return a.url.path < b.url.path
            }
            switch direction {
            case .ascending:
                return comparison == .orderedAscending
            case .descending:
                return comparison == .orderedDescending
            }
        }
    }

    private static func compareNames(_ lhs: String, _ rhs: String) -> ComparisonResult {
        let natural = lhs.localizedStandardCompare(rhs)
        if natural != .orderedSame {
            return natural
        }
        return lhs.compare(rhs)
    }
}
