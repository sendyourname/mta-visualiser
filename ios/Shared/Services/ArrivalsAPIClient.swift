import Foundation

public enum ArrivalsAPIError: LocalizedError {
    case unknownStation(String)
    case invalidURL
    case badStatusCode(Int)
    case allFeedsFailed
    case decodingFailed(Error)

    public var errorDescription: String? {
        switch self {
        case .unknownStation(let id):
            return "Unknown station ID: \(id)."
        case .invalidURL:
            return "Invalid API URL. Check Settings in the MTA Subway app."
        case .badStatusCode(let code):
            return "Server returned HTTP \(code)."
        case .allFeedsFailed:
            return "Could not reach live MTA feeds. Check your connection."
        case .decodingFailed(let err):
            return "Failed to decode arrivals: \(err.localizedDescription)"
        }
    }
}

public struct ArrivalsAPIClient: Sendable {
    public static let shared = ArrivalsAPIClient()

    private let session: URLSession

    public init(timeoutInterval: TimeInterval = 8.0) {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = timeoutInterval
        config.timeoutIntervalForResource = timeoutInterval
        config.waitsForConnectivity = false
        self.session = URLSession(configuration: config)
    }

    /// Hybrid fetcher:
    /// - `.directMTA` (default): fetches & decodes official public MTA GTFS-RT Protobuf feeds on-device ($0 hosting).
    /// - `.customProxy`: calls your configured stateless proxy API (`/api/arrivals`).
    public func fetchArrivals(
        stationId: String,
        direction: DirectionFilter = .both,
        lines: [String] = [],
        windowMinutes: Int = 60,
        limit: Int = 40,
        bypassCache: Bool = false,
        modeOverride: DataSourceMode? = nil,
        baseURL: URL? = nil
    ) async throws -> StationArrivalsResponse {
        let mode = modeOverride ?? AppGroupStore.shared.dataSourceMode
        let response: StationArrivalsResponse

        switch mode {
        case .directMTA:
            response = try await fetchDirectFromMTA(
                stationId: stationId,
                direction: direction,
                lines: lines,
                windowMinutes: windowMinutes,
                limit: limit
            )
        case .customProxy:
            response = try await fetchFromProxy(
                stationId: stationId,
                direction: direction,
                lines: lines,
                windowMinutes: windowMinutes,
                limit: limit,
                bypassCache: bypassCache,
                baseURL: baseURL
            )
        }

        AppGroupStore.shared.saveSnapshot(response, for: stationId)
        return response
    }

    // MARK: - Direct On-Device MTA GTFS-RT Fetch

    private func fetchDirectFromMTA(
        stationId: String,
        direction: DirectionFilter,
        lines: [String],
        windowMinutes: Int,
        limit: Int
    ) async throws -> StationArrivalsResponse {
        guard let station = StationCatalog.shared.station(id: stationId) else {
            throw ArrivalsAPIError.unknownStation(stationId)
        }

        var targetStopIds = Set<String>()
        for parent in station.stopIds {
            let upper = parent.uppercased()
            if direction == .north || direction == .both {
                targetStopIds.insert("\(upper)N")
            }
            if direction == .south || direction == .both {
                targetStopIds.insert("\(upper)S")
            }
        }

        let lineFilter: Set<String>? = lines.isEmpty
            ? nil
            : Set(lines.map { GtfsProtobufDecoder.normalizeRoute($0).route })

        let now = Date().timeIntervalSince1970
        let minTime = now - 30
        let maxTime = now + TimeInterval(windowMinutes * 60)

        let feedSlugs = station.feeds
        let session = self.session

        var feedTimestamps: [String: TimeInterval] = [:]
        var staleFeeds: [String] = []
        var dedup: [String: Arrival] = [:]

        await withTaskGroup(of: (String, GtfsProtobufDecoder.DecodedFeed?).self) { group in
            for slug in feedSlugs {
                guard let url = GtfsProtobufDecoder.mtaFeedURLs[slug] else { continue }
                group.addTask {
                    var req = URLRequest(url: url)
                    req.setValue("mta-visualiser-ios/1.0", forHTTPHeaderField: "User-Agent")
                    do {
                        let (data, resp) = try await session.data(for: req)
                        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                            return (slug, nil)
                        }
                        let decoded = GtfsProtobufDecoder.decodeArrivals(
                            from: data,
                            targetStopIds: targetStopIds,
                            lineFilter: lineFilter,
                            minTime: minTime,
                            maxTime: maxTime
                        )
                        return (slug, decoded)
                    } catch {
                        return (slug, nil)
                    }
                }
            }

            for await (slug, decoded) in group {
                if let decoded {
                    feedTimestamps[slug] = decoded.timestamp
                    for arrival in decoded.arrivals {
                        let key = arrival.id
                        if let existing = dedup[key] {
                            if arrival.arrivalTime < existing.arrivalTime {
                                dedup[key] = arrival
                            }
                        } else {
                            dedup[key] = arrival
                        }
                    }
                } else {
                    staleFeeds.append(slug)
                }
            }
        }

        if feedTimestamps.isEmpty && !feedSlugs.isEmpty {
            throw ArrivalsAPIError.allFeedsFailed
        }

        let sorted = dedup.values
            .sorted { $0.arrivalTime < $1.arrivalTime }
            .prefix(limit)

        return StationArrivalsResponse(
            station: StationSummary(
                id: station.id,
                name: station.name,
                borough: station.borough,
                routes: station.routes,
                northLabel: station.northLabel,
                southLabel: station.southLabel
            ),
            fetchedAt: now,
            feedTimestamps: feedTimestamps,
            staleFeeds: staleFeeds,
            arrivals: Array(sorted)
        )
    }

    // MARK: - Optional Custom Proxy API Fetch

    private func fetchFromProxy(
        stationId: String,
        direction: DirectionFilter,
        lines: [String],
        windowMinutes: Int,
        limit: Int,
        bypassCache: Bool,
        baseURL: URL?
    ) async throws -> StationArrivalsResponse {
        let root = baseURL ?? AppGroupStore.shared.apiBaseURL
        var components = URLComponents(url: root.appendingPathComponent("api/arrivals"), resolvingAgainstBaseURL: false)

        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "station", value: stationId),
            URLQueryItem(name: "direction", value: direction.rawValue),
            URLQueryItem(name: "window", value: String(windowMinutes)),
            URLQueryItem(name: "limit", value: String(limit)),
        ]
        if !lines.isEmpty {
            queryItems.append(URLQueryItem(name: "lines", value: lines.joined(separator: ",")))
        }
        if bypassCache {
            queryItems.append(URLQueryItem(name: "fresh", value: "1"))
        }
        components?.queryItems = queryItems

        guard let url = components?.url else {
            throw ArrivalsAPIError.invalidURL
        }

        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse else {
            throw ArrivalsAPIError.badStatusCode(-1)
        }
        guard (200..<300).contains(http.statusCode) else {
            throw ArrivalsAPIError.badStatusCode(http.statusCode)
        }

        do {
            return try JSONDecoder().decode(StationArrivalsResponse.self, from: data)
        } catch {
            throw ArrivalsAPIError.decodingFailed(error)
        }
    }
}
