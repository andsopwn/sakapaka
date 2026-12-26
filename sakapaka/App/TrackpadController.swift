import AppKit
import ApplicationServices
import Combine

@MainActor
final class TrackpadController: ObservableObject {
    enum Status { case off, needsAccess, unavailable, ready }
    @Published private(set) var status: Status = .off
    private var scrollTap: CFMachPort?
    private var touchTap: CFMachPort?
    private var gesture = TrackpadGesture()
    private let controls = EdgeControls()
    private var permissionCheck: Task<Void, Never>?

    func configure(enabled: Bool) {
        guard enabled else { stop(); return }
        guard AXIsProcessTrusted() else {
            if status == .needsAccess { return }
            stop()
            status = .needsAccess
            return
        }
        if status == .ready { return }

        let scrollMask: NSEvent.EventTypeMask = [.scrollWheel, .flagsChanged]
        guard let touches = installTap(for: .gesture, options: .listenOnly) else {
            status = .unavailable
            return
        }
        touchTap = touches
        CGEvent.tapEnable(tap: touches, enable: CGEventSource.flagsState(.combinedSessionState).contains(.maskCommand))
        guard let scroll = installTap(for: scrollMask, options: .defaultTap) else {
            stop()
            status = .unavailable
            return
        }
        scrollTap = scroll
        status = .ready
    }

    func requestAccess() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        if AXIsProcessTrustedWithOptions(options) { configure(enabled: true); return }
        permissionCheck?.cancel()
        permissionCheck = Task { [weak self] in
            for _ in 0..<60 {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                guard self?.status == .needsAccess else { return }
                if AXIsProcessTrusted() {
                    self?.configure(enabled: true)
                    return
                }
            }
        }
    }

    func stop() {
        permissionCheck?.cancel()
        if let scrollTap { CFMachPortInvalidate(scrollTap) }
        if let touchTap { CFMachPortInvalidate(touchTap) }
        scrollTap = nil
        touchTap = nil
        gesture = TrackpadGesture()
        controls.reset()
        status = .off
    }

    func screensChanged() {
        controls.screensChanged()
    }

    private func installTap(for mask: NSEvent.EventTypeMask, options: CGEventTapOptions) -> CFMachPort? {
        let callback: CGEventTapCallBack = { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            let controller = Unmanaged<TrackpadController>.fromOpaque(context).takeUnretainedValue()
            let consumed = MainActor.assumeIsolated { controller.handle(type, event) }
            return consumed ? nil : Unmanaged.passUnretained(event)
        }
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                          options: options, eventsOfInterest: CGEventMask(mask.rawValue),
                                          callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque()),
              let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else { return nil }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        return tap
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            // Disabling the touch tap on Command-up also delivers this notification.
            if let scrollTap, !CGEvent.tapIsEnabled(tap: scrollTap) {
                gesture = TrackpadGesture()
                CGEvent.tapEnable(tap: scrollTap, enable: true)
            }
            if let touchTap, !CGEvent.tapIsEnabled(tap: touchTap),
               CGEventSource.flagsState(.combinedSessionState).contains(.maskCommand) {
                CGEvent.tapEnable(tap: touchTap, enable: true)
            }
            return false
        }
        if type == .flagsChanged {
            let command = event.flags.contains(.maskCommand)
            if let touchTap, CGEvent.tapIsEnabled(tap: touchTap) != command {
                CGEvent.tapEnable(tap: touchTap, enable: command)
            }
            if !command { gesture.releaseCommand() }
            return false
        }
        if type == .scrollWheel && !event.flags.contains(.maskCommand) && !gesture.hasCapturedScroll { return false }
        guard let input = NSEvent(cgEvent: event) else { return false }
        if input.type == .gesture {
            guard !input.allTouches().isEmpty else { return false }
            let positions = input.touches(matching: .touching, in: nil).compactMap { touch in
                touch.type == .indirect && !touch.isResting ? touch.normalizedPosition.x : nil
            }
            gesture.touch(positions, time: input.timestamp)
            return false
        }
        guard input.type == .scrollWheel else { return false }
        switch gesture.scroll(phase: input.phase, momentum: input.momentumPhase, modifiers: input.modifierFlags,
                              precise: input.hasPreciseScrollingDeltas, x: input.scrollingDeltaX, y: input.scrollingDeltaY,
                              inverted: input.isDirectionInvertedFromDevice, time: input.timestamp) {
        case .pass: return false
        case .consume: return true
        case let .adjust(control, percent):
            // Return the event tap immediately, before any audio, display or window operations.
            DispatchQueue.main.async { [weak self] in
                guard let self, status == .ready else { return }
                controls.adjust(control, by: percent)
            }
            return true
        }
    }
}
