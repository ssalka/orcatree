import AppKit
import OrcatreeKit
import UniformTypeIdentifiers

/// The images one drag or paste brought, and how many more it offered that couldn't be had, such
/// as promised files that weren't written.
struct ImageBatch: Equatable {
    var sources: [ImageSource]
    var failed = 0
}

/// Reads the images out of a drag or the clipboard. An image can come as a file (from Finder, or
/// a screenshot's thumbnail), as a file that's promised and written once it's dropped (from
/// Photos, or a browser), or as its bytes (a screenshot copied to the clipboard).
enum ImagePasteboard {
    /// How long a drop waits for its promised files. One that hasn't come by then counts as an
    /// image that couldn't be had.
    static let promiseWait: TimeInterval = 60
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

    /// True when the pasteboard holds images. When it holds text too, its bytes only count as
    /// images when the text names an image (see `imageData`).
    static func hasImages(_ pasteboard: NSPasteboard) -> Bool {
        pasteboard.canReadObject(forClasses: [NSURL.self], options: imageFiles)
            || !promises(on: pasteboard).isEmpty
            || !imageData(on: pasteboard).isEmpty
    }

    /// Reads the images and hands them to `done` on the main thread. Promised files are only
    /// there once they've been written, so `done` can come a moment after the drop.
    @MainActor
    static func read(_ pasteboard: NSPasteboard, done: @escaping @MainActor (ImageBatch) -> Void) {
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: imageFiles) as? [URL],
            !urls.isEmpty
        {
            done(ImageBatch(sources: urls.map(ImageSource.file)))
            return
        }
        let promises = promises(on: pasteboard)
        if !promises.isEmpty {
            receive(promises, done: done)
            return
        }
        let data = imageData(on: pasteboard)
        if !data.isEmpty {
            done(ImageBatch(sources: data.map(ImageSource.data)))
        }
    }

    private static func promises(on pasteboard: NSPasteboard) -> [NSFilePromiseReceiver] {
        let receivers = pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver]
        return (receivers ?? []).filter { receiver in
            receiver.fileTypes.contains { UTType($0)?.conforms(to: .image) == true }
        }
    }

    /// The images' bytes. When there's text as well, it's the text that's meant, because text
    /// copied from a web page can come with its pictures. The exception is text that only names
    /// an image, such as the address a browser can put next to the bytes when it copies an image.
    private static func imageData(on pasteboard: NSPasteboard) -> [Data] {
        if let text = pasteboard.string(forType: .string), !namesAnImage(text) { return [] }
        return (pasteboard.pasteboardItems ?? []).compactMap { item in
            item.availableType(from: dataTypes).flatMap(item.data(forType:))
        }
    }

    /// True when `text` is an image's address or file name and nothing else: one line that's a
    /// web, file or data address, or that ends in an image's extension.
    static func namesAnImage(_ text: String) -> Bool {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return true }
        guard !text.contains(where: \.isNewline) else { return false }
        if !text.contains(where: \.isWhitespace), let scheme = URL(string: text)?.scheme?.lowercased(),
            ["http", "https", "file", "data"].contains(scheme)
        {
            return true
        }
        let ext = (text as NSString).pathExtension
        return !ext.isEmpty && UTType(filenameExtension: ext)?.conforms(to: .image) == true
    }

    /// Has the promised files written to a temp folder, then hands them on. They're copied to the
    /// image folder by then, so the temp folder goes afterwards.
    @MainActor
    private static func receive(
        _ promises: [NSFilePromiseReceiver], done: @escaping @MainActor (ImageBatch) -> Void
    ) {
        // A promise lists the kind of each file it holds, so that's how many files are waited for.
        let expected = promises.reduce(0) { $0 + $1.fileTypes.count }
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("orcatree-drop-\(UUID().uuidString)")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            done(ImageBatch(sources: [], failed: expected))
            return
        }
        let delivery = PromiseDelivery(expected: expected) { batch in
            done(batch)
            try? FileManager.default.removeItem(at: folder)
        }
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        for promise in promises {
            promise.receivePromisedFiles(atDestination: folder, options: [:], operationQueue: queue) { url, error in
                delivery.arrived(error == nil ? url : nil)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + promiseWait) { delivery.finish() }
    }
}

/// Collects the files of a drop's promises as they're written, and hands them on once as many
/// have come as were promised, or when `finish` is called first. A source can write fewer files
/// than it promised, or more, so the count only says when to stop waiting: a file that comes
/// after that is left out.
final class PromiseDelivery: @unchecked Sendable {
    private let lock = NSLock()
    private let expected: Int
    private let done: @MainActor (ImageBatch) -> Void
    private var urls: [URL] = []
    private var failed = 0
    private var finished = false

    init(expected: Int, done: @escaping @MainActor (ImageBatch) -> Void) {
        self.expected = expected
        self.done = done
    }

    /// Called on the reader's queue for each file: its URL once it's written, or nil when it
    /// couldn't be.
    func arrived(_ url: URL?) {
        let complete = lock.withLock {
            guard !finished else { return false }
            if let url { urls.append(url) } else { failed += 1 }
            return urls.count + failed >= expected
        }
        if complete { finish() }
    }

    /// Hands on what has come, on the main thread. A file that hasn't come counts as one that
    /// failed.
    func finish() {
        let batch: ImageBatch? = lock.withLock {
            guard !finished else { return nil }
            finished = true
            let missing = max(0, expected - urls.count - failed)
            return ImageBatch(sources: urls.map(ImageSource.file), failed: failed + missing)
        }
        guard let batch else { return }
        let done = done
        DispatchQueue.main.async { MainActor.assumeIsolated { done(batch) } }
    }
}
