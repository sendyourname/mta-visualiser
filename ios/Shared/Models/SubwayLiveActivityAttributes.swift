import ActivityKit
import Foundation

public struct SubwayLiveActivityAttributes: ActivityAttributes, Sendable {
    public struct TrackedTrain: Codable, Hashable, Sendable, Identifiable {
        public let tripId: String
        public let route: String
        public let isExpress: Bool
        public let direction: DirectionCode
        public let destination: String
        public let arrivalDate: Date
        public let track: String?

        public var id: String {
            "\(tripId):\(Int(arrivalDate.timeIntervalSince1970))"
        }

        public init(
            tripId: String,
            route: String,
            isExpress: Bool,
            direction: DirectionCode,
            destination: String,
            arrivalDate: Date,
            track: String?
        ) {
            self.tripId = tripId
            self.route = route
            self.isExpress = isExpress
            self.direction = direction
            self.destination = destination
            self.arrivalDate = arrivalDate
            self.track = track
        }

        public func leaveDate(walkMinutes: Int) -> Date {
            arrivalDate.addingTimeInterval(-TimeInterval(max(0, walkMinutes) * 60))
        }
    }

    public struct ContentState: Codable, Hashable, Sendable {
        public let trains: [TrackedTrain]
        public let fetchedAt: Date
        public let isStale: Bool
        public let errorMessage: String?

        public init(
            trains: [TrackedTrain],
            fetchedAt: Date,
            isStale: Bool = false,
            errorMessage: String? = nil
        ) {
            self.trains = trains
            self.fetchedAt = fetchedAt
            self.isStale = isStale
            self.errorMessage = errorMessage
        }

        public var primaryTrain: TrackedTrain? {
            trains.first
        }

        public var backupTrains: [TrackedTrain] {
            Array(trains.dropFirst().prefix(2))
        }
    }

    public let stationId: String
    public let stationName: String
    public let direction: DirectionFilter
    public let directionLabel: String
    public let trackedLines: [String]
    public let walkMinutes: Int
    public let pinnedTripId: String?

    public init(
        stationId: String,
        stationName: String,
        direction: DirectionFilter,
        directionLabel: String,
        trackedLines: [String],
        walkMinutes: Int,
        pinnedTripId: String? = nil
    ) {
        self.stationId = stationId
        self.stationName = stationName
        self.direction = direction
        self.directionLabel = directionLabel
        self.trackedLines = trackedLines
        self.walkMinutes = max(0, walkMinutes)
        self.pinnedTripId = pinnedTripId
    }
}
