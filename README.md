# LifeCache

> Turn scattered personal signals into a timeline you can inspect, correct, and question.

[![Flutter](https://img.shields.io/badge/Flutter-mobile%20app-02569B?logo=flutter&logoColor=white)](https://flutter.dev/)
[![Dart](https://img.shields.io/badge/Dart-3.11%2B-0175C2?logo=dart&logoColor=white)](https://dart.dev/)
[![Python](https://img.shields.io/badge/Python-backend-3776AB?logo=python&logoColor=white)](https://www.python.org/)
[![Download APK](https://img.shields.io/badge/Download-APK-3DDC84?logo=android&logoColor=white)](https://github.com/YOUR_GITHUB_USERNAME/YOUR_REPOSITORY/releases/latest)

<!-- Replace YOUR_GITHUB_USERNAME/YOUR_REPOSITORY in the APK badge after publishing. -->

## Screenshots

<!-- Add screenshots under docs/screenshots/ and uncomment the image lines below. -->


| Home | Timeline |
|---|---|
| ![LifeCache Today screen](docs/screenshots/home.jpeg) | ![LifeCache timeline](docs/screenshots/timeline.jpeg) |


## What it does

LifeCache builds a personal event graph from supported signals on the device. It links timeline events to their supporting evidence and makes uncertainty visible instead of silently treating every claim as fact.

- Reconstructs timelines from supported Android sources: photos and screenshots, location, calendar, voice notes, app activity, and health intervals.
- Aligns timestamps, clusters signals into events, and calculates event confidence.
- Marks observed, inferred, self-reported, contested, and planned information distinctly.
- Surfaces contradictions and lets the user resolve them.
- Provides local Ask, advisor, journal, insight, and memory experiences grounded in the graph.
- Offers an optional FastAPI service for advisor conversations, narration, and optional Supabase sync.
- Includes seeded demo data with planted conflicts and gaps for trying the prototype without connecting personal sources.

**Current scope:** Android is the implemented native data-collection target. Message and document sharing are represented in demo data but do not yet have real-device ingestion adapters. Ingestion currently runs in the foreground. Cloud mode is optional; local reconstruction is designed to work without it.

## Try the mobile app

### Requirements

- Flutter SDK compatible with the Dart constraint in `pubspec.yaml`
- Android Studio or Android SDK
- Android device or emulator (Android API 26 or newer)

### Run

```bash
flutter pub get
flutter run
```

Open **More → Privacy → Demo data → Load demo data** to explore the seeded timeline. To collect real signals, connect an available source and grant its Android permission. Source availability depends on device support and permissions.

### Build an APK

```bash
flutter build apk --debug
```

The debug APK is written under `build/app/outputs/flutter-apk/`. For public distribution, configure a release signing key and build a signed release APK. The repository currently uses debug signing for release builds, so do not distribute that build as a production release.

## Optional backend

The mobile app can use a self-hosted FastAPI backend for cloud advisor chat and narration. Cloud sync additionally requires Supabase configuration and a signed-in user. Groq provides model-generated phrasing when configured; otherwise, the backend can use deterministic templates.

### Run locally

```bash
cd backend
python -m venv .venv
```

Activate the virtual environment, then install the dependencies and start the service:

```bash
pip install -r requirements.txt
uvicorn app.main:app --host 0.0.0.0 --port 8000
```

The API health check is available at `http://localhost:8000/healthz`; interactive API docs are at `http://localhost:8000/docs`.

Set backend configuration through environment variables or a local `backend/.env` file. Common settings:

| Variable | Purpose |
|---|---|
| `APP_ENV` | Use `development` for local development. |
| `AUTH_MODE` | `jwt` requires Supabase JWT authentication. `disabled` is permitted only outside production. |
| `GROQ_API_KEY` | Optional key for model-generated responses. |
| `SUPABASE_URL` | Supabase project URL for cloud sync. |
| `SUPABASE_ANON_KEY` | Supabase public key used by the app's sign-in flow. |
| `SUPABASE_JWT_SECRET` or `SUPABASE_JWKS_URL` | Backend JWT verification configuration. |

For unauthenticated local testing only, set `APP_ENV=development` and `AUTH_MODE=disabled`. Never disable authentication in production. Apply `backend/supabase/schema.sql` to the Supabase project before using cloud sync. Keep secrets out of source control.

In the app, open **More → Privacy**, enter the backend URL, save it, and turn on **Use my own server**. Sign-in is needed for cloud sync. The current client requires a token for cloud API calls unless its anonymous-request behavior has been explicitly enabled in code.

## Architecture

```text
Android sources
      ↓
Flutter ingestion adapters → encrypted local SQLite graph
      ↓
Alignment → clustering → confidence → contradictions → inference
      ↓
Timeline, Ask, advisors, journal, insights, and memory
      ↓ optional
FastAPI → Groq phrasing / Supabase sync
```

Key folders:

| Path | Contents |
|---|---|
| `lib/ingestion/` | Signal adapters, normalization, and seeded demo data. |
| `lib/pipeline/` | Event reconstruction and graph rebuild pipeline. |
| `lib/query/` | Local retrieval, time parsing, narration, and citation validation. |
| `lib/companion/` | Advisors, guided sessions, insights, journal prompts, and memory proposals. |
| `lib/ui/` | Flutter screens and reusable widgets. |
| `backend/app/` | FastAPI routes, validation, advisor logic, and Python reference pipeline. |
| `backend/supabase/schema.sql` | Optional cloud database schema and row-level security policies. |

## Privacy and evidence

The app is designed local-first. Raw files are not uploaded by the sync implementation; cloud mode sends derived evidence nodes for requests, while signal text sync is optional. Every answer should cite graph evidence. Inferences remain marked as inferences, and unresolved contradictions remain visible.

Review the source permissions and cloud settings before enabling them. Use synthetic demo data when presenting the prototype.

## Development checks

```bash
flutter analyze
flutter test
```

Backend tests:

```bash
cd backend
pip install -r requirements-dev.txt
pytest
```

## Project documentation

- [Architecture and workflow](LifeCache_Architecture_and_Workflow.md)


