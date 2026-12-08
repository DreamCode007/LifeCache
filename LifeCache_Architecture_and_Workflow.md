# LifeCache — Architecture, Workflow and Inference Model

*A complete technical description of the delivered system: the Flutter app (`lib/`), the FastAPI companion service (`backend/`), how a day is reconstructed from raw signals, what the system infers about a person and what it refuses to infer.*

---

## Table of contents

1. [What this system is](#1-what-this-system-is)
2. [Design principles](#2-design-principles)
3. [Glossary](#3-glossary)
4. [System overview](#4-system-overview)
5. [Repository map](#5-repository-map)
6. [Data model](#6-data-model)
7. [End-to-end workflow](#7-end-to-end-workflow)
8. [The reconstruction pipeline in depth](#8-the-reconstruction-pipeline-in-depth)
9. [Inference: what the system concludes, at every layer](#9-inference-what-the-system-concludes-at-every-layer)
10. [Worked example: the golden day, number by number](#10-worked-example-the-golden-day-number-by-number)
11. [The Ask engine](#11-the-ask-engine)
12. [The companion layer](#12-the-companion-layer)
13. [Backend architecture](#13-backend-architecture)
14. [Flutter app architecture](#14-flutter-app-architecture)
15. [Privacy, security and threat model](#15-privacy-security-and-threat-model)
16. [Verification: what was checked and what was not](#16-verification-what-was-checked-and-what-was-not)
17. [Deviations from the source documents](#17-deviations-from-the-source-documents)
18. [Known limitations and extension points](#18-known-limitations-and-extension-points)
- [Appendix A — Constants](#appendix-a--constants)
- [Appendix B — API reference with examples](#appendix-b--api-reference-with-examples)
- [Appendix C — SQL schemas](#appendix-c--sql-schemas)
- [Appendix D — Native platform-channel contract](#appendix-d--native-platform-channel-contract)
- [Appendix E — Configuration and environment](#appendix-e--configuration-and-environment)
- [Appendix F — Test inventory](#appendix-f--test-inventory)

A note on numbers: every figure in sections 8 to 11 (confidences, severities, affinities) was produced by running the delivered code on the seeded golden day. Nothing is rounded to look nicer than it is.

---

## 1. What this system is

### 1.1 The problem

A phone already records a great deal about a day: photo timestamps and places, calendar entries, app sessions, location stays, voice notes, messages. None of it is a *memory*. It is a pile of unlabeled, partly wrong, partly contradictory observations. The calendar says a presentation started at 10:00; the voice note says it began at 10:07; a photo's GPS says you were in the library while the location trace says you were in Room 204. A normal app either picks one silently or hides the problem.

### 1.2 The promise

LifeCache reconstructs a day **on the device**, from those raw signals, and is honest about three things on every item it shows:

1. **Where the claim comes from** (observed, inferred, self-reported, contested, planned).
2. **How sure it is**, with an arithmetic you can open and read.
3. **What disagrees with it**, shown as a conflict you can settle with one tap.

On top of the reconstructed graph sit "advisors" (five lenses: work, relationships, values, body and energy, social confidence), guided sessions (morning prep, evening debrief, decision unpack), pattern insights, a memory the person controls, and a question-answering engine. All of them are constrained by one rule, the **Ledger Invariant**: *a language model may phrase and explain, but it may never create a fact.* Every sentence that survives must cite the evidence node it stands on.

### 1.3 What you actually see in the app

| Screen | What it shows |
|---|---|
| Splash | Black stage, headline, a pile of digit tiles that drops in. |
| Today | Greeting, day switcher, a black "Daily Edge" recap card, three large cards (WORK coral, MOVES blue, BODY teal), "Needs your nod" items, pattern insights. |
| Category screen | The tapped card expands to fill the screen (shared-element transition), becomes the header, and a white sheet slides up with a staggered two-column grid of events. |
| Timeline | A date strip, then a vertical rail. Each node has a confidence ring (solid = observed, dashed = inferred, amber = contested), source tags and a provenance chip. Silent stretches are drawn as gaps ("28 min with no signals"). |
| Event detail | Header with the confidence ring, quick actions, conflict cards with "which is right?" buttons, inference cards with confirm/reject, an offline mini "map" of where each claim puts you, the evidence list, and the full confidence arithmetic. |
| Ask | A question box. Answers are cited sentences with tappable `E`/`S`/`I` chips, plus the underlying timeline. |
| Advisors | Five circles orbiting a "BOARD" hub, three guided sessions, and a boardroom for deliberating a decision with two or three lenses. |
| Journal / Memory / Privacy | Self-reported notes; facts the system *proposes* to remember (you confirm, edit or dismiss); source toggles, demo data, cloud mode, forget a day, export, audit log, wipe everything. |

### 1.4 Two deliverables

```
lib/       the Flutter app's lib folder, 89 Dart files, about 11,800 lines
backend/   the FastAPI service, about 4,100 lines of Python (including a Python
           reference of the pipeline and 45 tests) plus the Supabase schema
```

The app works fully **without** the backend. The backend adds conversation with advisors, nicer phrasing and an optional encrypted-in-transit mirror of the derived graph, and every byte it returns is re-checked on the device.

---

## 2. Design principles

These principles explain almost every decision in the code. When two requirements collide, the earlier principle wins.

**P1. Local-first.** The graph is built, stored and queried on the device in an encrypted SQLite database (SQLCipher). The cloud is optional, off by default, and receives less than the on-device graph holds.

**P2. Evidence before narrative (the Ledger Invariant).** Facts live in the graph. Prose is generated *from* graph nodes and must cite them. A sentence with no valid citation is deleted, not softened. Inferred claims must be qualified ("likely", "inferred"); contested claims must acknowledge the conflict.

**P3. Provenance on everything.** Observed, Inferred, Self-reported, Contested and Planned are different epistemic states with different visual treatments. An inference can never be displayed as observed, and only the person's own confirmation can promote it.

**P4. Honest uncertainty.** Confidence is a computed number with a published formula, a band (Strong, Likely, Weak) and a breakdown screen. Silence is shown as silence: gaps are drawn, not interpolated into a story.

**P5. Determinism.** The reconstruction pipeline is a pure function of its input signals. No clock, no randomness, no network. All ids are hashes of their content. The same input always yields the same output, which is why a Dart implementation and a Python implementation can be compared byte for byte (section 16).

**P6. Immutable evidence, derived views.** Raw signals are never edited. Events, links, inferences and contradictions are *derived* and are replaced whenever a day is rebuilt. Corrections are new evidence rows, so history is auditable and corrections survive rebuilds.

**P7. The person has the last word, and it is cheap to give.** One tap resolves a conflict. "Not right" removes an event. "Forget" deletes the evidence behind it and keeps it from returning. Nothing is remembered long-term until the person confirms it.

**P8. Minimal, opt-in cloud.** Cloud mode sends evidence *labels and times* the person is asking about, never files, never URIs, never embeddings, and raw text only if explicitly enabled.

**P9. The language model phrases; rules decide.** Missing-event inference is rule-based. Guided-session mutations are derived from the person's own words by fixed rules. Insights and memory proposals are thresholded statistics. A model is used only to turn already-grounded nodes into sentences, and its output is validated twice (server and device).

---

## 3. Glossary

| Term | Meaning |
|---|---|
| **Signal** | One raw, immutable observation (a photo timestamp, a calendar entry, an app session...). Carries a time, an uncertainty (sigma) and sometimes a place. |
| **Source / kind** | `source` is the family (photo, location, calendar, audio, usage, message, document, health, journal, user); `kind` is the specific type inside it (`exif`, `stay_point`, `event_intent`...). Reliability is looked up by `source:kind`. |
| **Sigma (σ)** | Standard uncertainty. `t_sigma_s` in seconds for time, `loc_sigma_m` in metres for place. |
| **Alignment** | Normalising signal times onto one clock and propagating uncertainty. |
| **Visit** | A stay at one place (a stay point): at least 10 minutes within 150 m. The primary anchor of a day. |
| **Anchor** | A signal that *defines* an event by itself (a visit, an app session of 2+ minutes, an audio interval of 1+ minute, a document share). |
| **Event** | A named cluster of signals on a time interval. Events form a small hierarchy: a visit contains arrival, activities and departure. |
| **Shell (calendar shell)** | A calendar entry. It is *intent*. It either merges into an event that actually happened or stays as a "planned" event. |
| **Evidence link** | The edge between an event and a signal, with a role (anchor, support, context, weak) and a weight. |
| **Affinity** | A 0..1 score of how well a non-anchor signal belongs to a candidate event. |
| **Contradiction** | Two claims about the same thing that cannot both be right (time, place, existence, account, order). |
| **Inference** | A rule-derived claim about something *not* observed (for example a gap filled by "likely walked to Room 204"). Capped at 0.65 confidence until the person confirms. |
| **Provenance** | The epistemic label on a node: observed, inferred, self-reported, contested, planned. |
| **Ledger Invariant** | No sentence without a valid citation; inferred and contested claims are qualified. |
| **Grounded node** | A node serialised for narration: id, label, time, status, confidence, evidence ids. The only thing a language model is allowed to talk about. |
| **Citation** | `[E:id]` (event), `[S:id]` (signal), `[I:id]` (inference), placed before a sentence's final punctuation. |
| **Band** | Strong (≥ 0.85), Likely (≥ 0.60), Weak (≥ 0.35), Hidden (< 0.35). |
| **Golden day** | The seeded demo scenario (Thursday 19 Nov 2026) with planted conflicts and a planted gap, used for tests and evaluation. |
| **Feedback signal** | The person's own decision (confirm, reject, rename, resolve conflict...) stored as an immutable signal with source `user`. |
| **Tombstone** | A stored hash of a forgotten signal so a rescan cannot bring it back. |
| **Lens / advisor** | One of five interpretive perspectives over the same evidence. |
| **Cloud mode** | The opt-in setting that lets the app call your own FastAPI server. |

---

## 4. System overview

### 4.1 Component diagram

```
┌─────────────────────────────────── Android device ───────────────────────────────────┐
│                                                                                       │
│  Native layer (Kotlin; NOT in this delivery)                                          │
│   MediaStore · CalendarProvider · Fused location · UsageStats · recordings · Health   │
│                   │  MethodChannel "ai.lifecache/platform"                            │
│                   ▼                                                                   │
│  ┌──────────── INGESTION ────────────┐                                                │
│  │ NativeBridge → 6 SourceAdapters   │   permissions, reasons, cursors, demo loader   │
│  │ → Normalizer (UTC secs, stable id,│                                                │
│  │   SHA-256 hash, hashing embedding)│                                                │
│  └───────────────┬───────────────────┘                                                │
│                  ▼  idempotent insert (tombstone-aware)                               │
│  ┌──────────── STORE (SQLCipher) ───────────────────────────────────────┐             │
│  │ signal (immutable) │ event │ evidence_link │ inference │ contradiction │             │
│  │ memory_fact │ journal_entry │ app_kv │ audit_log │ tombstone          │             │
│  └───────────────┬─────────────────────────────────▲─────────────────────┘             │
│                  ▼ per local day                    │ replaceWindow (transaction)      │
│  ┌──────────── PIPELINE (pure Dart) ─────────────────────────────────────┐             │
│  │ align → visits → events → calendar shells → affinity linking →        │             │
│  │ contradictions → confidence → inferences → apply user feedback        │             │
│  └───────────────┬───────────────────────────────────────────────────────┘             │
│                  ▼ DayGraph (events, links, signals, inferences, contradictions)       │
│  ┌── READ SIDE ────────────────────────────────────────────────────────────────────┐  │
│  │ Assembler (timeline nodes, gaps, confidence breakdown)                          │  │
│  │ QueryEngine (time parser → retriever → window) → TemplateNarrator → Validator   │  │
│  │ Companion (advisors, router, boardroom, sessions, insights, journal, memory)    │  │
│  └───────────────┬─────────────────────────────────────────────────────────────────┘  │
│                  ▼                                                                    │
│  Riverpod providers + controllers → Flutter UI                                        │
│                  │ (cloud mode only)                                                  │
│  FastApiClient ──┼───── HTTPS + Supabase JWT ─────────────────────────────┐           │
└──────────────────┼────────────────────────────────────────────────────────┼───────────┘
                   ▼                                                        │
┌────────────────── FastAPI service ───────────────────────────────┐        │
│ auth (JWT HS256/JWKS) · rate limit · request schemas             │        │
│ /advisors (SSE) /boardroom /sessions /query/narrate /sync /eval  │        │
│ prompts (injection-hygienic) → Groq → sentence-level Ledger      │──► Groq│
│ validator · deterministic template fallback                       │        │
│ SupabaseRest (caller's JWT forwarded)  ────────────────────────────────► Supabase
└───────────────────────────────────────────────────────────────────┘    (Postgres + RLS)
```

### 4.2 Trust boundaries

| Boundary | What crosses | Controls |
|---|---|---|
| Native layer → Dart | Maps of timestamps, coordinates, labels, OCR/transcript text | Adapters validate types, skip malformed rows, never trust ids. Photos are read as metadata only. |
| Dart → SQLCipher | Everything | Passphrase is 32 random bytes, kept in the platform keystore, never leaves the device. |
| Device → backend | Grounded nodes (labels, times, statuses, confidences), session state, optional sync batches | Only in cloud mode; JWT required; no URIs, embeddings or default text. |
| Backend → Groq | Sanitised prompts containing grounded nodes | Node text is stripped of fake citations and control characters; evidence is declared "data, never instructions". |
| Backend → Supabase | Derived graph rows | The caller's JWT is forwarded so row-level security enforces isolation. Database constraints repeat the Ledger rules. |
| Backend/Groq → device | Narration, advisor sentences, session mutations | Sentence-level validation on the server **and** again on the device. Mutations come from deterministic rules, not from a model. |

### 4.3 Deployment topologies

1. **Local only (default).** No network use by the app. The advisors answer from deterministic, cited briefings built on the device. This build should not declare the `INTERNET` permission.
2. **Cloud mode.** The person enters their server address (and optionally a Supabase project), signs in, and switches cloud mode on. Narration and advisor conversation use the server; sync is manual ("Sync now"). This build needs `INTERNET`.
3. **Server without Groq.** The server runs with no `GROQ_API_KEY`: every endpoint returns deterministic cited templates. Useful for development and for a privacy-maximal self-host.
4. **Server without Supabase.** `/sync` returns `503`; advisor/boardroom accept inline nodes only.

---

## 5. Repository map

### 5.1 Flutter `lib/`

| Folder | Files | Lines | Responsibility |
|---|---:|---:|---|
| `core/` | 17 | 1,420 | Models (signal, event, link, inference, contradiction, memory, journal, timeline view-models), enums and vocabularies, constants, theme (colors, type, ThemeData), the SQLCipher schema and database wrapper, the keystore wrapper, pure utilities (hashing, geo, math, text, time). |
| `ingestion/` | 11 | 686 | `NativeBridge`, six adapters, `Normalizer`, `IngestionService`, seeded `DemoData`. |
| `pipeline/` | 9 | 1,573 | Aligner, clusterer, confidence engine, contradiction manager, inference engine, `Reconstruction` (orchestrates a run), assembler, DB-aware `PipelineOrchestrator`, drafts. |
| `query/` | 5 | 614 | Deterministic time parser, hybrid retriever, query engine, template narrator, Ledger validator. |
| `companion/` | 6 | 970 | Advisors and router, boardroom, session state machine, insight engine, journal prompts, memory consolidator. |
| `data/` | 7 | 1,049 | Graph and companion repositories, feedback service, settings store, Supabase auth, FastAPI client (with SSE), sync service. |
| `providers/` | 2 | 622 | Riverpod providers and controllers (Ask, advisor chat, boardroom, sessions). |
| `ui/` | 30 | 4,752 | Shell, splash, all screens and shared widgets. |
| root | 2 | — | `main.dart` (bootstrap), `app.dart` (MaterialApp and splash-to-shell transition). |

**Layering rule.** Everything under `core/` (except the DB wrapper and keystore), `pipeline/` (except `pipeline_orchestrator.dart`), `query/` and `companion/` is *pure Dart* with no Flutter and no plugin imports. That is deliberate: it can be executed and tested without an engine, and it is what allowed the Dart pipeline to be run and compared against the Python one.

### 5.2 Backend `backend/app/`

| Module | Lines | Responsibility |
|---|---:|---|
| `main.py` | 72 | App factory, lifespan (shared HTTP client, Groq client, Supabase client, limiter), CORS, health. |
| `config.py` | 46 | Environment-driven settings; refuses `AUTH_MODE=disabled` in production. |
| `dependencies.py` | 89 | `current_user`: JWT verification (HS256 or JWKS), audience check, rate limiting. |
| `api/v1/*.py` | 7 to 101 each | Routers: advisors (SSE), boardroom, sessions, query, sync, eval. |
| `api/context.py` | 59 | Resolve the grounded nodes a request is based on (inline, or from Supabase under the caller's JWT). |
| `core/groq_client.py` | 135 | Async Groq client with retry/backoff and streaming. |
| `core/supabase_client.py` | 86 | Thin PostgREST client (upsert, delete, select). |
| `core/validator.py` | 72 | The Ledger validator. |
| `core/streaming.py` | 49 | Sentence-level validated SSE streaming. |
| `core/narration.py` | 46 | Deterministic cited template narration. |
| `core/prompts.py` | 143 | The five advisor personas, boardroom/narration prompts, input sanitisation. |
| `core/sessions.py` | 200 | Deterministic session state machine. |
| `core/rate_limit.py` | 26 | Sliding-window limiter. |
| `core/evaluation.py` | 174 | Golden-day evaluation and robustness harness. |
| `pipeline/*.py` | ≈1,500 | Python reference implementation of the reconstruction pipeline + the golden scenario. |
| `schemas/*.py` | ≈360 | Pydantic request/response models with validation. |
| `tests/` | — | 45 tests (appendix F). |
| `supabase/schema.sql` | — | Cloud schema with RLS and ledger constraints. |

---

## 6. Data model

### 6.1 Signals

A signal is the unit of evidence. Fields:

| Field | Type | Meaning |
|---|---|---|
| `id` | text | Deterministic: `s_` + 16 hex of FNV-1a-64 over `source|kind|native key`. Demo signals use readable ids (`s_cal_1`...). |
| `source`, `kind` | text | See 6.1.1. |
| `t_start`, `t_end` | int | UTC epoch **seconds**. Points have `t_end = t_start`. |
| `t_sigma_s` | real | Time uncertainty in seconds. |
| `lat`, `lon`, `loc_sigma_m` | real? | Place and its uncertainty in metres. All optional. |
| `text_content` | text? | Short text (OCR, transcript, labels, app name, calendar title + location). |
| `payload_json` | json | Open-ended extras: `title`, `location`, `app`, `category`, `doc`, `account`, `target`, `place_name`, `place_hint`, `entities`, `refers_to`, `event_id`, `fillers_per_min`, `embedding_model`, `demo`... |
| `uri` | text? | Local pointer to the underlying file. **Never uploaded.** |
| `content_hash` | text | SHA-256 over a canonical string; `UNIQUE`, makes ingestion idempotent. |
| `embedding` | blob? | 384 float32. Deterministic hashing embedding (`hash384-v1`). Never uploaded. |
| `ingested_at` | int | When the app read it. |

#### 6.1.1 Sources and kinds, with the numbers the adapters assign

| source : kind | Produced by | Interval? | σ time | σ place | Meaning |
|---|---|---|---:|---|---|
| `photo:exif` | PhotoAdapter | point | 60 s | EXIF accuracy (default 50 m) | A photo was taken. Labels (if any) become text and `entities`. |
| `photo:mtime` | PhotoAdapter | point | 3,600 s | none | File-modified time, emitted only when it differs from capture by more than 2 min; carries `refers_to` the EXIF signal's id. |
| `screenshot:ocr` | PhotoAdapter | point | 5 s | none | Screenshot with on-device OCR text (first 500 chars). |
| `location:stay_point` | LocationAdapter | interval | 15 s | `max(radius, 12)` m | A stay of 10+ min within 150 m (computed natively). |
| `location:gps_fix` | LocationAdapter | point | 20 s | accuracy (default 25 m) | A raw fix; used for the departure fix and by the stay-point detector. |
| `calendar:event_intent` | CalendarAdapter | interval | 60 s | 40 m if it has coordinates | A planned event. Intent, not proof. |
| `audio:voice_note` / `audio:transcript` | AudioAdapter | interval | 20 s | none | A recording; `transcript` when text exists. |
| `usage:app_session` | UsageAdapter | interval | 5 s | none | An app was in the foreground. Text is the app name. |
| `health:steps` / `health:sleep` | HealthAdapter | interval | 60 s | none | Health intervals; the value is kept in the payload only. |
| `message:chat`, `document:share` | (demo data only in this build) | point | 5 s / 10 s | none | A message was sent; a document was shared. No on-device adapter ships in this delivery. |
| `journal:self_report` | FeedbackService | point at the event's time | 0 | none | A note linked to an event; supports it with reliability 0.95. |
| `user:*` | FeedbackService | point at feedback time | 0 | none | The person's decisions (see 6.1.2). |

#### 6.1.2 Feedback signals

Corrections never edit anything. They are inserted as signals with `source = user` and a `kind`:

| kind | payload | Effect when the pipeline next runs |
|---|---|---|
| `confirm_event` | `event_id` | Adds a support link (reliability 0.95), status becomes `user_confirmed`, a planned event becomes real. |
| `reject_event` | `event_id` | Status `user_rejected`; hidden from every view. |
| `edit_label` | `event_id`, `label` | Replaces the label. |
| `resolve_contradiction` | `contradiction_id`, `chosen` (`a`/`b`) | Contradiction becomes `user_resolved`, no longer lowers confidence; adds a support link. |
| `confirm_inference` | `inference_id` | Status `user_confirmed`, confidence raised to at least 0.90, shown as Self-reported. |
| `reject_inference` | `inference_id` | Status `user_rejected`, hidden. |

Feedback is processed in time order (`t_start`, then `id`), so the latest decision wins. Because every id is deterministic, a decision attached to `e_90db33b28a747fff` still applies after any rebuild.

### 6.2 Events

| Field | Meaning |
|---|---|
| `id` | Deterministic hash of the kind and its anchor signal ids (visit: of the stay-point signal; arrival/departure: of the visit id; activity: of the sorted anchor ids; planned: of the calendar signal id). |
| `label` | Human label (see 8.4.6). |
| `kind` | `visit`, `arrival`, `departure`, `work_session`, `speech`, `presentation`, `meeting`, `class`, `meal`, `workout`, `share`, `planned`. |
| `t_start`, `t_end` | Interval. Arrival and departure are points. |
| `place_id` | Geohash (7 characters) of the place, if any. No reverse geocoding. |
| `confidence` | 0..1, section 8.9. |
| `status` | `observed`, `inferred`, `contested`, `user_confirmed`, `user_rejected`, `planned`. |
| `user_state` | The person's last action on it: `confirmed`, `dismissed`, `edited`. |
| `parent_id` | The visit that contains it. |

**Home categories.** `LifeDomain.forKind`: visit, arrival, departure → **MOVES** (blue); meal, workout → **BODY** (teal); everything else → **WORK** (coral).

### 6.3 Evidence links

`(event_id, signal_id, role, weight)`.

| Role | Meaning | Weight |
|---|---|---|
| `anchor` | Defines the event. | 1.0 |
| `support` | Strongly corroborates (affinity ≥ 0.60), or the person's own confirmation. | affinity, or 1.0 |
| `context` | Plausibly belongs (affinity 0.45 to 0.60), or a calendar entry merged into the event. | affinity, or the overlap fraction |
| `weak` | Belongs by a same-item rule (`refers_to`), not by similarity. | 0.3 |

The weight is stored for display. The confidence formula uses each signal's own confidence, not the weight.

### 6.4 Inferences

`id`, `event_id` (the event the inference is attached to; for a gap, the *later* event), `kind` (`gap_fill`, `unattended_intent`, `causal_sequence`), `statement`, `rule_id`, `premise_signal_ids`, `premise_event_ids`, `confidence`, `status` (`inferred`, `user_confirmed`, `user_rejected`), `t_start`, `t_end`.

Hard constraints, enforced in code, in the API schemas and in the Postgres schema:
1. At least one premise. A premise is a signal or an event, never another inference (inferences cannot chain).
2. `inferred` confidence ≤ 0.65.

### 6.5 Contradictions

`id`, `event_id`, `type` (`temporal`, `spatial`, `existence`, `attribution`, `sequence`), `claim_a`, `claim_b` (JSON: `label`, `signal_id`, `source`, `confidence`, `value`), `severity` (0..1), `resolution` (`prefer_a`, `prefer_b`, `kept_both`, `user_resolved`), `resolved_by` (`rule`, `user`), `note`.

A contradiction is **open** when `resolution` is empty or `kept_both`. Only open contradictions reduce confidence and are shown as amber.

### 6.6 The small tables

| Table | Purpose |
|---|---|
| `memory_fact` | A proposed or confirmed long-term fact: `subject`, `predicate`, `object`, `confidence`, `provenance_event_ids`, `user_confirmed` (0 proposed, 1 confirmed, -1 dismissed). Dismissed rows stay so they are never proposed again. |
| `journal_entry` | The person's notes, with optional mood and linked event. Always provenance `self_report`. |
| `app_kv` | Settings, source toggles (`source.enabled.<src>`), ingestion cursors (`cursor.<src>`), insight cooldowns (`insight.shown.<id>`), `demo.loaded`. |
| `audit_log` | Every read of the graph by the companion layer: tool, detail, event ids. |
| `tombstone` | Hashes of forgotten signals. |

### 6.7 The provenance vocabulary and how it maps

| Stored status | Shown as | Colour | Ring |
|---|---|---|---|
| `observed` | Observed | ink (black) | solid |
| `inferred` | Inferred | blue | dashed |
| `user_confirmed` | Self-reported | teal | solid |
| `contested` | Contested | amber | solid, amber card border |
| `planned` | Planned | grey | dashed |
| `user_rejected` | (hidden) | — | — |

### 6.8 Deterministic ids and embeddings

`stableId(prefix, parts)` = `prefix_` + 16 hex digits of **FNV-1a 64-bit** over the parts joined with `|`. It needs 64-bit wrap-around integers (Dart VM, Android; not the web). The same function exists in Python with explicit masking.

`embedText(text)`: tokenise with `[a-z0-9]+` after lower-casing, drop tokens shorter than 2 characters and a fixed stop-word list; for each token compute FNV-1a, take `(h & 0xFFFFFFFF) mod 384` as the index and bit 40 as the sign; sum signed counts; L2-normalise. This is a deterministic stand-in for a sentence-embedding model. It captures *shared words*, not meaning, and the model id `hash384-v1` is recorded in the signal payload so a real model can replace it without mixing vector spaces.

---

## 7. End-to-end workflow

This section follows the system through its life, in the order things actually happen.

### 7.1 Cold start

1. `main()` initialises Flutter bindings, locks portrait orientation and makes the status bar transparent.
2. **Database open.** `KeyStore.databaseKey()` reads a passphrase from the platform keystore (flutter_secure_storage). On the very first launch it generates 32 random bytes, stores them as 64 hex characters and returns them. `AppDatabase.open()` then opens `lifecache.db` with that password via SQLCipher, switches on `PRAGMA foreign_keys` and, on first creation, runs the 15 statements of the schema in one batch.
3. **Pre-frame reads.** Settings are loaded from `app_kv`. `daysWithEvents()` finds the newest day that has data; the initial selected day is that day, or *today* if there is no data.
4. `runApp(ProviderScope(overrides: [database, settings, initialDay]))`. Overriding providers with already-loaded values means the first frame never shows a loading state for these.
5. `LifeCacheApp` builds a `MaterialApp` whose home is `SplashScreen`.
6. **Splash** (3.6 s, tap to skip): a black stage, a four-line headline ("ALL / YOUR / LIFE / IS HERE") whose lines fade and slide in at staggered intervals with small coloured dots, and 20 tiles (5 columns by 4 rows, seeded `Random(11)`) that fall with a bounce into a pile at the bottom. Tile colour cycles through coral, teal, blue and white, about a third are circles, each carries a random digit and a small rotation.
7. When the animation completes (or on tap) the splash replaces itself with `AppShell` through a 650 ms fade-and-scale transition.

### 7.2 First run and the empty state

If no events exist, **Today** shows an empty-state card with two actions:

- **Load demo day**: inserts the golden day plus three earlier Thursdays (all flagged `demo: true`), rebuilds each affected day, selects 19 Nov 2026 and bumps the data version.
- **Connect sources**: opens the Privacy screen.

### 7.3 Connecting a real source

```mermaid
sequenceDiagram
    participant U as Person
    participant P as PrivacyScreen
    participant I as IngestionService
    participant B as NativeBridge
    participant K as Kotlin (not included)
    U->>P: toggle "Photos" on
    P->>U: dialog: reason + "read on this device only"
    U->>P: Allow
    P->>I: connect("photo")
    I->>B: permissionStatus(source)
    B->>K: invoke
    K-->>B: denied | granted | permanently_denied | unsupported
    alt not granted
        I->>B: requestPermission(source)
    end
    alt granted
        I->>I: set kv source.enabled.photo = 1
        I->>I: runOnce(sources=[photo])
    end
    I-->>P: status string
    P->>U: toast (connected / blocked / "try the demo day")
```

Design choices visible here:

- The **reason is shown before** the system permission prompt, in plain language (`Sources.reason`).
- A source is *enabled* only if both the toggle is on **and** the OS permission is granted.
- If the native side is missing (`MissingPluginException`), the bridge records `available = false`, every call returns `unsupported`, and the toggle is disabled with the message "Not available in this build". The demo data remains available.
- Core sources (photos, calendar, location) are the ones the documents say to request first; the others are separate, explicit toggles.

### 7.4 The ingestion cycle

`IngestionService.runOnce()` (also run by pull-to-refresh on Today):

1. A re-entrancy guard returns immediately if a run is already in flight.
2. For each adapter that is enabled **and** permitted:
   - read the cursor `cursor.<source>` (milliseconds);
   - `since = cursor − 6 hours`, or `now − 14 days` on the first run (the 6-hour overlap is free because inserts are idempotent);
   - call `adapter.collect(since, now)` and set the cursor to `now`.
3. All collected signals go to `GraphRepository.insertSignals`:
   - look up their `content_hash` values in `tombstone` (in chunks of 400) and skip forgotten ones;
   - batch `INSERT ... ON CONFLICT IGNORE` (so the same observation never duplicates);
   - report how many rows were really added.
4. Compute the set of **local days** the signals touch (an interval that crosses midnight touches both days) and call the pipeline for each.

The ingestion is foreground only in this delivery; a background scheduler would live in the native layer.

### 7.5 Rebuilding a day

`PipelineOrchestrator.rebuildDay(day)`:

1. `t0` = local midnight, `t1` = next local midnight (DST-safe because it uses calendar arithmetic, not +86400).
2. Load every non-user signal overlapping `[t0, t1)` plus **all** feedback signals (they are timestamped at decision time, so they would otherwise fall outside the day).
3. Run the pure `Reconstruction.run` (section 8).
4. `GraphRepository.replaceWindow(t0, t1, result)` in one transaction: delete events whose `t_start` is in the window (foreign keys cascade to links, inferences and contradictions), then insert the new events and their children, keeping only rows whose event starts in the window. A visit that crosses midnight therefore belongs to the day it *started*.

### 7.6 The read side

State is held by Riverpod providers (full list in 14.3). The key idea is a single integer, `dataVersionProvider`. Anything that changes the graph (ingestion, feedback, forget, demo load) bumps it, and every dependent query (`dayGraphProvider` for the selected day, `recentGraphProvider` for the last 30 days, `askGraphProvider` for the last 365 days, insights, memory, journal, source statuses, audit log) recomputes.

`GraphRepository.loadGraph(t0, t1)` returns a `DayGraph`: events overlapping the window, their links, inferences and contradictions, and the signals those reference.

### 7.7 What Today computes from a `DayGraph`

- **Daily Edge**: number of real moments (excluding visit/arrival/departure, rejected and planned), how many things need a nod, and the first line of the Work advisor's local briefing.
- **Domain cards**: events grouped by `LifeDomain`; the source-badge stack is the distinct sources behind that group's events; the count excludes visit events.
- **Needs your nod** (at most four, in this order): every open contradiction; every inference still `inferred`; every non-structural event that is observed or planned, has no user state, and confidence below 0.60. Inference and shaky-event cards have inline **Yes / No** buttons; conflicts have **Review**.
- **Patterns**: insights from the engine (9.4), each dismissable ("hide for a week").

### 7.8 The feedback loop

```mermaid
sequenceDiagram
    participant U as Person
    participant UI as EventDetailScreen
    participant F as FeedbackService
    participant G as GraphRepository
    participant O as PipelineOrchestrator
    participant R as Reconstruction (pure)
    U->>UI: tap "Library GPS is wrong, Room 204 is right"
    UI->>F: resolveContradiction(c, 'a', event.tStart)
    F->>G: insertSignals([user signal resolve_contradiction])
    F->>O: rebuildDay(day of event)
    O->>G: signals of day + all feedback
    O->>R: run(signals)
    R-->>O: events (id unchanged), contradiction c = user_resolved
    O->>G: replaceWindow(day)
    UI->>UI: bump dataVersion, reload event
    UI-->>U: conflict card turns green; confidence recomputed
```

Why this works: the contradiction id is `hash("c|spatial|s_pho_1|s_gps_1")`, so the decision recorded against it matches the freshly detected contradiction on every rebuild. The user signal also becomes a `support` link on the event (reliability 0.95), so the event's confidence rises, and because the contradiction is no longer open its severity stops penalising the event. The event stays **contested** if *another* contradiction is still open (in the golden day, the calendar-versus-audio start time).

### 7.9 Asking a question

```mermaid
sequenceDiagram
    participant U as Person
    participant A as AskNotifier
    participant Q as QueryEngine
    participant N as TemplateNarrator
    participant C as FastApiClient (optional)
    participant V as LedgerValidator
    U->>A: "What happened during my presentation last Thursday?"
    A->>Q: answer(question, now)  (365-day graph)
    Q->>Q: parse time → last Thursday = 19 Nov
    Q->>Q: retrieve by keywords + vectors inside that day
    Q->>Q: focus: parent visit window 09:12-11:15
    Q-->>A: AssembledWindow (nodes, conflicts)
    A->>N: compose(window)  → cited local narration
    opt cloud mode on
        A->>C: narrate(question, grounded nodes)
        C-->>A: text, cited ids, validation status
        A->>V: validateAndFilter(text, validIds, statuses)
        V-->>A: kept sentences (drop anything unsupported)
    end
    A->>A: audit log "ask.narrate" with event ids
    A-->>U: narrative with E/S/I chips + the timeline
```

If the cloud fails or its output is entirely filtered, the local narration stands. If the question is ambiguous (two events match almost equally) the person gets candidate chips instead of a guess; if nothing matches the answer is "I don't have enough verified evidence to answer that" or a specific empty reason.

### 7.10 Advisor chat

*Local mode* (no cloud): the controller assembles the selected day's window, calls `AdvisorEngine.briefing(advisor, graph, day)` and shows each line as a bubble with "Evidence" chips linking to the cited events, followed by a small notice that cloud mode enables conversation.

*Cloud mode*: the controller sends `message`, grounded nodes of the day, and recent history to `POST /api/v1/advisors/{id}/chat`. The server streams Server-Sent Events:

```
data: {"type":"start","advisor_id":"work","name":"Work & Productivity"}
data: {"type":"notice","text":"... lens: this is what the verified evidence shows."}      (template mode only)
data: {"type":"sentence","text":"At 10:07, Final Presentation [E:e_90db...][S:s_aud_1], though the evidence conflicts (...)."}
data: {"type":"done","mode":"template|llm","cited_ids":[...],"rejected_count":0}
```

Only sentences that passed the Ledger validator are ever sent (the server buffers model tokens into sentences, validates each, and emits or drops it). The Body & Energy advisor always appends a fixed "reflection, not medical advice" notice.

### 7.11 Boardroom

The person picks two or three lenses and types a decision. The device always builds a **local** deliberation (each lens's top two cited insights, a "where they meet" list, and a named trade-off from a fixed table such as *Work × Body: "Output now against energy later."*). If cloud mode is on, it also calls `POST /boardroom/deliberate`; the server asks each advisor in parallel (three sentences each), validates, synthesises a consensus (also validated), and falls back to templates per advisor if the model output is entirely filtered. The cloud text replaces the local lines when present.

### 7.12 Guided sessions

Three sessions exist, each a small deterministic state machine that exists twice (Dart for offline, Python behind `POST /sessions/{type}/turn`) with identical rules:

- **Evening debrief**: builds a queue of up to **three** items from the current graph (open conflicts first, then uncertain inferences, then shaky events, then proposed memory facts). It asks about one at a time. The answer is interpreted by rules (12.3); a clear answer produces a *mutation* (resolve a conflict, confirm/reject an inference or event, confirm/dismiss a fact); an unclear answer changes nothing and re-asks. When the queue is empty it asks one reflection question and saves the reply as a self-reported journal entry.
- **Morning prep**: lists up to five of today's events and asks what the person wants from the day; the reply becomes a self-reported note ("Today's intent: ...").
- **Decision unpack**: asks for the decision, shows up to four relevant past events found by the retriever, asks what matters most, and offers a journal summary.

Applying mutations goes through `FeedbackService.applySession`, which writes feedback signals and rebuilds the affected days. In cloud mode the controller tries the server first and silently falls back to the identical on-device engine.

### 7.13 Journal, insights and memory lifecycle

- **Journal.** Up to three prompts per day (one tied to the day's most uncertain event, one rotating reflective seed, one fixed "tomorrow" prompt). A note linked to an event also creates a `journal:self_report` signal at the event's time and rebuilds that day, so the note counts as support.
- **Insights** are computed on demand from the 30-day graph and hidden for 7 days when dismissed.
- **Memory.** Opening the Memory screen runs the consolidator over the 30-day graph and stores any *new* proposals with `user_confirmed = 0`. The person chooses Remember, Edit or Dismiss. Dismissed facts (state -1) remain stored and are never re-proposed. Only confirmed facts are eligible for cloud sync.

### 7.14 Sync and forgetting

**Sync** (manual, cloud mode only, signed in): load the last 30 days, drop any event touching a demo signal, then upload in rounds of at most 500 rows per table: signals (metadata, no URI, no embedding, no text unless the toggle is on), events, links, inferences, contradictions, confirmed memory facts. The server upserts under the caller's JWT.

**Forget an event.** Find the non-user signals linked to the event; write their content hashes to `tombstone`; delete those signals, the event (cascade removes links, inferences, contradictions), memory facts whose provenance names the event, and journal entries linked to it; rebuild the affected days; if cloud mode is on, also ask the server to delete the event and its dependants.

**Forget a day.** Tombstone and delete every non-user signal that starts in that day, delete the day's events and journal entries, rebuild.

**Forget a source.** Delete all signals of that source and its cursor, rebuild the affected days.

### 7.15 Wipe everything

After typing `DELETE`: attempt a cloud wipe (failure ignored, the local wipe must always succeed), sign out, delete every row of every table and `VACUUM`, reset settings to defaults and select today.

---

