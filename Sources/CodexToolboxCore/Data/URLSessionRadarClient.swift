import Foundation

public final class URLSessionRadarClient: RadarClient, @unchecked Sendable {
    private let session: URLSession
    private let endpoint: URL
    private let now: @Sendable () -> Date
    private let sleep: @Sendable (Duration) async throws -> Void
    private let retryDelay: @Sendable (Int) -> Duration?
    private let usesManagedFeed: Bool

    public convenience init(endpoint: URL = AppMetadata.radarJSONURL) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 30
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.waitsForConnectivity = true
        self.init(session: URLSession(configuration: configuration), endpoint: endpoint)
    }

    public init(
        session: URLSession,
        endpoint: URL = AppMetadata.radarJSONURL,
        usesManagedFeed: Bool? = nil,
        now: @escaping @Sendable () -> Date = Date.init,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { duration in
            try await Task.sleep(for: duration)
        },
        retryDelay: @escaping @Sendable (Int) -> Duration? =
            NetworkRecoveryPolicy.interactiveRetryDelay
    ) {
        self.session = session
        self.endpoint = endpoint
        self.usesManagedFeed = usesManagedFeed ?? (endpoint == AppMetadata.radarJSONURL)
        self.now = now
        self.sleep = sleep
        self.retryDelay = retryDelay
    }

    public func fetch(cacheValidators: CacheValidators?) async throws -> RadarFetchResult {
        var completedRetries = 0
        while true {
            do {
                return try await fetchOnce(cacheValidators: cacheValidators)
            } catch {
                guard NetworkRecoveryPolicy.failure(in: error) != nil,
                      let delay = retryDelay(completedRetries) else {
                    throw error
                }
                completedRetries += 1
                try await sleep(delay)
            }
        }
    }

    private func fetchOnce(cacheValidators: CacheValidators?) async throws -> RadarFetchResult {
        let cacheValidators = cacheValidators?.applies(to: endpoint) == true ? cacheValidators : nil
        var request = URLRequest(url: endpoint)
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(
            "CodexToolbox/\(AppMetadata.version) (+\(AppMetadata.repositoryURL.absoluteString))",
            forHTTPHeaderField: "User-Agent"
        )
        if let etag = cacheValidators?.etag {
            request.setValue(etag, forHTTPHeaderField: "If-None-Match")
        }
        if let lastModified = cacheValidators?.lastModified {
            request.setValue(lastModified, forHTTPHeaderField: "If-Modified-Since")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await BoundedHTTPResponse.data(for: request, session: session, maximumBytes: 16 * 1024 * 1024)
        } catch is BoundedHTTPResponse.Failure {
            throw RadarClientError.invalidResponse
        }
        guard let http = response as? HTTPURLResponse else {
            throw RadarClientError.invalidResponse
        }
        let validators = CacheValidators(
            etag: http.value(forHTTPHeaderField: "ETag") ?? (http.statusCode == 304 ? cacheValidators?.etag : nil),
            lastModified: http.value(forHTTPHeaderField: "Last-Modified") ?? (http.statusCode == 304 ? cacheValidators?.lastModified : nil),
            sourceURL: endpoint.absoluteString
        )

        if http.statusCode == 304 {
            guard cacheValidators != nil else { throw RadarClientError.invalidResponse }
            return .notModified(validators)
        }
        guard (200...299).contains(http.statusCode) else {
            throw RadarClientError.httpStatus(http.statusCode)
        }

        do {
            guard data.count <= 16 * 1024 * 1024 else {
                throw RadarClientError.invalidPayload("榜单响应过大。")
            }
            if usesManagedFeed {
                let snapshot = try JSONDecoder().decode(ManagedRadarFeed.self, from: data)
                    .snapshot(fetchedAt: now(), validators: validators)
                try Self.validateDurations(snapshot.benchmarks)
                return .modified(snapshot)
            }
            let response = try JSONDecoder().decode(IntelligenceEfficiencyResponse.self, from: data)
            guard (2...3).contains(response.schema) else {
                throw RadarClientError.invalidPayload("不支持的数据版本：\(response.schema)")
            }
            guard let sourceUpdatedAt = response.normalizedSourceUpdatedAt, MetricFormatter.sourceDate(sourceUpdatedAt) != nil else {
                throw RadarClientError.invalidPayload("聚合快照缺少 source_updated_at。")
            }
            let benchmarks = response.benchmarks
            try Self.validateDurations(benchmarks)
            guard !benchmarks.isEmpty else {
                throw RadarClientError.invalidPayload("聚合快照没有可用的模型数据。")
            }
            return .modified(
                RadarSnapshot(
                    schemaVersion: "intelligence-efficiency/\(response.schema)",
                    sourceMonitoredAt: sourceUpdatedAt,
                    fetchedAt: now(),
                    benchmarks: benchmarks,
                    validators: validators,
                    benchmarkID: response.benchmarkID, aggregationMode: response.mode, scoringMode: response.scoringMode, priceRollingWindow: response.priceRollingWindow
                )
            )
        } catch let error as RadarClientError {
            throw error
        } catch {
            throw RadarClientError.invalidPayload(error.localizedDescription)
        }
    }
    static func validateDurations(_ benchmarks: [ModelBenchmark]) throws {
        for model in benchmarks {
            for record in [model.latest].compactMap({ $0 }) + model.recentDays {
                if let seconds = record.wallSeconds, !seconds.isFinite || seconds < 0 || seconds >= Double(Int.max) {
                    throw RadarClientError.invalidPayload("无效的指标数值。")
                }
            }
        }
    }

}
