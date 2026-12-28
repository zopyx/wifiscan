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
        /// M-Lab NDT7: WebSocket subprotocol `net.measurementlab.ndt.v7`, servers
        /// resolved through locate.measurementlab.net.
        case ndt7
    }

    public var id: String
    public var name: String
    public var location: String
    public var kind: Kind
    public var baseURL: URL
    /// For `.ndt7`: a server the user picked from the locate list. When set, the
    /// engine connects to it directly instead of asking locate for the nearest one.
    public var pinnedServer: MLabServer?

    public init(id: String, name: String, location: String, kind: Kind, baseURL: URL,
                pinnedServer: MLabServer? = nil) {
        self.id = id
        self.name = name
        self.location = location
        self.kind = kind
        self.baseURL = baseURL
        self.pinnedServer = pinnedServer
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

    /// M-Lab's NDT7 service: the base URL is the locate endpoint, the actual
    /// WebSocket URL of the nearest server is resolved per run.
    static let mlab = SpeedTestBackend(
        id: "mlab",
        name: "M-Lab",
        location: "NDT7 — nearest server",
        kind: .ndt7,
        baseURL: URL(string: "https://locate.measurementlab.net")!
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

    static let catalog: [SpeedTestBackend] = [cloudflare, mlab, clouviderFrankfurt, clouviderNewYork]

    static func backend(id: String) -> SpeedTestBackend? {
        catalog.first { $0.id == id }
    }

    /// The M-Lab backend pinned to one server from the locate list.
    static func mlab(server: MLabServer) -> SpeedTestBackend {
        var backend = SpeedTestBackend.mlab
        backend.pinnedServer = server
        backend.location = server.server.location
        return backend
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

public enum SpeedTestDirection: String, Sendable, CaseIterable, Identifiable, Codable {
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
    /// Initial seconds of a direction excluded from the reported average: TCP slow
    /// start is ramp-up, not the sustained rate the line delivers.
    public var warmupSeconds: Double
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
                window: Double = 1.5,
                smoothing: Double = 0.18,
                warmupSeconds: Double = 1.0,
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
        self.warmupSeconds = warmupSeconds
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

public struct SpeedTestResult: Sendable, Equatable, Codable {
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

public struct SpeedTestServer: Sendable, Equatable, Hashable, Codable {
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
        } else if !location.isEmpty {
            parts.append(location)
        }
        if let country, !country.isEmpty { parts.append(country) }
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
    /// The locate service gave no usable server (NDT7 only).
    case noServer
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

    public init(window: Double = 1.5, smoothing: Double = 0.18) {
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
/// tally without per-worker bookkeeping. `onRTT` carries a **server-observed** path
/// latency in milliseconds when the protocol reports one (NDT7's TCPInfo), which is
/// how the "under load" figure is filled without opening a second connection.
public protocol SpeedTestLink: Sendable {
    /// Transfers for up to `seconds`, reporting bytes as they arrive.
    func download(_ url: URL, seconds: Double,
                  onBytes: @escaping @Sendable (Int64) -> Void,
                  onRTT: @escaping @Sendable (Double) -> Void) async throws -> Int64
    /// Uploads for up to `seconds`, reporting bytes as they are sent.
    func upload(_ url: URL, chunkBytes: Int, seconds: Double,
                onBytes: @escaping @Sendable (Int64) -> Void,
                onRTT: @escaping @Sendable (Double) -> Void) async throws -> Int64
    /// Round trip of a tiny request, in seconds.
    func probe(_ url: URL) async throws -> Double
    /// Small request that returns a body (server identity, locate answers).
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

/// Latency readings taken while the line was busy — from a separate probe or from
/// the server's own TCP measurements, depending on the protocol.
final class LatencyWatch: @unchecked Sendable {
    private let lock = NSLock()
    private var samples: [Double] = []

    func record(milliseconds: Double) {
        guard milliseconds > 0, milliseconds.isFinite else { return }
        lock.lock(); samples.append(milliseconds); lock.unlock()
    }

    var medianMs: Double? {
        lock.lock(); defer { lock.unlock() }
        guard !samples.isEmpty else { return nil }
        let sorted = samples.sorted()
        return (sorted[sorted.count / 2] * 10).rounded() / 10
    }
}

// MARK: - M-Lab NDT7 locate

public struct MLabServer: Sendable, Equatable, Hashable, Identifiable {
    public var server: SpeedTestServer
    public var download: URL
    public var upload: URL
    /// Hostname of the measurement machine, e.g. ndt-mlab2-zrh03...
    public var machine: String

    public var id: String { machine.isEmpty ? download.absoluteString : machine }

    public init(server: SpeedTestServer, download: URL, upload: URL, machine: String = "") {
        self.server = server
        self.download = download
        self.upload = upload
        self.machine = machine
    }
}

public enum MLab {
    public static let locateURL = URL(string: "https://locate.measurementlab.net/v2/nearest/ndt/ndt7")!
    /// The subprotocol token from the NDT7 spec (v0.9+); the older
    /// `net.measurementlab.net/v0.1/ndt7.download` is rejected with HTTP 400.
    public static let subprotocol = "net.measurementlab.ndt.v7"

    struct Response: Decodable {
        struct Result: Decodable {
            struct Location: Decodable {
                var city: String?
                var country: String?
            }
            var machine: String?
            var location: Location?
            var urls: [String: String]
        }
        var results: [Result]
    }

    /// Nearest NDT7 server. The locate service answers with `wss://` URLs that
    /// already carry an access token, plus the city and country to display.
    /// Every server locate named, nearest first.
    public static func parseAll(_ data: Data) -> [MLabServer] {
        guard let response = try? JSONDecoder().decode(Response.self, from: data) else { return [] }
        return response.results.compactMap { result in
            let downloadString = result.urls["wss:///ndt/v7/download"] ?? result.urls["ws:///ndt/v7/download"]
            let uploadString = result.urls["wss:///ndt/v7/upload"] ?? result.urls["ws:///ndt/v7/upload"]
            guard let downloadString, let uploadString,
                  let download = URL(string: downloadString),
                  let upload = URL(string: uploadString) else { return nil }
            return MLabServer(server: SpeedTestServer(name: "M-Lab",
                                                      location: result.location?.city ?? "",
                                                      country: result.location?.country),
                              download: download,
                              upload: upload,
                              machine: result.machine ?? "")
        }
    }

    public static func parse(_ data: Data) -> MLabServer? {
        parseAll(data).first
    }

    static func locateAll(link: any SpeedTestLink) async -> [MLabServer] {
        guard let data = try? await link.fetch(locateURL) else { return [] }
        return parseAll(data)
    }

    static func locate(link: any SpeedTestLink) async -> MLabServer? {
        await locateAll(link: link).first
    }
}

// MARK: - Engine

/// Runs one speed test as a stream of updates: idle latency, then each direction
/// with several connections in parallel while latency under load is watched. A timer
/// samples the shared byte tally every `sampleInterval`, so the needle moves
/// smoothly whatever the callbacks do.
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

    // MARK: Targets

    /// Where this run connects and how many connections it may open. HTTP backends
    /// have static URLs; NDT7 resolves the nearest server from locate and is
    /// single-connection by design.
    struct Targets: Sendable {
        var server: SpeedTestServer
        var download: URL
        var upload: URL
        var latency: URL
        var parallelDownload: Int
        var parallelUpload: Int
        /// Whether a separate probe connection measures latency during load. NDT7
        /// reports its own TCP RTT instead, so it does not need one.
        var probeDuringLoad: Bool
    }

    func resolve(_ options: SpeedTestOptions) async throws -> Targets {
        let backend = options.backend
        switch backend.kind {
        case .ndt7:
            if let pinned = backend.pinnedServer {
                return Targets(server: pinned.server,
                               download: pinned.download,
                               upload: pinned.upload,
                               latency: pinned.download,
                               parallelDownload: 1,
                               parallelUpload: 1,
                               probeDuringLoad: false)
            }
            guard let located = await MLab.locate(link: link) else { throw SpeedTestError.noServer }
            return Targets(server: located.server,
                           download: located.download,
                           upload: located.upload,
                           latency: located.download,
                           parallelDownload: 1,
                           parallelUpload: 1,
                           probeDuringLoad: false)
        case .cloudflare, .libreSpeed:
            return Targets(server: await Self.server(for: backend, link: link),
                           download: Self.downloadURL(backend: backend, chunkBytes: options.downloadChunkBytes),
                           upload: Self.uploadURL(backend: backend),
                           latency: Self.latencyURL(backend: backend),
                           parallelDownload: max(1, options.parallelDownload),
                           parallelUpload: max(1, options.parallelUpload),
                           probeDuringLoad: true)
        }
    }

    // MARK: Execution

    private func execute(_ options: SpeedTestOptions,
                         continuation: AsyncThrowingStream<SpeedTestEvent, Error>.Continuation) async throws {
        let backend = options.backend

        continuation.yield(.update(Self.update(stage: .connecting)))
        let targets = try await resolve(options)
        continuation.yield(.server(targets.server))

        // Idle latency: the floor, and the baseline for bufferbloat.
        continuation.yield(.update(Self.update(stage: .latency)))
        var idleMs: [Double] = []
        for _ in 0..<max(1, options.latencyProbes) {
            try Task.checkCancellation()
            let seconds = try await link.probe(targets.latency)
            idleMs.append(seconds * 1000)
            continuation.yield(.update(Self.update(stage: .latency,
                                                   elapsed: Double(idleMs.count),
                                                   duration: Double(options.latencyProbes))))
        }
        let idleLatency = (SpeedMath.median(idleMs) * 10).rounded() / 10
        let jitter = SpeedMath.jitter(idleMs)

        var download = PhaseSummary.empty
        if options.direction.measuresDownload {
            download = try await phase(.download, options: options, targets: targets,
                                       idleLatencyMs: idleLatency, continuation: continuation,
                                       startWorker: { tally, watch, seconds in
                                           try await Self.downloadWorkers(link: link, url: targets.download,
                                                                          tally: tally, watch: watch,
                                                                          parallel: targets.parallelDownload,
                                                                          seconds: seconds)
                                       })
        }

        var upload = PhaseSummary.empty
        if options.direction.measuresUpload {
            upload = try await phase(.upload, options: options, targets: targets,
                                     idleLatencyMs: idleLatency, continuation: continuation,
                                     startWorker: { tally, watch, seconds in
                                         try await Self.uploadWorkers(link: link, url: targets.upload,
                                                                      tally: tally, watch: watch,
                                                                      chunkBytes: options.uploadChunkBytes,
                                                                      parallel: targets.parallelUpload,
                                                                      seconds: seconds)
                                     })
        }

        guard download.bytes > 0 || upload.bytes > 0 else { throw SpeedTestError.noTraffic }

        let result = SpeedTestResult(
            server: targets.server,
            backendID: backend.id,
            direction: options.direction,
            durationSeconds: options.duration,
            parallelStreams: options.direction == .uploadOnly ? targets.parallelUpload : targets.parallelDownload,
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
                       targets: Targets,
                       idleLatencyMs: Double,
                       continuation: AsyncThrowingStream<SpeedTestEvent, Error>.Continuation,
                       startWorker: @escaping @Sendable (ByteTally, LatencyWatch, Double) async throws -> Void) async throws -> PhaseSummary {
        let tally = ByteTally()
        let watch = LatencyWatch()
        let started = clock()
        let deadline = started + options.duration

        continuation.yield(.update(Self.update(stage: stage, elapsed: 0, duration: options.duration,
                                               idleLatencyMs: idleLatencyMs)))

        var watcher: Task<Void, Never>?
        if targets.probeDuringLoad {
            watcher = Task { [link, clock] in
                // Probe once straight away: the load is already running by now, and
                // a reading must exist even if the phase is short.
                if let rtt = try? await link.probe(targets.latency) {
                    watch.record(milliseconds: rtt * 1000)
                }
                while !Task.isCancelled, clock() < deadline {
                    try? await Task.sleep(nanoseconds: UInt64(max(0.1, options.loadProbeInterval) * 1_000_000_000))
                    guard !Task.isCancelled, clock() < deadline else { break }
                    if let rtt = try? await link.probe(targets.latency) {
                        watch.record(milliseconds: rtt * 1000)
                    }
                }
            }
        }

        let workers = Task {
            try await startWorker(tally, watch, max(0.5, options.duration))
        }

        // Seed the sampler with a zero reading so the first real sample is measured
        // from the start of the phase, not from an unknown moment.
        var sampler = RateSampler(window: options.window, smoothing: options.smoothing)
        _ = sampler.record(totalBytes: 0, at: started)
        var samples: [Double] = []
        var steadySamples: [Double] = []
        var warmupAt: Double?
        var warmupBytes: Int64 = 0
        var failure: Error?

        while clock() < deadline {
            try Task.checkCancellation()
            let now = clock()
            let reading = sampler.record(totalBytes: tally.bytes, at: now)
            samples.append(reading.instant)
            if warmupAt == nil, now - started >= options.warmupSeconds {
                warmupAt = now
                warmupBytes = tally.bytes
            }
            if warmupAt != nil { steadySamples.append(reading.instant) }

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

        watcher?.cancel()

        // The workers stop themselves at the same deadline; wait for them so a
        // late error can still be reported when nothing was measured.
        do {
            try await workers.value
        } catch {
            failure = error
        }
        if let failure, tally.bytes == 0 { throw failure }

        let elapsed = max(0.001, clock() - started)
        // Sustained rate: bytes since the warmup mark over the time since then, so
        // slow start does not drag the reported figure below what the line holds.
        let sustained: Double
        if let warmupAt, elapsed - warmupAt >= 0.5, tally.bytes > warmupBytes {
            sustained = SpeedMath.mbps(bytes: tally.bytes - warmupBytes, seconds: elapsed - warmupAt)
        } else {
            sustained = SpeedMath.mbps(bytes: tally.bytes, seconds: elapsed)
        }
        let stabilityInput = steadySamples.count > 1 ? steadySamples : samples
        return PhaseSummary(average: sustained,
                            peak: (sampler.peak * 10).rounded() / 10,
                            bytes: tally.bytes,
                            loadedMs: watch.medianMs,
                            stability: SpeedMath.stability(stabilityInput))
    }

    // MARK: Workers

    static func downloadWorkers(link: any SpeedTestLink, url: URL,
                                tally: ByteTally, watch: LatencyWatch,
                                parallel: Int, seconds: Double) async throws {
        let sink: @Sendable (Int64) -> Void = { delta in tally.add(delta) }
        let rtt: @Sendable (Double) -> Void = { ms in watch.record(milliseconds: ms) }
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<max(1, parallel) {
                group.addTask {
                    _ = try await link.download(url, seconds: seconds, onBytes: sink, onRTT: rtt)
                }
            }
            try await group.waitForAll()
        }
    }

    static func uploadWorkers(link: any SpeedTestLink, url: URL,
                              tally: ByteTally, watch: LatencyWatch,
                              chunkBytes: Int, parallel: Int, seconds: Double) async throws {
        let sink: @Sendable (Int64) -> Void = { delta in tally.add(delta) }
        let rtt: @Sendable (Double) -> Void = { ms in watch.record(milliseconds: ms) }
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<max(1, parallel) {
                group.addTask {
                    _ = try await link.upload(url, chunkBytes: chunkBytes, seconds: seconds,
                                              onBytes: sink, onRTT: rtt)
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

    // MARK: Endpoints (HTTP backends)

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
        case .ndt7:
            return backend.baseURL
        }
    }

    static func uploadURL(backend: SpeedTestBackend) -> URL {
        switch backend.kind {
        case .cloudflare:
            return backend.baseURL.appending(path: "__up")
        case .libreSpeed:
            return backend.baseURL.appending(path: "empty.php")
        case .ndt7:
            return backend.baseURL
        }
    }

    static func latencyURL(backend: SpeedTestBackend) -> URL {
        switch backend.kind {
        case .cloudflare:
            return backend.baseURL.appending(path: "__down")
                .appending(queryItems: [.init(name: "bytes", value: "0")])
        case .libreSpeed:
            return backend.baseURL.appending(path: "empty.php")
        case .ndt7:
            return backend.baseURL
        }
    }

    static func traceURL(backend: SpeedTestBackend) -> URL {
        switch backend.kind {
        case .cloudflare:
            return URL(string: "https://www.cloudflare.com/cdn-cgi/trace")!
        case .libreSpeed:
            return backend.baseURL.appending(path: "getIP.php")
        case .ndt7:
            return MLab.locateURL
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
        case .ndt7:
            if let pinned = backend.pinnedServer { return pinned.server }
            let located = await MLab.locate(link: link)
            return located?.server ?? SpeedTestServer(name: backend.name, location: backend.location)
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

// MARK: - NDT7 measurement messages

/// The subset of the server's JSON measurements this app reads: `TCPInfo.RTT` and
/// `TCPInfo.MinRTT`, both in microseconds.
struct NDT7Measurement: Decodable {
    struct TCPInfo: Decodable {
        var RTT: Int?
        var MinRTT: Int?
    }
    var TCPInfo: TCPInfo?
}

extension NDT7Measurement {
    static func parse(_ text: String) -> NDT7Measurement? {
        try? JSONDecoder().decode(NDT7Measurement.self, from: Data(text.utf8))
    }

    /// Current smoothed RTT of the measured connection, in milliseconds.
    static func rttMilliseconds(_ text: String) -> Double? {
        guard let value = parse(text)?.TCPInfo?.RTT, value > 0 else { return nil }
        return Double(value) / 1000
    }

    /// Path floor RTT in milliseconds — the closest thing NDT7 has to idle latency.
    static func minimumRTTMilliseconds(_ text: String) -> Double? {
        guard let info = parse(text)?.TCPInfo else { return nil }
        if let minimum = info.MinRTT, minimum > 0 { return Double(minimum) / 1000 }
        if let rtt = info.RTT, rtt > 0 { return Double(rtt) / 1000 }
        return nil
    }
}

// MARK: - URLSession link

/// Counts bytes from URLSession's delegate callbacks for HTTP endpoints and speaks
/// the NDT7 WebSocket protocol for M-Lab. Reading `URLSession.AsyncBytes` yields
/// one byte per suspension — far too slow at these rates — while `didReceive data:`
/// and `didSendBodyData` report at chunk granularity.
public struct URLSessionLink: SpeedTestLink {
    public init() {}

    private static func isWebSocket(_ url: URL) -> Bool {
        url.scheme == "ws" || url.scheme == "wss"
    }

    public func download(_ url: URL, seconds: Double,
                         onBytes: @escaping @Sendable (Int64) -> Void,
                         onRTT: @escaping @Sendable (Double) -> Void) async throws -> Int64 {
        if Self.isWebSocket(url) {
            return try await ndt7Download(url, seconds: seconds, onBytes: onBytes, onRTT: onRTT)
        }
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

    public func upload(_ url: URL, chunkBytes: Int, seconds: Double,
                       onBytes: @escaping @Sendable (Int64) -> Void,
                       onRTT: @escaping @Sendable (Double) -> Void) async throws -> Int64 {
        if Self.isWebSocket(url) {
            return try await ndt7Upload(url, seconds: seconds, onBytes: onBytes, onRTT: onRTT)
        }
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
        if Self.isWebSocket(url) {
            return try await ndt7Probe(url)
        }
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

    // MARK: NDT7 over WebSocket

    /// Downloads until the deadline: binary frames are payload, text frames are the
    /// server's measurements (which carry the RTT).
    private func ndt7Download(_ url: URL, seconds: Double,
                              onBytes: @escaping @Sendable (Int64) -> Void,
                              onRTT: @escaping @Sendable (Double) -> Void) async throws -> Int64 {
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let task = session.webSocketTask(with: url, protocols: [MLab.subprotocol])
        task.resume()

        let closer = Task {
            try? await Task.sleep(nanoseconds: UInt64(max(0.3, seconds) * 1_000_000_000))
            task.cancel(with: .normalClosure, reason: nil)
        }
        defer { closer.cancel() }

        var total: Int64 = 0
        while true {
            let message: URLSessionWebSocketTask.Message
            do {
                message = try await task.receive()
            } catch {
                break
            }
            switch message {
            case .data(let data):
                total += Int64(data.count)
                onBytes(Int64(data.count))
            case .string(let text):
                if let rtt = NDT7Measurement.rttMilliseconds(text) { onRTT(rtt) }
            @unknown default:
                break
            }
        }
        return total
    }

    /// Uploads fixed-size binary frames until the deadline, draining the server's
    /// text measurements in parallel so control frames never stall the socket.
    private func ndt7Upload(_ url: URL, seconds: Double,
                            onBytes: @escaping @Sendable (Int64) -> Void,
                            onRTT: @escaping @Sendable (Double) -> Void) async throws -> Int64 {
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let task = session.webSocketTask(with: url, protocols: [MLab.subprotocol])
        task.resume()

        let reader = Task {
            while true {
                let message: URLSessionWebSocketTask.Message
                do {
                    message = try await task.receive()
                } catch {
                    return
                }
                if case .string(let text) = message,
                   let rtt = NDT7Measurement.rttMilliseconds(text) {
                    onRTT(rtt)
                }
            }
        }

        let chunk = Data(count: 65_536)
        let deadline = DispatchTime.now().uptimeNanoseconds + UInt64(max(0.3, seconds) * 1_000_000_000)
        var total: Int64 = 0
        do {
            while DispatchTime.now().uptimeNanoseconds < deadline {
                try Task.checkCancellation()
                try await task.send(.data(chunk))
                total += Int64(chunk.count)
                onBytes(Int64(chunk.count))
            }
        } catch {
            if total == 0 {
                reader.cancel()
                throw error
            }
        }
        task.cancel(with: .normalClosure, reason: nil)
        reader.cancel()
        return total
    }

    /// NDT7 latency: the server's own `TCPInfo.MinRTT`, which is the path round trip
    /// without the TLS handshake in it. Falls back to the time the first message
    /// took if no measurement arrives in time.
    private func ndt7Probe(_ url: URL) async throws -> Double {
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let task = session.webSocketTask(with: url, protocols: [MLab.subprotocol])
        task.resume()

        let started = DispatchTime.now().uptimeNanoseconds
        let closer = Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            task.cancel(with: .normalClosure, reason: nil)
        }
        defer { closer.cancel() }

        while true {
            let message: URLSessionWebSocketTask.Message
            do {
                message = try await task.receive()
            } catch {
                break
            }
            if case .string(let text) = message,
               let minimum = NDT7Measurement.minimumRTTMilliseconds(text) {
                task.cancel(with: .normalClosure, reason: nil)
                return minimum / 1000
            }
        }
        return Double(DispatchTime.now().uptimeNanoseconds - started) / 1_000_000_000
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
