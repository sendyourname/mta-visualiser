import ActivityKit
import Foundation

public enum LiveActivityError: LocalizedError {
    case activitiesDisabled
    case noUpcomingTrains
    case failedToStart(Error)

    public var errorDescription: String? {
        switch self {
        case .activitiesDisabled:
            return "Live Activities are disabled. Enable them in iOS Settings → MTA Subway → Live Activities."
        case .noUpcomingTrains:
            return "No upcoming trains found to track right now."
        case .failedToStart(let err):
            return "Could not start Live Activity: \(err.localizedDescription)"
        }
    }
}

public final class LiveActivityManager: Sendable {
    public static let shared = LiveActivityManager()

    private init() {}

    public var areActivitiesEnabled: Bool {
        ActivityAuthorizationInfo().areActivitiesEnabled
    }

    public func activeActivities(for stationId: String) -> [Activity<SubwayLiveActivityAttributes>] {
        Activity<SubwayLiveActivityAttributes>.activities.filter {
            $0.attributes.stationId == stationId && $0.activityState == .active
        }
    }

    public func allActiveActivities() -> [Activity<SubwayLiveActivityAttributes>] {
        Activity<SubwayLiveActivityAttributes>.activities.filter {
            $0.activityState == .active
        }
    }

    /// Starts (or replaces) a Live Activity for a station/direction/lines or a specific pinned train.
    @discardableResult
    public func startTracking(
        station: Station,
        direction: DirectionFilter,
        lines: [String],
        walkMinutes: Int,
        pinnedTripId: String? = nil,
        prefetchedResponse: StationArrivalsResponse? = nil
    ) async throws -> Activity<SubwayLiveActivityAttributes> {
        guard areActivitiesEnabled else {
            throw LiveActivityError.activitiesDisabled
        }

        AppGroupStore.shared.setWalkMinutes(walkMinutes, for: station.id)

        let response: StationArrivalsResponse
        if let prefetchedResponse {
            response = prefetchedResponse
        } else {
            response = try await ArrivalsAPIClient.shared.fetchArrivals(
                stationId: station.id,
                direction: .both,
                windowMinutes: 60,
                limit: 40,
                bypassCache: true
            )
        }

        let dirLabel: String
        switch direction {
        case .north:
            dirLabel = "↑ \(station.northLabel.components(separatedBy: " & ").first ?? station.northLabel)"
        case .south:
            dirLabel = "↓ \(station.southLabel.components(separatedBy: " & ").first ?? station.southLabel)"
        case .both:
            dirLabel = "⇅ Both"
        }

        let sortedLines = lines.map { $0.uppercased() }.sorted()
        let attributes = SubwayLiveActivityAttributes(
            stationId: station.id,
            stationName: station.name,
            direction: direction,
            directionLabel: dirLabel,
            trackedLines: sortedLines,
            walkMinutes: max(0, walkMinutes),
            pinnedTripId: pinnedTripId
        )

        let state = buildContentState(
            from: response,
            station: station,
            direction: direction,
            trackedLines: sortedLines,
            walkMinutes: attributes.walkMinutes,
            pinnedTripId: pinnedTripId
        )

        guard !state.trains.isEmpty else {
            throw LiveActivityError.noUpcomingTrains
        }

        // Replace any existing Live Activity for the same station so the Lock Screen stays tidy.
        await endAll(forStationId: station.id)

        let content = ActivityContent(
            state: state,
            staleDate: computeStaleDate(for: state)
        )

        do {
            return try Activity.request(
                attributes: attributes,
                content: content,
                pushType: nil
            )
        } catch {
            throw LiveActivityError.failedToStart(error)
        }
    }

    /// Re-fetches live MTA GTFS-RT arrivals on-device and updates the Live Activity in place.
    public func refresh(activityId: String) async {
        guard let activity = Activity<SubwayLiveActivityAttributes>.activities.first(where: { $0.id == activityId }) else {
            return
        }
        await refresh(activity: activity)
    }

    /// Updates any active Live Activities for `station` using an already-fetched response (no extra network call).
    public func syncActiveActivities(for station: Station, using response: StationArrivalsResponse) async {
        let matching = activeActivities(for: station.id)
        for activity in matching {
            let attrs = activity.attributes
            let state = buildContentState(
                from: response,
                station: station,
                direction: attrs.direction,
                trackedLines: attrs.trackedLines,
                walkMinutes: attrs.walkMinutes,
                pinnedTripId: attrs.pinnedTripId
            )
            let content = ActivityContent(
                state: state,
                staleDate: computeStaleDate(for: state)
            )
            await activity.update(content)
        }
    }

    /// Refreshes all active Live Activities whose last fetch is older than `minAgeSeconds`.
    public func refreshStaleActiveActivities(minAgeSeconds: TimeInterval = 12) async {
        let now = Date()
        for activity in allActiveActivities() {
            if now.timeIntervalSince(activity.content.state.fetchedAt) >= minAgeSeconds {
                await refresh(activity: activity)
            }
        }
    }

    public func refresh(activity: Activity<SubwayLiveActivityAttributes>) async {
        let attrs = activity.attributes
        guard let station = StationCatalog.shared.station(id: attrs.stationId) else {
            return
        }

        do {
            let response = try await ArrivalsAPIClient.shared.fetchArrivals(
                stationId: attrs.stationId,
                direction: .both,
                windowMinutes: 60,
                limit: 40,
                bypassCache: true
            )

            let state = buildContentState(
                from: response,
                station: station,
                direction: attrs.direction,
                trackedLines: attrs.trackedLines,
                walkMinutes: attrs.walkMinutes,
                pinnedTripId: attrs.pinnedTripId
            )

            let content = ActivityContent(
                state: state,
                staleDate: computeStaleDate(for: state)
            )
            await activity.update(content)
        } catch {
            // Keep existing trains visible, mark stale with a compact error note.
            let prev = activity.content.state
            let fallback = SubwayLiveActivityAttributes.ContentState(
                trains: prev.trains,
                fetchedAt: prev.fetchedAt,
                isStale: true,
                errorMessage: "Offline · Tap ↻"
            )
            await activity.update(ActivityContent(state: fallback, staleDate: Date().addingTimeInterval(60)))
        }
    }

    public func end(activityId: String) async {
        guard let activity = Activity<SubwayLiveActivityAttributes>.activities.first(where: { $0.id == activityId }) else {
            return
        }
        await activity.end(nil, dismissalPolicy: .immediate)
    }

    public func endAll(forStationId stationId: String) async {
        let matching = Activity<SubwayLiveActivityAttributes>.activities.filter {
            $0.attributes.stationId == stationId
        }
        for activity in matching {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    // MARK: - Content State Builder

    private func buildContentState(
        from response: StationArrivalsResponse,
        station: Station,
        direction: DirectionFilter,
        trackedLines: [String],
        walkMinutes: Int,
        pinnedTripId: String?
    ) -> SubwayLiveActivityAttributes.ContentState {
        let now = Date()
        let cutoff = now.timeIntervalSince1970 - 30
        let lineSet = Set(trackedLines)

        let matching = response.arrivals
            .filter { arrival in
                arrival.arrivalTime >= cutoff
                    && direction.matches(arrival.direction)
                    && (lineSet.isEmpty || lineSet.contains(arrival.route.uppercased()))
            }
            .sorted { $0.arrivalTime < $1.arrivalTime }

        let allTracked: [SubwayLiveActivityAttributes.TrackedTrain] = matching.map { arrival in
            SubwayLiveActivityAttributes.TrackedTrain(
                tripId: arrival.tripId,
                route: arrival.route,
                isExpress: arrival.isExpress,
                direction: arrival.direction,
                destination: arrival.destination ?? station.label(for: arrival.direction),
                arrivalDate: arrival.arrivalDate,
                track: arrival.track
            )
        }

        let ordered: [SubwayLiveActivityAttributes.TrackedTrain]
        if let pinnedTripId,
           let pinnedIndex = allTracked.firstIndex(where: { $0.tripId == pinnedTripId }) {
            let pinned = allTracked[pinnedIndex]
            let later = allTracked.filter { $0.tripId != pinnedTripId && $0.arrivalDate >= pinned.arrivalDate }
            ordered = [pinned] + later
        } else if walkMinutes > 0 {
            // Put the soonest catchable train first (within a 45s grace window), while still falling back if none qualify.
            let minCatchable = now.addingTimeInterval(TimeInterval(walkMinutes * 60 - 45))
            let catchable = allTracked.filter { $0.arrivalDate >= minCatchable }
            ordered = catchable.isEmpty ? allTracked : catchable
        } else {
            ordered = allTracked
        }

        return SubwayLiveActivityAttributes.ContentState(
            trains: Array(ordered.prefix(3)),
            fetchedAt: response.fetchedDate,
            isStale: false,
            errorMessage: nil
        )
    }

    private func computeStaleDate(for state: SubwayLiveActivityAttributes.ContentState) -> Date {
        let now = Date()
        if let lastArrival = state.trains.last?.arrivalDate {
            let afterLast = lastArrival.addingTimeInterval(60)
            let fifteenMin = now.addingTimeInterval(15 * 60)
            return max(now.addingTimeInterval(120), min(afterLast, fifteenMin))
        }
        return now.addingTimeInterval(5 * 60)
    }
}
