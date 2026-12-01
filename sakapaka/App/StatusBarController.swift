import AppKit
import Combine
import SwiftUI

@MainActor
final class StatusBarController: NSObject, NSPopoverDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private let metricStore: MetricStore
    private let settingsStore: AppSettingsStore
    private let presentation = MenuBarPresentation()
    private var titleObservation: AnyCancellable?

    init(metricStore: MetricStore, settingsStore: AppSettingsStore) {
        self.metricStore = metricStore
        self.settingsStore = settingsStore
        super.init()

        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePopover)
        statusItem.button?.setAccessibilityLabel("sakapaka")
        popover.behavior = .transient
        popover.animates = false
        popover.delegate = self

        titleObservation = metricStore.menuBar.sink { [weak self] content in
            guard let self, let button = statusItem.button else { return }
            presentation.update(button, with: content)
        }
    }

    @objc private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.close()
            return
        }

        let height = min(560, (button.window?.screen?.visibleFrame.height ?? 620) - 24)
        let size = NSSize(width: 400, height: height)
        let panel = DetailPanelView(metricStore: metricStore, settingsStore: settingsStore) { [weak self] in
            self?.popover.close()
        }
        popover.contentViewController = NSHostingController(rootView: panel.frame(width: size.width, height: size.height))
        popover.contentSize = size
        NSApp.activate()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    func popoverWillShow(_ notification: Notification) {
        metricStore.isDetailPopoverShown = true
    }

    func popoverDidClose(_ notification: Notification) {
        metricStore.isDetailPopoverShown = false
        popover.contentViewController = nil
    }
}
