import XCTest
@testable import AirScanCore

final class AppPreferencesTests: XCTestCase {

    func testTextSizesScaleMonotonicallyAndDefaultIsLargerThanBefore() {
        let scales = TextSizeSetting.allCases.map(\.scale)
        XCTAssertEqual(scales, scales.sorted(), "each step must be at least as large as the one before")
        XCTAssertEqual(Set(scales).count, scales.count, "no two choices may look the same")
        XCTAssertEqual(TextSizeSetting.standard.scale, 1.0)
        XCTAssertGreaterThan(TextSizeSetting.default.scale, 1.0, "the default must fix the too-small type")
        XCTAssertEqual(TextSizeSetting.default, .large)
        XCTAssertLessThanOrEqual(scales.last!, 2.0, "a scale beyond 2× would break every fixed-width layout")
    }

    func testSignalDisplayMapsRSSIOrQuality() {
        XCTAssertEqual(SignalDisplay.allCases.map(\.title), ["dBm", "%"])
        XCTAssertEqual(SignalDisplay.dBm.value(for: -52), -52)
        XCTAssertEqual(SignalDisplay.percent.value(for: -52), SignalScale.quality(for: -52))
        XCTAssertEqual(SignalDisplay.percent.value(for: -40), 100)
        XCTAssertEqual(SignalDisplay.percent.value(for: -95), 10)
    }

    func testAppearanceChoicesRoundTripThroughTheirRawValues() {
        for choice in AppAppearance.allCases {
            XCTAssertEqual(AppAppearance(rawValue: choice.rawValue), choice)
            XCTAssertFalse(choice.title.isEmpty)
        }
        XCTAssertEqual(AppAppearance.allCases.map(\.title), ["System", "Light", "Dark"])
    }

    func testTextSizeTitlesAreDistinct() {
        let titles = TextSizeSetting.allCases.map(\.title)
        XCTAssertEqual(Set(titles).count, titles.count)
        for choice in TextSizeSetting.allCases {
            XCTAssertEqual(TextSizeSetting(rawValue: choice.rawValue), choice)
        }
    }
}
