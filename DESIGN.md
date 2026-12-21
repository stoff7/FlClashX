---
name: FlClashX TG/Apple Native
version: 1.0.0
platforms:
  - macos
  - windows
  - android
  - android-tv
colors:
  light:
    canvas: "#F2F2F7"
    surface: "#FFFFFF"
    surfaceSubtle: "#F7F7FA"
    surfaceElevated: "#FFFFFF"
    border: "#D1D1D6"
    borderSubtle: "#E5E5EA"
    primary: "#007AFF"
    onPrimary: "#FFFFFF"
    textPrimary: "#1C1C1E"
    textSecondary: "#636366"
    green: "#34C759"
    amber: "#FF9500"
    red: "#FF3B30"
  dark:
    canvas: "#0E0F12"
    surface: "#17191E"
    surfaceSubtle: "#1E2128"
    surfaceElevated: "#23262F"
    border: "#2C303A"
    borderSubtle: "#232730"
    primary: "#2AABEE"
    onPrimary: "#FFFFFF"
    textPrimary: "#F5F5F7"
    textSecondary: "#98989F"
    green: "#30D158"
    amber: "#FF9F0A"
    red: "#FF453A"
typography:
  monoFamily: "JetBrainsMono"
  displayWeight: 700
  headingWeight: 600
  bodyWeight: 400
  metricSize: 15
  captionSize: 11
spacing:
  xs: 4
  sm: 8
  md: 12
  lg: 16
  xl: 20
radii:
  control: 12
  button: 14
  card: 16
  sheet: 20
  pill: 999
motion:
  fastMs: 150
  standardMs: 180
  slowMs: 240
  curve: "easeOutCubic"
---

## 1. Colors

FlClashX follows a calm **Telegram / Apple Native** palette with clear separation between canvas, surface, and hairline borders:

- **Light Mode:** Soft cool-gray canvas (`#F2F2F7`) with crisp white cards (`#FFFFFF`) and subtle `1px` borders. Primary accent defaults to Apple Blue (`#007AFF`), respecting user-selected `themeProps.primaryColor` when customized.
- **Dark Mode:** Deep graphite canvas (`#0E0F12`) with layered cards (`#17191E`) and muted borders (`#2C303A`). Primary accent defaults to Telegram Blue (`#2AABEE`). Pure OLED black (`#000000`) stays supported via `pureBlack`.
- **Semantic Status Colors:**
  - Healthy / Connected / Download / Ping `< 120 ms`: `green` (`#34C759` light / `#30D158` dark)
  - Warning / Upload / Ping `120–250 ms`: `amber` (`#FF9500` light / `#FF9F0A` dark)
  - Error / Timeout / Ping `> 250 ms`: `red` (`#FF3B30` light / `#FF453A` dark)

## 2. Typography

- **UI Text:** System native sans-serif (`SF Pro` on macOS, `Segoe UI` on Windows, `Roboto` on Android) with crisp hierarchy: section titles at `w600`, body copy at `w400`, captions in `textSecondary`.
- **Numeric & Technical Data:** Use `JetBrainsMono` (`FontFamily.jetBrainsMono.value`) for speeds (`↓ / ↑`), ping latency (`ms`), IP addresses, byte counters, memory usage, ports, and Clash rule strings so values align cleanly without layout jitter.

## 3. Layout, Spacing & Elevation

- **Base Grid:** `4px` increments (`4 / 8 / 12 / 16 / 20`).
- **Elevation Philosophy:** Flat layered surfaces with `elevation: 0` and subtle `1px` borders instead of heavy drop shadows.
- **Dashboard Rhythm:** Cards stack cleanly with `12px` vertical spacing inside a scrollable viewport so desktop popovers (macOS `500×800`), Windows windows, phones, and Android TV screens never overflow.
- **Telemetry Visibility:** All telemetry widgets (Live Speed chart, Ping history bars, Session stats, Top hosts) are enabled by default and individually toggleable via the dashboard customization sheet (persisted in `SharedPreferences`).

## 4. Shapes & Borders

- **Cards:** `16px` border radius, `1px` hairline border (`outlineVariant` at ~`0.55` opacity).
- **Inputs / Chips:** `12px` radius, filled subtle surface.
- **Primary Buttons:** `14px` radius.
- **Dialogs & Sheets:** `20px` radius.
- **Status Pills & Latency Badges:** Full capsule (`999px`).

## 5. Components

- **`CommonCard`:** Universal surface container supporting `normal`, `hovered`, `selected` (`1.5px` primary border + subtle tinted background), and `focused` (`2px` primary focus ring for keyboard & TV D-pad).
- **Live Speed Area Chart (`LiveSpeedChartCard`):** Dual-series smooth cubic-bezier `CustomPainter` showing Download (`green`) and Upload (`primary`/`amber`) throughput with subtle horizontal gridlines and peak label.
- **Ping History Card (`PingHistoryCard`):** Rolling vertical rounded bars (up to 16 samples per active node) colored by latency threshold, plus capsule `ms` indicator and tap-to-retest.
- **Session Telemetry Card (`SessionTelemetryCard`):** 3-column summary (Session Traffic, Core Memory, Active Connections) plus top 3 hosts/processes with proportional horizontal bars.
- **Proxy Cards (`ProxyCard`):** Crisp capsule latency pill (colored status dot + `JetBrainsMono` `ms` value) preserving fixed height calculations for grid layouts.

## 6. Motion & Animation

Inspired by Emil Kowalski's UI polish principles:

- **Snappy & Predictable:** Keep transitions between `150–220ms` using `Curves.easeOutCubic`.
- **No Sluggish Bounce:** Avoid rubbery or oversized springs on utility controls (switches, tabs, latency badges, card focus).
- **Purposeful Repaints:** Charts update smoothly on incoming telemetry ticks without triggering full-page rebuilds.

## 7. Accessibility & Android TV D-pad Focus

- Maintain strong contrast between primary text and card surfaces (`>= 4.5:1` for body text).
- Every interactive card, chip, toggle, and button must expose a **clearly visible focus state** (`2px` primary border ring) so navigation with an Android TV D-pad remote or desktop keyboard is always obvious.
- Keep touch/click targets comfortable (`>= 40–44px` height for primary rows and action chips).

## 8. Do's and Don'ts

- **Do:** Keep one clear visual hierarchy per screen; use hairline borders and whitespace to separate sections.
- **Do:** Render speeds, IPs, ports, and latency in `JetBrainsMono`.
- **Do:** Keep custom telemetry widgets lightweight (`CustomPainter`, zero heavy chart packages).
- **Don't:** Add neon glows, noisy multi-stop gradients, or decorative empty cards ("AI slop").
- **Don't:** Mix incompatible corner radii inside the same card or stack nested heavy borders.
- **Don't:** Break fixed height calculations in `ProxiesListView` or hide focus indicators on Android TV.
