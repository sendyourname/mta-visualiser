import SwiftUI

@main
struct MTAVisualiserApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var deepLinkedStation: Station?

    var body: some Scene {
        WindowGroup {
            ContentView(deepLinkedStation: $deepLinkedStation)
                .preferredColorScheme(.dark)
                .onOpenURL { url in
                    handleDeepLink(url)
                }
                .task(id: scenePhase == .active) {
                    guard scenePhase == .active else { return }
                    while !Task.isCancelled {
                        await LiveActivityManager.shared.refreshStaleActiveActivities(minAgeSeconds: 12)
                        do {
                            try await Task.sleep(nanoseconds: 15 * 1_000_000_000)
                        } catch {
                            break
                        }
                    }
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
