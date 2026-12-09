import AppKit
import OrcatreeKit
import UniformTypeIdentifiers

/// Reads the images out of a drag or the clipboard. An image can come as a file (from Finder, or
/// a screenshot's thumbnail), as a file that's promised and written once it's dropped (from
/// Photos, or a browser), or as its bytes (a screenshot copied to the clipboard).
enum ImagePasteboard {
    /// The kinds of bytes taken as an image, the most common first.
    static let dataTypes: [NSPasteboard.PasteboardType] = [UTType.png, .tiff, .jpeg, .gif, .webP, .heic]
        .map { NSPasteboard.PasteboardType($0.identifier) }

    /// What a view has to register for, to be offered images.
    static let dragTypes: [NSPasteboard.PasteboardType] = [.fileURL] + dataTypes
        + NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }

    private static let imageFiles: [NSPasteboard.ReadingOptionKey: Any] = [
        .urlReadingFileURLsOnly: true,
        .urlReadingContentsConformToTypes: [UTType.image.identifier],
    ]

    /// True when the pasteboard holds images. Bytes only count when there's no text, because
    /// text copied from a web page can come with its pictures, and it's the text that's meant.
    static func hasImages(_ pasteboard: NSPasteboard) -> Bool {
        pasteboard.canReadObject(forClasses: [NSURL.self], options: imageFiles)
            || !promises(on: pasteboard).isEmpty
            || !imageData(on: pasteboard).isEmpty
    }

    /// Reads the images and hands them to `done` on the main thread. Promised files are only
    /// there once they've been written, so `done` can come a moment after the drop.
    @MainActor
    static func read(_ pasteboard: NSPasteboard, done: @escaping @MainActor ([ImageSource]) -> Void) {
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: imageFiles) as? [URL],
            !urls.isEmpty
        {
            done(urls.map(ImageSource.file))
            return
        }
        let promises = promises(on: pasteboard)
        if !promises.isEmpty {
            receive(promises, done: done)
            return
        }
        let data = imageData(on: pasteboard)
        if !data.isEmpty {
            done(data.map(ImageSource.data))
        }
    }

    private static func promises(on pasteboard: NSPasteboard) -> [NSFilePromiseReceiver] {
        let receivers = pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver]
        return (receivers ?? []).filter { receiver in
            receiver.fileTypes.contains { UTType($0)?.conforms(to: .image) == true }
        }
    }

    private static func imageData(on pasteboard: NSPasteboard) -> [Data] {
        guard pasteboard.string(forType: .string) == nil else { return [] }
        return (pasteboard.pasteboardItems ?? []).compactMap { item in
            item.availableType(from: dataTypes).flatMap(item.data(forType:))
        }
    }

    /// Has the promised files written to a temp folder, then hands them on. They're copied to the
    /// image folder by then, so the temp folder goes afterwards.
    private static func receive(
        _ promises: [NSFilePromiseReceiver], done: @escaping @MainActor ([ImageSource]) -> Void
    ) {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("orcatree-drop-\(UUID().uuidString)")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            return
        }
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        let received = Received()
        let group = DispatchGroup()
        for promise in promises {
            // The reader is called once for each file the promise holds.
            for _ in promise.fileTypes { group.enter() }
            promise.receivePromisedFiles(atDestination: folder, options: [:], operationQueue: queue) { url, error in
                if error == nil { received.append(url) }
                group.leave()
            }
        }
        group.notify(queue: .main) {
            MainActor.assumeIsolated { done(received.urls.map(ImageSource.file)) }
            try? FileManager.default.removeItem(at: folder)
        }
    }

    /// The files written so far. The reader adds to it on its queue, and the main thread reads it
    /// once they're all in.
    private final class Received: @unchecked Sendable {
        private let lock = NSLock()
        private var list: [URL] = []

        func append(_ url: URL) {
            lock.withLock { list.append(url) }
        }

        var urls: [URL] {
            lock.withLock { list }
        }
    }
}
