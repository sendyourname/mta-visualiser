import SwiftUI
import WidgetKit

struct SettingsView: View {
    @State private var dataSourceMode: DataSourceMode = AppGroupStore.shared.dataSourceMode
    @State private var apiBaseURL: String = AppGroupStore.shared.apiBaseURLString
    @State private var testStatus: String?
    @State private var isTesting = false

    var body: some View {
        Form {
            Section {
                Picker("Data Source", selection: $dataSourceMode) {
                    Text("Direct MTA (Default)").tag(DataSourceMode.directMTA)
                    Text("Custom Proxy API").tag(DataSourceMode.customProxy)
                }
                .pickerStyle(.segmented)
                .onChange(of: dataSourceMode) { _, newValue in
                    AppGroupStore.shared.dataSourceMode = newValue
                    WidgetCenter.shared.reloadAllTimelines()
                    testStatus = "Switched to \(newValue.displayName). Widgets reloaded."
                }

                if dataSourceMode == .customProxy {
                    TextField("https://mta-visualiser-api.your-subdomain.workers.dev", text: $apiBaseURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                }

                HStack {
                    if dataSourceMode == .customProxy {
                        Button("Save & Reload") {
                            AppGroupStore.shared.apiBaseURLString = apiBaseURL
                            WidgetCenter.shared.reloadAllTimelines()
                            testStatus = "Saved proxy URL and reloaded widgets."
                        }
                        .buttonStyle(.borderedProminent)
                    } else {
                        Button("Reload Widgets") {
                            WidgetCenter.shared.reloadAllTimelines()
                            testStatus = "Reloaded all Home Screen widgets."
                        }
                        .buttonStyle(.borderedProminent)
                    }

                    Spacer()

                    Button {
                        Task { await testConnection() }
                    } label: {
                        if isTesting {
                            ProgressView()
                        } else {
                            Text(dataSourceMode == .directMTA ? "Test Live MTA" : "Test Proxy")
                        }
                    }
                    .buttonStyle(.bordered)
                }

                if let testStatus {
                    Text(testStatus)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Live Feed Source (Hybrid)")
            } footer: {
                if dataSourceMode == .directMTA {
                    Text("Fetches official public MTA GTFS-RT subway feeds directly on-device — $0 hosting and zero server setup.")
                } else {
                    Text("Routes requests through your own stateless proxy (Cloudflare Workers, Vercel, or http://localhost:8787 in Simulator).")
                }
            }

            Section("Home Screen Widget & Live Activity Tips") {
                Label("Open any station and tap Start \"Leave Soon\" Live Activity to track trains on your Lock Screen & Dynamic Island with a walk-time countdown.", systemImage: "dot.radiowaves.left.and.right")
                    .font(.footnote)
                Label("Long-press the widget → Edit Widget to customize Station, Uptown/Downtown/Both, and specific Lines.", systemImage: "slider.horizontal.3")
                    .font(.footnote)
                Label("Tap the timestamp/↻ pill on the widget to refresh arrivals in place without opening the app.", systemImage: "arrow.clockwise")
                    .font(.footnote)
                Label("Tap ‹ / › or line bullets on the widget to switch between ALL lines and individual line pages without opening the app.", systemImage: "rectangle.stack")
                    .font(.footnote)
                Label("Stack multiple widgets in an iOS Smart Stack to swipe vertically between favorite stations.", systemImage: "square.stack.3d.up")
                    .font(.footnote)
            }
        }
        .navigationTitle("Settings")
    }

    private func testConnection() async {
        isTesting = true
        defer { isTesting = false }

        if dataSourceMode == .directMTA {
            do {
                let sample = try await ArrivalsAPIClient.shared.fetchArrivals(
                    stationId: StationCatalog.defaultStationId,
                    direction: .both,
                    modeOverride: .directMTA
                )
                testStatus = "Direct MTA OK: \(sample.arrivals.count) upcoming trains at \(sample.station.name)."
            } catch {
                testStatus = "Direct MTA failed: \(error.localizedDescription)"
            }
            return
        }

        let cleaned = apiBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: "\(cleaned)/health") else {
            testStatus = "Invalid URL format."
            return
        }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                testStatus = "Proxy responded with an error."
                return
            }
            if let text = String(data: data, encoding: .utf8) {
                AppGroupStore.shared.apiBaseURLString = cleaned
                testStatus = "Connected: \(text)"
            }
        } catch {
            testStatus = "Connection failed: \(error.localizedDescription)"
        }
    }
}
