import Foundation

// MARK: - Backends

/// A speed test endpoint family. Cloudflare answers from its nearest anycast edge;
/// the LibreSpeed instances are fixed servers you can pick deliberately.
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

    /// Ordered for the picker: nearest first.
    static let catalog: [SpeedTestBackend] = [cloudflare, clouviderFrankfurt, clouviderNewYork]

    static func backend(id: String) -> SpeedTestBackend? {
        catalog.first { $0.id == id }
    }
}

// MARK: - Plan and results

public struct SpeedTestPlan: Sendable, Equatable {
    public var backend: SpeedTestBackend
    /// Long enough to outlast TCP ramp-up and let the line settle.
    public var downloadSeconds: Double
    public var uploadSeconds: Double
    public var latencyProbes: Int
    public var uploadChunkBytes: Int
    public var downloadChunkBytes: Int

    public init(backend: SpeedTestBackend = .cloudflare,
                downloadSeconds: Double = 15,
                uploadSeconds: Double = 10,
                latencyProbes: Int = 5,
                uploadChunkBytes: Int = 4_000_000,
                downloadChunkBytes: Int = 50_000_000) {
        self.backend = backend
        self.downloadSeconds = downloadSeconds
        self.uploadSeconds = uploadSeconds
        self.latencyProbes = latencyProbes
        self.uploadChunkBytes = uploadChunkBytes
        self.downloadChunkBytes = downloadChunkBytes
    }
}

public enum SpeedTestPhase: Sendable, Equatable {
    case idle
    case connecting
    case latency
    case download
    case upload
    case done

    public var title: String {
        switch self {
        case .idle: return "Not run yet"
        case .connecting: return "Contacting the server…"
        case .latency: return "Measuring latency…"
        case .download: return "Measuring download…"
        case .upload: return "Measuring upload…"
        case .done: return "Done"
        }
    }
}

/// One instantaneous reading, emitted while a phase runs.
public struct SpeedSample: Sendable, Equatable {
    public var phase: SpeedTestPhase
    /// Rate since the previous reading, in Mbps.
    public var mbps: Double
    /// Cumulative average for the phase, in Mbps.
    public var average: Double
    public var peak: Double
    public var elapsed: Double

    public init(phase: SpeedTestPhase, mbps: Double, average: Double, peak: Double, elapsed: Double) {
        self.phase = phase
        self.mbps = mbps
        self.average = average
        self.peak = peak
        self.elapsed = elapsed
    }
}

public struct SpeedTestServer: Sendable, Equatable {
    public var name: String
    /// City or region of the endpoint.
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

public struct SpeedTestResult: Sendable, Equatable {
    public var server: SpeedTestServer
    public var backendID: String
    public var latencyMs: Double
    public var downloadMbps: Double
    public var uploadMbps: Double
    /// Best instantaneous reading seen in each direction.
    public var downloadPeakMbps: Double
    public var uploadPeakMbps: Double
    public var downloadBytes: Int64
    public var uploadBytes: Int64
    public var measuredAt: Date

    public init(server: SpeedTestServer,
                backendID: String = SpeedTestBackend.cloudflare.id,
                latencyMs: Double,
                downloadMbps: Double,
                uploadMbps: Double,
                downloadPeakMbps: Double = 0,
                uploadPeakMbps: Double = 0,
                downloadBytes: Int64,
                uploadBytes: Int64,
                measuredAt: Date) {
        self.server = server
        self.backendID = backendID
        self.latencyMs = latencyMs
        self.downloadMbps = downloadMbps
        self.uploadMbps = uploadMbps
        self.downloadPeakMbps = downloadPeakMbps
        self.uploadPeakMbps = uploadPeakMbps
        self.downloadBytes = downloadBytes
        self.uploadBytes = uploadBytes
        self.measuredAt = measuredAt
    }
}

public enum SpeedTestEvent: Sendable, Equatable {
    case phase(SpeedTestPhase)
    case server(SpeedTestServer)
    case sample(SpeedSample)
    case result(SpeedTestResult)
}

public enum SpeedTestError: Error, Equatable {
    case badStatus(Int)
    case noTraffic
}

// MARK: - Meter

/// Turns cumulative byte counts into rates. Pure, so the arithmetic is testable
/// without a socket: each reading is "bytes since the last tick over time since the
/// last tick", with the cumulative average and the peak alongside.
public struct SpeedMeter: Sendable, Equatable {
    public private(set) var bytes: Int64 = 0
    public private(set) var peak: Double = 0

    private struct Point: Equatable {
        var at: Double
        var bytes: Int64
    }

    private let started: Double
    private let windowSeconds: Double
    private let minimumSpan: Double
    private var history: [Point] = []
    private var lastInstant: Double = 0

    /// Instantaneous rate is measured over a short window rather than between two
    /// callbacks: the first callback of a download arrives with several megabytes
    /// already buffered, and dividing that by a few microseconds invents a
    /// six-figure peak.
    public init(startedAt: Double, windowSeconds: Double = 1.5, minimumSpan: Double = 0.25) {
        self.started = startedAt
        self.windowSeconds = windowSeconds
        self.minimumSpan = minimumSpan
        self.history = [Point(at: startedAt, bytes: 0)]
    }

    public mutating func record(totalBytes: Int64, at time: Double) -> (instant: Double, average: Double, elapsed: Double) {
        let elapsed = max(0.0001, time - started)
        history.append(Point(at: time, bytes: totalBytes))

        // Base the instantaneous rate on the oldest reading still inside the window:
        // at the very start that is the origin, later it slides forward.
        let windowStart = time - windowSeconds
        while history.count > 1, history[1].at <= windowStart {
            history.removeFirst()
        }
        let base = history.first ?? Point(at: started, bytes: 0)
        let span = time - base.at

        if span >= minimumSpan {
            let value = Self.mbps(bytes: totalBytes - base.bytes, seconds: span)
            // Sanity ceiling: nothing on a Mac measures past 100 Gbps, and a bogus
            // spike would otherwise destroy the gauge scale for the whole run.
            lastInstant = min(value, 100_000)
        }

        bytes = totalBytes
        peak = max(peak, lastInstant)
        let average = Self.mbps(bytes: totalBytes, seconds: elapsed)
        return (lastInstant, average, elapsed)
    }

    public static func mbps(bytes: Int64, seconds: Double) -> Double {
        guard seconds > 0, bytes > 0 else { return 0 }
        return (Double(bytes) * 8 / seconds / 1_000_000 * 10).rounded() / 10
    }
}

/// Holds the meter behind a lock so the transport's callbacks (other threads) and
/// the runner (async) never touch it directly. `NSLock` cannot be used inline in an
/// async function under Swift 6, hence the box.
final class MeterBox: @unchecked Sendable {
    private let lock = NSLock()
    private var meter: SpeedMeter
    private var latest: (instant: Double, average: Double, elapsed: Double) = (0, 0, 0)

    init(startedAt: Double) {
        self.meter = SpeedMeter(startedAt: startedAt)
    }

    func record(total: Int64, at now: Double) -> (peak: Double, reading: (instant: Double, average: Double, elapsed: Double)) {
        lock.lock(); defer { lock.unlock() }
        latest = meter.record(totalBytes: total, at: now)
        return (meter.peak, latest)
    }

    func snapshot() -> (bytes: Int64, average: Double, elapsed: Double) {
        lock.lock(); defer { lock.unlock() }
        return (meter.bytes, latest.average, latest.elapsed)
    }
}

/// Per-phase bookkeeping for the UI: the running peak, and whether enough time has
/// passed that this reading is worth an update (the transport ticks far faster).
final class PhaseTracker: @unchecked Sendable {
    private let lock = NSLock()
    private let interval: Double
    private var peak: Double = 0
    private var lastEmitted: Double = -1

    init(interval: Double) {
        self.interval = interval
    }

    func accept(_ sample: SpeedSample) -> Bool {
        lock.lock(); defer { lock.unlock() }
        peak = max(peak, sample.peak)
        if lastEmitted < 0 || sample.elapsed - lastEmitted >= interval {
            lastEmitted = sample.elapsed
            return true
        }
        return false
    }

    var maxPeak: Double {
        lock.lock(); defer { lock.unlock() }; return peak
    }
}

// MARK: - Transport

public protocol SpeedTestTransport: Sendable {
    /// Fetches `chunkBytes` at a time for at most `seconds`, reporting cumulative
    /// bytes. Chunked because the endpoints refuse very large single requests.
    func measureDownload(url: (Int) -> URL,
                         chunkBytes: Int,
                         seconds: Double,
                         onBytes: @escaping @Sendable (Int64) -> Void) async throws -> Int64
    /// Repeatedly posts `chunkBytes` for at most `seconds`, reporting cumulative bytes.
    func measureUpload(url: URL,
                       chunkBytes: Int,
                       seconds: Double,
                       onBytes: @escaping @Sendable (Int64) -> Void) async throws -> Int64
    /// Small request used for latency probes and server metadata.
    func fetch(_ url: URL) async throws -> (data: Data, seconds: Double)
}

// MARK: - Runner

public struct SpeedTestRunner: Sendable {
    private let transport: any SpeedTestTransport
    private let plan: SpeedTestPlan
    private let clock: @Sendable () -> Double
    private let sampleInterval: Double

    public init(transport: any SpeedTestTransport,
                plan: SpeedTestPlan = SpeedTestPlan(),
                clock: @escaping @Sendable () -> Double = SpeedTestRunner.monotonicSeconds,
                sampleInterval: Double = 0.2) {
        self.transport = transport
        self.plan = plan
        self.clock = clock
        self.sampleInterval = sampleInterval
    }

    /// Monotonic seconds; wall-clock time would break if the system clock stepped
    /// during a measurement.
    public static func monotonicSeconds() -> Double {
        Double(DispatchTime.now().uptimeNanoseconds) / 1_000_000_000
    }

    public func run(emit: @escaping @Sendable (SpeedTestEvent) -> Void = { _ in }) async throws -> SpeedTestResult {
        let backend = plan.backend

        emit(.phase(.connecting))
        let server = await Self.server(for: backend, transport: transport)
        emit(.server(server))

        emit(.phase(.latency))
        let latencyMs = try await measureLatency(backend: backend)

        emit(.phase(.download))
        let downTracker = PhaseTracker(interval: sampleInterval)
        let download = try await measure(
            phase: .download,
            feed: { sink in
                try await transport.measureDownload(url: { bytes in
                    Self.downloadURL(backend: backend, chunkBytes: bytes)
                },
                                                    chunkBytes: plan.downloadChunkBytes,
                                                    seconds: plan.downloadSeconds,
                                                    onBytes: sink)
            },
            emit: { sample in
                if downTracker.accept(sample) { emit(.sample(sample)) }
            }
        )

        emit(.phase(.upload))
        let upTracker = PhaseTracker(interval: sampleInterval)
        let upload = try await measure(
            phase: .upload,
            feed: { sink in
                try await transport.measureUpload(url: Self.uploadURL(backend: backend),
                                                  chunkBytes: plan.uploadChunkBytes,
                                                  seconds: plan.uploadSeconds,
                                                  onBytes: sink)
            },
            emit: { sample in
                if upTracker.accept(sample) { emit(.sample(sample)) }
            }
        )

        guard download.bytes > 0 || upload.bytes > 0 else { throw SpeedTestError.noTraffic }

        let result = SpeedTestResult(
            server: server,
            backendID: backend.id,
            latencyMs: (latencyMs * 10).rounded() / 10,
            downloadMbps: download.average,
            uploadMbps: upload.average,
            downloadPeakMbps: downTracker.maxPeak,
            uploadPeakMbps: upTracker.maxPeak,
            downloadBytes: download.bytes,
            uploadBytes: upload.bytes,
            measuredAt: Date()
        )
        emit(.phase(.done))
        emit(.result(result))
        return result
    }

    // MARK: Steps

    private func measureLatency(backend: SpeedTestBackend) async throws -> Double {
        let probes = max(1, plan.latencyProbes)
        var best = Double.infinity
        for _ in 0..<probes {
            let reply = try await transport.fetch(Self.latencyURL(backend: backend))
            best = min(best, reply.seconds)
        }
        return best.isFinite ? best * 1000 : 0
    }

    private func measure(phase: SpeedTestPhase,
                         feed: @escaping @Sendable (@escaping @Sendable (Int64) -> Void) async throws -> Int64,
                         emit: @escaping @Sendable (SpeedSample) -> Void) async throws -> (bytes: Int64, average: Double) {
        let box = MeterBox(startedAt: clock())
        let sink: @Sendable (Int64) -> Void = { total in
            let reading = box.record(total: total, at: clock())
            emit(SpeedSample(phase: phase,
                             mbps: reading.reading.instant,
                             average: reading.reading.average,
                             peak: reading.peak,
                             elapsed: reading.reading.elapsed))
        }

        let total = try await feed(sink)
        let snap = box.snapshot()

        // A run that ended without a final tick still has to report its total.
        if total > snap.bytes {
            return (total, SpeedMeter.mbps(bytes: total, seconds: max(0.001, snap.elapsed)))
        }
        return (snap.bytes, snap.average)
    }

    // MARK: Endpoints

    /// 50 MB per request: Cloudflare answers 403 above roughly 99 MB, and looping
    /// also mimics how the line is used — many connections, not one huge stream.
    static func downloadURL(backend: SpeedTestBackend, chunkBytes: Int) -> URL {
        switch backend.kind {
        case .cloudflare:
            return backend.baseURL.appending(path: "__down")
                .appending(queryItems: [.init(name: "bytes", value: String(chunkBytes))])
        case .libreSpeed:
            // ckSize is in MiB.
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
    static func server(for backend: SpeedTestBackend, transport: any SpeedTestTransport) async -> SpeedTestServer {
        switch backend.kind {
        case .cloudflare:
            guard let reply = try? await transport.fetch(traceURL(backend: backend)),
                  let text = String(data: reply.data, encoding: .utf8) else {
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

// MARK: - URLSession transport

/// Counts bytes from URLSession's delegate callbacks. Reading `URLSession.AsyncBytes`
/// yields one byte per suspension — far too slow at these rates — while
/// `didReceive data:` and `didSendBodyData` report at chunk granularity.
public struct URLSessionTransport: SpeedTestTransport {
    public init() {}

    public func measureDownload(url: (Int) -> URL,
                                chunkBytes: Int,
                                seconds: Double,
                                onBytes: @escaping @Sendable (Int64) -> Void) async throws -> Int64 {
        let counter = ByteCounter(onProgress: onBytes)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.urlCache = nil
        let session = URLSession(configuration: configuration, delegate: counter, delegateQueue: nil)
        defer { session.invalidateAndCancel() }

        let deadline = DispatchTime.now().uptimeNanoseconds + UInt64(max(0.5, seconds) * 1_000_000_000)

        while DispatchTime.now().uptimeNanoseconds < deadline {
            var request = URLRequest(url: url(chunkBytes), timeoutInterval: 60)
            request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
            let task = session.dataTask(with: request)
            task.resume()

            // Let the request run until it completes or the phase is over.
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

    public func measureUpload(url: URL,
                              chunkBytes: Int,
                              seconds: Double,
                              onBytes: @escaping @Sendable (Int64) -> Void) async throws -> Int64 {
        let counter = ByteCounter(onProgress: onBytes)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.urlCache = nil
        let session = URLSession(configuration: configuration, delegate: counter, delegateQueue: nil)
        defer { session.invalidateAndCancel() }

        let body = Data(count: max(64_000, chunkBytes))
        let deadline = DispatchTime.now().uptimeNanoseconds + UInt64(max(0.5, seconds) * 1_000_000_000)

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

    public func fetch(_ url: URL) async throws -> (data: Data, seconds: Double) {
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        let started = DispatchTime.now().uptimeNanoseconds.doubleSeconds
        let (data, response) = try await URLSession.shared.data(for: request)
        let elapsed = DispatchTime.now().uptimeNanoseconds.doubleSeconds - started
        if let http = response as? HTTPURLResponse, !(200...399).contains(http.statusCode) {
            throw SpeedTestError.badStatus(http.statusCode)
        }
        return (data, elapsed)
    }
}

/// Shared counter for both delegate callbacks. A class because URLSession needs an
/// object; `@unchecked Sendable` because every read and write holds the lock.
private final class ByteCounter: NSObject, URLSessionDataDelegate, URLSessionTaskDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var bytes: Int64 = 0
    private var httpStatus: Int?
    private let onProgress: @Sendable (Int64) -> Void

    init(onProgress: @escaping @Sendable (Int64) -> Void) {
        self.onProgress = onProgress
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
        lock.lock()
        bytes += count
        let total = bytes
        lock.unlock()
        onProgress(total)
    }
}

extension UInt64 {
    var doubleSeconds: Double { Double(self) / 1_000_000_000 }
}
