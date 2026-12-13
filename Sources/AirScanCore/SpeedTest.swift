import Foundation

/// One request the speed test wants performed. Sending is delegated so the maths
/// can be tested without a network and so the UI can render a canned run.
public struct SpeedTestRequest: Sendable, Equatable {
    public var url: URL
    public var method: String
    /// Bytes of payload to send; 0 for a plain GET.
    public var bodyBytes: Int

    public init(url: URL, method: String = "GET", bodyBytes: Int = 0) {
        self.url = url
        self.method = method
        self.bodyBytes = bodyBytes
    }
}

public struct SpeedTestResponse: Sendable, Equatable {
    public var status: Int
    public var bytes: Int64
    public var seconds: Double
    public var payload: Data

    public init(status: Int, bytes: Int64, seconds: Double, payload: Data = Data()) {
        self.status = status
        self.bytes = bytes
        self.seconds = seconds
        self.payload = payload
    }
}

public protocol SpeedTestTransport: Sendable {
    func send(_ request: SpeedTestRequest) async throws -> SpeedTestResponse
}

public enum SpeedTestError: Error, Equatable {
    case badStatus(Int)
    case emptyPayload
}

/// Which edge answered. `name` is the display string: "Cloudflare AMS".
public struct SpeedTestServer: Sendable, Equatable {
    public var colo: String?
    public var city: String?
    public var country: String?

    public init(colo: String? = nil, city: String? = nil, country: String? = nil) {
        self.colo = colo
        self.city = city
        self.country = country
    }

    public var name: String {
        if let colo, !colo.isEmpty {
            if let city, !city.isEmpty { return "Cloudflare \(city) (\(colo))" }
            return "Cloudflare (\(colo))"
        }
        return "Cloudflare"
    }
}

public struct SpeedTestResult: Sendable, Equatable {
    public var server: SpeedTestServer
    public var latencyMs: Double
    public var downloadMbps: Double
    public var uploadMbps: Double
    public var downloadBytes: Int64
    public var uploadBytes: Int64
    public var measuredAt: Date

    public init(server: SpeedTestServer,
                latencyMs: Double,
                downloadMbps: Double,
                uploadMbps: Double,
                downloadBytes: Int64,
                uploadBytes: Int64,
                measuredAt: Date) {
        self.server = server
        self.latencyMs = latencyMs
        self.downloadMbps = downloadMbps
        self.uploadMbps = uploadMbps
        self.downloadBytes = downloadBytes
        self.uploadBytes = uploadBytes
        self.measuredAt = measuredAt
    }
}

public enum SpeedTestPhase: Sendable, Equatable {
    case idle
    case latency
    case download
    case upload
    case done

    public var title: String {
        switch self {
        case .idle: return "Not run yet"
        case .latency: return "Measuring latency…"
        case .download: return "Measuring download…"
        case .upload: return "Measuring upload…"
        case .done: return "Done"
        }
    }
}

public struct SpeedTestConfiguration: Sendable {
    public var latencySamples: Int
    public var downloadBytes: Int
    public var uploadBytes: Int
    public var baseURL: URL

    public init(latencySamples: Int = 4,
                downloadBytes: Int = 25_000_000,
                uploadBytes: Int = 10_000_000,
                baseURL: URL = URL(string: "https://speed.cloudflare.com")!) {
        self.latencySamples = latencySamples
        self.downloadBytes = downloadBytes
        self.uploadBytes = uploadBytes
        self.baseURL = baseURL
    }

    public static let `default` = SpeedTestConfiguration()

    /// `bytes=0` returns immediately, which is what makes it a latency probe.
    public func downloadURL(bytes: Int) -> URL {
        baseURL.appending(path: "__down").appending(queryItems: [.init(name: "bytes", value: String(bytes))])
    }

    public var uploadURL: URL { baseURL.appending(path: "__up") }
    public var metaURL: URL { baseURL.appending(path: "meta") }
}

public struct SpeedTestRunner: Sendable {
    private let transport: any SpeedTestTransport
    private let configuration: SpeedTestConfiguration

    public init(transport: any SpeedTestTransport,
                configuration: SpeedTestConfiguration = .default) {
        self.transport = transport
        self.configuration = configuration
    }

    public func run(progress: @Sendable (SpeedTestPhase) -> Void = { _ in }) async throws -> SpeedTestResult {
        let config = configuration

        progress(.latency)
        var latencies: [Double] = []
        for _ in 0..<max(1, config.latencySamples) {
            let reply = try await transport.send(SpeedTestRequest(url: config.downloadURL(bytes: 0)))
            try Self.check(reply)
            latencies.append(reply.seconds)
        }
        // The floor, not the mean: queuing and scheduling only ever add time.
        let latencyMs = (latencies.min() ?? 0) * 1000

        progress(.download)
        let down = try await transport.send(SpeedTestRequest(url: config.downloadURL(bytes: config.downloadBytes)))
        try Self.check(down)
        let downloadMbps = Self.megabitsPerSecond(bytes: down.bytes, seconds: down.seconds)

        progress(.upload)
        let up = try await transport.send(SpeedTestRequest(url: config.uploadURL,
                                                           method: "POST",
                                                           bodyBytes: config.uploadBytes))
        try Self.check(up)
        let uploadMbps = Self.megabitsPerSecond(bytes: Int64(config.uploadBytes), seconds: up.seconds)

        let server = await Self.server(from: config, transport: transport)

        progress(.done)
        return SpeedTestResult(server: server,
                               latencyMs: (latencyMs * 10).rounded() / 10,
                               downloadMbps: downloadMbps,
                               uploadMbps: uploadMbps,
                               downloadBytes: down.bytes,
                               uploadBytes: Int64(config.uploadBytes),
                               measuredAt: Date())
    }

    static func megabitsPerSecond(bytes: Int64, seconds: Double) -> Double {
        guard seconds > 0, bytes > 0 else { return 0 }
        let value = Double(bytes) * 8 / seconds / 1_000_000
        return (value * 10).rounded() / 10
    }

    private static func check(_ reply: SpeedTestResponse) throws {
        guard (200...399).contains(reply.status) else { throw SpeedTestError.badStatus(reply.status) }
    }

    /// Best effort: a missing or broken meta reply must not fail a finished test.
    static func server(from config: SpeedTestConfiguration,
                       transport: any SpeedTestTransport) async -> SpeedTestServer {
        struct Meta: Decodable {
            var colo: String?
            var city: String?
            var country: String?
        }
        guard let reply = try? await transport.send(SpeedTestRequest(url: config.metaURL)),
              (200...399).contains(reply.status),
              let meta = try? JSONDecoder().decode(Meta.self, from: reply.payload) else {
            return SpeedTestServer()
        }
        return SpeedTestServer(colo: meta.colo, city: meta.city, country: meta.country)
    }
}

/// The real transport. Only this type touches the network, so every test stays offline.
public struct URLSessionTransport: SpeedTestTransport {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func send(_ request: SpeedTestRequest) async throws -> SpeedTestResponse {
        var urlRequest = URLRequest(url: request.url, timeoutInterval: 120)
        urlRequest.httpMethod = request.method
        urlRequest.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        if request.bodyBytes > 0 {
            urlRequest.httpBody = Data(count: request.bodyBytes)
        }
        let started = Date()
        let (data, response) = try await session.data(for: urlRequest)
        let elapsed = Date().timeIntervalSince(started)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        return SpeedTestResponse(status: status, bytes: Int64(data.count), seconds: elapsed, payload: data)
    }
}
