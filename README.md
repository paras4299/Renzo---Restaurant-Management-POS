# 🍽️ Renzo — Restaurant POS & Captain Management System

A complete, production-style **Point-of-Sale and Captain Management System** built with Flutter. Renzo streamlines restaurant operations — from order-taking by captains to billing, reporting, and PDF invoice generation.

![Flutter](https://img.shields.io/badge/Flutter-3.x-02569B?logo=flutter&logoColor=white)
![Dart](https://img.shields.io/badge/Dart-3.11+-0175C2?logo=dart&logoColor=white)
![Platform](https://img.shields.io/badge/Platform-Android%20%7C%20Windows-4CAF50)
![Status](https://img.shields.io/badge/Status-MVP%20Complete-brightgreen)

---

## 📸 Screenshots

| Home / Dashboard | Billing Screen |
|:---:|:---:|
| ![Home](assets/images/renzo_logo.png) | *See `screenshot_home.png` in repo* |

> 📷 Live app screenshot: [`screenshot_home.png`](./screenshot_home.png)

---

## ✨ What it does

- 🧾 **POS / Billing** — Fast checkout flow, item-level check verification, quantity controls
- 👨‍🍳 **Captain Management** — Track captains, assign tables, manage shifts
- 🍽️ **Menu Management** — Categories, items, modifiers, pricing (CSV-importable)
- 📊 **Reports** — Daily sales, captain-wise performance
- 🖨️ **PDF Invoice Generation** — via Syncfusion
- 💾 **Local-first Storage** — SQLite (sqflite) — no server needed
- 🎨 **Custom Theming** — Google Fonts + branded UI

---

## 🛠️ Tech Stack

| Layer | Tech |
|---|---|
| Framework | **Flutter** (Dart 3.11+) |
| State Management | **Provider** |
| Local DB | **SQLite** (`sqflite` + `sqflite_common_ffi`) |
| PDF | **syncfusion_flutter_pdf** |
| File picking | **file_picker** |
| Preferences | **shared_preferences** |
| Server (local) | **shelf** |
| Fonts | **google_fonts** |

---

## 🏗️ Architecture

```
lib/
├── main.dart              # App entry point
├── app.dart               # Root MaterialApp + theme
│
├── data/                  # Repositories & DB layer
├── models/                # Domain models (Order, Captain, MenuItem…)
├── providers/             # State (Provider) — billing, cart, reports
│
├── screens/               # Top-level screens
│   └── billing_screen.dart
│
├── server/                # Local HTTP server (shelf)
├── theme/                 # App-wide theming
├── utils/                 # Helpers, formatters
└── widgets/               # Reusable UI components
```

Pattern: **Provider + Repository + SQLite** — clean separation of UI, state, and persistence.

---

## 🚀 Getting Started

### Prerequisites
- Flutter SDK (Dart `^3.11.5`)
- Android Studio or VS Code
- Android SDK / Windows toolchain

### Run
```bash
flutter pub get
flutter run                # default device
flutter run -d windows     # desktop
```

### Build release
```bash
flutter build apk --release
flutter build windows
```

---

## 📚 What I learned building this

- Designing a **multi-role restaurant workflow** (captain → kitchen → billing)
- **Local-first data architecture** with SQLite + reactive UI via Provider
- Generating **branded PDF invoices** programmatically
- Building a **production-style Flutter app** with theming, state, and persistence

📝 See [`UI_IMPROVEMENTS.md`](./UI_IMPROVEMENTS.md) for the design notes & iteration log.

---

## 🧑‍💻 Author

**paras4299** · [github.com/paras4299](https://github.com/paras4299)

Built as a portfolio project — open to feedback and collaboration.
