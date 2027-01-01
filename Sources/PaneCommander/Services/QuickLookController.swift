import AppKit
@preconcurrency import QuickLookUI

@MainActor
final class QuickLookController: NSObject, @MainActor QLPreviewPanelDataSource, @MainActor QLPreviewPanelDelegate {
    static let shared = QuickLookController()

    private(set) var currentURL: URL?
    var onMoveSelection: ((Int) -> Void)?

    private override init() {
        super.init()
    }

    var isVisible: Bool {
        guard QLPreviewPanel.sharedPreviewPanelExists(),
              let panel = QLPreviewPanel.shared() else {
            return false
        }
        return panel.isVisible
    }

    func toggle(url: URL?) {
        if isVisible {
            QLPreviewPanel.shared()?.orderOut(nil)
            return
        }
        guard let url, let panel = QLPreviewPanel.shared() else { return }
        currentURL = url.standardizedFileURL
        panel.dataSource = self
        panel.delegate = self
        panel.reloadData()
        panel.makeKeyAndOrderFront(nil)
    }

    func updatePreview(url: URL?) {
        currentURL = url?.standardizedFileURL
        guard isVisible, let panel = QLPreviewPanel.shared() else { return }
        panel.dataSource = self
        panel.delegate = self
        panel.reloadData()
        panel.refreshCurrentPreviewItem()
    }

    func closeIfVisible() {
        guard isVisible else { return }
        QLPreviewPanel.shared()?.orderOut(nil)
    }

    func attach(to panel: QLPreviewPanel) {
        panel.dataSource = self
        panel.delegate = self
        panel.reloadData()
    }

    func detach(from panel: QLPreviewPanel) {
        if panel.dataSource === self {
            panel.dataSource = nil
        }
        if panel.delegate === self {
            panel.delegate = nil
        }
    }

    // MARK: - QLPreviewPanelDataSource

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        currentURL == nil ? 0 : 1
    }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        guard let currentURL else { return nil }
        return currentURL as NSURL
    }

    // MARK: - QLPreviewPanelDelegate

    func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        guard let event, event.type == .keyDown else {
            return false
        }
        switch event.keyCode {
        case 99: // F3
            panel.orderOut(nil)
            return true
        case 126: // Up arrow
            onMoveSelection?(-1)
            return true
        case 125: // Down arrow
            onMoveSelection?(1)
            return true
        default:
            return false
        }
    }
}
