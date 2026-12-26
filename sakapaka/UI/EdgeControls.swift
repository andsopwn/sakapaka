import AudioToolbox
import SwiftUI

@MainActor
final class EdgeControls {
    private var shades: [CGDirectDisplayID: NSPanel] = [:]
    private var hud: NSPanel?
    private var dismissal: Task<Void, Never>?

    func adjust(_ control: TrackpadGesture.Control, by percent: Int) {
        let delta = Float(percent) / 100
        let value = control == .volume ? OutputVolume.adjust(by: delta) : adjustBrightness(by: delta)
        showLevel(control, value: value)
    }

    func reset() {
        dismissal?.cancel()
        hud?.orderOut(nil)
        hud = nil
        for shade in shades.values { shade.orderOut(nil) }
        shades.removeAll()
    }

    func screensChanged() {
        let screens = NSScreen.screens
        for (id, shade) in shades {
            if let screen = screens.first(where: { $0.displayID == id }) {
                shade.setFrame(screen.frame, display: true)
            } else {
                shade.orderOut(nil)
                shades.removeValue(forKey: id)
            }
        }
    }

    private func adjustBrightness(by delta: Float) -> Float? {
        var primary: Float?
        for screen in NSScreen.screens {
            guard let id = screen.displayID else { continue }
            let value: Float
            if shades[id] == nil, let level = DisplayBrightness.adjust(id: id, by: delta) {
                value = level
            } else {
                // External panels without a system brightness control get a click-through shade.
                let current = 1 - Float(shades[id]?.alphaValue ?? 0)
                value = min(1, max(0.15, current + delta))
                if value >= 0.999 {
                    shades.removeValue(forKey: id)?.orderOut(nil)
                } else {
                    let shade = shades[id] ?? Self.panel()
                    if shades[id] == nil {
                        shade.backgroundColor = .black
                        shade.setFrame(screen.frame, display: false)
                        shades[id] = shade
                    }
                    shade.alphaValue = CGFloat(1 - value)
                    if !shade.isVisible { shade.orderFrontRegardless() }
                }
            }
            if primary == nil { primary = value }
        }
        return primary
    }

    private static func panel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.level = .init(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.setAccessibilityElement(false)
        return panel
    }

    private func showLevel(_ control: TrackpadGesture.Control, value: Float?) {
        guard let screen = NSScreen.screens.first else { return }
        let panel = hud ?? Self.panel()
        let view = LevelIndicator(control: control, value: value)
        if let host = panel.contentView as? NSHostingView<LevelIndicator> {
            host.rootView = view
        } else {
            panel.level = .init(rawValue: panel.level.rawValue + 1)
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.contentView = NSHostingView(rootView: view)
            hud = panel
        }
        let frame = screen.visibleFrame
        panel.setFrame(NSRect(x: frame.midX - 116, y: frame.maxY - 64, width: 232, height: 46), display: true)
        if !panel.isVisible { panel.orderFrontRegardless() }
        dismissal?.cancel()
        dismissal = Task { [weak panel] in
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
            panel?.orderOut(nil)
        }
    }
}

private extension NSScreen {
    var displayID: CGDirectDisplayID? { deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID }
}

private struct LevelIndicator: View {
    let control: TrackpadGesture.Control
    let value: Float?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: control == .brightness ? "sun.max.fill" : (value == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill"))
                .frame(width: 20)
            if let value {
                ProgressView(value: value).tint(.accentColor)
                Text("\(Int((value * 100).rounded()))%")
                    .monospacedDigit().frame(width: 44, alignment: .trailing)
            } else {
                Text("Control unavailable")
            }
        }
        .font(.system(size: 14, weight: .medium))
        .padding(.horizontal, 16)
        .frame(width: 232, height: 46)
        .background(.regularMaterial, in: Capsule())
    }
}

private enum OutputVolume {
    static func adjust(by delta: Float) -> Float? {
        var device = AudioDeviceID(kAudioObjectUnknown)
        var output = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &output, 0, nil, &size, &device) == noErr,
              device != kAudioObjectUnknown else { return nil }

        var volume = AudioObjectPropertyAddress(mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                                                mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        var mute = volume
        mute.mSelector = kAudioDevicePropertyMute
        var muted: UInt32 = 0
        var muteSize = UInt32(MemoryLayout<UInt32>.size)
        let canReadMute = AudioObjectGetPropertyData(device, &mute, 0, nil, &muteSize, &muted) == noErr
        var level: Float = 0
        size = UInt32(MemoryLayout<Float>.size)
        guard AudioObjectGetPropertyData(device, &volume, 0, nil, &size, &level) == noErr, level.isFinite else { return nil }
        if muted != 0 && delta < 0 { return 0 }
        level = min(1, max(0, (muted == 0 ? level : 0) + delta))
        guard AudioObjectSetPropertyData(device, &volume, 0, nil, size, &level) == noErr else { return nil }
        if canReadMute && (muted != 0) != (level == 0) {
            muted = level == 0 ? 1 : 0
            if AudioObjectSetPropertyData(device, &mute, 0, nil, muteSize, &muted) != noErr && level > 0 { return nil }
        }
        return level
    }
}

private enum DisplayBrightness {
    private typealias Get = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Set = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private static let api: (get: Get, set: Set)? = {
        guard let framework = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY),
              let get = dlsym(framework, "DisplayServicesGetBrightness"),
              let set = dlsym(framework, "DisplayServicesSetBrightness") else { return nil }
        return (unsafeBitCast(get, to: Get.self), unsafeBitCast(set, to: Set.self))
    }()

    static func adjust(id: CGDirectDisplayID, by delta: Float) -> Float? {
        var level: Float = 0
        guard let api, api.get(id, &level) == 0, (0...1).contains(level) else { return nil }
        let target = min(1, max(min(level, 0.05), level + delta))
        return api.set(id, target) == 0 ? target : nil
    }
}
