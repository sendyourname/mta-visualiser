import SwiftUI

struct StationSearchView: View {
    let onFavoritesChanged: () -> Void

    @State private var query = ""
    @State private var selectedRoute: String?

    private var filteredStations: [Station] {
        StationCatalog.shared.search(query: query, routeFilter: selectedRoute)
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Button {
                        selectedRoute = nil
                    } label: {
                        Text("All")
                            .font(.caption.bold())
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(selectedRoute == nil ? Color.white : Color.white.opacity(0.14))
                            .foregroundStyle(selectedRoute == nil ? Color.black : Color.white)
                            .clipShape(Capsule())
                    }

                    ForEach(SubwayLineStyle.allLines, id: \.self) { route in
                        Button {
                            selectedRoute = (selectedRoute == route) ? nil : route
                        } label: {
                            SubwayBulletView(
                                route: route,
                                size: 26,
                                isSelected: selectedRoute == route
                            )
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
            }
            .background(Color(.secondarySystemBackground))

            List(filteredStations) { station in
                NavigationLink {
                    StationDetailView(station: station, onFavoritesChanged: onFavoritesChanged)
                } label: {
                    StationRowView(station: station)
                }
            }
            .listStyle(.plain)
        }
        .navigationTitle("NYC Subway (\(filteredStations.count))")
        .searchable(text: $query, prompt: "Station, borough, or line (e.g. Union Sq)")
    }
}
