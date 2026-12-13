import XCTest
@testable import AirScanCore

/// A clock the fake transport can advance, so sample rates are deterministic.
final class FakeClock: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Double = 0

    var now: Double {
        lock.lock(); defer { lock.unlock() }; return value
    }

    func advance(_ seconds: Double) {
        lock.lock(); value += seconds; lock.unlock()
    }
}

/// Replays a scripted run: fixed latency probes, a trace reply, and byte counts
/// advanced by the fake clock. No test here opens a socket.
final class ScriptedTransport: SpeedTestTransport, @unchecked Sendable {
    struct Step {
        var bytes: Int64
        var seconds: Double
    }

    private let lock = NSLock()
    private let clock: FakeClock
    private let downloadSteps: [Step]
    private let uploadSteps: [Step]
    private var probeSeconds: [Double]
    private var probeIndex = 0
    private let trace: String?
    private(set) var requests: [String] = []
    private(set) var lastStatus: Int?

    init(clock: FakeClock,
         download: [Step] = [],
         upload: [Step] = [],
         probes: [Double] = [0.02],
         trace: String? = "colo=FRA\nloc=DE\nip=2a02::1") {
        self.clock = clock
        self.downloadSteps = download
        self.uploadSteps = upload
        self.probeSeconds = probes
        self.trace = trace
    }

    func measureDownload(url: (Int) -> URL,
                         chunkBytes: Int,
                         seconds: Double,
                         onBytes: @escaping @Sendable (Int64) -> Void) async throws -> Int64 {
        record(url(chunkBytes))
        var total: Int64 = 0
        for step in downloadSteps {
            clock.advance(step.seconds)
            total += step.bytes
            onBytes(total)
        }
        return total
    }

    func measureUpload(url: URL,
                       chunkBytes: Int,
                       seconds: Double,
                       onBytes: @escaping @Sendable (Int64) -> Void) async throws -> Int64 {
        record(url)
        var total: Int64 = 0
        for step in uploadSteps {
            clock.advance(step.seconds)
            total += step.bytes
            onBytes(total)
        }
        return total
    }

    func fetch(_ url: URL) async throws -> (data: Data, seconds: Double) {
        record(url)
        if url.absoluteString.contains("cdn-cgi/trace") || url.absoluteString.contains("getIP.php") {
            let text = trace ?? ""
            return (Data(text.utf8), 0.03)
        }
        return (Data(), nextProbe())
    }

    /// Non-async so the lock is legal under Swift 6.
    private func nextProbe() -> Double {
        lock.lock(); defer { lock.unlock() }
        let index = min(probeIndex, max(0, probeSeconds.count - 1))
        probeIndex += 1
        return probeSeconds.isEmpty ? 0.02 : probeSeconds[index]
    }

    private func record(_ url: URL) {
        lock.lock(); requests.append(url.absoluteString); lock.unlock()
    }
}

final class SpeedTestTests: XCTestCase {

    private func plan(_ backend: SpeedTestBackend = .cloudflare) -> SpeedTestPlan {
        SpeedTestPlan(backend: backend, downloadSeconds: 1, uploadSeconds: 1,
                      latencyProbes: 3, uploadChunkBytes: 1_000_000)
    }

    // MARK: Meter

    func testMeterSeparatesInstantaneousFromAverage() {
        var meter = SpeedMeter(startedAt: 0)

        // 1 MB in the first quarter second, 2 MB in the next.
        let first = meter.record(totalBytes: 1_000_000, at: 0.25)
        XCTAssertEqual(first.instant, 32)
        XCTAssertEqual(first.average, 32)

        let second = meter.record(totalBytes: 3_000_000, at: 0.5)
        XCTAssertEqual(second.instant, 48, "the window covers both intervals, not just the last")
        XCTAssertEqual(second.average, 48, "the average covers the whole phase")
        XCTAssertEqual(meter.peak, 48, "the peak is the highest windowed reading, not the first")
        XCTAssertEqual(meter.bytes, 3_000_000)
    }

    func testBufferedFirstBurstDoesNotInventAPeak() {
        // 20 MB arriving after 0.002 s is the socket flushing a buffer, not 80 Gbps.
        var meter = SpeedMeter(startedAt: 0)
        let burst = meter.record(totalBytes: 20_000_000, at: 0.002)
        XCTAssertEqual(burst.instant, 0, "a span shorter than the minimum measures nothing")

        // Once a quarter second of traffic exists the reading becomes real.
        let settled = meter.record(totalBytes: 21_000_000, at: 0.3)
        XCTAssertEqual(settled.instant, 560)
        XCTAssertLessThan(meter.peak, 100_000, "the sanity ceiling holds")
    }

    func testMeterIgnoresZeroTimeAndZeroBytes() {
        var meter = SpeedMeter(startedAt: 1)
        XCTAssertEqual(meter.record(totalBytes: 0, at: 1).instant, 0)
        XCTAssertEqual(SpeedMeter.mbps(bytes: 1_000, seconds: 0), 0)
        XCTAssertEqual(SpeedMeter.mbps(bytes: 25_000_000, seconds: 3), 66.7)
    }

    // MARK: Endpoints per backend

    func testCloudflareURLs() {
        let backend = SpeedTestBackend.cloudflare
        XCTAssertEqual(SpeedTestRunner.downloadURL(backend: backend, chunkBytes: 50_000_000).absoluteString,
                       "https://speed.cloudflare.com/__down?bytes=50000000")
        XCTAssertEqual(SpeedTestRunner.uploadURL(backend: backend).absoluteString,
                       "https://speed.cloudflare.com/__up")
        XCTAssertEqual(SpeedTestRunner.latencyURL(backend: backend).absoluteString,
                       "https://speed.cloudflare.com/__down?bytes=0")
        XCTAssertEqual(SpeedTestRunner.traceURL(backend: backend).absoluteString,
                       "https://www.cloudflare.com/cdn-cgi/trace")
    }

    func testLibreSpeedURLs() {
        let backend = SpeedTestBackend.clouviderFrankfurt
        XCTAssertEqual(SpeedTestRunner.downloadURL(backend: backend, chunkBytes: 50_000_000).absoluteString,
                       "https://fra.speedtest.clouvider.net/backend/garbage.php?ckSize=50")
        XCTAssertEqual(SpeedTestRunner.uploadURL(backend: backend).absoluteString,
                       "https://fra.speedtest.clouvider.net/backend/empty.php")
        XCTAssertEqual(SpeedTestRunner.latencyURL(backend: backend).absoluteString,
                       "https://fra.speedtest.clouvider.net/backend/empty.php")
    }

    func testEveryCatalogBackendIsHTTPS() {
        for backend in SpeedTestBackend.catalog {
            XCTAssertEqual(backend.baseURL.scheme, "https",
                           "\(backend.id) must stay on TLS: App Transport Security forbids plain HTTP")
        }
    }

    // MARK: Run

    func testRunStreamsSamplesAndReportsPeaks() async throws {
        let clock = FakeClock()
        // 2 MB every 0.25 s = 64 Mbps instant, steady; upload half that.
        let download = Array(repeating: ScriptedTransport.Step(bytes: 2_000_000, seconds: 0.25), count: 8)
        let upload = Array(repeating: ScriptedTransport.Step(bytes: 1_000_000, seconds: 0.25), count: 4)
        let transport = ScriptedTransport(clock: clock, download: download, upload: upload)

        let recorder = EventRecorder()
        let runner = SpeedTestRunner(transport: transport, plan: plan(), clock: { clock.now }, sampleInterval: 0.2)
        let result = try await runner.run { recorder.add($0) }

        let events = recorder.events
        let phases = events.compactMap { event -> SpeedTestPhase? in
            if case .phase(let phase) = event { return phase }
            return nil
        }
        XCTAssertEqual(phases.first, .connecting)
        XCTAssertEqual(phases.last, .done)
        XCTAssertTrue(phases.contains(.latency))
        XCTAssertTrue(phases.contains(.download))
        XCTAssertTrue(phases.contains(.upload))

        let samples = events.compactMap { event -> SpeedSample? in
            if case .sample(let sample) = event { return sample }
            return nil
        }
        XCTAssertGreaterThanOrEqual(samples.count, 4, "the panel needs a live reading every 200 ms")
        XCTAssertTrue(samples.contains { $0.phase == .download })
        XCTAssertTrue(samples.contains { $0.phase == .upload })

        XCTAssertEqual(result.downloadMbps, 64)
        XCTAssertEqual(result.downloadPeakMbps, 64)
        XCTAssertEqual(result.uploadMbps, 32)
        XCTAssertEqual(result.downloadBytes, 16_000_000)
        XCTAssertEqual(result.uploadBytes, 4_000_000)
        XCTAssertEqual(result.server.colo, "FRA")
        XCTAssertEqual(result.server.display, "Cloudflare · Frankfurt (FRA) · DE")
    }

    func testLatencyUsesTheFastestProbe() async throws {
        let clock = FakeClock()
        let transport = ScriptedTransport(clock: clock,
                                          download: [.init(bytes: 1_000_000, seconds: 0.25)],
                                          upload: [.init(bytes: 1_000_000, seconds: 0.25)],
                                          probes: [0.04, 0.011, 0.03])

        let result = try await SpeedTestRunner(transport: transport, plan: plan(), clock: { clock.now }).run()

        XCTAssertEqual(result.latencyMs, 11)
    }

    func testLibreSpeedServerUsesTheCatalogLocation() async throws {
        let clock = FakeClock()
        let transport = ScriptedTransport(clock: clock,
                                          download: [.init(bytes: 1_000_000, seconds: 0.25)],
                                          upload: [.init(bytes: 1_000_000, seconds: 0.25)])

        let result = try await SpeedTestRunner(transport: transport,
                                               plan: plan(.clouviderFrankfurt),
                                               clock: { clock.now }).run()

        XCTAssertEqual(result.server.display, "Clouvider · Frankfurt, Germany")
        XCTAssertEqual(result.backendID, "clouvider-fra")
    }

    func testSilentTransportIsAnError() async {
        let clock = FakeClock()
        let transport = ScriptedTransport(clock: clock)

        do {
            _ = try await SpeedTestRunner(transport: transport, plan: plan(), clock: { clock.now }).run()
            XCTFail("a run that moved no bytes must not report numbers")
        } catch {
            XCTAssertEqual(error as? SpeedTestError, .noTraffic)
        }
    }

    func testCloudfareColoMapsToACity() {
        XCTAssertEqual(SpeedTestRunner.city(forColo: "FRA"), "Frankfurt")
        XCTAssertEqual(SpeedTestRunner.city(forColo: "ams"), "Amsterdam")
        XCTAssertEqual(SpeedTestRunner.city(forColo: "XYZ"), "XYZ", "unknown codes still show")
        XCTAssertEqual(SpeedTestRunner.city(forColo: nil), "")
    }
}

/// Collects events in order; the runner emits synchronously.
final class EventRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [SpeedTestEvent] = []

    func add(_ event: SpeedTestEvent) {
        lock.lock(); items.append(event); lock.unlock()
    }

    var events: [SpeedTestEvent] {
        lock.lock(); defer { lock.unlock() }; return items
    }
}
