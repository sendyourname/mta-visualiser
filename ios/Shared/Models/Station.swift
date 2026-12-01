import Foundation

public struct Station: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let borough: String
    public let stopIds: [String]
    public let routes: [String]
    public let feeds: [String]
    public let northLabel: String
    public let southLabel: String
    public let lat: Double
    public let lon: Double

    public var displaySubtitle: String {
        "\(borough) · \(routes.joined(separator: " "))"
    }

    public func label(for direction: DirectionCode) -> String {
        switch direction {
        case .north: return northLabel
        case .south: return southLabel
        }
    }
}

public struct StationCatalogPayload: Codable, Sendable {
    public let generatedAt: String
    public let source: String
    public let count: Int
    public let stations: [Station]
}

public enum DirectionCode: String, Codable, Hashable, Sendable {
    case north = "N"
    case south = "S"

    public var arrow: String {
        switch self {
        case .north: return "↑"
        case .south: return "↓"
        }
    }

    public var fallbackLabel: String {
        switch self {
        case .north: return "Uptown"
        case .south: return "Downtown"
        }
    }
}

public enum DirectionFilter: String, Codable, CaseIterable, Hashable, Sendable {
    case north = "N"
    case south = "S"
    case both = "both"

    public var shortLabel: String {
        switch self {
        case .north: return "Uptown"
        case .south: return "Downtown"
        case .both: return "Both"
        }
    }

    public var symbol: String {
        switch self {
        case .north: return "↑"
        case .south: return "↓"
        case .both: return "⇅"
        }
    }

    public func next() -> DirectionFilter {
        switch self {
        case .both: return .north
        case .north: return .south
        case .south: return .both
        }
    }

    public func matches(_ code: DirectionCode) -> Bool {
        switch self {
        case .both: return true
        case .north: return code == .north
        case .south: return code == .south
        }
    }
}

public struct Arrival: Codable, Identifiable, Hashable, Sendable {
    public let tripId: String
    public let route: String
    public let rawRoute: String
    public let isExpress: Bool
    public let direction: DirectionCode
    public let stopId: String
    public let arrivalTime: TimeInterval
    public let destination: String?
    public let track: String?
    public let isAssigned: Bool?

    public var id: String { "\(tripId):\(stopId)" }

    public var arrivalDate: Date {
        Date(timeIntervalSince1970: arrivalTime)
    }

    public func minutesUntil(from date: Date) -> Int {
        let delta = arrivalTime - date.timeIntervalSince1970
        return max(0, Int(floor(delta / 60.0 + 0.5)))
    }

    public func formattedCountdown(from date: Date) -> String {
        let mins = minutesUntil(from: date)
        return mins <= 0 ? "Due" : "\(mins)m"
    }
}

public struct StationSummary: Codable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let borough: String
    public let routes: [String]
    public let northLabel: String
    public let southLabel: String
}

public struct StationArrivalsResponse: Codable, Hashable, Sendable {
    public let station: StationSummary
    public let fetchedAt: TimeInterval
    public let feedTimestamps: [String: TimeInterval]
    public let staleFeeds: [String]
    public let arrivals: [Arrival]

    public var fetchedDate: Date {
        Date(timeIntervalSince1970: fetchedAt)
    }
}
