import AppKit
import Combine
import SwiftUI

@MainActor
final class StatusBarController: NSObject {
    private let statusItem: NSStatusItem
    private let popover = NSPopover()
    private var cancellables: Set<AnyCancellable> = []
    private var currentMetricHistory: MetricHistory
    private var currentMenuBarText: String

    init(
        metricStore: MetricStore,
        settingsStore: AppSettingsStore,
        petWindowController: FloatingPetWindowController
    ) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        currentMenuBarText = metricStore.menuBarText
        currentMetricHistory = metricStore.history
        super.init()

        if let button = statusItem.button {
            button.title = ""
            button.attributedTitle = MenuBarPresentation.attributedStatusTitle(
                text: currentMenuBarText,
                networkHistory: []
            )
            button.target = self
            button.action = #selector(togglePopover)
        }

        popover.behavior = .transient
        popover.contentSize = NSSize(width: 370, height: 620)
        popover.contentViewController = NSHostingController(
            rootView: DetailPanelView(
                metricStore: metricStore,
                settingsStore: settingsStore,
                toggleFloatingPet: {
                    petWindowController.toggle()
                }
            )
        )

        metricStore.$menuBarText
            .receive(on: RunLoop.main)
            .sink { [weak self] text in
                self?.currentMenuBarText = text
                self?.applyStatusTitle()
            }
            .store(in: &cancellables)

        metricStore.$history
            .receive(on: RunLoop.main)
            .sink { [weak self] history in
                self?.currentMetricHistory = history
                self?.applyStatusTitle()
            }
            .store(in: &cancellables)
    }

    @objc private func togglePopover() {
        guard let button = statusItem.button else { return }

        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    private func applyStatusTitle() {
        guard let button = statusItem.button else { return }
        button.title = ""
        button.attributedTitle = MenuBarPresentation.attributedStatusTitle(
            text: currentMenuBarText,
            networkHistory: currentMenuBarText.contains("NET")
                ? MenuBarPresentation.networkHistory(from: currentMetricHistory)
                : []
        )
    }
}
