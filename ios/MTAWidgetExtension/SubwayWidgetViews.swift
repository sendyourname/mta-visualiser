import AppIntents
import SwiftUI
import WidgetKit

struct SubwayWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SubwayBoardEntry

    private var deepLinkURL: URL? {
        URL(string: "mta-visualiser://station/\(entry.station.id)")
    }

    var body: some View {
        Group {
            switch family {
            case .systemSmall:
                SmallVignelliWidgetView(entry: entry)
            case .systemMedium:
                MediumVignelliWidgetView(entry: entry)
            case .systemLarge:
                LargeVignelliWidgetView(entry: entry)
            default:
                MediumVignelliWidgetView(entry: entry)
            }
        }
        .widgetURL(deepLinkURL)
        .containerBackground(for: .widget) {
            MTASignPalette.enamelBlack
        }
    }
}

// MARK: - Small Vignelli Enamel Widget (2x2)

private struct SmallVignelliWidgetView: View {
    let entry: SubwayBoardEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Iconic Vignelli white top rule (segmented when multiple stations) + station name
            VStack(alignment: .leading, spacing: 5) {
                VignelliTopRule(
                    stationCount: entry.stationCount,
                    activeIndex: entry.activeStationIndex,
                    height: 2
                )

                HStack(alignment: .top, spacing: 4) {
                    VStack(alignment: .leading, spacing: 1) {
                        StationSwitcherTitle(
                            entry: entry,
                            fontSize: 12.5,
                            tracking: -0.3,
                            showArrows: false
                        )

                        Button(intent: ToggleDirectionIntent(
                            widgetKey: entry.widgetKey,
                            currentDirection: entry.activeDirection
                        )) {
                            Text(entry.compactDirectionTitle)
                                .font(MTAFont.medium(9.5))
                                .foregroundStyle(MTASignPalette.mutedText)
                                .lineLimit(1)
                        }
                        .buttonStyle(.plain)
                    }

                    Spacer(minLength: 2)

                    CompactRefreshButton(stationId: entry.station.id, size: 21)
                }
            }
            .padding(.bottom, 6)

            // Up to 3 upcoming arrivals
            if let errorMessage = entry.errorMessage, entry.arrivals.isEmpty {
                Spacer()
                Text(errorMessage)
                    .font(MTAFont.medium(11))
                    .foregroundStyle(.orange)
                Spacer()
            } else if entry.arrivals.isEmpty {
                Spacer()
                Text("No trains soon")
                    .font(MTAFont.medium(11))
                    .foregroundStyle(MTASignPalette.mutedText)
                Spacer()
            } else {
                VStack(spacing: 4) {
                    ForEach(Array(entry.arrivals.prefix(3).enumerated()), id: \.element.id) { idx, arrival in
                        if idx > 0 {
                            Rectangle()
                                .fill(MTASignPalette.divider)
                                .frame(height: 0.75)
                        }
                        HStack(spacing: 5) {
                            SubwayBulletView(
                                route: arrival.route,
                                isExpress: arrival.isExpress,
                                size: 19
                            )

                            if entry.activeDirection == .both {
                                Text(arrival.direction.arrow)
                                    .font(MTAFont.bold(9.5))
                                    .foregroundStyle(MTASignPalette.mutedText)
                            }

                            Text(arrival.destination ?? entry.station.label(for: arrival.direction))
                                .font(MTAFont.medium(11))
                                .tracking(-0.2)
                                .foregroundStyle(.white)
                                .lineLimit(1)

                            Spacer(minLength: 2)

                            CountdownText(arrival: arrival, now: entry.date, compact: true)
                        }
                    }
                }
                Spacer(minLength: 4)
            }

            // Bottom Pager (in-place line switching without opening app)
            if entry.pages.count > 1 {
                HStack(spacing: 6) {
                    Button(intent: CycleLinePageIntent(
                        widgetKey: entry.widgetKey,
                        delta: -1,
                        pageCount: entry.pages.count
                    )) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 22, height: 18)
                            .background(MTASignPalette.pillFill)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    if entry.isShowingAllLines {
                        Text("ALL")
                            .font(MTAFont.bold(9.5))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.white)
                            .clipShape(Capsule())
                    } else {
                        SubwayBulletView(route: entry.activePageLabel, size: 18)
                    }

                    Spacer()

                    Button(intent: CycleLinePageIntent(
                        widgetKey: entry.widgetKey,
                        delta: 1,
                        pageCount: entry.pages.count
                    )) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 22, height: 18)
                            .background(MTASignPalette.pillFill)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 4)
            } else if let fetchedAt = entry.fetchedAt {
                HStack(spacing: 4) {
                    if entry.isStale {
                        Image(systemName: "wifi.slash")
                            .font(.system(size: 8.5))
                            .foregroundStyle(.orange)
                    }
                    Text(fetchedAt.formatted(date: .omitted, time: .shortened))
                        .font(MTAFont.medium(9.5))
                        .monospacedDigit()
                        .foregroundStyle(MTASignPalette.mutedText)
                }
                .padding(.top, 4)
            }
        }
    }
}

// MARK: - Medium Vignelli Enamel Widget (4x2)

private struct MediumVignelliWidgetView: View {
    let entry: SubwayBoardEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Roomy Single-Line Vignelli Header (segmented white rule + station switcher when multi-station)
            VStack(alignment: .leading, spacing: 6) {
                VignelliTopRule(
                    stationCount: entry.stationCount,
                    activeIndex: entry.activeStationIndex,
                    height: 2
                )

                HStack(alignment: .center, spacing: 6) {
                    StationSwitcherTitle(
                        entry: entry,
                        fontSize: 14.5,
                        tracking: -0.35,
                        showArrows: true
                    )

                    Spacer(minLength: 4)

                    // In-place Direction Toggle Pill
                    Button(intent: ToggleDirectionIntent(
                        widgetKey: entry.widgetKey,
                        currentDirection: entry.activeDirection
                    )) {
                        Text(entry.compactDirectionTitle)
                            .font(MTAFont.medium(10.5))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(MTASignPalette.pillFill)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)

                    // In-place Refresh Pill with clean timestamp ("5:56 ↻")
                    TimestampRefreshPill(
                        stationId: entry.station.id,
                        fetchedAt: entry.fetchedAt,
                        isStale: entry.isStale
                    )
                }
            }
            .padding(.bottom, 6)

            // 3 Upcoming Trains with hairline dividers
            if let errorMessage = entry.errorMessage, entry.arrivals.isEmpty {
                Spacer()
                Text(errorMessage)
                    .font(MTAFont.medium(12))
                    .foregroundStyle(.orange)
                Spacer()
            } else if entry.arrivals.isEmpty {
                Spacer()
                Text("No upcoming trains for \(entry.isShowingAllLines ? "selected lines" : "the \(entry.activePageLabel) train").")
                    .font(MTAFont.medium(12))
                    .foregroundStyle(MTASignPalette.mutedText)
                Spacer()
            } else {
                VStack(spacing: 4.5) {
                    ForEach(Array(entry.arrivals.prefix(3).enumerated()), id: \.element.id) { idx, arrival in
                        if idx > 0 {
                            Rectangle()
                                .fill(MTASignPalette.divider)
                                .frame(height: 0.75)
                        }
                        VignelliArrivalRow(
                            arrival: arrival,
                            station: entry.station,
                            showDirectionArrow: entry.activeDirection == .both,
                            showTrack: false,
                            now: entry.date
                        )
                    }
                }
                Spacer(minLength: 4)
            }

            // Interactive Line Tabs / Pager Bar (in-place, never opens app)
            if entry.pages.count > 1 {
                Rectangle()
                    .fill(MTASignPalette.divider)
                    .frame(height: 0.75)
                    .padding(.bottom, 5)

                InteractiveLinePagerBar(entry: entry, maxDirectChips: 6)
            }
        }
    }
}

// MARK: - Large Vignelli Enamel Widget (4x4)

private struct LargeVignelliWidgetView: View {
    let entry: SubwayBoardEntry

    private var northArrivals: [Arrival] {
        entry.arrivals.filter { $0.direction == .north }
    }

    private var southArrivals: [Arrival] {
        entry.arrivals.filter { $0.direction == .south }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Iconic Vignelli Header (segmented top rule + station switcher when multi-station)
            VStack(alignment: .leading, spacing: 7) {
                VignelliTopRule(
                    stationCount: entry.stationCount,
                    activeIndex: entry.activeStationIndex,
                    height: 2.5
                )

                HStack(alignment: .center, spacing: 6) {
                    StationSwitcherTitle(
                        entry: entry,
                        fontSize: 16,
                        tracking: -0.4,
                        showArrows: true
                    )

                    Spacer(minLength: 4)

                    Button(intent: ToggleDirectionIntent(
                        widgetKey: entry.widgetKey,
                        currentDirection: entry.activeDirection
                    )) {
                        Text(entry.compactDirectionTitle)
                            .font(MTAFont.medium(11))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(MTASignPalette.pillFill)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)

                    TimestampRefreshPill(
                        stationId: entry.station.id,
                        fetchedAt: entry.fetchedAt,
                        isStale: entry.isStale
                    )
                }
            }
            .padding(.bottom, 10)

            // Arrivals Board
            if let errorMessage = entry.errorMessage, entry.arrivals.isEmpty {
                Spacer()
                Text(errorMessage)
                    .font(MTAFont.medium(13))
                    .foregroundStyle(.orange)
                Spacer()
            } else if entry.activeDirection == .both {
                VStack(alignment: .leading, spacing: 10) {
                    DirectionSectionView(
                        title: "↑ \(entry.station.northLabel)",
                        arrivals: Array(northArrivals.prefix(3)),
                        station: entry.station,
                        now: entry.date
                    )

                    Rectangle()
                        .fill(Color.white.opacity(0.22))
                        .frame(height: 1.5)

                    DirectionSectionView(
                        title: "↓ \(entry.station.southLabel)",
                        arrivals: Array(southArrivals.prefix(3)),
                        station: entry.station,
                        now: entry.date
                    )
                }
                Spacer(minLength: 6)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text((entry.activeDirection == .north ? "↑ \(entry.station.northLabel)" : "↓ \(entry.station.southLabel)").uppercased())
                        .font(MTAFont.bold(10.5))
                        .tracking(0.4)
                        .foregroundStyle(MTASignPalette.mutedText)

                    if entry.arrivals.isEmpty {
                        Spacer()
                        Text("No upcoming trains.")
                            .font(MTAFont.medium(12))
                            .foregroundStyle(MTASignPalette.mutedText)
                        Spacer()
                    } else {
                        ForEach(Array(entry.arrivals.prefix(7).enumerated()), id: \.element.id) { idx, arrival in
                            if idx > 0 {
                                Rectangle()
                                    .fill(MTASignPalette.divider)
                                    .frame(height: 0.75)
                            }
                            VignelliArrivalRow(
                                arrival: arrival,
                                station: entry.station,
                                showDirectionArrow: false,
                                showTrack: true,
                                now: entry.date
                            )
                        }
                        Spacer(minLength: 4)
                    }
                }
            }

            // Bottom Interactive Line Pager Bar
            if entry.pages.count > 1 {
                Rectangle()
                    .fill(MTASignPalette.divider)
                    .frame(height: 0.75)
                    .padding(.bottom, 6)

                InteractiveLinePagerBar(entry: entry, maxDirectChips: 7)
            }
        }
    }
}

// MARK: - Reusable Vignelli Components

/// Solid 2pt white Vignelli stripe for a single station, or crisp N-segment indicator bar for up to 5 stations.
private struct VignelliTopRule: View {
    let stationCount: Int
    let activeIndex: Int
    let height: CGFloat

    var body: some View {
        if stationCount <= 1 {
            Rectangle()
                .fill(Color.white)
                .frame(height: height)
        } else {
            HStack(spacing: 3) {
                ForEach(0..<stationCount, id: \.self) { idx in
                    Rectangle()
                        .fill(idx == activeIndex ? Color.white : Color.white.opacity(0.24))
                        .frame(height: height)
                }
            }
        }
    }
}

/// Renders either the plain station title (1 station) or an in-place ‹ Station › switcher (2–5 stations).
private struct StationSwitcherTitle: View {
    let entry: SubwayBoardEntry
    let fontSize: CGFloat
    let tracking: CGFloat
    let showArrows: Bool

    var body: some View {
        if entry.stationCount <= 1 {
            Text(entry.station.name)
                .font(MTAFont.bold(fontSize))
                .tracking(tracking)
                .foregroundStyle(.white)
                .lineLimit(1)
        } else if showArrows {
            HStack(spacing: 4) {
                Button(intent: CycleStationIntent(
                    widgetKey: entry.widgetKey,
                    stationIds: entry.stationIds,
                    delta: -1
                )) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 18, height: 18)
                        .background(MTASignPalette.pillFill)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)

                Button(intent: CycleStationIntent(
                    widgetKey: entry.widgetKey,
                    stationIds: entry.stationIds,
                    delta: 1
                )) {
                    Text(entry.station.name)
                        .font(MTAFont.bold(fontSize))
                        .tracking(tracking)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                .buttonStyle(.plain)

                Button(intent: CycleStationIntent(
                    widgetKey: entry.widgetKey,
                    stationIds: entry.stationIds,
                    delta: 1
                )) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 18, height: 18)
                        .background(MTASignPalette.pillFill)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
            }
        } else {
            Button(intent: CycleStationIntent(
                widgetKey: entry.widgetKey,
                stationIds: entry.stationIds,
                delta: 1
            )) {
                HStack(spacing: 3) {
                    Text(entry.station.name)
                        .font(MTAFont.bold(fontSize))
                        .tracking(tracking)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(MTASignPalette.mutedText)
                }
            }
            .buttonStyle(.plain)
        }
    }
}

private struct DirectionSectionView: View {
    let title: String
    let arrivals: [Arrival]
    let station: Station
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title.uppercased())
                .font(MTAFont.bold(10))
                .tracking(0.4)
                .foregroundStyle(MTASignPalette.mutedText)

            if arrivals.isEmpty {
                Text("No trains in the next hour")
                    .font(MTAFont.medium(11.5))
                    .foregroundStyle(Color(white: 0.48))
            } else {
                ForEach(Array(arrivals.enumerated()), id: \.element.id) { idx, arrival in
                    if idx > 0 {
                        Rectangle()
                            .fill(MTASignPalette.divider)
                            .frame(height: 0.75)
                    }
                    VignelliArrivalRow(
                        arrival: arrival,
                        station: station,
                        showDirectionArrow: false,
                        showTrack: true,
                        now: now
                    )
                }
            }
        }
    }
}

private struct VignelliArrivalRow: View {
    let arrival: Arrival
    let station: Station
    let showDirectionArrow: Bool
    let showTrack: Bool
    let now: Date

    var body: some View {
        HStack(spacing: 8) {
            SubwayBulletView(
                route: arrival.route,
                isExpress: arrival.isExpress,
                size: 22
            )

            Text(arrival.destination ?? station.label(for: arrival.direction))
                .font(MTAFont.medium(13))
                .tracking(-0.2)
                .foregroundStyle(.white)
                .lineLimit(1)

            if showDirectionArrow {
                Text(arrival.direction.arrow)
                    .font(MTAFont.bold(10.5))
                    .foregroundStyle(MTASignPalette.mutedText)
            }

            Spacer(minLength: 4)

            if showTrack, let track = arrival.track {
                Text("Trk \(track)")
                    .font(MTAFont.medium(10))
                    .monospacedDigit()
                    .foregroundStyle(MTASignPalette.mutedText)
            }

            CountdownText(arrival: arrival, now: now, compact: false)
        }
    }
}

private struct CountdownText: View {
    let arrival: Arrival
    let now: Date
    let compact: Bool

    var body: some View {
        let mins = arrival.minutesUntil(from: now)
        let label = mins <= 0 ? "Due" : (compact ? "\(mins)m" : "\(mins) min")
        Text(label)
            .font(MTAFont.bold(compact ? 12 : 13))
            .monospacedDigit()
            .foregroundStyle(mins <= 2 ? MTASignPalette.approachingGreen : .white)
            .lineLimit(1)
    }
}

/// Clean combined timestamp + refresh pill ("5:56 ↻") that keeps the header single-line and roomy.
private struct TimestampRefreshPill: View {
    let stationId: String
    let fetchedAt: Date?
    let isStale: Bool

    private var shortClockText: String? {
        guard let fetchedAt else { return nil }
        let formatted = fetchedAt.formatted(
            Date.FormatStyle().hour(.defaultDigits(amPM: .omitted)).minute(.twoDigits)
        )
        return formatted
    }

    var body: some View {
        Button(intent: RefreshBoardIntent(stationId: stationId)) {
            HStack(spacing: 4) {
                if isStale {
                    Image(systemName: "wifi.slash")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.orange)
                } else if let clock = shortClockText {
                    Text(clock)
                        .font(MTAFont.medium(10.5))
                        .monospacedDigit()
                        .foregroundStyle(Color(white: 0.84))
                }
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, 7.5)
            .padding(.vertical, 3.5)
            .background(MTASignPalette.pillFill)
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Refresh train arrivals")
    }
}

private struct CompactRefreshButton: View {
    let stationId: String
    let size: CGFloat

    var body: some View {
        Button(intent: RefreshBoardIntent(stationId: stationId)) {
            Image(systemName: "arrow.clockwise")
                .font(.system(size: size * 0.48, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(MTASignPalette.pillFill)
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Refresh train arrivals")
    }
}

private struct InteractiveLinePagerBar: View {
    let entry: SubwayBoardEntry
    let maxDirectChips: Int

    private var visibleIndices: [Int] {
        let total = entry.pages.count
        guard total > maxDirectChips else { return Array(0..<total) }
        let half = maxDirectChips / 2
        let start = max(0, min(entry.activePageIndex - half, total - maxDirectChips))
        return Array(start..<(start + maxDirectChips))
    }

    var body: some View {
        HStack(spacing: 5) {
            Button(intent: CycleLinePageIntent(
                widgetKey: entry.widgetKey,
                delta: -1,
                pageCount: entry.pages.count
            )) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 20, height: 20)
                    .background(MTASignPalette.pillFill)
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)

            ForEach(visibleIndices, id: \.self) { idx in
                let page = entry.pages[idx]
                let isActive = idx == entry.activePageIndex

                Button(intent: SelectLinePageIntent(
                    widgetKey: entry.widgetKey,
                    pageIndex: idx
                )) {
                    if page == "ALL" {
                        Text("ALL")
                            .font(MTAFont.bold(9.5))
                            .foregroundStyle(isActive ? .black : Color(white: 0.80))
                            .padding(.horizontal, 7)
                            .frame(height: 20)
                            .background(isActive ? Color.white : MTASignPalette.pillFill)
                            .clipShape(Capsule())
                    } else {
                        SubwayBulletView(
                            route: page,
                            size: 20,
                            isSelected: isActive
                        )
                        .opacity(isActive ? 1.0 : 0.48)
                    }
                }
                .buttonStyle(.plain)
            }

            if entry.pages.count > maxDirectChips {
                Text("\(entry.activePageIndex + 1)/\(entry.pages.count)")
                    .font(MTAFont.medium(9.5))
                    .monospacedDigit()
                    .foregroundStyle(MTASignPalette.mutedText)
            }

            Spacer(minLength: 0)

            Button(intent: CycleLinePageIntent(
                widgetKey: entry.widgetKey,
                delta: 1,
                pageCount: entry.pages.count
            )) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 20, height: 20)
                    .background(MTASignPalette.pillFill)
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
        }
    }
}

private extension SubwayBoardEntry {
    var compactDirectionTitle: String {
        switch activeDirection {
        case .north:
            let short = station.northLabel.components(separatedBy: " & ").first ?? station.northLabel
            return "↑ \(short)"
        case .south:
            let short = station.southLabel.components(separatedBy: " & ").first ?? station.southLabel
            return "↓ \(short)"
        case .both:
            return "⇅ Both"
        }
    }
}
