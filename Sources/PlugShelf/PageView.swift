import AppKit
import UniformTypeIdentifiers
import WebKit

/// The page of the window. A page never learns where a dropped file lies, so the view remembers it: a song dropped on the
/// Analysis tab is measured where it is, without a copy.
final class PageView: WKWebView {
    var dropped: ((URL?) -> Void)?

    /// Over Live's browser the panel is not the key window; the first click already counts.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// What the tile being dragged is as a file; Live takes it on a track. The page says so just before the drag begins.
    var dragFile: URL?

    override func beginDraggingSession(with items: [NSDraggingItem], event: NSEvent, source: NSDraggingSource) -> NSDraggingSession {
        guard let f = dragFile else { return super.beginDraggingSession(with: items, event: event, source: source) }
        dragFile = nil
        let session = super.beginDraggingSession(with: items, event: event, source: source)
        // WebKit puts the page's text on the pasteboard right after this call and wipes whatever was there, so the file comes after it
        DispatchQueue.main.async { PageView.put(f, on: session.draggingPasteboard) }
        return session
    }
    /// The file alone, as the Finder does it: with the page's text beside it Live reads the text.
    static func put(_ f: URL, on board: NSPasteboard) { board.clearContents(); board.writeObjects([f as NSURL]) }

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
