import Foundation

public struct WidgetInteractiveState: Codable, Hashable, Sendable {
    /// Selected page index: 0 = "All" (combined lines), 1...N = individual line index.
    public var pageIndex: Int
    /// Optional in-place direction override toggled from the widget without editing configuration.
    public var directionOverride: DirectionFilter?

    public init(pageIndex: Int = 0, directionOverride: DirectionFilter? = nil) {
        self.pageIndex = pageIndex
        self.directionOverride = directionOverride
    }
}

public enum DataSourceMode: String, Codable, CaseIterable, Sendable {
    /// Fetches official public MTA GTFS-RT feeds directly on-device ($0 hosting, zero server setup).
    case directMTA
    /// Fetches compact JSON from a custom hosted proxy API (Cloudflare Workers / Vercel / Fly.io).
    case customProxy

    public var displayName: String {
        switch self {
        case .directMTA: return "Direct MTA (On-Device)"
        case .customProxy: return "Custom Proxy API"
        }
    }
}

public final class AppGroupStore: @unchecked Sendable {
    public static let shared = AppGroupStore()

    /// Update this identifier in both entitlements files if you change your bundle ID prefix.
    public static let appGroupIdentifier = "group.com.mtavisualiser.shared"

    /// Default optional proxy URL for local simulator testing when `customProxy` mode is enabled.
    public static let defaultAPIBaseURL = "http://localhost:8787"

    private enum Keys {
        static let dataSourceMode = "mta.dataSourceMode"
        static let apiBaseURL = "mta.apiBaseURL"
        static let favoriteStationIds = "mta.favoriteStationIds"
        static let widgetStatePrefix = "mta.widgetState."
        static let snapshotPrefix = "mta.snapshot."
    }

    private let defaults: UserDefaults

    private init() {
        self.defaults = UserDefaults(suiteName: Self.appGroupIdentifier) ?? .standard
    }

    // MARK: - Hybrid Data Source Mode

    public var dataSourceMode: DataSourceMode {
        get {
            guard let raw = defaults.string(forKey: Keys.dataSourceMode),
                  let mode = DataSourceMode(rawValue: raw) else {
                return .directMTA
            }
            return mode
        }
        set {
            defaults.set(newValue.rawValue, forKey: Keys.dataSourceMode)
        }
    }

    // MARK: - API Base URL

    public var apiBaseURLString: String {
        get {
            let stored = defaults.string(forKey: Keys.apiBaseURL)?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let stored, !stored.isEmpty {
                return stored
            }
            return Self.defaultAPIBaseURL
        }
        set {
            let cleaned = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            defaults.set(cleaned.isEmpty ? Self.defaultAPIBaseURL : cleaned, forKey: Keys.apiBaseURL)
        }
    }

    public var apiBaseURL: URL {
        URL(string: apiBaseURLString) ?? URL(string: Self.defaultAPIBaseURL)!
    }

    // MARK: - Favorite Stations

    public var favoriteStationIds: [String] {
        get {
            defaults.stringArray(forKey: Keys.favoriteStationIds) ?? [StationCatalog.defaultStationId]
        }
        set {
            defaults.set(newValue, forKey: Keys.favoriteStationIds)
        }
    }

    public func isFavorite(_ stationId: String) -> Bool {
        favoriteStationIds.contains(stationId)
    }

    public func toggleFavorite(_ stationId: String) {
        var list = favoriteStationIds
        if let idx = list.firstIndex(of: stationId) {
            list.remove(at: idx)
        } else {
            list.insert(stationId, at: 0)
        }
        favoriteStationIds = list
    }

    // MARK: - Per-Widget Interactive State (Page & Direction Toggle)

    public func widgetState(for widgetKey: String) -> WidgetInteractiveState {
        guard let data = defaults.data(forKey: Keys.widgetStatePrefix + widgetKey),
              let state = try? JSONDecoder().decode(WidgetInteractiveState.self, from: data) else {
            return WidgetInteractiveState()
        }
        return state
    }

    public func saveWidgetState(_ state: WidgetInteractiveState, for widgetKey: String) {
        if let data = try? JSONEncoder().encode(state) {
            defaults.set(data, forKey: Keys.widgetStatePrefix + widgetKey)
        }
    }

    // MARK: - Cached Station Snapshots

    public func cachedSnapshot(for stationId: String) -> StationArrivalsResponse? {
        guard let data = defaults.data(forKey: Keys.snapshotPrefix + stationId),
              let snapshot = try? JSONDecoder().decode(StationArrivalsResponse.self, from: data) else {
            return nil
        }
        return snapshot
    }

    public func saveSnapshot(_ snapshot: StationArrivalsResponse, for stationId: String) {
        if let data = try? JSONEncoder().encode(snapshot) {
            defaults.set(data, forKey: Keys.snapshotPrefix + stationId)
        }
    }
}
