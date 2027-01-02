import Foundation

enum FileOperationKind: String, Sendable, Equatable {
    case copy
    case move
    case trash
    case deletePermanently
    case packZip
    case unpackArchive
    case extractArchiveEntries

    var displayTitle: String {
        switch self {
        case .copy: return L10n.text("op.copy")
        case .move: return L10n.text("op.move")
        case .trash: return L10n.text("op.trash")
        case .deletePermanently: return L10n.text("op.delete_permanently")
        case .packZip: return L10n.text("op.pack_zip")
        case .unpackArchive: return L10n.text("op.unpack_archive")
        case .extractArchiveEntries: return L10n.text("op.extract_entries")
        }
    }

    var shortPillTitle: String {
        switch self {
        case .copy: return L10n.text("op.pill.copy")
        case .move: return L10n.text("op.pill.move")
        case .trash: return L10n.text("op.pill.trash")
        case .deletePermanently: return L10n.text("op.pill.delete_permanently")
        case .packZip: return L10n.text("op.pill.pack_zip")
        case .unpackArchive: return L10n.text("op.pill.unpack_archive")
        case .extractArchiveEntries: return L10n.text("op.pill.extract_entries")
        }
    }

    var isTransfer: Bool {
        self == .copy || self == .move
    }
}

enum FileOperationStatus: Sendable, Equatable {
    case queued
    case running
    case completed
    case cancelled
    case failed(String)

    var isActive: Bool {
        switch self {
        case .queued, .running:
            return true
        case .completed, .cancelled, .failed:
            return false
        }
    }

    var isFinished: Bool {
        !isActive
    }
}

enum NameConflictResolution: String, Sendable, Equatable {
    case overwrite
    case skip
    case keepBoth
}

struct FileOperationJob: Identifiable, Sendable, Equatable {
    let id: UUID
    let kind: FileOperationKind
    let sourceURLs: [URL]
    let destinationDirectory: URL?
    let title: String
    let fromName: String
    let toName: String?
    var status: FileOperationStatus
    var bytesCompleted: Int64
    var bytesTotal: Int64
    var itemsCompleted: Int
    var itemsTotal: Int
    var currentItemName: String?
    var bytesPerSecond: Double
    let createdAt: Date
    var visibleInUI: Bool

    var progress: Double {
        if status == .completed {
            return 1.0
        }
        if bytesTotal > 0 {
            return min(1.0, max(0.0, Double(bytesCompleted) / Double(bytesTotal)))
        }
        if itemsTotal > 0 {
            return min(1.0, max(0.0, Double(itemsCompleted) / Double(itemsTotal)))
        }
        return status == .running ? 0.0 : 0.0
    }

    var percentInt: Int {
        Int((progress * 100.0).rounded())
    }
}

struct TransferConflictPrompt: Identifiable {
    let id = UUID()
    let kind: FileOperationKind
    let sourceURLs: [URL]
    let destinationDirectory: URL
    let conflictingNames: [String]
    let sourceSide: PaneSide?
    var archiveURL: URL? = nil
    var archiveExtractionEntries: [String]? = nil

    var isArchiveExtraction: Bool {
        kind == .extractArchiveEntries && archiveURL != nil && archiveExtractionEntries != nil
    }
}

struct NewItemPrompt: Identifiable {
    let id = UUID()
    let directoryURL: URL
    let isFile: Bool
    let paneSide: PaneSide
}

struct DeletePrompt: Identifiable {
    let id = UUID()
    let targets: [FileEntry]
    let permanentOnly: Bool
    let paneSide: PaneSide
}

enum FileMutationError: LocalizedError, Sendable, Equatable {
    case emptyName
    case invalidName(String)
    case alreadyExists(String)
    case sameDirectoryMove
    case cannotCopyIntoSelf(String)

    var errorDescription: String? {
        switch self {
        case .emptyName:
            return L10n.text("error.mutation.empty_name")
        case .invalidName(let name):
            return L10n.format("error.mutation.invalid_name", name)
        case .alreadyExists(let name):
            return L10n.format("error.mutation.already_exists", name)
        case .sameDirectoryMove:
            return L10n.text("error.mutation.same_dir_move")
        case .cannotCopyIntoSelf(let name):
            return L10n.format("error.mutation.copy_into_self", name)
        }
    }
}
