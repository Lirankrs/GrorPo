@preconcurrency import QuickLookUI
import AppKit

@MainActor
final class QuickLookCoordinator: NSObject, @preconcurrency QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    private var previewURLs: [URL] = []

    func present(items: [ShelfItem], startingAt index: Int = 0) {
        previewURLs = items.compactMap { FileReferenceService.resolve($0).url }
        guard !previewURLs.isEmpty, let panel = QLPreviewPanel.shared() else {
            NSSound.beep()
            return
        }
        panel.dataSource = self
        panel.delegate = self
        panel.currentPreviewItemIndex = min(max(0, index), previewURLs.count - 1)
        panel.reloadData()
        panel.makeKeyAndOrderFront(nil)
        Log.quickLook.info("Presented \(self.previewURLs.count) preview items")
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { previewURLs.count }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        previewURLs[index] as NSURL
    }
}
