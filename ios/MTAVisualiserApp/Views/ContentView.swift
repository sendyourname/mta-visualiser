import SwiftUI
import WidgetKit

struct ContentView: View {
    @Binding var deepLinkedStation: Station?

    @State private var selectedTab = 0
    @State private var favoriteIds: [String] = AppGroupStore.shared.favoriteStationIds
    @State private var navigationPath = NavigationPath()

    private var favoriteStations: [Station] {
        favoriteIds.compactMap { StationCatalog.shared.station(id: $0) }
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            NavigationStack(path: $navigationPath) {
                favoritesList
                    .navigationTitle("My Stations")
                    .navigationDestination(for: Station.self) { station in
                        StationDetailView(station: station, onFavoritesChanged: refreshFavorites)
                    }
            }
            .tabItem {
                Label("Favorites", systemImage: "star.fill")
            }
            .tag(0)

            NavigationStack {
                StationSearchView(onFavoritesChanged: refreshFavorites)
            }
            .tabItem {
                Label("Stations", systemImage: "tram.fill")
            }
            .tag(1)

            NavigationStack {
                SettingsView()
            }
            .tabItem {
                Label("Settings", systemImage: "gearshape.fill")
            }
            .tag(2)
        }
        .onChange(of: deepLinkedStation) { _, station in
            guard let station else { return }
            selectedTab = 0
            navigationPath = NavigationPath()
            navigationPath.append(station)
            deepLinkedStation = nil
        }
    }

    private var favoritesList: some View {
        List {
            if favoriteStations.isEmpty {
                ContentUnavailableView(
                    "No Favorite Stations",
                    systemImage: "tram.fill",
                    description: Text("Star stations in the Stations tab so they appear first in your Home Screen widget picker.")
                )
            } else {
                Section("Pinned Stations (Widget Suggestions)") {
                    ForEach(favoriteStations) { station in
                        NavigationLink(value: station) {
                            StationRowView(station: station)
                        }
                    }
                    .onDelete(perform: deleteFavorites)
                }
            }
        }
        .onAppear(perform: refreshFavorites)
    }

    private func refreshFavorites() {
        favoriteIds = AppGroupStore.shared.favoriteStationIds
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func deleteFavorites(at offsets: IndexSet) {
        var list = favoriteIds
        list.remove(atOffsets: offsets)
        AppGroupStore.shared.favoriteStationIds = list
        refreshFavorites()
    }
}

struct StationRowView: View {
    let station: Station

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(station.name)
                    .font(.headline)
                    .foregroundStyle(.primary)
                Spacer()
                Text(station.borough)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 4) {
                ForEach(station.routes, id: \.self) { route in
                    SubwayBulletView(route: route, size: 20)
                }
            }
        }
        .padding(.vertical, 2)
    }
}
