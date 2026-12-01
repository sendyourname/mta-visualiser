import Foundation

public final class StationCatalog: @unchecked Sendable {
    public static let shared = StationCatalog()

    public let stations: [Station]
    private let byId: [String: Station]
    private let byStopId: [String: Station]

    /// Default station (14 St-Union Sq) when no station has been configured yet.
    public static let defaultStationId = "mta-602"

    /// Popular hubs shown as suggestions in the widget picker when favorites are empty.
    private static let popularHubIds: [String] = [
        "mta-602", // 14 St-Union Sq
        "mta-611", // Times Sq-42 St
        "mta-610", // Grand Central-42 St
        "mta-628", // Fulton St
        "mta-617", // Atlantic Av-Barclays Ctr
        "mta-607", // 34 St-Herald Sq
        "mta-616", // 74 St-Broadway / Jackson Hts
        "mta-623", // Canal St
    ]

    private init() {
        let loaded = Self.loadBundledStations()
        self.stations = loaded

        var idMap: [String: Station] = [:]
        var stopMap: [String: Station] = [:]
        idMap.reserveCapacity(loaded.count)

        for station in loaded {
            idMap[station.id] = station
            for stopId in station.stopIds {
                stopMap[stopId.uppercased()] = station
            }
        }
        self.byId = idMap
        self.byStopId = stopMap
    }

    private static func loadBundledStations() -> [Station] {
        let candidates: [Bundle] = [
            Bundle.main,
            Bundle(for: StationCatalog.self),
        ]
        for bundle in candidates {
            if let url = bundle.url(forResource: "stations", withExtension: "json"),
               let data = try? Data(contentsOf: url),
               let payload = try? JSONDecoder().decode(StationCatalogPayload.self, from: data) {
                return payload.stations
            }
        }
        return []
    }

    public func station(id: String) -> Station? {
        byId[id] ?? byStopId[id.uppercased()]
    }

    /// Resolves a directed or parent GTFS stop_id (e.g. "601N") to a clean terminal station name ("Pelham Bay Park").
    public func resolveStopName(_ stopId: String) -> String? {
        let upper = stopId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !upper.isEmpty else { return nil }
        let parent: String
        if upper.hasSuffix("N") || upper.hasSuffix("S") {
            parent = String(upper.dropLast())
        } else {
            parent = upper
        }
        guard let station = byStopId[parent] else { return nil }
        return station.name.components(separatedBy: " / ").first ?? station.name
    }

    public var defaultStation: Station {
        station(id: Self.defaultStationId)
            ?? stations.first
            ?? Station(
                id: Self.defaultStationId,
                name: "14 St-Union Sq",
                borough: "Manhattan",
                stopIds: ["635", "L03", "R20"],
                routes: ["4", "5", "6", "L", "N", "Q", "R", "W"],
                feeds: ["gtfs", "gtfs-l", "gtfs-nqrw"],
                northLabel: "Uptown",
                southLabel: "Downtown",
                lat: 40.73574,
                lon: -73.98995
            )
    }

    public func suggestedStations(favoriteIds: [String]) -> [Station] {
        var result: [Station] = []
        var seen = Set<String>()

        for id in favoriteIds + Self.popularHubIds {
            if !seen.contains(id), let st = station(id: id) {
                seen.insert(id)
                result.append(st)
            }
        }
        if result.count < 15 {
            for st in stations where !seen.contains(st.id) {
                seen.insert(st.id)
                result.append(st)
                if result.count >= 20 { break }
            }
        }
        return result
    }

    public func search(query: String, routeFilter: String? = nil) -> [Station] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let routeUpper = routeFilter?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()

        return stations.filter { station in
            if let routeUpper, !routeUpper.isEmpty, !station.routes.contains(routeUpper) {
                return false
            }
            if trimmed.isEmpty {
                return true
            }
            return station.name.lowercased().contains(trimmed)
                || station.borough.lowercased().contains(trimmed)
                || station.routes.contains { $0.lowercased() == trimmed }
        }
    }
}
