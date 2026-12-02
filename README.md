# MTA Visualiser — NYC Subway Home Screen Widget

An iOS 17+ SwiftUI app and interactive **Vignelli Enamel Home Screen `WidgetKit` widget** displaying live NYC MTA subway countdowns.

Works **zero-config out of the box** using a **Hybrid architecture**:
- **Default (`Direct MTA — On-Device`):** Fetches and decodes official public MTA GTFS-RT Protobuf feeds directly in Swift (\$0 hosting, zero server setup, 1 network hop, streaming decoder stays well under WidgetKit's 30 MB memory cap).
- **Optional (`Custom Proxy API`):** Switch to a hosted proxy ([`backend/`](backend/)) in Settings anytime if you want shared edge caching or future Live Activity push notifications.

## Features

- **Live Activities (Lock Screen & Dynamic Island):**
  - Open any station and tap **Start "Leave Soon" Live Activity** (or tap the track button on any specific train row).
  - Set a remembered **walk time** (`Off`, `3m`, `5m`, `7m`, `10m`, `15m`) per station to get a live second-by-second **Leave In** countdown (`🚶 4:32`) alongside the train's arrival countdown and next backup trains.
  - Tap **`↻`** right on the Lock Screen or Dynamic Island to refresh live MTA ETAs in place, or **`✕`** to dismiss.
- **Vignelli Enamel Home Screen Widgets (`Small`, `Medium`, `Large`):**
  - Pure `#000000` enamel plate, iconic 2pt white top rule, native iOS **`Helvetica Neue`**, official MTA trunk colors, and 45° rotated express diamonds (`<6>`, `<7>`, `<F>`).
  - **Customize per widget** (long-press → *Edit Widget*):
    - **Station:** Search across all 445 NYC MTA subway complexes (favorites appear first).
    - **Direction:** Uptown / Northbound, Downtown / Southbound, or Both.
    - **Lines:** Leave empty for all lines at the station, or pick specific lines.
    - **Multi-Line View:** Start on *All Selected Lines Together* or *One Line Per Page*.
  - **In-Place Interactive Controls (never open the app):**
    - Tap **`5:56 ↻`** to fetch live MTA arrivals right on the Home Screen.
    - Tap **`‹` / `›`** or **line bullets (`ALL`, `4`, `5`, `6`, `L`...)** to switch between combined multi-line view and individual line pages.
    - Tap the **direction pill (`↑` / `↓` / `⇅`)** to switch directions in place.
    - Tap the station title or arrival list to deep-link into the companion app's live board.
  - **Smooth countdowns without burning refresh budget:** Fetches 60 minutes of arrivals per reload and schedules 30 minute-stepped `TimelineEntry` snapshots (`Due`, `1 min`, `2 min`...) so departed trains drop off automatically.

---

## Project Structure

```text
mta_visualiser/
├── scripts/
│   └── build-stations.mjs        # Fetches official MTA station catalog (445 complexes)
├── ios/                          # Native SwiftUI + WidgetKit app (iOS 17+)
│   ├── project.yml               # XcodeGen project definition
│   ├── Shared/
│   │   ├── Models/               # Station, Arrival, MTAFont (Helvetica Neue), MTA colors
│   │   ├── Services/
│   │   │   ├── GtfsProtobufDecoder.swift  # Zero-dep streaming Swift GTFS-RT decoder
│   │   │   ├── ArrivalsAPIClient.swift    # Hybrid client (Direct MTA default + optional Proxy)
│   │   │   ├── StationCatalog.swift       # 445-station lookup & terminal resolver
│   │   │   └── AppGroupStore.swift        # App Group shared state & snapshot cache
│   │   ├── Views/                # SubwayBulletView (circles & express diamonds)
│   │   └── Resources/stations.json
│   ├── MTAVisualiserApp/         # Companion app (Favorites, Search, Live Board, Settings)
│   └── MTAWidgetExtension/       # Interactive Vignelli Home Screen widget + AppIntents
└── backend/                      # Optional stateless TypeScript GTFS-RT proxy API
    ├── src/                      # Cloudflare Workers / Node / Web Fetch API handler
    └── test/                     # Unit tests & live MTA feed smoke test
```

---

## 1. Build & Run on iPhone / Simulator (Zero Backend Required!)

1. On your Mac, install [XcodeGen](https://github.com/yonaskolb/XcodeGen) if needed:
   ```bash
   brew install xcodegen
   ```
2. Generate the Xcode project and open it:
   ```bash
   cd ios
   xcodegen generate
   open MTAVisualiser.xcodeproj
   ```
3. Configure signing & App Group in Xcode on **both** targets (`MTAVisualiserApp` and `MTAWidgetExtension`):
   - Under **Signing & Capabilities**, select your **Team**.
   - Change the bundle ID prefix (`com.mtavisualiser.*`) to something unique to your Apple ID (e.g. `com.yourname.mtavisualiser.app` and `com.yourname.mtavisualiser.app.widget`).
   - Update the App Group ID (`group.com.mtavisualiser.shared`) if you change it in:
     - `ios/MTAVisualiserApp/MTAVisualiserApp.entitlements`
     - `ios/MTAWidgetExtension/MTAWidgetExtension.entitlements`
     - `AppGroupStore.appGroupIdentifier` in `ios/Shared/Services/AppGroupStore.swift`
4. Hit **Run (`⌘R`)** on your iPhone or Simulator:
   - Live MTA arrivals work immediately via **Direct MTA (On-Device)** — no server required!
   - Star your local station(s) in the **Stations** tab.
5. Add the Home Screen widget:
   - Long-press your iPhone Home Screen → **`+`** → search **MTA Subway** → pick **Small**, **Medium**, or **Large**.
   - Long-press the widget → **Edit Widget** to choose **Station**, **Direction**, **Lines**, and **Multi-Line View**.
   - *(Tip)* Stack multiple widgets into an **iOS Smart Stack** to swipe vertically between stations.

### Sharing via Unlisted App Store Link (or TestFlight)
- With a paid Apple Developer Program account (\$99/yr), archive & upload from Xcode → App Store Connect.
- Share privately via **TestFlight** (up to 100 internal testers with no review, 90-day build expiry) or request an **Unlisted App** link in App Store Connect (permanent, link-only install, hidden from App Store search).

---

## 2. Optional Backend Proxy (`backend/`)

Only needed if you later switch Settings to **Custom Proxy API** (for shared edge caching or future Live Activity pushes):

```bash
cd backend
npm test                         # Run unit tests (Node 22+)
node test/smoke-live.ts mta-602  # Live MTA feed check
npm run dev:node                 # Local server on http://localhost:8787
```

## Refreshing Static Station Metadata

To refresh `stations.json` from NY Open Data (`39hk-dx4f`):

```bash
node scripts/build-stations.mjs
```
