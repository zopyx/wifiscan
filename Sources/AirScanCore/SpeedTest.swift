import Foundation

// MARK: - Backends

/// A speed test endpoint family. Cloudflare answers from its nearest anycast edge;
/// LibreSpeed instances are fixed servers you can pick deliberately.
public struct SpeedTestBackend: Sendable, Identifiable, Equatable, Hashable {
    public enum Kind: String, Sendable {
        /// `__down?bytes=`, `__up`, latency probe `__down?bytes=0`.
        case cloudflare
        /// LibreSpeed protocol: `garbage.php?ckSize=`, `empty.php`, `getIP.php`.
        case libreSpeed
    }

    public var id: String
    public var name: String
    public var location: String
    public var kind: Kind
    public var baseURL: URL

    public init(id: String, name: String, location: String, kind: Kind, baseURL: URL) {
        self.id = id
        self.name = name
        self.location = location
        self.kind = kind
        self.baseURL = baseURL
    }
}

public extension SpeedTestBackend {
    static let cloudflare = SpeedTestBackend(
        id: "cloudflare",
        name: "Cloudflare",
        location: "Anycast — nearest edge",
        kind: .cloudflare,
        baseURL: URL(string: "https://speed.cloudflare.com")!
    )

    static let clouviderFrankfurt = SpeedTestBackend(
        id: "clouvider-fra",
        name: "Clouvider",
        location: "Frankfurt, Germany",
        kind: .libreSpeed,
        baseURL: URL(string: "https://fra.speedtest.clouvider.net/backend")!
    )

    static let clouviderNewYork = SpeedTestBackend(
        id: "clouvider-nyc",
        name: "Clouvider",
        location: "New York, USA",
        kind: .libreSpeed,
        baseURL: URL(string: "https://nyc.speedtest.clouvider.net/backend")!
    )

    static let catalog: [SpeedTestBackend] = [cloudflare, clouviderFrankfurt, clouviderNewYork]

    static func backend(id: String) -> SpeedTestBackend? {
        catalog.first { $0.id == id }
    }

    /// A user-supplied LibreSpeed-compatible endpoint. HTTPS only: App Transport
    /// Security forbids cleartext and a speed test should not be the reason to
    /// weaken it.
    static func custom(_ url: URL) -> SpeedTestBackend? {
        guard url.scheme?.lowercased() == "https", let host = url.host, !host.isEmpty else { return nil }
        var trimmed = url.absoluteString
        if trimmed.hasSuffix("/") { trimmed.removeLast() }
        guard let base = URL(string: trimmed) else { return nil }
        return SpeedTestBackend(id: "custom-\(host)", name: host,
                                location: "Custom LibreSpeed server", kind: .libreSpeed,
                                baseURL: base)
    }
}

// MARK: - Options

public enum SpeedTestDirection: String, Sendable, CaseIterable, Identifiable {
    case both
    case downloadOnly
    case uploadOnly

    public var id: String { rawValue }
    public var measuresDownload: Bool { self != .uploadOnly }
    public var measuresUpload: Bool { self != .downloadOnly }

    public var title: String {
        switch self {
        case .both: return "Both"
        case .downloadOnly: return "Download"
        case .uploadOnly: return "Upload"
        }
    }
}

public struct SpeedTestOptions: Sendable, Equatable {
    public var backend: SpeedTestBackend
    /// Seconds per measured direction.
    public var duration: Double
    /// Connections in parallel per direction. One TCP stream rarely fills a modern
    /// line, which is why every real speed test opens several.
    public var parallelDownload: Int
    public var parallelUpload: Int
    public var direction: SpeedTestDirection
    public var latencyProbes: Int
    /// Interval between latency probes while a direction is loading the line.
    public var loadProbeInterval: Double
    /// How often the UI receives a reading.
    public var sampleInterval: Double
    /// Window the instantaneous rate is measured over.
    public var window: Double
    /// Exponential smoothing factor for the needle.
    public var smoothing: Double
    public var downloadChunkBytes: Int
    public var uploadChunkBytes: Int

    public init(backend: SpeedTestBackend = .cloudflare,
                duration: Double = 10,
                parallelDownload: Int = 6,
                parallelUpload: Int = 3,
                direction: SpeedTestDirection = .both,
                latencyProbes: Int = 5,
                loadProbeInterval: Double = 0.5,
                sampleInterval: Double = 0.1,
                window: Double = 0.5,
                smoothing: Double = 0.35,
                downloadChunkBytes: Int = 50_000_000,
                uploadChunkBytes: Int = 8_000_000) {
        self.backend = backend
        self.duration = duration
        self.parallelDownload = parallelDownload
        self.parallelUpload = parallelUpload
        self.direction = direction
        self.latencyProbes = latencyProbes
        self.loadProbeInterval = loadProbeInterval
        self.sampleInterval = sampleInterval
        self.window = window
        self.smoothing = smoothing
        self.downloadChunkBytes = downloadChunkBytes
        self.uploadChunkBytes = uploadChunkBytes
    }
}

// MARK: - Progress and result

public enum SpeedTestStage: String, Sendable, Equatable {
    case idle
    case connecting
    case latency
    case download
    case upload
    case finished

    public var title: String {
        switch self {
        case .idle: return "Not run yet"
        case .connecting: return "Contacting the server…"
        case .latency: return "Measuring latency…"
        case .download: return "Download"
        case .upload: return "Upload"
        case .finished: return "Done"
        }
    }
}

/// One reading of the running test, emitted every `sampleInterval`.
public struct SpeedTestUpdate: Sendable, Equatable {
    public var stage: SpeedTestStage
    public var elapsed: Double
    public var duration: Double
    /// Rate over the last `window` seconds.
    public var instantMbps: Double
    /// Exponentially smoothed rate — what the needle follows.
    public var smoothedMbps: Double
    /// Cumulative average for the phase.
    public var averageMbps: Double
    public var peakMbps: Double
    /// Latency probed while the line was loaded, if one has answered yet.
    public var loadedLatencyMs: Double?
    /// Idle latency, carried on every update once the probes are done.
    public var idleLatencyMs: Double?
    public var bytes: Int64

    public init(stage: SpeedTestStage, elapsed: Double, duration: Double, instantMbps: Double,
                smoothedMbps: Double, averageMbps: Double, peakMbps: Double,
                loadedLatencyMs: Double?, idleLatencyMs: Double? = nil, bytes: Int64) {
        self.stage = stage
        self.elapsed = elapsed
        self.duration = duration
        self.instantMbps = instantMbps
        self.smoothedMbps = smoothedMbps
        self.averageMbps = averageMbps
        self.peakMbps = peakMbps
        self.loadedLatencyMs = loadedLatencyMs
        self.idleLatencyMs = idleLatencyMs
        self.bytes = bytes
    }

    public var fraction: Double {
        guard duration > 0 else { return 0 }
        return min(1, max(0, elapsed / duration))
    }

    public static let idle = SpeedTestUpdate(stage: .idle, elapsed: 0, duration: 0, instantMbps: 0,
                                             smoothedMbps: 0, averageMbps: 0, peakMbps: 0,
                                             loadedLatencyMs: nil, idleLatencyMs: nil, bytes: 0)
}

public struct SpeedTestResult: Sendable, Equatable {
    public var server: SpeedTestServer
    public var backendID: String
    public var direction: SpeedTestDirection
    public var durationSeconds: Double
    public var parallelStreams: Int
    public var downloadMbps: Double
    public var uploadMbps: Double
    public var downloadPeakMbps: Double
    public var uploadPeakMbps: Double
    public var downloadBytes: Int64
    public var uploadBytes: Int64
    public var latencyIdleMs: Double
    public var latencyLoadedMs: Double?
    public var jitterMs: Double
    /// 0…100: how steady the download rate was (one minus the coefficient of variation).
    public var stabilityPercent: Double
    public var measuredAt: Date

    public init(server: SpeedTestServer,
                backendID: String = SpeedTestBackend.cloudflare.id,
                direction: SpeedTestDirection = .both,
                durationSeconds: Double = 10,
                parallelStreams: Int = 6,
                downloadMbps: Double,
                uploadMbps: Double,
                downloadPeakMbps: Double = 0,
                uploadPeakMbps: Double = 0,
                downloadBytes: Int64 = 0,
                uploadBytes: Int64 = 0,
                latencyIdleMs: Double = 0,
                latencyLoadedMs: Double? = nil,
                jitterMs: Double = 0,
                stabilityPercent: Double = 0,
                measuredAt: Date) {
        self.server = server
        self.backendID = backendID
        self.direction = direction
        self.durationSeconds = durationSeconds
        self.parallelStreams = parallelStreams
        self.downloadMbps = downloadMbps
        self.uploadMbps = uploadMbps
        self.downloadPeakMbps = downloadPeakMbps
        self.uploadPeakMbps = uploadPeakMbps
        self.downloadBytes = downloadBytes
        self.uploadBytes = uploadBytes
        self.latencyIdleMs = latencyIdleMs
        self.latencyLoadedMs = latencyLoadedMs
        self.jitterMs = jitterMs
        self.stabilityPercent = stabilityPercent
        self.measuredAt = measuredAt
    }

    /// Latency the line adds under load — what a call or a game feels as lag.
    public var bufferbloatMs: Double? {
        guard let latencyLoadedMs else { return nil }
        return max(0, latencyLoadedMs - latencyIdleMs)
    }
}

public struct SpeedTestServer: Sendable, Equatable {
    public var name: String
    public var location: String
    public var colo: String?
    public var country: String?

    public init(name: String, location: String = "", colo: String? = nil, country: String? = nil) {
        self.name = name
        self.location = location
        self.colo = colo
        self.country = country
    }

    /// "Cloudflare · Frankfurt (FRA) · DE" or "Clouvider · Frankfurt, Germany".
    public var display: String {
        var parts = [name]
        if let colo, !colo.isEmpty {
            parts.append(location.isEmpty ? colo : "\(location) (\(colo))")
            if let country, !country.isEmpty { parts.append(country) }
        } else if !location.isEmpty {
            parts.append(location)
        }
        return parts.joined(separator: " · ")
    }
}

public enum SpeedTestEvent: Sendable, Equatable {
    case server(SpeedTestServer)
    case update(SpeedTestUpdate)
    case finished(SpeedTestResult)
}

public enum SpeedTestError: Error, Equatable {
    case badStatus(Int)
    case noTraffic
}

// MARK: - Rate sampling

/// Turns cumulative byte counts into the three numbers the UI needs: a windowed
/// instantaneous rate, an exponentially smoothed one for the needle, and the
/// cumulative average and peak. Pure and clock-injected so it is unit-testable.
public struct RateSampler: Sendable, Equatable {
    private struct Point: Equatable {
        var at: Double
        var bytes: Int64
    }

    private let window: Double
    private let smoothing: Double
    private var started: Double?
    private var history: [Point] = []
    private var smoothed: Double = 0
    public private(set) var peak: Double = 0
    public private(set) var totalBytes: Int64 = 0

    public init(window: Double = 0.5, smoothing: Double = 0.35) {
        self.window = max(0.05, window)
        self.smoothing = min(1, max(0.01, smoothing))
    }

    public mutating func record(totalBytes: Int64, at time: Double) -> (instant: Double, smoothed: Double, average: Double, peak: Double) {
        if started == nil { started = time }
        let start = started ?? time
        self.totalBytes = totalBytes
        history.append(Point(at: time, bytes: totalBytes))

        // Keep the oldest reading still inside the window, plus everything newer.
        while history.count > 1, history[1].at <= time - window {
            history.removeFirst()
        }
        let base = history.first ?? Point(at: start, bytes: 0)
        let span = time - base.at
        let instant = span > 0.02 ? SpeedMath.mbps(bytes: totalBytes - base.bytes, seconds: span) : 0
        let clamped = min(instant, 100_000)

        // The first real value seeds the smoothing instead of ramping up from zero.
        smoothed = smoothed == 0 ? clamped : smoothed + smoothing * (clamped - smoothed)
        peak = max(peak, clamped)
        let spanFromStart = time - start
        let average = spanFromStart > 0.02 ? SpeedMath.mbps(bytes: totalBytes, seconds: spanFromStart) : 0
        return (clamped, smoothed, average, peak)
    }
}

public enum SpeedMath {
    public static func mbps(bytes: Int64, seconds: Double) -> Double {
        guard seconds > 0, bytes > 0 else { return 0 }
        return (Double(bytes) * 8 / seconds / 1_000_000 * 10).rounded() / 10
    }

    /// 0…100 from the coefficient of variation of a series of readings.
    public static func stability(_ values: [Double]) -> Double {
        let usable = values.filter { $0 > 0 }
        guard usable.count > 1 else { return 0 }
        let mean = usable.reduce(0, +) / Double(usable.count)
        guard mean > 0 else { return 0 }
        let variance = usable.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(usable.count)
        let cv = variance.squareRoot() / mean
        return max(0, min(100, (100 * (1 - cv)).rounded()))
    }

    public static func median(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        return sorted[sorted.count / 2]
    }

    /// Mean absolute difference between consecutive probes: the standard jitter
    /// definition, in milliseconds when the input is in milliseconds.
    public static func jitter(_ values: [Double]) -> Double {
        guard values.count > 1 else { return 0 }
        var total = 0.0
        for index in 1..<values.count { total += abs(values[index] - values[index - 1]) }
        return (total / Double(values.count - 1) * 10).rounded() / 10
    }
}

// MARK: - Link

/// One connection's worth of work. The engine opens several of these in parallel,
/// so this protocol describes a single transfer, never the whole test. Callbacks
/// report byte *deltas*, not running totals, so workers can add them to a shared
/// tally without per-worker bookkeeping.
public protocol SpeedTestLink: Sendable {
    /// Transfers for up to `seconds`, reporting bytes as they arrive.
    func download(_ url: URL, seconds: Double, onBytes: @escaping @Sendable (Int64) -> Void) async throws -> Int64
    /// Uploads for up to `seconds`, reporting bytes as they are sent.
    func upload(_ url: URL, chunkBytes: Int, seconds: Double, onBytes: @escaping @Sendable (Int64) -> Void) async throws -> Int64
    /// Round trip of a tiny request, in seconds.
    func probe(_ url: URL) async throws -> Double
    /// Small request that returns a body (server identity).
    func fetch(_ url: URL) async throws -> Data
}

// MARK: - Shared synchronisation

/// Sum of bytes across every worker and callback thread.
public final class ByteTally: @unchecked Sendable {
    private let lock = NSLock()
    private var total: Int64 = 0

    public init() {}

    public func add(_ delta: Int64) {
        guard delta != 0 else { return }
        lock.lock(); total += delta; lock.unlock()
    }

    public var bytes: Int64 {
        lock.lock(); defer { lock.unlock() }; return total
    }
}

/// Latency probes taken while the line was busy.
final class LatencyWatch: @unchecked Sendable {
    private let lock = NSLock()
    private var samples: [Double] = []

    func record(seconds: Double) {
        lock.lock(); samples.append(seconds * 1000); lock.unlock()
    }

    var medianMs: Double? {
        lock.lock(); defer { lock.unlock() }
        guard !samples.isEmpty else { return nil }
        let sorted = samples.sorted()
        return (sorted[sorted.count / 2] * 10).rounded() / 10
    }
}

// MARK: - Engine

/// Runs one speed test as a stream of updates: idle latency, then each direction
/// with several connections in parallel while a separate probe watches how much
/// latency the load adds. A timer samples the shared byte tally every
/// `sampleInterval`, so the needle moves smoothly whatever the callbacks do.
public struct SpeedTestEngine: Sendable {
    private let link: any SpeedTestLink
    private let clock: @Sendable () -> Double

    public init(link: any SpeedTestLink = URLSessionLink(),
                clock: @escaping @Sendable () -> Double = SpeedTestEngine.monotonicSeconds) {
        self.link = link
        self.clock = clock
    }

    /// Monotonic seconds; wall time would jump if the system clock stepped.
    public static func monotonicSeconds() -> Double {
        Double(DispatchTime.now().uptimeNanoseconds) / 1_000_000_000
    }

    public func run(_ options: SpeedTestOptions) -> AsyncThrowingStream<SpeedTestEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try await execute(options, continuation: continuation)
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    // MARK: Execution

    private func execute(_ options: SpeedTestOptions,
                         continuation: AsyncThrowingStream<SpeedTestEvent, Error>.Continuation) async throws {
        let backend = options.backend

        continuation.yield(.update(Self.update(stage: .connecting)))
        let server = await Self.server(for: backend, link: link)
        continuation.yield(.server(server))

        // Idle latency: the floor, and the baseline for bufferbloat.
        continuation.yield(.update(Self.update(stage: .latency)))
        var idleMs: [Double] = []
        for _ in 0..<max(1, options.latencyProbes) {
            try Task.checkCancellation()
            let seconds = try await link.probe(Self.latencyURL(backend: backend))
            idleMs.append(seconds * 1000)
            continuation.yield(.update(Self.update(stage: .latency,
                                                   elapsed: Double(idleMs.count),
                                                   duration: Double(options.latencyProbes),
                                                   loadedLatencyMs: nil)))
        }
        let idleLatency = (SpeedMath.median(idleMs) * 10).rounded() / 10
        let jitter = SpeedMath.jitter(idleMs)

        var download = PhaseSummary.empty
        if options.direction.measuresDownload {
            download = try await phase(.download, options: options, backend: backend,
                                       parallel: max(1, options.parallelDownload),
                                       idleLatencyMs: idleLatency,
                                       continuation: continuation,
                                       startWorker: { tally, seconds in
                                           try await Self.downloadWorkers(link: link, backend: backend,
                                                                tally: tally, chunkBytes: options.downloadChunkBytes,
                                                                parallel: max(1, options.parallelDownload), seconds: seconds)
                                       })
        }

        var upload = PhaseSummary.empty
        if options.direction.measuresUpload {
            upload = try await phase(.upload, options: options, backend: backend,
                                     parallel: max(1, options.parallelUpload),
                                     idleLatencyMs: idleLatency,
                                     continuation: continuation,
                                     startWorker: { tally, seconds in
                                         try await Self.uploadWorkers(link: link, backend: backend,
                                                            tally: tally, chunkBytes: options.uploadChunkBytes,
                                                            parallel: max(1, options.parallelUpload), seconds: seconds)
                                     })
        }

        guard download.bytes > 0 || upload.bytes > 0 else { throw SpeedTestError.noTraffic }

        let result = SpeedTestResult(
            server: server,
            backendID: backend.id,
            direction: options.direction,
            durationSeconds: options.duration,
            parallelStreams: options.direction == .uploadOnly ? options.parallelUpload : options.parallelDownload,
            downloadMbps: download.average,
            uploadMbps: upload.average,
            downloadPeakMbps: download.peak,
            uploadPeakMbps: upload.peak,
            downloadBytes: download.bytes,
            uploadBytes: upload.bytes,
            latencyIdleMs: idleLatency,
            latencyLoadedMs: download.loadedMs ?? upload.loadedMs,
            jitterMs: jitter,
            stabilityPercent: download.bytes > 0 ? download.stability : upload.stability,
            measuredAt: Date()
        )
        continuation.yield(.finished(result))
    }

    struct PhaseSummary: Sendable {
        var average: Double = 0
        var peak: Double = 0
        var bytes: Int64 = 0
        var loadedMs: Double?
        var stability: Double = 0

        static let empty = PhaseSummary()
    }

    private func phase(_ stage: SpeedTestStage,
                       options: SpeedTestOptions,
                       backend: SpeedTestBackend,
                       parallel: Int,
                       idleLatencyMs: Double,
                       continuation: AsyncThrowingStream<SpeedTestEvent, Error>.Continuation,
                       startWorker: @escaping @Sendable (ByteTally, Double) async throws -> Void) async throws -> PhaseSummary {
        let tally = ByteTally()
        let watch = LatencyWatch()
        let started = clock()
        let deadline = started + options.duration

        continuation.yield(.update(Self.update(stage: stage, elapsed: 0, duration: options.duration,
                                               idleLatencyMs: idleLatencyMs)))

        let watcher = Task { [link, clock] in
            // Probe once straight away: the load is already running by now, and a
            // reading must exist even if the phase is short.
            if let rtt = try? await link.probe(Self.latencyURL(backend: backend)) {
                watch.record(seconds: rtt)
            }
            while !Task.isCancelled, clock() < deadline {
                try? await Task.sleep(nanoseconds: UInt64(max(0.1, options.loadProbeInterval) * 1_000_000_000))
                guard !Task.isCancelled, clock() < deadline else { break }
                if let rtt = try? await link.probe(Self.latencyURL(backend: backend)) {
                    watch.record(seconds: rtt)
                }
            }
        }

        let workers = Task {
            try await startWorker(tally, max(0.5, options.duration))
        }

        // Seed the sampler with a zero reading so the first real sample is measured
        // from the start of the phase, not from an unknown moment.
        var sampler = RateSampler(window: options.window, smoothing: options.smoothing)
        _ = sampler.record(totalBytes: 0, at: started)
        var samples: [Double] = []
        var failure: Error?

        while clock() < deadline {
            try Task.checkCancellation()
            let now = clock()
            let reading = sampler.record(totalBytes: tally.bytes, at: now)
            samples.append(reading.instant)

            var update = Self.update(stage: stage, elapsed: now - started, duration: options.duration,
                                     loadedLatencyMs: watch.medianMs, idleLatencyMs: idleLatencyMs)
            update.instantMbps = reading.instant
            update.smoothedMbps = reading.smoothed
            update.averageMbps = reading.average
            update.peakMbps = reading.peak
            update.loadedLatencyMs = watch.medianMs
            update.bytes = tally.bytes
            continuation.yield(.update(update))

            try? await Task.sleep(nanoseconds: UInt64(max(0.02, options.sampleInterval) * 1_000_000_000))
        }

        watcher.cancel()

        // The workers stop themselves at the same deadline; wait for them so a
        // late error can still be reported when nothing was measured.
        do {
            try await workers.value
        } catch {
            failure = error
        }
        if let failure, tally.bytes == 0 { throw failure }

        let elapsed = max(0.001, clock() - started)
        return PhaseSummary(average: SpeedMath.mbps(bytes: tally.bytes, seconds: elapsed),
                            peak: (sampler.peak * 10).rounded() / 10,
                            bytes: tally.bytes,
                            loadedMs: watch.medianMs,
                            stability: SpeedMath.stability(samples))
    }

    // MARK: Workers

    static func downloadWorkers(link: any SpeedTestLink, backend: SpeedTestBackend,
                                tally: ByteTally, chunkBytes: Int, parallel: Int,
                                seconds: Double) async throws {
        let url = downloadURL(backend: backend, chunkBytes: chunkBytes)
        let sink: @Sendable (Int64) -> Void = { delta in tally.add(delta) }
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<parallel {
                group.addTask {
                    _ = try await link.download(url, seconds: seconds, onBytes: sink)
                }
            }
            try await group.waitForAll()
        }
    }

    static func uploadWorkers(link: any SpeedTestLink, backend: SpeedTestBackend,
                              tally: ByteTally, chunkBytes: Int, parallel: Int,
                              seconds: Double) async throws {
        let url = uploadURL(backend: backend)
        let sink: @Sendable (Int64) -> Void = { delta in tally.add(delta) }
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<parallel {
                group.addTask {
                    _ = try await link.upload(url, chunkBytes: chunkBytes, seconds: seconds, onBytes: sink)
                }
            }
            try await group.waitForAll()
        }
    }

    static func update(stage: SpeedTestStage,
                       elapsed: Double = 0,
                       duration: Double = 0,
                       loadedLatencyMs: Double? = nil,
                       idleLatencyMs: Double? = nil) -> SpeedTestUpdate {
        SpeedTestUpdate(stage: stage, elapsed: elapsed, duration: duration,
                        instantMbps: 0, smoothedMbps: 0, averageMbps: 0, peakMbps: 0,
                        loadedLatencyMs: loadedLatencyMs, idleLatencyMs: idleLatencyMs, bytes: 0)
    }

    // MARK: Endpoints

    /// 50 MB per request: Cloudflare answers 403 above roughly 99 MB, and many
    /// connections in parallel is how a line is actually used anyway.
    static func downloadURL(backend: SpeedTestBackend, chunkBytes: Int) -> URL {
        switch backend.kind {
        case .cloudflare:
            return backend.baseURL.appending(path: "__down")
                .appending(queryItems: [.init(name: "bytes", value: String(chunkBytes))])
        case .libreSpeed:
            let megabytes = max(1, chunkBytes / 1_000_000)
            return backend.baseURL.appending(path: "garbage.php")
                .appending(queryItems: [.init(name: "ckSize", value: String(megabytes))])
        }
    }

    static func uploadURL(backend: SpeedTestBackend) -> URL {
        switch backend.kind {
        case .cloudflare:
            return backend.baseURL.appending(path: "__up")
        case .libreSpeed:
            return backend.baseURL.appending(path: "empty.php")
        }
    }

    static func latencyURL(backend: SpeedTestBackend) -> URL {
        switch backend.kind {
        case .cloudflare:
            return backend.baseURL.appending(path: "__down")
                .appending(queryItems: [.init(name: "bytes", value: "0")])
        case .libreSpeed:
            return backend.baseURL.appending(path: "empty.php")
        }
    }

    static func traceURL(backend: SpeedTestBackend) -> URL {
        switch backend.kind {
        case .cloudflare:
            return URL(string: "https://www.cloudflare.com/cdn-cgi/trace")!
        case .libreSpeed:
            return backend.baseURL.appending(path: "getIP.php")
        }
    }

    /// Cloudflare names its serving edge in `cdn-cgi/trace` (`colo=FRA`, `loc=DE`);
    /// a fixed LibreSpeed server only knows the location it was configured with.
    static func server(for backend: SpeedTestBackend, link: any SpeedTestLink) async -> SpeedTestServer {
        switch backend.kind {
        case .cloudflare:
            guard let data = try? await link.fetch(traceURL(backend: backend)),
                  let text = String(data: data, encoding: .utf8) else {
                return SpeedTestServer(name: backend.name, location: backend.location)
            }
            var colo: String?
            var country: String?
            for line in text.split(separator: "\n") {
                if line.hasPrefix("colo=") { colo = String(line.dropFirst(5)) }
                if line.hasPrefix("loc=") { country = String(line.dropFirst(4)) }
            }
            return SpeedTestServer(name: backend.name,
                                   location: city(forColo: colo),
                                   colo: colo,
                                   country: country)
        case .libreSpeed:
            return SpeedTestServer(name: backend.name, location: backend.location)
        }
    }

    /// The API only gives an airport code; the common ones get a city name.
    static func city(forColo colo: String?) -> String {
        guard let colo, !colo.isEmpty else { return "" }
        let names: [String: String] = [
            "FRA": "Frankfurt", "AMS": "Amsterdam", "LHR": "London", "CDG": "Paris",
            "MUC": "Munich", "BER": "Berlin", "DUS": "Düsseldorf", "HAM": "Hamburg",
            "VIE": "Vienna", "ZRH": "Zurich", "MAD": "Madrid", "BCN": "Barcelona",
            "MXP": "Milan", "FCO": "Rome", "ARN": "Stockholm", "CPH": "Copenhagen",
            "OSL": "Oslo", "HEL": "Helsinki", "WAW": "Warsaw", "PRG": "Prague",
            "JFK": "New York", "EWR": "Newark", "IAD": "Washington", "ORD": "Chicago",
            "DFW": "Dallas", "LAX": "Los Angeles", "SFO": "San Francisco",
            "SEA": "Seattle", "YYZ": "Toronto", "NRT": "Tokyo", "SIN": "Singapore",
            "SYD": "Sydney", "GRU": "São Paulo", "BOM": "Mumbai", "HKG": "Hong Kong",
        ]
        return names[colo.uppercased()] ?? colo.uppercased()
    }
}

// MARK: - URLSession link

/// Counts bytes from URLSession's delegate callbacks. Reading `URLSession.AsyncBytes`
/// yields one byte per suspension — far too slow at these rates — while
/// `didReceive data:` and `didSendBodyData` report at chunk granularity.
public struct URLSessionLink: SpeedTestLink {
    public init() {}

    public func download(_ url: URL, seconds: Double, onBytes: @escaping @Sendable (Int64) -> Void) async throws -> Int64 {
        let counter = ByteCounter(onDelta: onBytes)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.urlCache = nil
        let session = URLSession(configuration: configuration, delegate: counter, delegateQueue: nil)
        defer { session.invalidateAndCancel() }

        let deadline = DispatchTime.now().uptimeNanoseconds + UInt64(max(0.3, seconds) * 1_000_000_000)

        while DispatchTime.now().uptimeNanoseconds < deadline {
            var request = URLRequest(url: url, timeoutInterval: 60)
            request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
            let task = session.dataTask(with: request)
            task.resume()

            while task.state == .running || task.state == .suspended {
                if DispatchTime.now().uptimeNanoseconds >= deadline {
                    task.cancel()
                    break
                }
                try await Task.sleep(nanoseconds: 20_000_000)
            }
            if let response = task.response as? HTTPURLResponse,
               !(200...399).contains(response.statusCode) {
                throw SpeedTestError.badStatus(response.statusCode)
            }
        }
        return counter.total
    }

    public func upload(_ url: URL, chunkBytes: Int, seconds: Double, onBytes: @escaping @Sendable (Int64) -> Void) async throws -> Int64 {
        let counter = ByteCounter(onDelta: onBytes)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.urlCache = nil
        let session = URLSession(configuration: configuration, delegate: counter, delegateQueue: nil)
        defer { session.invalidateAndCancel() }

        let body = Data(count: max(64_000, chunkBytes))
        let deadline = DispatchTime.now().uptimeNanoseconds + UInt64(max(0.3, seconds) * 1_000_000_000)

        while DispatchTime.now().uptimeNanoseconds < deadline {
            var request = URLRequest(url: url, timeoutInterval: 60)
            request.httpMethod = "POST"
            request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
            let task = session.uploadTask(with: request, from: body)
            task.resume()

            while task.state == .running || task.state == .suspended {
                if DispatchTime.now().uptimeNanoseconds >= deadline {
                    task.cancel()
                    break
                }
                try await Task.sleep(nanoseconds: 20_000_000)
            }
            if let response = task.response as? HTTPURLResponse,
               !(200...399).contains(response.statusCode) {
                throw SpeedTestError.badStatus(response.statusCode)
            }
        }
        return counter.total
    }

    public func probe(_ url: URL) async throws -> Double {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        let started = DispatchTime.now().uptimeNanoseconds
        let (_, response) = try await URLSession.shared.data(for: request)
        let elapsed = Double(DispatchTime.now().uptimeNanoseconds - started) / 1_000_000_000
        if let http = response as? HTTPURLResponse, !(200...399).contains(http.statusCode) {
            throw SpeedTestError.badStatus(http.statusCode)
        }
        return elapsed
    }

    public func fetch(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...399).contains(http.statusCode) {
            throw SpeedTestError.badStatus(http.statusCode)
        }
        return data
    }
}

/// Shared counter for both delegate callbacks. A class because URLSession needs an
/// object; `@unchecked Sendable` because every read and write holds the lock.
private final class ByteCounter: NSObject, URLSessionDataDelegate, URLSessionTaskDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var bytes: Int64 = 0
    private var httpStatus: Int?
    private let onDelta: @Sendable (Int64) -> Void

    init(onDelta: @escaping @Sendable (Int64) -> Void) {
        self.onDelta = onDelta
    }

    var total: Int64 {
        lock.lock(); defer { lock.unlock() }; return bytes
    }

    var status: Int? {
        lock.lock(); defer { lock.unlock() }; return httpStatus
    }

    func urlSession(_ session: URLSession,
                    dataTask: URLSessionDataTask,
                    didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        if let http = response as? HTTPURLResponse {
            lock.lock(); httpStatus = http.statusCode; lock.unlock()
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        add(Int64(data.count))
    }

    func urlSession(_ session: URLSession,
                    task: URLSessionTask,
                    didSendBodyData bytesSent: Int64,
                    totalBytesSent: Int64,
                    totalBytesExpectedToSend: Int64) {
        add(bytesSent)
    }

    private func add(_ count: Int64) {
        guard count != 0 else { return }
        lock.lock(); bytes += count; lock.unlock()
        onDelta(count)
    }
}
