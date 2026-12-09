import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Where an image dropped or pasted on the prompt comes from.
public enum ImageSource: Equatable, Sendable {
    /// A file, such as one dragged from Finder, or a screenshot's thumbnail.
    case file(URL)
    /// An image's bytes, such as a picture copied in a browser.
    case data(Data)
}

/// The images the app holds for its prompt. Each one is copied into the app's image folder as
/// it's added, because some go away soon after they're dropped: the thumbnail of a screenshot is
/// a file that's deleted once it has been dragged. A run makes copies of its own, next to its
/// prompt file, so the app's copy is only needed until then, or for as long as a draft has it.
public enum PromptImages {
    /// The kinds of image Claude's Read tool shows, which the library takes as they are.
    public static let readable: [UTType] = [.png, .jpeg, .gif, .webP]

    public enum Failure: Error, Equatable {
        /// The bytes aren't an image this Mac can read.
        case notAnImage
        /// The image couldn't be converted to PNG.
        case notConverted
    }

    /// Copies an image into `folder` and returns the copy. An image of another kind, such as a
    /// HEIC photo or a TIFF, is converted to PNG on the way.
    public static func take(_ source: ImageSource, into folder: URL) throws -> URL {
        let data: Data
        switch source {
        case .file(let url): data = try Data(contentsOf: url)
        case .data(let bytes): data = bytes
        }
        guard let image = CGImageSourceCreateWithData(data as CFData, nil),
            CGImageSourceGetCount(image) > 0,
            let identifier = CGImageSourceGetType(image), let type = UTType(identifier as String)
        else { throw Failure.notAnImage }

        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = folder.appendingPathComponent(UUID().uuidString.lowercased())
        if let kind = readable.first(where: type.conforms(to:)) {
            let copy = name.appendingPathExtension(kind.preferredFilenameExtension ?? "png")
            try data.write(to: copy, options: .atomic)
            return copy
        }

        let copy = name.appendingPathExtension("png")
        guard let frame = uprightFrame(of: image),
            let destination = CGImageDestinationCreateWithURL(
                copy as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { throw Failure.notConverted }
        CGImageDestinationAddImage(destination, frame, nil)
        guard CGImageDestinationFinalize(destination) else { throw Failure.notConverted }
        return copy
    }

    /// The image's first frame at full size, turned the way its orientation says, as a photo
    /// from a phone needs.
    private static func uprightFrame(of image: CGImageSource) -> CGImage? {
        let properties = CGImageSourceCopyPropertiesAtIndex(image, 0, nil) as? [CFString: Any]
        let width = properties?[kCGImagePropertyPixelWidth] as? Int ?? 0
        let height = properties?[kCGImagePropertyPixelHeight] as? Int ?? 0
        guard width > 0, height > 0 else { return CGImageSourceCreateImageAtIndex(image, 0, nil) }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(width, height),
        ]
        return CGImageSourceCreateThumbnailAtIndex(image, 0, options as CFDictionary)
    }

    /// Deletes the files in `folder` that none of the paths in `kept` names. Each copy has a name
    /// of its own, so the names are what's compared.
    public static func sweep(_ folder: URL, keeping kept: Set<String>) {
        let files = FileManager.default
        guard let urls = try? files.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles])
        else { return }
        let names = Set(kept.map { URL(fileURLWithPath: $0).lastPathComponent })
        for url in urls where !names.contains(url.lastPathComponent) {
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else { continue }
            try? files.removeItem(at: url)
        }
    }
}
