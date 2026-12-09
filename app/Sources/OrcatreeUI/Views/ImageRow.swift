import AppKit
import ImageIO
import SwiftUI

/// The images on the prompt, in a row along the bottom of its frame. Under the pointer, each one
/// shows a key that takes it off. The row scrolls sideways once it holds more than fit.
struct ImageRow: View {
    /// The row's height: a thumbnail, with room above it for the remove key to stick out.
    static let height: CGFloat = Thumbnail.side + 20

    let images: [String]
    var isEnabled = true
    let remove: (String) -> Void
    /// Puts the keyboard back in the text, for a click on the row between the images.
    let focusText: () -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(images.enumerated()), id: \.element) { index, path in
                    Thumbnail(path: path, number: index + 1, isEnabled: isEnabled) {
                        remove(path)
                    }
                }
            }
            // The text starts 14 points in: its inset, plus the padding of its line.
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .padding(.bottom, 12)
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .background {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(perform: focusText)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("images")
    }
}

/// One image, cut to a square.
private struct Thumbnail: View {
    static let side: CGFloat = 48

    let path: String
    let number: Int
    let isEnabled: Bool
    let remove: () -> Void

    @State private var image: CGImage?
    /// True once loading the image has finished, whether or not it worked.
    @State private var loaded = false
    @State private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 4, style: .continuous)
        ZStack {
            if let image {
                Image(decorative: image, scale: 2)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
            } else if loaded {
                // The file is gone, which happens to a draft's image once the draft has been in
                // the Trash. A run would stop on it.
                Image(systemName: "photo.badge.exclamationmark")
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.redOnBody)
            }
        }
        .frame(width: Self.side, height: Self.side)
        .background(Theme.key)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Theme.line, lineWidth: 1))
        .opacity(isEnabled ? 1 : 0.45)
        .overlay(alignment: .topTrailing) {
            if hovering && isEnabled {
                RemoveKey(action: remove)
                    .offset(x: 6, y: -6)
                    .transition(.opacity.animation(.easeOut(duration: 0.12)))
            }
        }
        .contentShape(shape)
        .onHover { hovering = $0 }
        .help(loaded && image == nil
            ? "This image is gone, and a run would stop on it. Take it off the prompt"
            : "--image: Claude sees this image with the prompt")
        .contextMenu {
            Button("Open") {
                NSWorkspace.shared.open(URL(fileURLWithPath: path))
            }
            .disabled(image == nil)
            Button("Remove", action: remove)
                .disabled(!isEnabled)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(loaded && image == nil ? "image \(number), missing" : "image \(number)")
        .accessibilityAddTraits(.isImage)
        .accessibilityAction(named: "Remove", remove)
        .task(id: path) {
            let path = path
            let pixels = Int(Self.side) * 4
            image = await Task.detached(priority: .userInitiated) {
                Self.load(path, pixels: pixels)
            }.value
            loaded = true
        }
    }

    /// The image cut down to `pixels` on its longer side, and turned upright. A screenshot is far
    /// bigger than its thumbnail, and only this much of it is decoded. Four times the side still
    /// fills the square on a Retina screen, unless the image is more than twice as wide as it's
    /// tall.
    private nonisolated static func load(_ path: String, pixels: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}

/// The small round key on a thumbnail that takes the image off the prompt.
private struct RemoveKey: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 7, weight: .bold))
                .foregroundStyle(Theme.body)
                .frame(width: 16, height: 16)
                .background(Circle().fill(Theme.ink))
                // A ring of the well's colour sets the key off from the image under it.
                .overlay(Circle().strokeBorder(Theme.well, lineWidth: 1.5))
                .frame(width: 22, height: 22)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help("Take this image off the prompt")
        .accessibilityLabel("remove")
    }
}
