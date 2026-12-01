import SwiftUI

struct StationDetailView: View {
    let station: Station
    let onFavoritesChanged: () -> Void

    @State private var direction: DirectionFilter = .both
    @State private var selectedLines: Set<String> = []
    @State private var response: StationArrivalsResponse?
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var isFavorite = false

    private var filteredArrivals: [Arrival] {
        guard let response else { return [] }
        let now = Date()
        return response.arrivals.filter { arrival in
            arrival.arrivalTime >= now.timeIntervalSince1970 - 30
                && direction.matches(arrival.direction)
                && (selectedLines.isEmpty || selectedLines.contains(arrival.route))
        }
    }

    var body: some View {
        List {
            Section {
                Picker("Direction", selection: $direction) {
                    Text("Both").tag(DirectionFilter.both)
                    Text("↑ \(station.northLabel)").tag(DirectionFilter.north)
                    Text("↓ \(station.southLabel)").tag(DirectionFilter.south)
                }
                .pickerStyle(.segmented)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Button {
                            selectedLines.removeAll()
                        } label: {
                            Text("All Lines")
                                .font(.caption.bold())
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(selectedLines.isEmpty ? Color.white : Color.white.opacity(0.14))
                                .foregroundStyle(selectedLines.isEmpty ? Color.black : Color.white)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)

                        ForEach(station.routes, id: \.self) { route in
                            let active = selectedLines.contains(route)
                            Button {
                                if active {
                                    selectedLines.remove(route)
                                } else {
                                    selectedLines.insert(route)
                                }
                            } label: {
                                SubwayBulletView(route: route, size: 28, isSelected: active)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }

            if let errorMessage {
                Section {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .font(.footnote)
                }
            }

            Section {
                if isLoading && response == nil {
                    HStack {
                        Spacer()
                        ProgressView("Fetching live MTA arrivals...")
                        Spacer()
                    }
                    .padding(.vertical, 24)
                } else if filteredArrivals.isEmpty {
                    Text("No upcoming trains in the next 60 minutes.")
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 12)
                } else {
                    ForEach(filteredArrivals) { arrival in
                        ArrivalBoardRow(arrival: arrival, station: station)
                    }
                }
            } header: {
                HStack {
                    Text("Upcoming Trains")
                    Spacer()
                    if let fetched = response?.fetchedDate {
                        Text("Updated \(fetched.formatted(date: .omitted, time: .shortened))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle(station.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    Task { await loadArrivals(bypassCache: true) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }

                Button {
                    AppGroupStore.shared.toggleFavorite(station.id)
                    isFavorite = AppGroupStore.shared.isFavorite(station.id)
                    onFavoritesChanged()
                } label: {
                    Image(systemName: isFavorite ? "star.fill" : "star")
                        .foregroundStyle(isFavorite ? .yellow : .primary)
                }
            }
        }
        .refreshable {
            await loadArrivals(bypassCache: true)
        }
        .task(id: station.id) {
            isFavorite = AppGroupStore.shared.isFavorite(station.id)
            response = AppGroupStore.shared.cachedSnapshot(for: station.id)
            await loadArrivals(bypassCache: false)
        }
    }

    private func loadArrivals(bypassCache: Bool) async {
        isLoading = true
        defer { isLoading = false }
        do {
            let fresh = try await ArrivalsAPIClient.shared.fetchArrivals(
                stationId: station.id,
                direction: .both,
                bypassCache: bypassCache
            )
            response = fresh
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct ArrivalBoardRow: View {
    let arrival: Arrival
    let station: Station

    var body: some View {
        HStack(spacing: 12) {
            SubwayBulletView(route: arrival.route, isExpress: arrival.isExpress, size: 30)

            VStack(alignment: .leading, spacing: 2) {
                Text(arrival.destination ?? station.label(for: arrival.direction))
                    .font(MTAFont.bold(15))
                    .tracking(-0.2)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    Text("\(arrival.direction.arrow) \(station.label(for: arrival.direction))")
                        .font(MTAFont.medium(12))
                        .foregroundStyle(.secondary)
                    if let track = arrival.track {
                        Text("· Track \(track)")
                            .font(MTAFont.medium(12))
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Spacer()

            let mins = arrival.minutesUntil(from: Date())
            Text(mins <= 0 ? "Due" : "\(mins) min")
                .font(MTAFont.bold(16))
                .monospacedDigit()
                .foregroundStyle(mins <= 2 ? MTASignPalette.approachingGreen : .primary)
        }
        .padding(.vertical, 2)
    }
}
