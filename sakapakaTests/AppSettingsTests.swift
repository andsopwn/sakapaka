import Foundation
import XCTest
@testable import sakapaka

final class AppSettingsTests: XCTestCase {
    func testDefaultSettings() {
        let settings = AppSettings.default
        XCTAssertEqual(settings.visibleMenuMetrics, [.cpu, .memory, .temperature, .fan])
        XCTAssertEqual(settings.menuBarPreset, .custom)
        XCTAssertEqual(settings.samplingIntervalSeconds, 1)
        XCTAssertEqual(settings.temperatureUnit, .celsius)
        XCTAssertFalse(settings.launchAtLogin)
        XCTAssertTrue(settings.edgeScrollEnabled)
    }

    func testMenuBarPresetsMapToExpectedMetrics() {
        XCTAssertEqual(MenuBarPreset.auto.visibleMetrics, [.cpu, .memory, .network])
        XCTAssertEqual(MenuBarPreset.compact.visibleMetrics, [.cpu, .memory, .network])
        XCTAssertEqual(MenuBarPreset.graphOnly.visibleMetrics, [.network])
        XCTAssertEqual(MenuBarPreset.cpuRam.visibleMetrics, [.cpu, .memory])
        XCTAssertEqual(MenuBarPreset.thermal.visibleMetrics, [.temperature, .fan, .power])
        XCTAssertEqual(MenuBarPreset.full.visibleMetrics, MetricKind.allCases)
    }

    @MainActor
    func testSettingsStoreClampsIntervalsAndKeepsCustomMetricsInDisplayOrder() {
        let store = AppSettingsStore(storage: .inMemory)
        var settings = store.settings
        settings.visibleMenuMetrics = [.fan, .memory, .fan]
        settings.samplingIntervalSeconds = 10
        store.update(settings)
        XCTAssertEqual(store.settings.visibleMenuMetrics, [.memory, .fan])
        XCTAssertEqual(store.settings.samplingIntervalSeconds, 5)
        settings.samplingIntervalSeconds = 0.1
        store.update(settings)
        XCTAssertEqual(store.settings.samplingIntervalSeconds, 0.5)
        settings.samplingIntervalSeconds = .nan
        store.update(settings)
        XCTAssertEqual(store.settings.samplingIntervalSeconds, AppSettings.default.samplingIntervalSeconds)
    }

    @MainActor
    func testLegacyPreferencesSurviveLoadingAndSavingWithoutCharacterKeys() throws {
        let name = "sakapaka.AppSettingsTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let key = "sakapaka.settings.v1"
        defaults.set(Data("""
        {"visibleMenuMetrics":["cpu","network"],"samplingIntervalSeconds":0.75,"temperatureUnit":"fahrenheit",
         "selectedCharacterID":"dog","floatingPetEnabled":true,"enabledMischiefs":["pizza"],"launchAtLogin":true}
        """.utf8), forKey: key)

        let store = AppSettingsStore(storage: .userDefaults(defaults, key: key))
        XCTAssertEqual(store.settings.visibleMenuMetrics, [.cpu, .network])
        XCTAssertEqual(store.settings.samplingIntervalSeconds, 0.75)
        XCTAssertEqual(store.settings.temperatureUnit, .fahrenheit)
        XCTAssertEqual(store.settings.menuBarPreset, .custom)
        XCTAssertTrue(store.settings.launchAtLogin)
        XCTAssertTrue(store.settings.edgeScrollEnabled)

        var edited = store.settings
        edited.menuBarPreset = .thermal
        edited.edgeScrollEnabled = false
        store.update(edited)
        let reloaded = AppSettingsStore(storage: .userDefaults(defaults, key: key))
        XCTAssertEqual(reloaded.settings, store.settings)
        XCTAssertEqual(reloaded.settings.menuMetrics, [.temperature, .fan, .power])
        let data = try XCTUnwrap(defaults.data(forKey: key))
        let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(Set(fields.keys), ["visibleMenuMetrics", "menuBarPreset", "samplingIntervalSeconds", "temperatureUnit", "launchAtLogin", "edgeScrollEnabled"])
        XCTAssertFalse(reloaded.settings.edgeScrollEnabled)
        edited = reloaded.settings
        edited.menuBarPreset = .custom
        reloaded.update(edited)
        XCTAssertEqual(reloaded.settings.menuMetrics, [.cpu, .network])
    }
}
