import XCTest
@testable import AirScanCore

/// Every `now()` call returns a value `step` later, so an engine loop bounded by a
/// deadline makes a bounded number of iterations regardless of real time.
final class SteppingClock: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Double = 0
    private let step: Double

    init(step: Double = 0.05) {
        self.step = step
    }

    func now() -> Double {
        lock.lock(); defer { lock.unlock() }
        let current = value
        value += step
        return current
    }
}

/// A link that emits a fixed number of byte ticks per call, with scripted probes.
final class FakeLink: SpeedTestLink, @unchecked Sendable {
    private let lock = NSLock()
    private let ticks: Int
    private let bytesPerTick: Int64
    private var probes: [Double]
    private var probeIndex = 0
    private let traceText: String?
    private var downloadCalls = 0
    private var uploadCalls = 0
    private var active = 0
    private var maxActive = 0
    private var probeTotal = 0
    private var rttSamples: [Double]
    private let locateJSON: String?

    init(ticks: Int = 4,
         bytesPerTick: Int64 = 1_000_000,
         probes: [Double] = [0.010, 0.020, 0.030, 0.020, 0.020],
         trace: String? = "colo=FRA\nloc=DE\nip=2a02::1",
         rttMilliseconds: [Double] = [],
         locate: String? = nil) {
        self.ticks = ticks
        self.bytesPerTick = bytesPerTick
        self.probes = probes
        self.traceText = trace
        self.rttSamples = rttMilliseconds
        self.locateJSON = locate
    }

    var probeCallCount: Int { lock.lock(); defer { lock.unlock() }; return probeTotal }

    private func nextRTT() -> Double {
        lock.lock(); defer { lock.unlock() }
        guard !rttSamples.isEmpty else { return 0 }
        let value = rttSamples.removeFirst()
        return value
    }

    var downloadCallCount: Int { lock.lock(); defer { lock.unlock() }; return downloadCalls }
    var uploadCallCount: Int { lock.lock(); defer { lock.unlock() }; return uploadCalls }
    var peakConcurrency: Int { lock.lock(); defer { lock.unlock() }; return maxActive }

    private func enter(upload: Bool) {
        lock.lock()
        if upload { uploadCalls += 1 } else { downloadCalls += 1 }
        active += 1
        maxActive = max(maxActive, active)
        lock.unlock()
    }

    private func leave() {
        lock.lock(); active -= 1; lock.unlock()
    }

    private func nextProbe() -> Double {
        lock.lock(); defer { lock.unlock() }
        let index = min(probeIndex, max(0, probes.count - 1))
        probeIndex += 1
        return probes.isEmpty ? 0.02 : probes[index]
    }

    func download(_ url: URL, seconds: Double,
                  onBytes: @escaping @Sendable (Int64) -> Void,
                  onRTT: @escaping @Sendable (Double) -> Void) async throws -> Int64 {
        enter(upload: false)
        defer { leave() }
        var total: Int64 = 0
        for _ in 0..<ticks {
            try Task.checkCancellation()
            total += bytesPerTick
            onBytes(bytesPerTick)
            let rtt = nextRTT()
            if rtt > 0 { onRTT(rtt) }
            await Task.yield()
        }
        return total
    }

    func upload(_ url: URL, chunkBytes: Int, seconds: Double,
                onBytes: @escaping @Sendable (Int64) -> Void,
                onRTT: @escaping @Sendable (Double) -> Void) async throws -> Int64 {
        enter(upload: true)
        defer { leave() }
        var total: Int64 = 0
        for _ in 0..<ticks {
            try Task.checkCancellation()
            total += bytesPerTick
            onBytes(bytesPerTick)
            let rtt = nextRTT()
            if rtt > 0 { onRTT(rtt) }
            await Task.yield()
        }
        return total
    }

    func probe(_ url: URL) async throws -> Double {
        bumpProbe()
        return nextProbe()
    }

    private func bumpProbe() {
        lock.lock(); probeTotal += 1; lock.unlock()
    }

    func fetch(_ url: URL) async throws -> Data {
        if url.absoluteString.contains("locate.measurementlab.net"), let locateJSON {
            return Data(locateJSON.utf8)
        }
        return Data((traceText ?? "").utf8)
    }
}

/// Collects events from a stream on the test side.
final class EventBox: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [SpeedTestEvent] = []

    func add(_ event: SpeedTestEvent) {
        lock.lock(); items.append(event); lock.unlock()
    }

    var events: [SpeedTestEvent] {
        lock.lock(); defer { lock.unlock() }; return items
    }
}

final class SpeedTestTests: XCTestCase {

    private func options(_ backend: SpeedTestBackend = .cloudflare,
                         direction: SpeedTestDirection = .both,
                         parallel: Int = 2,
                         duration: Double = 0.3) -> SpeedTestOptions {
        SpeedTestOptions(backend: backend,
                         duration: duration,
                         parallelDownload: parallel,
                         parallelUpload: parallel,
                         direction: direction,
                         latencyProbes: 5,
                         loadProbeInterval: 5,
                         sampleInterval: 0.01,
                         window: 0.2,
                         smoothing: 0.5,
                         downloadChunkBytes: 10_000_000,
                         uploadChunkBytes: 1_000_000)
    }

    private func run(_ options: SpeedTestOptions,
                     link: FakeLink) async throws -> (result: SpeedTestResult, events: [SpeedTestEvent]) {
        let clock = SteppingClock()
        let engine = SpeedTestEngine(link: link, clock: { clock.now() })
        let box = EventBox()
        var finished: SpeedTestResult?
        for try await event in engine.run(options) {
            box.add(event)
            if case .finished(let result) = event { finished = result }
        }
        return (try XCTUnwrap(finished), box.events)
    }

    // MARK: RateSampler

    func testSamplerMeasuresOverAWindowAndSmoothsTheNeedle() {
        var sampler = RateSampler(window: 0.5, smoothing: 0.5)
        _ = sampler.record(totalBytes: 0, at: 0)   // the phase starts with no bytes

        let first = sampler.record(totalBytes: 1_000_000, at: 0.25)
        XCTAssertEqual(first.instant, 32, "1 MB in 250 ms")
        XCTAssertEqual(first.smoothed, 32, "the first reading seeds the smoothing")
        XCTAssertEqual(first.average, 32)

        let second = sampler.record(totalBytes: 3_000_000, at: 0.5)
        XCTAssertEqual(second.instant, 48, "the 0.5 s window covers both intervals")
        XCTAssertEqual(second.smoothed, 40, "40 = 32 + 0.5 × (48 − 32)")
        XCTAssertEqual(second.average, 48)
        XCTAssertEqual(second.peak, 48)
    }

    func testSamplerIgnoresASpanTooShortToMeasure() {
        var sampler = RateSampler(window: 0.5, smoothing: 0.35)
        let reading = sampler.record(totalBytes: 20_000_000, at: 0.001)
        XCTAssertEqual(reading.instant, 0, "a buffered burst must not invent a peak")
        XCTAssertEqual(reading.peak, 0)
    }

    // MARK: Maths

    func testStabilityIsZeroToOneHundred() {
        XCTAssertEqual(SpeedMath.stability([100, 100, 100, 100]), 100)
        XCTAssertLessThan(SpeedMath.stability([100, 10, 90, 20]), 70)
        XCTAssertEqual(SpeedMath.stability([100]), 0, "one reading is not a series")
    }

    func testJitterIsMeanAbsoluteDifferenceBetweenProbes() {
        XCTAssertEqual(SpeedMath.jitter([10, 20, 30]), 10)
        XCTAssertEqual(SpeedMath.jitter([10, 30, 30]), 10)
        XCTAssertEqual(SpeedMath.jitter([10]), 0)
        XCTAssertEqual(SpeedMath.median([30, 10, 20]), 20)
        XCTAssertEqual(SpeedMath.median([5, 1, 3, 9]), 5)
    }

    // MARK: Endpoints

    func testEndpointURLsPerBackend() {
        XCTAssertEqual(SpeedTestEngine.downloadURL(backend: .cloudflare, chunkBytes: 50_000_000).absoluteString,
                       "https://speed.cloudflare.com/__down?bytes=50000000")
        XCTAssertEqual(SpeedTestEngine.downloadURL(backend: .clouviderFrankfurt, chunkBytes: 50_000_000).absoluteString,
                       "https://fra.speedtest.clouvider.net/backend/garbage.php?ckSize=50")
        XCTAssertEqual(SpeedTestEngine.uploadURL(backend: .clouviderFrankfurt).absoluteString,
                       "https://fra.speedtest.clouvider.net/backend/empty.php")
        XCTAssertEqual(SpeedTestEngine.latencyURL(backend: .cloudflare).absoluteString,
                       "https://speed.cloudflare.com/__down?bytes=0")
        XCTAssertEqual(SpeedTestEngine.traceURL(backend: .cloudflare).absoluteString,
                       "https://www.cloudflare.com/cdn-cgi/trace")
    }

    func testEveryCatalogBackendIsHTTPS() {
        for backend in SpeedTestBackend.catalog {
            XCTAssertEqual(backend.baseURL.scheme, "https", "\(backend.id) must stay on TLS")
        }
    }

    func testCustomBackendRequiresHTTPS() {
        XCTAssertNotNil(SpeedTestBackend.custom(URL(string: "https://speed.example.org/backend/")!))
        XCTAssertEqual(SpeedTestBackend.custom(URL(string: "https://speed.example.org/backend/")!)?.baseURL.absoluteString,
                       "https://speed.example.org/backend", "a trailing slash is trimmed")
        XCTAssertNil(SpeedTestBackend.custom(URL(string: "http://speed.example.org/backend")!),
                     "cleartext would need an ATS exception")
        XCTAssertNil(SpeedTestBackend.custom(URL(string: "ftp://example.org")!))
    }

    func testColoMapsToCity() {
        XCTAssertEqual(SpeedTestEngine.city(forColo: "FRA"), "Frankfurt")
        XCTAssertEqual(SpeedTestEngine.city(forColo: "XYZ"), "XYZ")
        XCTAssertEqual(SpeedTestEngine.city(forColo: nil), "")
    }

    // MARK: Engine

    func testEngineAggregatesParallelStreamsAndReportsTheServer() async throws {
        let link = FakeLink()
        let outcome = try await run(options(), link: link)

        // 2 workers × 4 ticks × 1 MB each, in both directions.
        XCTAssertEqual(outcome.result.downloadBytes, 8_000_000)
        XCTAssertEqual(outcome.result.uploadBytes, 8_000_000)
        XCTAssertEqual(link.downloadCallCount, 2, "parallelDownload workers must be opened")
        XCTAssertEqual(link.uploadCallCount, 2)
        XCTAssertGreaterThan(link.peakConcurrency, 1, "workers must overlap in time")

        XCTAssertEqual(outcome.result.server.colo, "FRA")
        XCTAssertEqual(outcome.result.server.display, "Cloudflare · Frankfurt (FRA) · DE")
        XCTAssertEqual(outcome.result.direction, .both)
        XCTAssertEqual(outcome.result.parallelStreams, 2)
        XCTAssertGreaterThan(outcome.result.downloadMbps, 0)
        XCTAssertGreaterThanOrEqual(outcome.result.stabilityPercent, 0)
        XCTAssertLessThanOrEqual(outcome.result.stabilityPercent, 100)

        // 10, 20, 30, 20, 20 ms → median 20 ms; jitter = mean of |10|, |10|, |10|, |0| = 7.5 ms.
        XCTAssertEqual(outcome.result.latencyIdleMs, 20)
        XCTAssertEqual(outcome.result.jitterMs, 7.5)
    }

    func testEngineStreamsUpdatesWhileADirectionRuns() async throws {
        let outcome = try await run(options(), link: FakeLink())

        let updates = outcome.events.compactMap { event -> SpeedTestUpdate? in
            if case .update(let update) = event { return update }
            return nil
        }
        let stages = updates.map(\.stage)
        XCTAssertTrue(stages.contains(.latency))
        XCTAssertTrue(stages.contains(.download))
        XCTAssertTrue(stages.contains(.upload))
        XCTAssertTrue(updates.contains { $0.stage == .download && $0.bytes > 0 }, "live byte counts must flow")
        XCTAssertTrue(updates.contains { $0.smoothedMbps > 0 }, "the needle needs a smoothed value")
        let servers = outcome.events.compactMap { event -> SpeedTestServer? in
            if case .server(let server) = event { return server }
            return nil
        }
        XCTAssertEqual(servers.first?.name, "Cloudflare")
    }

    func testLatencyIsProbedWhileTheLineIsLoaded() async throws {
        let outcome = try await run(options(), link: FakeLink())
        XCTAssertNotNil(outcome.result.latencyLoadedMs, "a probe must run during the load phase")
        XCTAssertNotNil(outcome.result.bufferbloatMs)
    }

    func testUploadOnlySkipsDownload() async throws {
        let link = FakeLink()
        let outcome = try await run(options(direction: .uploadOnly), link: link)

        XCTAssertEqual(link.downloadCallCount, 0)
        XCTAssertEqual(link.uploadCallCount, 2)
        XCTAssertEqual(outcome.result.downloadBytes, 0)
        XCTAssertEqual(outcome.result.downloadMbps, 0)
        XCTAssertGreaterThan(outcome.result.uploadBytes, 0)
        XCTAssertEqual(outcome.result.parallelStreams, 2)
    }

    func testDownloadOnlySkipsUpload() async throws {
        let link = FakeLink()
        let outcome = try await run(options(direction: .downloadOnly), link: link)

        XCTAssertEqual(link.uploadCallCount, 0)
        XCTAssertGreaterThan(outcome.result.downloadBytes, 0)
        XCTAssertEqual(outcome.result.uploadBytes, 0)
    }

    // MARK: M-Lab NDT7

    private let locateFixture = """
    {"results":[{"machine":"mlab2-zrh03.mlab-oti.measurement-lab.org",
      "location":{"city":"Zurich","country":"CH"},
      "urls":{"wss:///ndt/v7/download":"wss://ndt-mlab2-zrh03.mlab-oti.measurement-lab.org/ndt/v7/download?access_token=t",
              "wss:///ndt/v7/upload":"wss://ndt-mlab2-zrh03.mlab-oti.measurement-lab.org/ndt/v7/upload?access_token=t"}}]}
    """

    func testMLabLocateParsesNearestServer() throws {
        let located = try XCTUnwrap(MLab.parse(Data(locateFixture.utf8)))
        XCTAssertEqual(located.server.display, "M-Lab · Zurich · CH")
        XCTAssertEqual(located.download.scheme, "wss")
        XCTAssertTrue(located.download.absoluteString.hasSuffix("/ndt/v7/download?access_token=t"))
        XCTAssertTrue(located.upload.absoluteString.contains("/ndt/v7/upload"))
    }

    func testMLabLocateRejectsAnEmptyAnswer() {
        XCTAssertNil(MLab.parse(Data(#"{"results":[]}"#.utf8)))
        XCTAssertNil(MLab.parse(Data("not json".utf8)))
    }

    func testNDT7MeasurementReadsServerRTT() {
        let text = #"{"TCPInfo":{"RTT":27016,"MinRTT":17320},"BBRInfo":{"BW":5}}"#
        XCTAssertEqual(NDT7Measurement.rttMilliseconds(text), 27.016)
        XCTAssertEqual(NDT7Measurement.minimumRTTMilliseconds(text), 17.32)
        XCTAssertNil(NDT7Measurement.rttMilliseconds("plain text"))
        XCTAssertNil(NDT7Measurement.minimumRTTMilliseconds(#"{"TCPInfo":{"RTT":0}}"#))
    }

    func testNDT7BackendIsListedAndUsesOneConnection() async throws {
        XCTAssertTrue(SpeedTestBackend.catalog.contains(.mlab))
        XCTAssertEqual(SpeedTestBackend.mlab.kind, .ndt7)

        let link = FakeLink(rttMilliseconds: [22, 30, 26, 24], locate: locateFixture)
        let outcome = try await run(options(.mlab, parallel: 6), link: link)

        XCTAssertEqual(outcome.result.server.display, "M-Lab · Zurich · CH")
        XCTAssertEqual(outcome.result.backendID, "mlab")
        XCTAssertEqual(link.downloadCallCount, 1, "NDT7 is single-connection by design")
        XCTAssertEqual(link.uploadCallCount, 1)
        XCTAssertEqual(outcome.result.parallelStreams, 1)
        // Loaded latency comes from the server's TCPInfo stream, not from probes.
        XCTAssertNotNil(outcome.result.latencyLoadedMs)
        XCTAssertEqual(link.probeCallCount, 5, "only the idle probes open a connection")
        XCTAssertNotNil(outcome.result.bufferbloatMs)
    }

    func testNDT7WithoutLocateIsAnErrorNotASilentZero() async {
        let link = FakeLink(locate: nil)
        do {
            _ = try await run(options(.mlab), link: link)
            XCTFail("no locate answer must fail the run")
        } catch {
            XCTAssertEqual(error as? SpeedTestError, .noServer)
        }
    }

    private let locateTwoFixture = """
    {"results":[
     {"machine":"ndt-ams1.example","location":{"city":"Amsterdam","country":"NL"},
      "urls":{"wss:///ndt/v7/download":"wss://ndt-ams1.example/ndt/v7/download","wss:///ndt/v7/upload":"wss://ndt-ams1.example/ndt/v7/upload"}},
     {"machine":"ndt-fra2.example","location":{"city":"Frankfurt","country":"DE"},
      "urls":{"wss:///ndt/v7/download":"wss://ndt-fra2.example/ndt/v7/download","wss:///ndt/v7/upload":"wss://ndt-fra2.example/ndt/v7/upload"}}]}
    """

    func testMLabParseAllKeepsOrderAndMachineNames() throws {
        let servers = MLab.parseAll(Data(locateTwoFixture.utf8))
        XCTAssertEqual(servers.map(\.server.location), ["Amsterdam", "Frankfurt"])
        XCTAssertEqual(servers.map(\.machine), ["ndt-ams1.example", "ndt-fra2.example"])
        XCTAssertEqual(servers.first?.server.display, "M-Lab · Amsterdam · NL")

        let pinned = SpeedTestBackend.mlab(server: servers[1])
        XCTAssertEqual(pinned.id, "mlab")
        XCTAssertEqual(pinned.kind, .ndt7)
        XCTAssertEqual(pinned.location, "Frankfurt")
        XCTAssertEqual(pinned.pinnedServer, servers[1])
        XCTAssertNotEqual(pinned, SpeedTestBackend.mlab, "a pinned backend is not the nearest-server one")
    }

    func testPinnedMLabServerSkipsLocate() async throws {
        // The fixture's nearest is Amsterdam; pinning Frankfurt must win.
        let servers = MLab.parseAll(Data(locateTwoFixture.utf8))
        let link = FakeLink(rttMilliseconds: [20, 22], locate: locateTwoFixture)
        let pinned = options(SpeedTestBackend.mlab(server: servers[1]))

        let outcome = try await run(pinned, link: link)

        XCTAssertEqual(outcome.result.server.display, "M-Lab · Frankfurt · DE")
        XCTAssertEqual(outcome.result.parallelStreams, 1)
        XCTAssertEqual(link.probeCallCount, 5)
    }

    /// A short spike must not throw the needle around: with the current defaults
    /// (1.5 s window, 0.18 smoothing) one wild sample moves the smoothed value far
    /// less than it moves the instantaneous one.
    func testSmoothingDampsSpikes() {
        var sampler = RateSampler()
        var elapsed = 0.0
        var bytes: Int64 = 0
        // Steady 100 Mbps for three seconds.
        while elapsed < 3.0 {
            elapsed += 0.1
            bytes = Int64(elapsed * 100_000_000 / 8)
            _ = sampler.record(totalBytes: bytes, at: elapsed)
        }
        let steadySmoothed = sampler.record(totalBytes: bytes, at: elapsed + 0.01).smoothed
        // One 0.1 s burst at ~800 Mbps on top.
        bytes += Int64(0.1 * 800_000_000 / 8)
        elapsed += 0.11
        let spike = sampler.record(totalBytes: bytes, at: elapsed)
        // The 1.5 s window already softens the burst in the instant value; the
        // smoothed needle moves only a fraction of even that.
        XCTAssertGreaterThan(spike.instant, 130, "the burst shows in the windowed rate")
        XCTAssertLessThan(abs(spike.smoothed - steadySmoothed), 30,
                          "the needle must stay close to the sustained rate")
        XCTAssertEqual(SpeedTestOptions().window, 1.5)
        XCTAssertEqual(SpeedTestOptions().smoothing, 0.18)
        XCTAssertEqual(SpeedTestOptions().warmupSeconds, 1.0)
    }

    func testSilentLinkIsAnErrorNotAZero() async {
        let link = FakeLink(ticks: 0)
        do {
            _ = try await run(options(), link: link)
            XCTFail("a run that moved no bytes must not report numbers")
        } catch {
            XCTAssertEqual(error as? SpeedTestError, .noTraffic)
        }
    }
}
