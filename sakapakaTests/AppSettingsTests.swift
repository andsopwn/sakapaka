import Foundation
import XCTest
@testable import sakapaka

final class AppSettingsTests: XCTestCase {
    func testDefaultSettingsMatchFirstVersionScope() {
        let settings = AppSettings.default
        XCTAssertEqual(settings.visibleMenuMetrics, [.cpu, .memory, .temperature, .fan])
        XCTAssertEqual(settings.samplingIntervalSeconds, 0.5)
        XCTAssertEqual(settings.temperatureUnit, .celsius)
        XCTAssertEqual(settings.selectedCharacterID, "gunter")
        XCTAssertTrue(settings.floatingPetEnabled)
        XCTAssertFalse(settings.mischiefEnabled)
        XCTAssertEqual(settings.enabledMischiefs, PetMischief.allCases)
        XCTAssertTrue(settings.systemReactionsEnabled)
        XCTAssertTrue(settings.cursorAwarenessEnabled)
        XCTAssertTrue(settings.sleepWhenIdleEnabled)
        XCTAssertEqual(settings.sleepIdleThresholdSeconds, 120)
    }

    func testActiveMischiefKindsDoNotIncludeFootprints() {
        XCTAssertEqual(
            PetMischief.allCases.map(\.rawValue),
            ["pizza", "poop", "peek", "ball", "bone", "tug", "treat"]
        )
    }

    func testSettingsViewSplitsMajorControlsIntoTabs() {
        XCTAssertEqual(SettingsView.SettingsSectionTab.allCases.map(\.title), ["General", "Character", "Mischief"])
    }

    func testMenuBarPresetsMapToExpectedMetrics() {
        XCTAssertEqual(MenuBarPreset.auto.visibleMetrics, [.cpu, .memory, .network])
        XCTAssertEqual(MenuBarPreset.compact.visibleMetrics, [.cpu, .memory, .network])
        XCTAssertEqual(MenuBarPreset.graphOnly.visibleMetrics, [.network])
        XCTAssertEqual(MenuBarPreset.cpuRam.visibleMetrics, [.cpu, .memory])
        XCTAssertEqual(MenuBarPreset.thermal.visibleMetrics, [.temperature, .fan, .power])
        XCTAssertEqual(MenuBarPreset.full.visibleMetrics, MetricKind.allCases)
    }

    func testDefaultMenuBarPresetIsCustomToPreserveExistingMetricSelection() {
        XCTAssertEqual(AppSettings.default.menuBarPreset, .custom)
        XCTAssertEqual(AppSettings.default.visibleMenuMetrics, [.cpu, .memory, .temperature, .fan])
    }

    func testSettingsViewLimitsSamplingIntervalToFastRange() {
        XCTAssertEqual(SettingsView.samplingIntervalRange.lowerBound, 0.5)
        XCTAssertEqual(SettingsView.samplingIntervalRange.upperBound, 1.0)
        XCTAssertEqual(SettingsView.samplingIntervalStep, 0.1)
    }

    @MainActor
    func testSettingsStoreNormalizesPersistedSamplingIntervalIntoSupportedRange() throws {
        let suiteName = "sakapaka.AppSettingsTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        let key = "settings"
        defer {
            defaults.removeObject(forKey: key)
            defaults.removePersistentDomain(forName: suiteName)
        }

        var storedSettings = AppSettings.default
        storedSettings.samplingIntervalSeconds = 2.0
        defaults.set(try JSONEncoder().encode(storedSettings), forKey: key)

        let store = AppSettingsStore(storage: .userDefaults(defaults, key: key))

        XCTAssertEqual(store.settings.samplingIntervalSeconds, 1.0)
    }

    @MainActor
    func testSettingsStoreNormalizesUpdatedSamplingIntervalIntoSupportedRange() {
        let store = AppSettingsStore(storage: .inMemory)
        var settings = store.settings
        settings.samplingIntervalSeconds = 0.1

        store.update(settings)

        XCTAssertEqual(store.settings.samplingIntervalSeconds, 0.5)
    }

    @MainActor
    func testSettingsRoundTripThroughStore() {
        let store = AppSettingsStore(storage: .inMemory)
        var settings = AppSettings.default
        settings.characterScale = 1.5
        settings.mischiefEnabled = true
        settings.enabledMischiefs = [.pizza, .poop]
        settings.sleepWhenIdleEnabled = false
        store.update(settings)
        XCTAssertEqual(store.settings.characterScale, 1.5)
        XCTAssertTrue(store.settings.mischiefEnabled)
        XCTAssertEqual(store.settings.enabledMischiefs, [.pizza, .poop])
        XCTAssertFalse(store.settings.sleepWhenIdleEnabled)
    }

    func testLegacySettingsDecodeWithMischiefAndSleepDefaults() throws {
        let json = """
        {
            "visibleMenuMetrics": ["cpu", "memory"],
            "samplingIntervalSeconds": 0.75,
            "temperatureUnit": "celsius",
            "selectedCharacterID": "gunter",
            "characterScale": 1.35,
            "characterMovementSpeed": 0.8,
            "floatingPetEnabled": true,
            "floatingPetAlwaysOnTop": false,
            "launchAtLogin": true
        }
        """

        let settings = try JSONDecoder().decode(AppSettings.self, from: try XCTUnwrap(json.data(using: .utf8)))

        XCTAssertEqual(settings.visibleMenuMetrics, [.cpu, .memory])
        XCTAssertEqual(settings.samplingIntervalSeconds, 0.75)
        XCTAssertEqual(settings.characterScale, 1.35)
        XCTAssertEqual(settings.characterMovementSpeed, 0.8)
        XCTAssertFalse(settings.floatingPetAlwaysOnTop)
        XCTAssertTrue(settings.launchAtLogin)
        XCTAssertFalse(settings.mischiefEnabled)
        XCTAssertEqual(settings.enabledMischiefs, PetMischief.allCases)
        XCTAssertTrue(settings.systemReactionsEnabled)
        XCTAssertTrue(settings.cursorAwarenessEnabled)
        XCTAssertTrue(settings.sleepWhenIdleEnabled)
        XCTAssertEqual(settings.sleepIdleThresholdSeconds, 120)
        XCTAssertEqual(settings.menuBarPreset, .custom)
    }

    func testLegacyFootprintMischiefSettingIsIgnoredWhenDecoded() throws {
        let json = """
        {
            "enabledMischiefs": ["pizza", "footprints", "poop"]
        }
        """

        let settings = try JSONDecoder().decode(AppSettings.self, from: try XCTUnwrap(json.data(using: .utf8))).normalized()

        XCTAssertEqual(settings.enabledMischiefs, [.pizza, .poop])
    }

    @MainActor
    func testSettingsPersistAndReloadFromUserDefaults() {
        let suiteName = "sakapaka.AppSettingsTests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Unable to create isolated UserDefaults suite")
            return
        }
        let key = "settings"
        defer {
            defaults.removeObject(forKey: key)
            defaults.removePersistentDomain(forName: suiteName)
        }

        let store = AppSettingsStore(storage: .userDefaults(defaults, key: key))
        var settings = AppSettings.default
        settings.characterScale = 1.75
        store.update(settings)

        let reloadedStore = AppSettingsStore(storage: .userDefaults(defaults, key: key))
        XCTAssertEqual(reloadedStore.settings.characterScale, 1.75)
    }
}
