import SwiftUI

@main
struct MTAVisualiserApp: App {
    @State private var deepLinkedStation: Station?

    var body: some Scene {
        WindowGroup {
            ContentView(deepLinkedStation: $deepLinkedStation)
                .preferredColorScheme(.dark)
                .onOpenURL { url in
                    handleDeepLink(url)
                }
        }
    }

    private func handleDeepLink(_ url: URL) {
        guard url.scheme == "mta-visualiser" else { return }
        // mta-visualiser://station/mta-602
        if url.host == "station",
           let stationId = url.pathComponents.dropFirst().first,
           let station = StationCatalog.shared.station(id: stationId) {
            deepLinkedStation = station
        }
    }
}
