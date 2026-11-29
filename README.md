<div align="center">
  <img src="logo.svg" alt="Swift Ride Logo" width="110" height="110" />
  <h1>Swift Ride</h1>
  <p><strong>A dark-mode, glove-friendly motorcycle ride tracker built with Flutter.</strong></p>
  <p>Real-time GPS telemetry, customizable speed-colored route heatmaps, geo-tagged ride photos, GPX/JSON export, and integrated petrol &amp; mileage logging.</p>

  <p>
    <img src="https://img.shields.io/badge/Flutter-3.x-02569B?logo=flutter&logoColor=white" alt="Flutter" />
    <img src="https://img.shields.io/badge/Dart-%3E%3D3.3.0-0175C2?logo=dart&logoColor=white" alt="Dart >= 3.3.0" />
    <img src="https://img.shields.io/badge/Map-OpenStreetMap-7EBC6F?logo=openstreetmap&logoColor=white" alt="OpenStreetMap" />
    <img src="https://img.shields.io/badge/Platform-Android-3DDC84?logo=android&logoColor=white" alt="Android" />
    <a href="https://github.com/omkarpradhan12/ride_tracker_1/releases">
      <img src="https://img.shields.io/github/v/release/omkarpradhan12/ride_tracker_1?color=orange&label=Release" alt="Latest Release" />
    </a>
  </p>
</div>

---

## 📱 Screenshots

<table align="center">
  <tr>
    <td align="center" width="33%">
      <img src="docs/screenshots/live_tracking.png" alt="Live Tracking & Speed Heatmap" width="240" /><br />
      <strong>Live GPS &amp; Speed Heatmap</strong><br />
      <sub>Real-time distance, timer, top speed, speed legend, and glove-friendly controls.</sub>
    </td>
    <td align="center" width="33%">
      <img src="docs/screenshots/ride_logs.png" alt="Ride Logs" width="240" /><br />
      <strong>Ride Logs &amp; Archives</strong><br />
      <sub>Chronological ride history with custom names, photo counts, and archive tools.</sub>
    </td>
    <td align="center" width="33%">
      <img src="docs/screenshots/ride_details.png" alt="Ride Details & Geo-Tagged Photos" width="240" /><br />
      <strong>Ride Details &amp; Photos</strong><br />
      <sub>Auto-fitted heatmap route, start/end pins, and geo-tagged photo markers.</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="50%">
      <img src="docs/screenshots/petrol_logs.png" alt="Petrol Logs & Mileage" width="240" /><br />
      <strong>Petrol &amp; Mileage Tracker</strong><br />
      <sub>Tracks KM/L, ₹/L, KM/₹, Cost/100KM, and distance since your last fill-up.</sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/screenshots/speed_settings.png" alt="Speed Color Settings & Backup" width="240" /><br />
      <strong>Speed Thresholds &amp; Backup</strong><br />
      <sub>Custom speed-range color picker plus JSON ride backup &amp; restore.</sub>
    </td>
  </tr>
</table>

> **Note:** On device, map views load live street tiles from OpenStreetMap (`tile.openstreetmap.org`). The preview screenshots above use offline vector map tiles for deterministic rendering.

---

## ✨ Key Features

### 🛰️ Live Tracking & Speed Heatmap
- **High-Visibility Dashboard**: Tracks real-time **Distance (KM)**, **Elapsed Time**, and **Top Speed (KM/H)** on an AMOLED-friendly dark UI.
- **Dynamic Speed Heatmap**: Draws your OpenStreetMap polyline segment-by-segment in colors mapped to your speed, with high-speed (> 75 km/h) black border highlights and a live legend.
- **GPS Jitter Filtering**: Discards low-accuracy fixes (`accuracy > 25 m`) and micro-jitter (`distanceDelta <= 2 m`) for cleaner routes.
- **Glove-Friendly Controls**: Large **Start**, **Pause / Resume**, **Camera**, and **Finish** buttons.

### 📸 Geo-Tagged Ride Photos
- Capture photos mid-ride directly from the live dashboard.
- Photos are pinned to their exact GPS coordinates on both the live map and the post-ride detail map, with a horizontal thumbnail strip and full-screen viewer.

### 📂 Ride Logs, Archiving & Export
- **Organize Rides**: Rename rides or group multiple rides into named **Archives**.
- **Export & Share**: Export any ride as a standard **GPX** track (`application/gpx+xml`) or raw **JSON** via the system share sheet.

### ⛽ Petrol & Mileage Logs
- **Fill-Up Logging**: Log liters, total cost (₹), and date (with backdating support) in the **Petrol** tab.
- **Automatic Mileage Calculation**: Cross-references logged rides between consecutive fill-ups to compute **KM/L**, **KM/Rupee**, **Cost/L**, **Cost/100KM**, and live **KM since last fill**.

### 🔔 Background Tracking & Quick Actions
- **Foreground Service & Persistent Notification**: Keeps GPS active when the screen is off or backgrounded, with interactive **Pause / Resume** and **Stop** notification actions.
- **App Icon Shortcuts**: Long-press the launcher icon for quick **Start Ride** and **Stop Ride** shortcuts (`quick_actions`).

### 🎨 Customization & Local Backup
- **Speed Color Settings**: Add, edit, reorder, or delete speed brackets and assign custom colors via an interactive color picker (`flutter_colorpicker`).
- **Local Backup & Restore**: Export all rides to `/storage/emulated/0/Download` as timestamped JSON backups and restore them later.

---

## 🧱 Tech Stack & Project Structure

| Layer | Technology / Package |
| --- | --- |
| **Framework** | Flutter (`Dart >= 3.3.0`) |
| **Maps & Coordinates** | `flutter_map`, `latlong2` (OpenStreetMap tiles) |
| **Location & Permissions** | `geolocator`, `permission_handler` |
| **Background & Shortcuts** | `flutter_local_notifications`, `quick_actions` |
| **Media & Sharing** | `image_picker`, `share_plus` |
| **Persistence & Formatting** | `path_provider` (local JSON), `shared_preferences`, `intl` |
| **UI Utilities** | `flutter_colorpicker` |

```text
ride_tracker_1/
├── .github/workflows/
│   └── post_merge.yaml          # Automated APK build & GitHub Release on PR merge
├── lib/
│   ├── main.dart                # Navigation, GPSDashboard, HistoryPage, RideDetailsPage, SettingsPage
│   ├── models/
│   │   ├── fuel_fill.dart       # FuelFill model & efficiency getters
│   │   ├── ride_session.dart    # RideSession model
│   │   └── speed_settings.dart  # SpeedRange threshold + color model
│   ├── pages/
│   │   ├── fuel_page.dart       # Petrol logs & summary screen
│   │   └── fuel_dashboard.dart  # Collapsible fuel analytics & CustomPaint trend charts
│   └── services/
│       ├── fuel_service.dart    # Fuel persistence & mileage calculation across rides
│       ├── ride_service.dart    # Ride JSON backup/restore service
│       └── settings_service.dart# Speed range persistence via SharedPreferences
├── test/
│   ├── widget_test.dart         # App startup smoke test
│   └── location_mock_test.dart  # Mocked GPS tracking test
├── integration_test/
│   └── app_test.dart            # End-to-end UI tracking integration test
├── docs/screenshots/            # App screenshots used in this README
├── FEATURES.md                  # Feature walkthrough & Mermaid architecture diagrams
├── CI_CD_GUIDE.md               # GitHub Actions release pipeline guide
└── FUEL_MODULE_ANALYSIS.md      # Fuel & analytics module design notes
```

---

## 🛠️ Getting Started

### Prerequisites
- [Flutter SDK](https://docs.flutter.dev/get-started/install) (Dart `>=3.3.0 <4.0.0`)
- Android Studio / Android SDK (or a physical Android device with USB debugging enabled)

### Setup & Run
1. **Clone the repository**:
   ```bash
   git clone https://github.com/omkarpradhan12/ride_tracker_1.git
   cd ride_tracker_1
   ```
2. **Install dependencies**:
   ```bash
   flutter pub get
   ```
3. **Run the app** (connect an Android device or start an emulator):
   ```bash
   flutter run
   ```
4. **Run static analysis & tests**:
   ```bash
   flutter analyze
   flutter test
   ```
5. **Build a release APK**:
   ```bash
   flutter build apk --release
   ```

---

## 📚 Documentation & CI/CD

- **[Feature Guide (`FEATURES.md`)](FEATURES.md)** — Detailed walkthrough of tracking lifecycle, data models, and notifications.
- **[CI/CD & Release Guide (`CI_CD_GUIDE.md`)](CI_CD_GUIDE.md)** — How [`post_merge.yaml`](.github/workflows/post_merge.yaml) builds `swift_ride_<version>.apk` on merge to `main` using `tr#x.y.z` PR body tags or auto-incremented patch versions.
- **[Fuel Module Analysis (`FUEL_MODULE_ANALYSIS.md`)](FUEL_MODULE_ANALYSIS.md)** — Data flow, efficiency formulas, and schema details for petrol tracking.

---

## 📝 Patch Notes

- **v1.2.0** — Improved map rendering stability, refined export and archiving workflows, and fixed background GPS permission handling.
- **v1.1.0** — Added ride archiving, customizable speed thresholds, and interactive Android notification controls.
- **v1.0.0** — Launched real-time ride tracking, speed heatmap visualization, photo geo-tagging, and GPX/JSON export support.
