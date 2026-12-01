import AppIntents
import Foundation
import WidgetKit

// MARK: - Station Picker Entity

struct StationEntity: AppEntity, Hashable {
    let id: String
    let name: String
    let subtitle: String

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Subway Station"
    static var defaultQuery = StationEntityQuery()

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: LocalizedStringResource(stringLiteral: name),
            subtitle: LocalizedStringResource(stringLiteral: subtitle)
        )
    }

    init(station: Station) {
        self.id = station.id
        self.name = station.name
        self.subtitle = station.displaySubtitle
    }
}

struct StationEntityQuery: EntityStringQuery {
    func entities(for identifiers: [StationEntity.ID]) async throws -> [StationEntity] {
        identifiers.compactMap { id in
            StationCatalog.shared.station(id: id).map(StationEntity.init)
        }
    }

    func entities(matching string: String) async throws -> [StationEntity] {
        StationCatalog.shared
            .search(query: string)
            .prefix(25)
            .map(StationEntity.init)
    }

    func suggestedEntities() async throws -> [StationEntity] {
        let favs = AppGroupStore.shared.favoriteStationIds
        return StationCatalog.shared
            .suggestedStations(favoriteIds: favs)
            .map(StationEntity.init)
    }

    func defaultResult() async -> StationEntity? {
        let favId = AppGroupStore.shared.favoriteStationIds.first
        let station = favId.flatMap { StationCatalog.shared.station(id: $0) }
            ?? StationCatalog.shared.defaultStation
        return StationEntity(station: station)
    }
}

// MARK: - Subway Line Multi-Select Entity

struct SubwayLineEntity: AppEntity, Hashable {
    let id: String

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Subway Line"
    static var defaultQuery = SubwayLineEntityQuery()

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: LocalizedStringResource(stringLiteral: "\(id) Train"))
    }
}

struct SubwayLineEntityQuery: EntityStringQuery {
    func entities(for identifiers: [SubwayLineEntity.ID]) async throws -> [SubwayLineEntity] {
        identifiers.map { SubwayLineEntity(id: $0.uppercased()) }
    }

    func entities(matching string: String) async throws -> [SubwayLineEntity] {
        let q = string.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let matches = SubwayLineStyle.allLines.filter { q.isEmpty || $0.contains(q) }
        return matches.map { SubwayLineEntity(id: $0) }
    }

    func suggestedEntities() async throws -> [SubwayLineEntity] {
        SubwayLineStyle.allLines.map { SubwayLineEntity(id: $0) }
    }
}

// MARK: - Direction & View Mode Enums

enum WidgetDirectionOption: String, AppEnum {
    case both
    case uptown
    case downtown

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Direction"

    static var caseDisplayRepresentations: [WidgetDirectionOption: DisplayRepresentation] = [
        .both: "Both Directions",
        .uptown: "Uptown / Northbound",
        .downtown: "Downtown / Southbound",
    ]

    var directionFilter: DirectionFilter {
        switch self {
        case .both: return .both
        case .uptown: return .north
        case .downtown: return .south
        }
    }
}

enum WidgetDisplayModeOption: String, AppEnum {
    case combined
    case paged

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Multi-Line Layout"

    static var caseDisplayRepresentations: [WidgetDisplayModeOption: DisplayRepresentation] = [
        .combined: "All Selected Lines Together",
        .paged: "One Line Per Page (Tap to Switch)",
    ]
}

// MARK: - Main Widget Configuration Intent (Edit Widget)

struct SubwayBoardConfigurationIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Subway Station Board"
    static var description = IntentDescription(
        "Customize your NYC subway station, direction, and lines."
    )

    @Parameter(title: "Station")
    var station: StationEntity?

    @Parameter(title: "Direction", default: .both)
    var direction: WidgetDirectionOption

    @Parameter(title: "Lines (Empty = All)", default: [])
    var lines: [SubwayLineEntity]

    @Parameter(title: "Multi-Line View", default: .combined)
    var displayMode: WidgetDisplayModeOption

    var resolvedStation: Station {
        if let id = station?.id, let found = StationCatalog.shared.station(id: id) {
            return found
        }
        if let favId = AppGroupStore.shared.favoriteStationIds.first,
           let fav = StationCatalog.shared.station(id: favId) {
            return fav
        }
        return StationCatalog.shared.defaultStation
    }

    var selectedLineIds: [String] {
        let stationRoutes = Set(resolvedStation.routes)
        let configured = lines.map { $0.id.uppercased() }
        // Keep only lines that serve this station; fall back to all station lines if none match
        let valid = configured.filter { stationRoutes.contains($0) }
        return valid.isEmpty ? resolvedStation.routes : valid
    }

    /// Stable key isolating interactive widget state (page & direction) per configured widget.
    var widgetKey: String {
        let st = resolvedStation.id
        let ln = selectedLineIds.joined(separator: ",")
        return "\(st)|\(direction.rawValue)|\(ln)|\(displayMode.rawValue)"
    }
}

// MARK: - In-Place Interactive Intents (Never Open the App!)

/// Tap ↻ on the widget to fetch fresh MTA arrivals in place without launching the app.
struct RefreshBoardIntent: AppIntent {
    static var title: LocalizedStringResource = "Refresh Arrivals"
    static var description = IntentDescription("Fetches the latest MTA subway arrivals in place.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Station ID")
    var stationId: String

    init() {
        self.stationId = StationCatalog.defaultStationId
    }

    init(stationId: String) {
        self.stationId = stationId
    }

    func perform() async throws -> some IntentResult {
        _ = try? await ArrivalsAPIClient.shared.fetchArrivals(
            stationId: stationId,
            direction: .both,
            bypassCache: true
        )
        return .result()
    }
}

/// Tap ‹ or › on the widget to page through lines (All -> Line 1 -> Line 2 -> ...) without opening the app.
struct CycleLinePageIntent: AppIntent {
    static var title: LocalizedStringResource = "Switch Line Page"
    static var description = IntentDescription("Cycles through subway line pages directly on the widget.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Widget Key")
    var widgetKey: String

    @Parameter(title: "Step")
    var delta: Int

    @Parameter(title: "Page Count")
    var pageCount: Int

    init() {
        self.widgetKey = ""
        self.delta = 1
        self.pageCount = 1
    }

    init(widgetKey: String, delta: Int, pageCount: Int) {
        self.widgetKey = widgetKey
        self.delta = delta
        self.pageCount = max(1, pageCount)
    }

    func perform() async throws -> some IntentResult {
        guard pageCount > 1 else { return .result() }
        var state = AppGroupStore.shared.widgetState(for: widgetKey)
        let next = (state.pageIndex + delta) % pageCount
        state.pageIndex = next < 0 ? next + pageCount : next
        AppGroupStore.shared.saveWidgetState(state, for: widgetKey)
        return .result()
    }
}

/// Tap a specific line bullet or "All" pill on the widget to jump directly to that line without opening the app.
struct SelectLinePageIntent: AppIntent {
    static var title: LocalizedStringResource = "Select Line Page"
    static var description = IntentDescription("Jumps to All lines or a specific subway line on the widget.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Widget Key")
    var widgetKey: String

    @Parameter(title: "Page Index")
    var pageIndex: Int

    init() {
        self.widgetKey = ""
        self.pageIndex = 0
    }

    init(widgetKey: String, pageIndex: Int) {
        self.widgetKey = widgetKey
        self.pageIndex = max(0, pageIndex)
    }

    func perform() async throws -> some IntentResult {
        var state = AppGroupStore.shared.widgetState(for: widgetKey)
        state.pageIndex = pageIndex
        AppGroupStore.shared.saveWidgetState(state, for: widgetKey)
        return .result()
    }
}

/// Tap the direction badge (↑ / ↓ / ⇅) on the widget to toggle Uptown/Downtown/Both in place.
struct ToggleDirectionIntent: AppIntent {
    static var title: LocalizedStringResource = "Toggle Direction"
    static var description = IntentDescription("Switches between Uptown, Downtown, and Both directions on the widget.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Widget Key")
    var widgetKey: String

    @Parameter(title: "Current Direction")
    var currentDirectionRaw: String

    init() {
        self.widgetKey = ""
        self.currentDirectionRaw = DirectionFilter.both.rawValue
    }

    init(widgetKey: String, currentDirection: DirectionFilter) {
        self.widgetKey = widgetKey
        self.currentDirectionRaw = currentDirection.rawValue
    }

    func perform() async throws -> some IntentResult {
        let current = DirectionFilter(rawValue: currentDirectionRaw) ?? .both
        var state = AppGroupStore.shared.widgetState(for: widgetKey)
        state.directionOverride = current.next()
        AppGroupStore.shared.saveWidgetState(state, for: widgetKey)
        return .result()
    }
}
