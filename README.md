# 🛡️ SafeCircle

SafeCircle is a comprehensive, cross-platform personal safety application built with Flutter. It focuses on family protection, real-time location tracking, journey monitoring, and instant SOS evidence generation.

> [!NOTE]
> **Active Development:** This project is currently ongoing. Features and UI components are actively being built, refined, and tested. The current commit history reflects the foundational architecture and initial feature modules implemented so far.

## 🚀 Core Features (In Progress)
- **Family Circle & Map:** Real-time location sharing and geofencing among trusted family members.
- **Active Journey Tracking:** Track your travel path with "Safe Zones". If a user deviates or doesn't reach their destination, alerts are triggered.
- **SOS & Evidence Vault:** Instantly trigger an SOS that securely records evidence (audio/video) and uploads it directly to the backend.
- **Weather Decoy Mode:** A stealth mode that disguises the app as a standard weather application during high-risk scenarios.

## 🏗️ Architecture & Tech Stack
This project follows a strict **Clean Architecture** pattern to ensure scalability.
- **Framework:** Flutter (iOS, Android, Web)
- **State Management:** Riverpod / GetX (Modularized Controllers)
- **Backend & Auth:** Supabase (PostgreSQL, Auth, Storage)
- **Structure:** Divided cleanly into `core`, `shared`, and distinct `features` (Auth, Family, Location, Journey, SOS).

## 🔒 Security Notice
This repository requires a `.env` file within the `safeCircle/` directory to run correctly. 
Required variables include `SUPABASE_URL` and `SUPABASE_ANON_KEY`. 
*These are strictly ignored from version control via `.gitignore` to maintain the integrity of our databases.*
