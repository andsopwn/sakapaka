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
        case .ball:
            return CGSize(width: 38, height: 38)
        case .bone:
            return CGSize(width: 54, height: 28)
        case .tug:
            return CGSize(width: 58, height: 34)
        case .treat:
            return CGSize(width: 34, height: 42)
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
        case .ball, .bone, .tug, .treat:
            return 3.0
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
        case .ball:
            return CGPoint(x: petFrame.midX - size.width / 2, y: petFrame.maxY - size.height * 0.8)
        case .bone:
            return CGPoint(x: petFrame.midX - size.width / 2, y: petFrame.minY + petFrame.height * 0.18)
        case .tug:
            return CGPoint(x: petFrame.midX + petFrame.width * 0.06, y: petFrame.midY - size.height / 2)
        case .treat:
            return CGPoint(x: petFrame.midX - size.width / 2, y: petFrame.maxY - size.height * 0.9)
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
            case .ball:
                BallOverlayView()
            case .bone:
                BoneOverlayView()
            case .tug:
                TugToyOverlayView()
            case .treat:
                TreatOverlayView()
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

private struct BallOverlayView: View {
    var body: some View {
        Circle()
            .fill(Color(red: 0.92, green: 0.08, blue: 0.07))
            .overlay(Circle().stroke(Color.black.opacity(0.75), lineWidth: 2))
            .overlay(
                Path { path in
                    path.move(to: CGPoint(x: 7, y: 22))
                    path.addCurve(to: CGPoint(x: 31, y: 14), control1: CGPoint(x: 15, y: 13), control2: CGPoint(x: 23, y: 25))
                }
                .stroke(Color.white.opacity(0.85), lineWidth: 2)
            )
            .padding(3)
    }
}

private struct BoneOverlayView: View {
    var body: some View {
        ZStack {
            Capsule()
                .fill(Color(red: 0.96, green: 0.82, blue: 0.52))
                .frame(width: 42, height: 12)
            HStack(spacing: 28) {
                VStack(spacing: -2) {
                    Circle().frame(width: 12, height: 12)
                    Circle().frame(width: 12, height: 12)
                }
                VStack(spacing: -2) {
                    Circle().frame(width: 12, height: 12)
                    Circle().frame(width: 12, height: 12)
                }
            }
            .foregroundStyle(Color(red: 0.96, green: 0.82, blue: 0.52))
        }
        .overlay(BoneOutlineShape().stroke(Color.black.opacity(0.65), lineWidth: 2))
        .padding(2)
    }
}

private struct BoneOutlineShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addRoundedRect(in: rect.insetBy(dx: 4, dy: 8), cornerSize: CGSize(width: 7, height: 7))
        path.addEllipse(in: CGRect(x: rect.minX + 1, y: rect.minY + 3, width: 14, height: 14))
        path.addEllipse(in: CGRect(x: rect.minX + 1, y: rect.maxY - 17, width: 14, height: 14))
        path.addEllipse(in: CGRect(x: rect.maxX - 15, y: rect.minY + 3, width: 14, height: 14))
        path.addEllipse(in: CGRect(x: rect.maxX - 15, y: rect.maxY - 17, width: 14, height: 14))
        return path
    }
}

private struct TugToyOverlayView: View {
    var body: some View {
        ZStack {
            Capsule()
                .fill(Color(red: 0.12, green: 0.27, blue: 0.85))
                .frame(width: 46, height: 9)
                .rotationEffect(.degrees(-12))
            Capsule()
                .fill(Color(red: 0.9, green: 0.1, blue: 0.12))
                .frame(width: 46, height: 5)
                .rotationEffect(.degrees(-12))
            Circle()
                .fill(Color(red: 0.12, green: 0.27, blue: 0.85))
                .frame(width: 15, height: 15)
                .offset(x: -23, y: 6)
            Circle()
                .fill(Color(red: 0.9, green: 0.1, blue: 0.12))
                .frame(width: 15, height: 15)
                .offset(x: 23, y: -6)
        }
    }
}

private struct TreatOverlayView: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 5)
            .fill(Color(red: 0.62, green: 0.36, blue: 0.12))
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.black.opacity(0.7), lineWidth: 2))
            .overlay(
                VStack(spacing: 5) {
                    HStack(spacing: 5) {
                        Circle().frame(width: 4, height: 4)
                        Circle().frame(width: 4, height: 4)
                    }
                    HStack(spacing: 5) {
                        Circle().frame(width: 4, height: 4)
                        Circle().frame(width: 4, height: 4)
                    }
                }
                .foregroundStyle(Color(red: 0.2, green: 0.12, blue: 0.05))
            )
            .padding(4)
    }
}
