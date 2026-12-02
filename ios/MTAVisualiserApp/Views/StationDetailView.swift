import ActivityKit
import SwiftUI

struct StationDetailView: View {
    @Environment(\.scenePhase) private var scenePhase
    let station: Station
    let onFavoritesChanged: () -> Void

    @State private var direction: DirectionFilter = .both
    @State private var selectedLines: Set<String> = []
    @State private var response: StationArrivalsResponse?
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var isFavorite = false

    @State private var walkMinutes: Int = 5
    @State private var activeActivityId: String?
    @State private var activePinnedTripId: String?
    @State private var liveActivityStatus: String?
    @State private var isUpdatingLiveActivity = false

    private let walkPresets = [0, 3, 5, 7, 10, 15]
    private let pollIntervalSeconds: UInt64 = 15

    private func filteredArrivals(at now: Date) -> [Arrival] {
        guard let response else { return [] }
        return response.arrivals.filter { arrival in
            arrival.arrivalTime >= now.timeIntervalSince1970 - 30
                && direction.matches(arrival.direction)
                && (selectedLines.isEmpty || selectedLines.contains(arrival.route))
        }
    }

    private var filteredArrivals: [Arrival] {
        filteredArrivals(at: Date())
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

            // Live Activity ("Leave Soon") Controls
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label("Walk to station", systemImage: "figure.walk")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(walkMinutes == 0 ? "Arrival only" : "\(walkMinutes) min walk")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(walkMinutes == 0 ? .secondary : MTASignPalette.approachingGreen)
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(walkPresets, id: \.self) { mins in
                                let selected = walkMinutes == mins
                                Button {
                                    walkMinutes = mins
                                    AppGroupStore.shared.setWalkMinutes(mins, for: station.id)
                                } label: {
                                    Text(mins == 0 ? "Off" : "\(mins)m")
                                        .font(.caption.bold())
                                        .monospacedDigit()
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 6)
                                        .background(selected ? Color.white : Color.white.opacity(0.12))
                                        .foregroundStyle(selected ? Color.black : Color.white)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    if let activeActivityId {
                        HStack(spacing: 8) {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(MTASignPalette.approachingGreen)
                                    .frame(width: 8, height: 8)
                                Text("Live on Lock Screen")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white)
                            }

                            Spacer()

                            Button {
                                Task { await refreshLiveActivity(id: activeActivityId) }
                            } label: {
                                Image(systemName: "arrow.clockwise")
                                    .font(.caption.bold())
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(Color.white.opacity(0.14))
                                    .foregroundStyle(.white)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .disabled(isUpdatingLiveActivity)

                            Button {
                                Task { await stopLiveActivity(id: activeActivityId) }
                            } label: {
                                Text("Stop")
                                    .font(.caption.bold())
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(Color.red.opacity(0.24))
                                    .foregroundStyle(.red)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .disabled(isUpdatingLiveActivity)
                        }
                        .padding(.top, 2)
                    } else {
                        Button {
                            Task { await startLiveActivity(pinnedTripId: nil) }
                        } label: {
                            HStack {
                                if isUpdatingLiveActivity {
                                    ProgressView()
                                        .tint(.black)
                                } else {
                                    Image(systemName: "dot.radiowaves.left.and.right")
                                }
                                Text(walkMinutes > 0
                                    ? "Start \"Leave Soon\" Live Activity"
                                    : "Track Next Trains in Live Activity")
                                    .font(.subheadline.bold())
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Color.white)
                            .foregroundStyle(.black)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .disabled(isUpdatingLiveActivity || filteredArrivals.isEmpty)
                        .opacity(filteredArrivals.isEmpty ? 0.45 : 1.0)
                    }

                    if let liveActivityStatus {
                        Text(liveActivityStatus)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 2)
            } header: {
                Text("Live Activity (Lock Screen & Dynamic Island)")
            } footer: {
                Text("Shows a live countdown on your Lock Screen and Dynamic Island. Tap any train below to pin that specific train, or tap ↻ on the Lock Screen to refresh ETAs in place.")
            }

            if let errorMessage {
                Section {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .font(.footnote)
                }
            }

            Section {
                TimelineView(.periodic(from: .now, by: 1)) { timeline in
                    let arrivals = filteredArrivals(at: timeline.date)
                    if isLoading && response == nil {
                        HStack {
                            Spacer()
                            ProgressView("Fetching live MTA arrivals...")
                            Spacer()
                        }
                        .padding(.vertical, 24)
                    } else if arrivals.isEmpty {
                        Text("No upcoming trains in the next 60 minutes.")
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 12)
                    } else {
                        ForEach(arrivals) { arrival in
                            ArrivalBoardRow(
                                arrival: arrival,
                                station: station,
                                now: timeline.date,
                                isTracked: activePinnedTripId == arrival.tripId,
                                onTrackTrain: {
                                    Task { await startLiveActivity(pinnedTripId: arrival.tripId) }
                                }
                            )
                        }
                    }
                }
            } header: {
                HStack(spacing: 6) {
                    Text("Upcoming Trains")
                    Circle()
                        .fill(MTASignPalette.approachingGreen)
                        .frame(width: 6, height: 6)
                    Text("15s")
                        .font(.caption2.bold())
                        .foregroundStyle(MTASignPalette.approachingGreen)
                    Spacer()
                    if isLoading {
                        ProgressView()
                            .controlSize(.mini)
                    } else if let fetched = response?.fetchedDate {
                        Text(fetched.formatted(date: .omitted, time: .standard))
                            .font(.caption2)
                            .monospacedDigit()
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
        .task(id: "\(station.id)-\(scenePhase == .active)") {
            isFavorite = AppGroupStore.shared.isFavorite(station.id)
            walkMinutes = AppGroupStore.shared.walkMinutes(for: station.id)
            syncActiveLiveActivityState()
            if response == nil {
                response = AppGroupStore.shared.cachedSnapshot(for: station.id)
            }
            guard scenePhase == .active else { return }

            // Poll MTA GTFS-RT every 15s while open in foreground (matches MTA feed publication cadence).
            while !Task.isCancelled {
                await loadArrivals(bypassCache: true)
                do {
                    try await Task.sleep(nanoseconds: pollIntervalSeconds * 1_000_000_000)
                } catch {
                    break
                }
            }
        }
    }

    private func syncActiveLiveActivityState() {
        let active = LiveActivityManager.shared.activeActivities(for: station.id).first
        activeActivityId = active?.id
        activePinnedTripId = active?.attributes.pinnedTripId
    }

    private func startLiveActivity(pinnedTripId: String?) async {
        isUpdatingLiveActivity = true
        defer { isUpdatingLiveActivity = false }
        do {
            let activity = try await LiveActivityManager.shared.startTracking(
                station: station,
                direction: direction,
                lines: Array(selectedLines),
                walkMinutes: walkMinutes,
                pinnedTripId: pinnedTripId,
                prefetchedResponse: response
            )
            activeActivityId = activity.id
            activePinnedTripId = pinnedTripId
            if pinnedTripId != nil {
                liveActivityStatus = "Tracking selected train on your Lock Screen & Dynamic Island."
            } else if walkMinutes > 0 {
                liveActivityStatus = "Live Activity started with \(walkMinutes)m walk-time countdown."
            } else {
                liveActivityStatus = "Live Activity started on your Lock Screen & Dynamic Island."
            }
        } catch {
            liveActivityStatus = error.localizedDescription
        }
    }

    private func refreshLiveActivity(id: String) async {
        isUpdatingLiveActivity = true
        defer { isUpdatingLiveActivity = false }
        await LiveActivityManager.shared.refresh(activityId: id)
        syncActiveLiveActivityState()
        liveActivityStatus = "Refreshed Live Activity with live MTA data."
    }

    private func stopLiveActivity(id: String) async {
        isUpdatingLiveActivity = true
        defer { isUpdatingLiveActivity = false }
        await LiveActivityManager.shared.end(activityId: id)
        activeActivityId = nil
        activePinnedTripId = nil
        liveActivityStatus = "Live Activity ended."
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
            await LiveActivityManager.shared.syncActiveActivities(for: station, using: fresh)
            syncActiveLiveActivityState()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct ArrivalBoardRow: View {
    let arrival: Arrival
    let station: Station
    let now: Date
    let isTracked: Bool
    let onTrackTrain: () -> Void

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

            let mins = arrival.minutesUntil(from: now)
            Text(mins <= 0 ? "Due" : "\(mins) min")
                .font(MTAFont.bold(16))
                .monospacedDigit()
                .foregroundStyle(mins <= 2 ? MTASignPalette.approachingGreen : .primary)

            Button(action: onTrackTrain) {
                Image(systemName: isTracked ? "dot.radiowaves.left.and.right" : "platter.filled.top.iphone")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isTracked ? .black : .white)
                    .frame(width: 28, height: 28)
                    .background(isTracked ? MTASignPalette.approachingGreen : Color.white.opacity(0.14))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Track this train in Live Activity")
        }
        .padding(.vertical, 2)
    }
}
