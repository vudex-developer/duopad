import XCTest
@testable import DuoPadKit

final class AppPresetTests: XCTestCase {
    func testOnlyInstalledAppsAndWebPresetsAreOffered() {
        let groups = AppPresets.available { $0 == "com.apple.Terminal" }
        let titles = groups.flatMap { $0.presets.map(\.title) }
        XCTAssertEqual(titles, ["Gmail", "Terminal"])
        XCTAssertEqual(groups.map(\.name), ["Communication", "Development"])
    }

    func testPresetKeysAreNeutralAndActionsAreLaunchOrURL() {
        for preset in AppPresets.groups.flatMap(\.presets) {
            XCTAssertEqual(preset.key().tint, AppPreset.neutralTint)
            switch preset.action {
            case .launchApp(let id): XCTAssertFalse(id.isEmpty)
            case .openURL(let url): XCTAssertTrue(url.hasPrefix("https://"))
            default: XCTFail("\(preset.title) has an unexpected action")
            }
        }
        let titles = AppPresets.groups.flatMap(\.presets).map(\.title)
        XCTAssertEqual(Set(titles).count, titles.count)
    }

    func testAppFoundUnderAnOlderBundleIDOpensThatOne() {
        let groups = AppPresets.available { $0 == "com.openai.chat" }
        let chat = groups.flatMap(\.presets).first { $0.title == "ChatGPT" }
        XCTAssertEqual(chat?.action, .launchApp(bundleID: "com.openai.chat"))
    }
}
