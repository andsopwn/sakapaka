import AppKit
import SwiftUI

struct CharacterPetAsset: Equatable {
    let state: String
    let type: CharacterAssetType
    let url: URL
}

struct CharacterPetView: View {
    let asset: CharacterPetAsset?
    let onClick: () -> Void
    let onDrag: (CGSize) -> Void
    let onDragEnded: () -> Void

    init(
        asset: CharacterPetAsset?,
        onClick: @escaping () -> Void,
        onDrag: @escaping (CGSize) -> Void,
        onDragEnded: @escaping () -> Void = {}
    ) {
        self.asset = asset
        self.onClick = onClick
        self.onDrag = onDrag
        self.onDragEnded = onDragEnded
    }

    var body: some View {
        renderedImage
            .contentShape(Rectangle())
            .gesture(dragGesture)
            .highPriorityGesture(tapGesture)
    }

    private var dragGesture: some Gesture {
        DragGesture()
            .onChanged { value in onDrag(value.translation) }
            .onEnded { _ in onDragEnded() }
    }

    private var tapGesture: some Gesture {
        TapGesture(count: 1).onEnded { onClick() }
    }

    @ViewBuilder
    private var renderedImage: some View {
        if let asset {
            switch asset.type {
            case .gif, .apng:
                AnimatedCharacterImageView(url: asset.url)
            case .png, .spriteSheet:
                staticImage(for: asset)
            }
        } else {
            fallbackImage
        }
    }

    @ViewBuilder
    private func staticImage(for asset: CharacterPetAsset) -> some View {
        if let image = NSImage(contentsOf: asset.url) {
            Image(nsImage: image)
                .resizable()
                .scaledToFit()
        } else {
            fallbackImage
        }
    }

    private var fallbackImage: some View {
        Image(systemName: "questionmark.app")
            .resizable()
            .scaledToFit()
            .foregroundStyle(.secondary)
            .padding(12)
    }
}

private struct AnimatedCharacterImageView: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> NSImageView {
        let imageView = FittingAnimatedNSImageView()
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.animates = true
        return imageView
    }

    func updateNSView(_ imageView: NSImageView, context: Context) {
        imageView.image = NSImage(contentsOf: url) ?? NSImage(systemSymbolName: "questionmark.app", accessibilityDescription: nil)
        imageView.animates = true
    }
}

private final class FittingAnimatedNSImageView: NSImageView {
    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric)
    }
}
