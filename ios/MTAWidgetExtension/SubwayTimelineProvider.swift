import Foundation
import WidgetKit

struct SubwayBoardEntry: TimelineEntry {
    let date: Date
    let station: Station
    let stationIds: [String]
    let activeStationIndex: Int
    let widgetKey: String
    let activeDirection: DirectionFilter
    /// Pages available on this widget. When multiple lines exist, index 0 is "ALL" (or individual line in `.paged` mode).
    let pages: [String]
    let activePageIndex: Int
    /// All upcoming arrivals for the current page & direction at `date` (already sorted soonest-first).
    let arrivals: [Arrival]
    let fetchedAt: Date?
    let isStale: Bool
    let errorMessage: String?

    var stationCount: Int {
        max(1, stationIds.count)
    }

    var activePageLabel: String {
        guard pages.indices.contains(activePageIndex) else { return "ALL" }
        return pages[activePageIndex]
    }

    var isShowingAllLines: Bool {
        activePageLabel == "ALL"
    }

    var directionTitle: String {
        switch activeDirection {
        case .north: return "↑ \(station.northLabel)"
        case .south: return "↓ \(station.southLabel)"
        case .both: return "⇅ All Dir"
        }
    }
}

struct SubwayTimelineProvider: AppIntentTimelineProvider {
    typealias Entry = SubwayBoardEntry
    typealias Intent = SubwayBoardConfigurationIntent

    func placeholder(in context: Context) -> SubwayBoardEntry {
        Self.sampleEntry(station: StationCatalog.shared.defaultStation)
    }

    func snapshot(for configuration: SubwayBoardConfigurationIntent, in context: Context) async -> SubwayBoardEntry {
        if context.isPreview {
            return Self.sampleEntry(station: configuration.resolvedStation)
        }
        return await buildEntries(for: configuration, singleEntry: true).first
            ?? Self.sampleEntry(station: configuration.resolvedStation)
    }

    func timeline(for configuration: SubwayBoardConfigurationIntent, in context: Context) async -> Timeline<SubwayBoardEntry> {
        let entries = await buildEntries(for: configuration, singleEntry: false)
        let now = Date()
        // Ask iOS to refresh ~15 minutes from now while minute-stepped entries keep countdowns live for 30+ min.
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 15, to: now) ?? now.addingTimeInterval(900)
        return Timeline(entries: entries, policy: .after(nextRefresh))
    }

    // MARK: - Timeline Builder

    private func buildEntries(
        for configuration: SubwayBoardConfigurationIntent,
        singleEntry: Bool
    ) async -> [SubwayBoardEntry] {
        let now = Date()
        let stations = configuration.resolvedStations
        let stationIds = stations.map(\.id)
        let widgetKey = configuration.widgetKey
        let interactiveState = AppGroupStore.shared.widgetState(for: widgetKey)
        let safeStationIndex = stations.indices.contains(interactiveState.stationIndex)
            ? interactiveState.stationIndex
            : 0
        let station = stations[safeStationIndex]
        let activeDirection = interactiveState.directionOverride ?? configuration.direction.directionFilter

        // Build pages list:
        // - If only 1 line is selected, just show that single line (no paging needed).
        // - If multiple lines are selected:
        //   - `.combined`: ["ALL", "4", "5", "6", ...] (starts on "ALL", tap ‹/› or bullet to focus a single line)
        //   - `.paged`: ["4", "5", "6", ..., "ALL"] (starts on first line, tap ‹/› to flip line by line)
        let configuredLines = configuration.selectedLineIds(for: station)
        let pages: [String]
        if configuredLines.count <= 1 {
            pages = configuredLines.isEmpty ? ["ALL"] : configuredLines
        } else if configuration.displayMode == .paged {
            pages = configuredLines + ["ALL"]
        } else {
            pages = ["ALL"] + configuredLines
        }

        let safePageIndex = pages.indices.contains(interactiveState.pageIndex)
            ? interactiveState.pageIndex
            : 0
        let activePage = pages[safePageIndex]

        // Reuse very recent cached snapshot (< 90s) so tapping ‹/›, line bullets, or direction toggle
        // renders instantaneously without an extra network round-trip.
        // Note: RefreshBoardIntent fetches fresh data directly before WidgetKit invokes timeline().
        var snapshot = AppGroupStore.shared.cachedSnapshot(for: station.id)
        var isStale = false
        var errorMessage: String?

        let cacheAge = snapshot.map { now.timeIntervalSince($0.fetchedDate) } ?? .infinity
        if cacheAge > 180 {
            do {
                snapshot = try await ArrivalsAPIClient.shared.fetchArrivals(
                    stationId: station.id,
                    direction: .both,
                    windowMinutes: 60,
                    limit: 40
                )
            } catch {
                if snapshot != nil {
                    isStale = true
                } else {
                    errorMessage = "Offline · Tap ↻"
                }
            }
        }

        let allArrivals = snapshot?.arrivals ?? []
        let lineSet = Set(configuredLines)

        // Filter arrivals for the active page & direction
        let matchingArrivals = allArrivals.filter { arrival in
            guard activeDirection.matches(arrival.direction) else { return false }
            if activePage == "ALL" {
                return lineSet.isEmpty || lineSet.contains(arrival.route)
            }
            return arrival.route == activePage
        }

        // Build minute-stepped timeline entries so countdowns ("Due", "1m", "2m"...) tick cleanly
        // and departed trains drop off automatically without using WidgetKit refresh budget.
        let stepCount = singleEntry ? 1 : 30
        var entries: [SubwayBoardEntry] = []
        entries.reserveCapacity(stepCount)

        for minuteOffset in 0..<stepCount {
            let entryDate = minuteOffset == 0
                ? now
                : now.addingTimeInterval(TimeInterval(minuteOffset * 60))

            let cutoff = entryDate.timeIntervalSince1970 - 30
            let upcoming = matchingArrivals.filter { $0.arrivalTime >= cutoff }

            entries.append(
                SubwayBoardEntry(
                    date: entryDate,
                    station: station,
                    stationIds: stationIds,
                    activeStationIndex: safeStationIndex,
                    widgetKey: widgetKey,
                    activeDirection: activeDirection,
                    pages: pages,
                    activePageIndex: safePageIndex,
                    arrivals: upcoming,
                    fetchedAt: snapshot?.fetchedDate,
                    isStale: isStale,
                    errorMessage: errorMessage
                )
            )
        }

        return entries
    }

    private static func sampleEntry(station: Station) -> SubwayBoardEntry {
        let now = Date()
        let routes = station.routes.isEmpty ? ["4", "6", "L"] : station.routes
        let sampleArrivals: [Arrival] = [
            Arrival(
                tripId: "preview-1",
                route: routes[0],
                rawRoute: routes[0],
                isExpress: false,
                direction: .north,
                stopId: (station.stopIds.first ?? "635") + "N",
                arrivalTime: now.timeIntervalSince1970 + 120,
                destination: station.northLabel,
                track: "4",
                isAssigned: true
            ),
            Arrival(
                tripId: "preview-2",
                route: routes.count > 1 ? routes[1] : routes[0],
                rawRoute: routes.count > 1 ? routes[1] : routes[0],
                isExpress: false,
                direction: .south,
                stopId: (station.stopIds.first ?? "635") + "S",
                arrivalTime: now.timeIntervalSince1970 + 300,
                destination: station.southLabel,
                track: "2",
                isAssigned: true
            ),
            Arrival(
                tripId: "preview-3",
                route: routes.count > 2 ? routes[2] : routes[0],
                rawRoute: routes.count > 2 ? routes[2] : routes[0],
                isExpress: false,
                direction: .north,
                stopId: (station.stopIds.first ?? "635") + "N",
                arrivalTime: now.timeIntervalSince1970 + 480,
                destination: station.northLabel,
                track: "4",
                isAssigned: true
            ),
        ]

        return SubwayBoardEntry(
            date: now,
            station: station,
            stationIds: [station.id],
            activeStationIndex: 0,
            widgetKey: "preview",
            activeDirection: .both,
            pages: routes.count > 1 ? ["ALL"] + routes : routes,
            activePageIndex: 0,
            arrivals: sampleArrivals,
            fetchedAt: now,
            isStale: false,
            errorMessage: nil
        )
    }
}
