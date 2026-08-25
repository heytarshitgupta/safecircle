# SafeCircle 🛡️

**SafeCircle** is a modern personal safety app designed for women, children, and elderly people — built emergency-response-first, consent-aware, and battery-efficient.

---

## 🏗️ Folder Structure

SafeCircle follows a clean **feature-first** architecture:

```text
lib/
├── core/                        # Global app components
│   ├── constants/               # App & environment constants
│   ├── errors/                  # Custom exceptions & failures
│   ├── network/                 # Network connection helpers
│   ├── services/                # Supabase & native background services
│   └── theme/                   # Dark/Light material theme system
│
├── features/                    # Feature modules
│   ├── auth/                    # Supabase Authentication
│   │   ├── data/                # Auth repositories & API calls
│   │   ├── domain/              # Auth state & user domain models
│   │   └── presentation/        # Auth UI screens & login/signup flow
│   ├── family_circle/           # Family Circle & trusted contacts management
│   │   ├── data/
│   │   ├── domain/
│   │   └── presentation/
│   ├── tracking/                # Journey Guardian live location tracking
│   │   ├── data/
│   │   ├── domain/
│   │   └── presentation/
│   ├── sos/                     # Emergency SOS trigger settings
│   │   ├── data/
│   │   ├── domain/
│   │   └── presentation/
│   └── splash/                  # Auth state splash gatekeeper
│       └── presentation/
│
└── shared/                      # Shared reusable elements
    ├── models/                  # Common domain models (UserProfile)
    ├── utilities/               # Helper utilities & UI snackbars
    └── widgets/                 # Reusable UI widgets & HomeShell navigation
```

---

## 🔑 Environment Setup

1. Copy `.env.example` to `.env`:
   ```bash
   cp .env.example .env
   ```

2. Open `.env` and fill in your Supabase project credentials:
   ```env
   SUPABASE_URL=https://your-supabase-project-id.supabase.co
   SUPABASE_ANON_KEY=your-supabase-anon-key-here
   ```

---

## ⚡ Packages & State Management

- **State Management**: [Riverpod (`flutter_riverpod`)](https://pub.dev/packages/flutter_riverpod)
- **Backend & Auth**: [Supabase Flutter (`supabase_flutter`)](https://pub.dev/packages/supabase_flutter)
- **Location Services**: [`geolocator`](https://pub.dev/packages/geolocator)
- **Background Execution**: [`flutter_background_service`](https://pub.dev/packages/flutter_background_service) & [`workmanager`](https://pub.dev/packages/workmanager)
- **Permissions**: [`permission_handler`](https://pub.dev/packages/permission_handler)
- **Env Config**: [`flutter_dotenv`](https://pub.dev/packages/flutter_dotenv)

---

## 🚀 Running on Android

### Prerequisites
- Flutter SDK `^3.12.0` (Dart `^3.12.2`)
- Android Studio / Android SDK (API 24+)
- Running Android Emulator or connected physical device

### Commands

1. **Install Dependencies**:
   ```bash
   flutter pub get
   ```

2. **Analyze Code Integrity**:
   ```bash
   flutter analyze
   ```

3. **Run on Android Emulator/Device**:
   ```bash
   flutter run
   ```

4. **Run with `--dart-define` override (Optional)**:
   ```bash
   flutter run --dart-define=SUPABASE_URL=https://your-id.supabase.co --dart-define=SUPABASE_ANON_KEY=your-key
   ```
