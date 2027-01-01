import Darwin
import Dispatch
import Foundation

@MainActor
protocol DirectoryWatching: AnyObject {
    func watch(url: URL, onChange: @escaping @MainActor () -> Void)
    func stop()
}

@MainActor
final class DirectoryWatcher: DirectoryWatching {
    let debounceInterval: TimeInterval

    nonisolated(unsafe) private var source: DispatchSourceFileSystemObject?
    nonisolated(unsafe) private var debounceTask: Task<Void, Never>?
    private var watchedPath: String?
    private var onChangeHandler: (@MainActor () -> Void)?

    init(debounceInterval: TimeInterval = 0.15) {
        self.debounceInterval = debounceInterval
    }

    deinit {
        debounceTask?.cancel()
        source?.cancel()
    }

    func watch(url: URL, onChange: @escaping @MainActor () -> Void) {
        let targetPath = url.standardizedFileURL.path
        if watchedPath == targetPath, source != nil {
            onChangeHandler = onChange
            return
        }

        stop()

        let fileDescriptor = Darwin.open(targetPath, O_EVTONLY)
        guard fileDescriptor >= 0 else {
            return
        }

        let newSource = Self.makeSource(fileDescriptor: fileDescriptor) { [weak self] in
            Task { @MainActor [weak self] in
                self?.scheduleDebouncedNotify()
            }
        }

        watchedPath = targetPath
        onChangeHandler = onChange
        source = newSource
        newSource.resume()
    }

    func stop() {
        debounceTask?.cancel()
        debounceTask = nil
        watchedPath = nil
        onChangeHandler = nil
        source?.cancel()
        source = nil
    }

    private func scheduleDebouncedNotify() {
        debounceTask?.cancel()
        let interval = debounceInterval
        debounceTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: .seconds(interval))
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            self?.onChangeHandler?()
        }
    }

    /// Creates the DispatchSource in a nonisolated context so Swift 6 does not insert
    /// MainActor executor assertions inside event or cancel handlers run on a background queue.
    nonisolated private static func makeSource(
        fileDescriptor: Int32,
        onEvent: @escaping @Sendable () -> Void
    ) -> DispatchSourceFileSystemObject {
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fileDescriptor,
            eventMask: [.write, .delete, .rename, .attrib, .revoke],
            queue: DispatchQueue.global(qos: .utility)
        )
        source.setEventHandler(handler: onEvent)
        source.setCancelHandler {
            Darwin.close(fileDescriptor)
        }
        return source
    }
}
