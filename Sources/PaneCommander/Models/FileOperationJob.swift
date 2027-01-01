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
        case .copy: return "Kopiowanie"
        case .move: return "Przenoszenie"
        case .trash: return "Do Kosza"
        case .deletePermanently: return "Trwałe usuwanie"
        case .packZip: return "Pakowanie ZIP"
        case .unpackArchive: return "Rozpakowywanie"
        case .extractArchiveEntries: return "Wypakowywanie z archiwum"
        }
    }

    var shortPillTitle: String {
        switch self {
        case .copy: return "Kopiowanie"
        case .move: return "Przenoszenie"
        case .trash: return "Kosz"
        case .deletePermanently: return "Usuwanie"
        case .packZip: return "Pakowanie"
        case .unpackArchive: return "Rozpakowywanie"
        case .extractArchiveEntries: return "Wypakowywanie"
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
    let sourceSide: PaneSide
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
            return "Nazwa nie może być pusta."
        case .invalidName(let name):
            return "Nieprawidłowa nazwa: „\(name)”."
        case .alreadyExists(let name):
            return "Element „\(name)” już istnieje."
        case .sameDirectoryMove:
            return "Oba panele wskazują ten sam katalog."
        case .cannotCopyIntoSelf(let name):
            return "Nie można skopiować lub przenieść folderu „\(name)” do samego siebie."
        }
    }
}
