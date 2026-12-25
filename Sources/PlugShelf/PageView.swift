import AppKit
import UniformTypeIdentifiers
import WebKit

/// The page of the window. A page never learns where a dropped file lies, so the view remembers it: a song dropped on the
/// Analysis tab is measured where it is, without a copy.
final class PageView: WKWebView {
    var dropped: ((URL?) -> Void)?

    /// Over Live's browser the panel is not the key window; the first click already counts.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        dropped?(PageView.song(in: sender.draggingPasteboard))
        return super.performDragOperation(sender)
    }
    /// The first audio file of what is being dragged.
    static func song(in board: NSPasteboard) -> URL? {
        let l = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return l.first { UTType(filenameExtension: $0.pathExtension)?.conforms(to: .audio) == true }
    }
}
