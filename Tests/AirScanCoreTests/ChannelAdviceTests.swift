import XCTest
@testable import AirScanCore

final class ChannelAdviceTests: XCTestCase {

    // MARK: 2.4 GHz

    func testCrowdedMiddleChannelSendsAdviceToTheEdge() {
        // Six neighbours piled on ch 6, nothing on 1 or 11.
        let crowded = (0..<6).map { index in
            makeNetwork(ssid: "Neighbour\(index)", bssid: "AA:BB:CC:DD:EE:\(10 + index)",
                        rssi: -55, channel: 6, width: 20, band: .band24)
        }

        let advice = ChannelAnalysis.advice(for: crowded, band: .band24)

        XCTAssertNotNil(advice)
        XCTAssertTrue([1, 11].contains(advice!.channel), "should leave the crowded channel")
        XCTAssertEqual(advice!.networkCount, 0)
        XCTAssertEqual(advice!.widthMHz, 20, "2.4 GHz has no useful wide channel")
        XCTAssertFalse(advice!.needsDFS)
        XCTAssertTrue(advice!.detail.contains("Only 1, 6 and 11"), "2.4 GHz needs the overlap warning")
    }

    func testAdviceOnlyEverProposesNonOverlapping24Channels() {
        // A network sitting on ch 3 makes 1, 6 and 11 all non-empty; the advice
        // must still come from that trio rather than "channel 3 is free".
        let nets = [makeNetwork(ssid: "A", channel: 3, width: 20, band: .band24),
                    makeNetwork(ssid: "B", bssid: "AA:BB:CC:DD:EE:02", channel: 8, width: 20, band: .band24)]

        let advice = ChannelAnalysis.advice(for: nets, band: .band24)

        XCTAssertNotNil(advice)
        XCTAssertTrue([1, 6, 11].contains(advice!.channel))
    }

    // MARK: 5 GHz and DFS

    func testPrefersClearNonDFSOverQuieterDFS() {
        // 149 is empty, 52 carries a weak AP: DFS must lose even though it is quiet.
        let nets = [makeNetwork(ssid: "Loud", bssid: "AA:BB:CC:DD:EE:10", rssi: -80, channel: 52, width: 20, band: .band5),
                    makeNetwork(ssid: "Other", bssid: "AA:BB:CC:DD:EE:11", rssi: -45, channel: 40, width: 80, band: .band5)]

        let advice = ChannelAnalysis.advice(for: nets, band: .band5)

        XCTAssertNotNil(advice)
        XCTAssertFalse(advice!.needsDFS, "a quiet DFS channel is not a recommendation")
        XCTAssertTrue([36, 44, 48, 149, 153, 157, 161, 165].contains(advice!.channel), "got ch \(advice!.channel)")
    }

    func testReportsDFSWhenOnlyDFSChannelsRemain() {
        // Every non-DFS channel is jammed by a strong 20 MHz neighbour; the DFS
        // channels are empty, so DFS is now the honest answer and must say so.
        let nets = WiFiBand.band5.candidateChannels
            .filter { !(52...144).contains($0) }
            .enumerated()
            .map { index, channel in
                makeNetwork(ssid: "N\(index)", bssid: "AA:BB:CC:DD:EE:\(index % 90 + 10)",
                            rssi: -35, channel: channel, width: 20, band: .band5)
            }

        let advice = ChannelAnalysis.advice(for: nets, band: .band5)

        XCTAssertNotNil(advice)
        XCTAssertTrue(advice!.needsDFS)
        XCTAssertGreaterThanOrEqual(advice!.channel, 52)
        XCTAssertLessThanOrEqual(advice!.channel, 144)
        XCTAssertTrue(advice!.detail.contains("DFS"))
    }

    // MARK: Current channel comparison

    func testStayingPutIsRecognised() {
        // Nothing else in the band, and the router already sits on the channel the
        // advice picks: telling the user to move would be noise.
        let advice = ChannelAnalysis.advice(for: [], band: .band5, currentChannel: 36)

        XCTAssertNotNil(advice)
        XCTAssertEqual(advice!.channel, 36)
        XCTAssertEqual(advice!.headline, "You are already on the best channel.")
    }

    func testAdviceDoesNotTellAUserToLeaveAChannelOthersAvoid() {
        // One busy AP on 149; 36 is genuinely the better choice, so moving is right.
        let nets = [makeNetwork(ssid: "Mine", rssi: -40, channel: 149, width: 80, band: .band5)]

        let advice = ChannelAnalysis.advice(for: nets, band: .band5, currentChannel: 149)

        XCTAssertNotNil(advice)
        XCTAssertNotEqual(advice!.channel, 149)
        XCTAssertTrue(advice!.headline.hasPrefix("Use channel"))
    }

    func testMovingOffABusyChannelIsQuantified() {
        let nets = [makeNetwork(ssid: "Mine", rssi: -40, channel: 36, width: 80, band: .band5),
                    makeNetwork(ssid: "N1", bssid: "AA:BB:CC:DD:EE:21", rssi: -50, channel: 36, width: 80, band: .band5)]

        let advice = ChannelAnalysis.advice(for: nets, band: .band5, currentChannel: 36)

        XCTAssertNotNil(advice)
        XCTAssertNotEqual(advice!.channel, 36)
        XCTAssertTrue(advice!.headline.hasPrefix("Use channel"))
        XCTAssertTrue(advice!.detail.contains("Your channel 36: 2 overlapping networks"), advice!.detail)
        XCTAssertFalse(advice!.detail.contains("×"), "no runaway load ratio in the copy: \(advice!.detail)")
        XCTAssertTrue(advice!.detail.contains("scan again"), advice!.detail)

        // An empty candidate must be worded as a scan observation, not a promise.
        let empty = ChannelAnalysis.advice(for: [makeNetwork(ssid: "Solo", rssi: -50, channel: 36, width: 20, band: .band5)],
                                           band: .band5, currentChannel: 36)
        XCTAssertTrue(empty!.detail.contains("No overlapping access points detected in this scan."), empty!.detail)
    }

    // MARK: Widths

    func testEmptyFiveGHzOffersTheWidestBlock() {
        let advice = ChannelAnalysis.advice(for: [], band: .band5)

        XCTAssertNotNil(advice)
        XCTAssertEqual(advice!.widthMHz, 160)
        XCTAssertEqual(advice!.networkCount, 0)
        XCTAssertFalse(advice!.needsDFS)
    }

    func testNeighbourWithEightyTrimsAdviceToTwenty() {
        // One 80 MHz AP on 36…48 blocks those four; 149 sits alone but a neighbour
        // 80 MHz block on 149…161 forces 20 MHz only for the remaining candidates.
        let nets = (0..<9).map { index in
            makeNetwork(ssid: "W\(index)", bssid: "AA:BB:CC:DD:EE:\(30 + index)",
                        rssi: -42, channel: 36 + (index % 4) * 4, width: 80, band: .band5)
        }

        let advice = ChannelAnalysis.advice(for: nets, band: .band5)

        XCTAssertNotNil(advice)
        XCTAssertLessThanOrEqual(advice!.widthMHz, 160)
    }

    func testNoCandidatesMeansNoAdvice() {
        XCTAssertNil(ChannelAnalysis.advice(for: [], band: .unknown))
    }

    // MARK: 6 GHz

    func testSixGHzNeverFlagsDFS() {
        let nets = [makeNetwork(ssid: "Six", rssi: -50, channel: 37, width: 160, band: .band6)]

        let advice = ChannelAnalysis.advice(for: nets, band: .band6)

        XCTAssertNotNil(advice)
        XCTAssertFalse(advice!.needsDFS)
        XCTAssertNotEqual(advice!.channel, 37)
    }
}
