import AppKit
import SwiftUI

@MainActor
final class PetMischiefOverlayController {
    private var windows: [NSWindow] = []
    nonisolated(unsafe) private var timers: [Timer] = []

    deinit {
        timers.forEach { $0.invalidate() }
    }

    func show(_ kind: PetMischief, near petFrame: CGRect, alwaysOnTop: Bool) {
        let overlayFrame = PetMischiefOverlayLayout.frame(for: kind, near: petFrame)
        let overlayWindow = NSWindow(
            contentRect: overlayFrame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        overlayWindow.backgroundColor = .clear
        overlayWindow.isOpaque = false
        overlayWindow.hasShadow = false
        overlayWindow.ignoresMouseEvents = true
        overlayWindow.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        overlayWindow.level = alwaysOnTop ? .floating : .normal

        let contentView = NSHostingView(
            rootView: PetMischiefOverlayView(kind: kind)
                .frame(width: overlayFrame.width, height: overlayFrame.height)
        )
        contentView.frame = CGRect(origin: .zero, size: overlayFrame.size)
        contentView.autoresizingMask = [.width, .height]
        contentView.sizingOptions = []
        overlayWindow.contentView = contentView

        windows.append(overlayWindow)
        overlayWindow.orderFrontRegardless()
        scheduleDismissal(for: overlayWindow, after: PetMischiefOverlayLayout.lifetime(for: kind))
    }

    func clear() {
        timers.forEach { $0.invalidate() }
        timers = []
        windows.forEach { $0.orderOut(nil) }
        windows = []
    }

    private func scheduleDismissal(for window: NSWindow, after interval: TimeInterval) {
        let timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { [weak self, weak window] _ in
            Task { @MainActor in
                guard let window else { return }
                window.orderOut(nil)
                self?.windows.removeAll { $0 === window }
                self?.timers.removeAll { !$0.isValid }
            }
        }
        timers.append(timer)
    }

}

enum PetMischiefOverlayLayout {
    static func frame(for kind: PetMischief, near petFrame: CGRect) -> CGRect {
        let size = size(for: kind)
        return CGRect(origin: origin(for: kind, near: petFrame, size: size), size: size)
    }

    static func size(for kind: PetMischief) -> CGSize {
        switch kind {
        case .pizza:
            return CGSize(width: 48, height: 48)
        case .poop:
            return CGSize(width: 44, height: 38)
        case .peek:
            return CGSize(width: 1, height: 1)
        }
    }

    static func lifetime(for kind: PetMischief) -> TimeInterval {
        switch kind {
        case .pizza:
            return 3.0
        case .poop:
            return 12.0
        case .peek:
            return 0.1
        }
    }

    private static func origin(for kind: PetMischief, near petFrame: CGRect, size: CGSize) -> CGPoint {
        switch kind {
        case .pizza:
            return CGPoint(x: petFrame.midX + petFrame.width * 0.18, y: petFrame.midY + petFrame.height * 0.08)
        case .poop:
            return CGPoint(x: petFrame.midX - size.width / 2, y: petFrame.minY - size.height * 0.2)
        case .peek:
            return petFrame.origin
        }
    }
}

private struct PetMischiefOverlayView: View {
    let kind: PetMischief

    var body: some View {
        ZStack {
            switch kind {
            case .pizza:
                PizzaOverlayView()
            case .poop:
                PoopOverlayView()
            case .peek:
                EmptyView()
            }
        }
        .drawingGroup()
    }
}

private struct PizzaOverlayView: View {
    var body: some View {
        ZStack {
            PizzaSliceShape()
                .fill(Color(red: 1.0, green: 0.78, blue: 0.14))
            PizzaSliceShape()
                .stroke(Color(red: 0.62, green: 0.28, blue: 0.08), lineWidth: 2)

            Capsule()
                .fill(Color(red: 0.9, green: 0.52, blue: 0.18))
                .frame(width: 30, height: 8)
                .rotationEffect(.degrees(16))
                .offset(x: -5, y: -14)

            Circle()
                .fill(Color(red: 0.86, green: 0.12, blue: 0.1))
                .frame(width: 7, height: 7)
                .offset(x: -4, y: -1)
            Circle()
                .fill(Color(red: 0.86, green: 0.12, blue: 0.1))
                .frame(width: 6, height: 6)
                .offset(x: 8, y: 9)
            Circle()
                .fill(Color(red: 0.86, green: 0.12, blue: 0.1))
                .frame(width: 5, height: 5)
                .offset(x: 9, y: -9)
        }
        .padding(5)
    }
}

private struct PizzaSliceShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + rect.width * 0.1, y: rect.minY + rect.height * 0.22))
        path.addLine(to: CGPoint(x: rect.maxX - rect.width * 0.08, y: rect.minY + rect.height * 0.36))
        path.addLine(to: CGPoint(x: rect.midX + rect.width * 0.02, y: rect.maxY - rect.height * 0.08))
        path.closeSubpath()
        return path
    }
}

private struct PoopOverlayView: View {
    var body: some View {
        ZStack {
            VStack(spacing: -8) {
                Circle()
                    .fill(Color(red: 0.42, green: 0.22, blue: 0.1))
                    .frame(width: 13, height: 13)
                Ellipse()
                    .fill(Color(red: 0.36, green: 0.18, blue: 0.08))
                    .frame(width: 25, height: 14)
                Ellipse()
                    .fill(Color(red: 0.3, green: 0.14, blue: 0.06))
                    .frame(width: 36, height: 16)
            }
            .offset(y: 2)

            Circle()
                .fill(Color.white.opacity(0.92))
                .frame(width: 5, height: 5)
                .offset(x: -6, y: 6)
            Circle()
                .fill(Color.white.opacity(0.92))
                .frame(width: 5, height: 5)
                .offset(x: 6, y: 6)
            Circle()
                .fill(Color.black.opacity(0.85))
                .frame(width: 2, height: 2)
                .offset(x: -6, y: 6)
            Circle()
                .fill(Color.black.opacity(0.85))
                .frame(width: 2, height: 2)
                .offset(x: 6, y: 6)
        }
    }
}
