import AppKit
import Combine
import SwiftUI

@MainActor
final class StatusBarController: NSObject {
    private let statusItem: NSStatusItem
    private let popover = NSPopover()
    private var cancellables: Set<AnyCancellable> = []
    private var networkHistory: [NetworkGraphSample] = []
    private var currentMenuBarText: String

    init(
        metricStore: MetricStore,
        settingsStore: AppSettingsStore,
        petWindowController: FloatingPetWindowController
    ) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        currentMenuBarText = metricStore.menuBarText
        super.init()

        if let button = statusItem.button {
            button.title = ""
            button.attributedTitle = MenuBarPresentation.attributedStatusTitle(
                text: currentMenuBarText,
                networkHistory: networkHistory
            )
            button.target = self
            button.action = #selector(togglePopover)
        }

        popover.behavior = .transient
        popover.contentSize = NSSize(width: 320, height: 340)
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

        metricStore.$snapshot
            .receive(on: RunLoop.main)
            .sink { [weak self] snapshot in
                self?.recordNetworkSample(from: snapshot)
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

    private func recordNetworkSample(from snapshot: MetricSnapshot) {
        guard let sample = MenuBarPresentation.networkSample(from: snapshot) else {
            networkHistory = []
            return
        }

        networkHistory.append(sample)
        networkHistory = MenuBarPresentation.trimmedNetworkHistory(networkHistory)
    }

    private func applyStatusTitle() {
        guard let button = statusItem.button else { return }
        button.title = ""
        networkHistory = MenuBarPresentation.trimmedNetworkHistory(networkHistory)
        button.attributedTitle = MenuBarPresentation.attributedStatusTitle(
            text: currentMenuBarText,
            networkHistory: currentMenuBarText.contains("NET") ? networkHistory : []
        )
    }
}
