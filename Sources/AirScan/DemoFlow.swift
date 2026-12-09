// Scripted tour of the UI for the App Review screen recording.
//
// Enabled with `--demo-flow`. Steps through the real views with real scan data so
// the recording shows a typical session without needing synthetic mouse events.
// Timing is deliberately slow: the reviewer must be able to read each state.

import Foundation
import AppKit

@MainActor
func runDemoFlow(model: AppModel) async {
    func wait(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    NotificationCenter.default.post(name: .airScanDemoDidStart, object: nil)

    // 1. let the first scan land and the list settle
    await wait(9)

    // 2. band filter: 5 GHz only
    model.section = .networks
    model.toggleBand(.band5)
    await wait(6)

    // 3. name filter
    model.toggleBand(.band5)
    model.setQuery("HKK")
    await wait(6)

    // 4. frequency window (6 GHz downlink block)
    model.setQuery("")
    model.advancedFiltersExpanded = true
    await wait(2)
    model.setFrequencyMin(5925)
    model.setFrequencyMax(6425)
    await wait(6)

    // 5. hidden networks
    model.setFrequencyMin(nil)
    model.setFrequencyMax(nil)
    model.setShowHidden(true)
    await wait(5)

    // 6. channel occupancy per band
    model.setShowHidden(false)
    model.section = .channels
    model.channelsBand = .band5
    await wait(5)
    model.channelsBand = .band6
    await wait(5)
    model.channelsBand = .band24
    await wait(4)

    // 7. back to the list, inspect the strongest network
    model.section = .networks
    model.selectFirstVisibleIfNeeded()
    if let strongest = model.strongest {
        model.select(strongest)
    }
    await wait(8)

    // 8. About window
    NotificationCenter.default.post(name: .airScanShowAbout, object: nil)
    await wait(6)

    // 9. tidy exit so the recording ends predictably
    NotificationCenter.default.post(name: .airScanDemoDidFinish, object: nil)
    NSApp.terminate(nil)
}

extension Notification.Name {
    static let airScanDemoDidStart = Notification.Name("AirScanDemoDidStart")
    static let airScanShowAbout = Notification.Name("AirScanShowAbout")
    static let airScanDemoDidFinish = Notification.Name("AirScanDemoDidFinish")
}
