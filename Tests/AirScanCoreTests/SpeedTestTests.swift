import XCTest
@testable import AirScanCore

/// Records what the runner asked for and replays canned replies, so no test here
/// ever opens a socket.
actor FakeTransport: SpeedTestTransport {
    private let replies: [String: SpeedTestResponse]
    private(set) var requests: [SpeedTestRequest] = []

    init(replies: [String: SpeedTestResponse]) {
        self.replies = replies
    }

    func send(_ request: SpeedTestRequest) async throws -> SpeedTestResponse {
        requests.append(request)
        guard let reply = replies[request.url.absoluteString] else {
            return SpeedTestResponse(status: 404, bytes: 0, seconds: 0)
        }
        return reply
    }
}

/// Progress is reported synchronously inside `run`, so a locked box preserves order
/// without the concurrency checker rejecting a mutated capture.
final class PhaseRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [SpeedTestPhase] = []

    func add(_ phase: SpeedTestPhase) {
        lock.lock(); items.append(phase); lock.unlock()
    }

    var phases: [SpeedTestPhase] {
        lock.lock(); defer { lock.unlock() }; return items
    }
}

final class SpeedTestTests: XCTestCase {

    private let metaPayload = #"{"colo":"AMS","city":"Amsterdam","country":"NL"}"#.data(using: .utf8)!

    private func config() -> SpeedTestConfiguration {
        SpeedTestConfiguration(latencySamples: 3, downloadBytes: 25_000_000, uploadBytes: 10_000_000)
    }

    /// Every endpoint answered by default, so a test only overrides what it is about.
    private func transport(probeSeconds: Double = 0.02,
                           down: SpeedTestResponse = SpeedTestResponse(status: 200, bytes: 25_000_000, seconds: 2.0),
                           up: SpeedTestResponse = SpeedTestResponse(status: 200, bytes: 0, seconds: 1.0),
                           meta: SpeedTestResponse? = nil) -> FakeTransport {
        let configuration = SpeedTestConfiguration.default
        let metaReply = meta ?? SpeedTestResponse(status: 200,
                                                  bytes: Int64(metaPayload.count),
                                                  seconds: 0.01,
                                                  payload: metaPayload)
        return FakeTransport(replies: [
            configuration.downloadURL(bytes: 0).absoluteString:
                SpeedTestResponse(status: 200, bytes: 0, seconds: probeSeconds),
            configuration.downloadURL(bytes: 25_000_000).absoluteString: down,
            configuration.uploadURL.absoluteString: up,
            configuration.metaURL.absoluteString: metaReply,
        ])
    }

    // MARK: Maths

    func testBitsPerSecondArithmetic() {
        XCTAssertEqual(SpeedTestRunner.megabitsPerSecond(bytes: 25_000_000, seconds: 2), 100)
        XCTAssertEqual(SpeedTestRunner.megabitsPerSecond(bytes: 10_000_000, seconds: 1), 80)
        XCTAssertEqual(SpeedTestRunner.megabitsPerSecond(bytes: 1_000_000, seconds: 0.5), 16)
        XCTAssertEqual(SpeedTestRunner.megabitsPerSecond(bytes: 100, seconds: 0), 0, "no time, no answer")
        XCTAssertEqual(SpeedTestRunner.megabitsPerSecond(bytes: 0, seconds: 1), 0)
    }

    func testRoundTripsToTenths() {
        // 25 MB in 3 s is 66.66… Mbps; the API must not leak raw doubles into the UI.
        XCTAssertEqual(SpeedTestRunner.megabitsPerSecond(bytes: 25_000_000, seconds: 3), 66.7)
    }

    // MARK: Endpoints

    func testURLsMatchTheCloudflareEndpoints() {
        let configuration = SpeedTestConfiguration.default

        XCTAssertEqual(configuration.downloadURL(bytes: 0).absoluteString,
                       "https://speed.cloudflare.com/__down?bytes=0")
        XCTAssertEqual(configuration.downloadURL(bytes: 25_000_000).absoluteString,
                       "https://speed.cloudflare.com/__down?bytes=25000000")
        XCTAssertEqual(configuration.uploadURL.absoluteString, "https://speed.cloudflare.com/__up")
        XCTAssertEqual(configuration.metaURL.absoluteString, "https://speed.cloudflare.com/meta")
    }

    // MARK: Run

    func testFullRunUsesTheFloorLatencyAndBothDirections() async throws {
        let recorder = PhaseRecorder()
        let result = try await SpeedTestRunner(transport: transport(probeSeconds: 0.012), configuration: config())
            .run { recorder.add($0) }

        XCTAssertEqual(result.downloadMbps, 100)
        XCTAssertEqual(result.uploadMbps, 80)
        XCTAssertEqual(result.latencyMs, 12, "the fastest of three probes is the latency")
        XCTAssertEqual(result.server.colo, "AMS")
        XCTAssertEqual(result.server.name, "Cloudflare Amsterdam (AMS)")
        XCTAssertEqual(result.uploadBytes, 10_000_000)

        let phases = recorder.phases
        XCTAssertEqual(phases.first, .latency)
        XCTAssertEqual(phases.last, .done)
        XCTAssertTrue(phases.contains(.download))
        XCTAssertTrue(phases.contains(.upload))
    }

    func testUploadIsAPostWithTheConfiguredBytes() async throws {
        let fake = transport()
        _ = try await SpeedTestRunner(transport: fake, configuration: config()).run()

        let requests = await fake.requests
        let upload = try XCTUnwrap(requests.first { $0.method == "POST" })
        XCTAssertEqual(upload.bodyBytes, 10_000_000)
        XCTAssertEqual(upload.url.path, "/__up")
        XCTAssertTrue(requests.allSatisfy { $0.url.host == "speed.cloudflare.com" },
                      "must stay on the public endpoint")
        // Three probes + one download + one upload + one meta call.
        XCTAssertEqual(requests.count, 6)
    }

    func testServerErrorFailsTheTest() async {
        let fake = transport(down: SpeedTestResponse(status: 503, bytes: 0, seconds: 0.2))

        do {
            _ = try await SpeedTestRunner(transport: fake, configuration: config()).run()
            XCTFail("a 503 must not be reported as a measurement")
        } catch {
            XCTAssertEqual(error as? SpeedTestError, .badStatus(503))
        }
    }

    func testBrokenMetaStillYieldsAMeasurement() async throws {
        let fake = transport(meta: SpeedTestResponse(status: 500, bytes: 0, seconds: 0.1))

        let result = try await SpeedTestRunner(transport: fake, configuration: config()).run()

        XCTAssertEqual(result.downloadMbps, 100)
        XCTAssertEqual(result.server.name, "Cloudflare", "unknown edge falls back to the service name")
    }
}
