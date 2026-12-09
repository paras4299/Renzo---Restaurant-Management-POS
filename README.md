# Renzo POS

A restaurant point-of-sale app built with Flutter — Windows desktop + Android
(Captain App). Handles tables, KOT, billing, hold orders, live view, reports,
and thermal-printer output.

## Stack

- **Flutter 3.11.5+** / Dart
- **State**: `provider` package
- **Storage**: `sqflite_common_ffi` (SQLite, WAL mode, 5s busy timeout)
- **HTTP server**: `shelf` for Captain App pairing on LAN
- **Print**: ESC/POS raster image via TCP (port 9100) or Windows raw print
- **Translation**: MyMemory free API (Gujarati + Hindi, cached in DB)

## Run

```bash
# install deps
flutter pub get

# run on Windows desktop
flutter run -d windows

# build release Windows EXE
flutter build windows --release
# output: build/windows/x64/runner/Release/renzo_pos.exe

# build Android APK
flutter build apk --release
# output: build/app/outputs/flutter-apk/app-release.apk
```

## Project layout

```
lib/
├── main.dart                 # entry point + global error handling
├── app.dart                  # MaterialApp + ErrorBoundary
├── components/               # 15 reusable widgets
├── data/database_helper.dart # SQLite + migrations v1..v20
├── models/                   # MenuItem, OrderItem, TableItem
├── providers/                # MenuProvider, OrderProvider, TableProvider
├── screens/                  # Home, Billing, History, Settings, ...
│   └── captain/              # Captain App (Android target)
├── server/pos_server.dart    # Captain App HTTP server (LAN)
├── theme/                    # design_system.dart (tokens) + app_theme.dart (compat)
├── utils/                    # print_service, receipt_renderer, translation_service, error_reporter
└── widgets/                  # sidebar, top_navbar, menu_item_card, table_card, ...
```

## Features

- Tables, KOT, billing, hold orders, settlements, KOT reprint
- Captain App (Android) — take orders from phone, fractional qty, auto-sync
- Auto-KOT on running-table append (reprint to kitchen, reset kot_time)
- Average order time tracking (today / week / all-time)
- Gujarati + Hindi menu item names (auto-translated, cached)
- 3-mode KOT/Bill print language (EN / GU / EN+GU)
- 19 print font options (Cascadia Mono default + 18 others)
- Crash protection: `runZonedGuarded` + `FlutterError.onError` +
  `PlatformDispatcher.onError` + in-memory DB fallback
- Per-button busy state (only the active spinner shows)

## Build notes

- Print language default: English. Switch from Settings → Printers.
- Translation settings live in Settings → Menu (not Printers).
- Print Font changes apply on the next KOT/Bill, no restart.
- `print_font` setting persists to DB (`server_ip_override` and `print_font`
  added in migration v20).
