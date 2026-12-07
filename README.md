# Link2Lanka (L2L)

**Link2Lanka** is a real-time, Sri Lankan multilingual messaging application built with **Flutter**, **Supabase**, and **Google Gemini** for **DevFest Sri Lanka 2026**. It bridges communication across **English**, **Sinhala (සිංහල)**, **Tamil (தமிழ்)**, **Singlish (`si-Latn`)**, **Tanglish (`ta-Latn`)**, and code-mixed Sri Lankan conversations — across text, voice snippets, and photos/banners.

---

## Key Features

- **Real-Time Multilingual Messaging:** Each participant reads incoming messages in their own preferred language (`en`, `si`, `ta`, `si-Latn`, `ta-Latn`), with per-chat language overrides, natural/formal translation styles, and a compact **`Show original`** toggle displaying the original text and source language.
- **Context-Aware Translation with 3-Hour Session Boundary:** Uses up to the last 5 messages of the *same* conversation within an active **3-hour time window** (`CONTEXT_MAX_AGE_HOURS = 3`) so yesterday's topic never bleeds into today's chat — while always honoring explicit **Reply** targets regardless of age.
- **Sri Lankan Linguistic Knowledge Base:** Grounded in curated Sinhala, Singlish, and Sri Lankan/Jaffna Tamil colloquial expressions and deterministic validation (preserving URLs, numbers, module codes, and preventing wrong-script leakage).
- **Photo OCR + Translation (Gemini Multimodal Vision):** Tap **`Translate photo`** on any image message (or the Translate icon in the full-screen viewer) to read Tamil/Sinhala/English banners, flyers, notices, or menus and get a quick summary + full translation + collapsible original OCR text.
- **Voice Snippet Transcription & Translation:** Record colloquial Sinhala/Tamil/English voice snippets, verify the detected meaning, and send translated text (`transcribe-voice`).
- **Opt-In Client-Side End-to-End Encryption (E2EE):** Enable **Settings → Chat History → End-to-End Encrypted Mode** to encrypt outgoing messages on-device with **X25519 + HKDF-SHA256 + AES-256-GCM** (`e2ee:v1:...`). Supabase stores only opaque ciphertext, and recipients decrypt locally and translate via the stateless, zero-retention `translate-ephemeral` endpoint.
- **Offline-First On-Device Cache:** Persists the chat list and the last 40 recent messages per chat locally (`ChatLocalCache`) so recent conversations appear immediately even after app restarts, phone reboots, or offline/no-data mode.
- **Privacy-Preserving Device Contact Matching:** On Android/iOS, matches only phone numbers saved in the user's address book via the `match_contacts_by_phone` RPC and displays each contact using the device owner's saved name (never exposing the full user directory).
- **Full Messaging Experience:** Direct & group chats, admin/member roles, invite links with previews, `@mentions`, replies, forwarding, pinning, starring, media & storage management, blocking, phone-number change notices, and native Android heads-up & lock-screen notifications.

---

## System Architecture

### High-Level Architecture

```mermaid
flowchart LR
    subgraph Client["Flutter Client (Android / iOS / Web)"]
        UI["Screens & Riverpod State<br/>(Home, Chat, Photo Viewer, Voice, Settings)"]
        Cache["Persistent Local Cache<br/>(ChatLocalCache + E2EE Translation Cache)"]
        Crypto["Client-Side E2EE Engine<br/>(X25519 + HKDF-SHA256 + AES-256-GCM)"]
        Contacts["Device Contacts & Local Notifications<br/>(flutter_contacts, flutter_local_notifications)"]
    end

    subgraph Supabase["Supabase Backend (ap-south-1)"]
        Auth["Supabase Auth"]
        DB[("PostgreSQL + RLS<br/>profiles, conversations, messages,<br/>message_translations, translation_jobs,<br/>linguistic_expressions, group_events")]
        RT["Supabase Realtime<br/>(Scoped Postgres Changes)"]
        Storage["Supabase Storage<br/>(avatars, attachments)"]
        EF["Edge Functions (Deno)<br/>send-message, process-translation-jobs,<br/>retry-translation, translate-ephemeral,<br/>translate-image, transcribe-voice, dev-login"]
    end

    subgraph AI["Google AI"]
        Gemini["Google Gemini API<br/>(gemini-3.5-flash-lite — Text, Audio, Vision)"]
    end

    UI <--> Cache
    UI <--> Crypto
    UI <--> Contacts
    UI <--> Auth
    UI <--> DB
    RT --> UI
    UI <--> Storage
    UI --> EF
    EF <--> DB
    EF <--> Gemini
```

### Standard Asynchronous Translation Pipeline

```mermaid
sequenceDiagram
    participant S as Sender App
    participant SM as send-message (Edge)
    participant DB as Postgres + Realtime
    participant WK as translation-queue
    participant AI as Google Gemini
    participant R as Recipient App

    S->>SM: POST /send-message (idempotent client_message_id)
    SM->>DB: RPC send_message (saves original + enqueues translation_jobs)
    SM-->>S: 200 OK (immediate delivery, never blocked by AI)
    DB-->>R: Realtime INSERT on messages
    SM->>WK: Background waitUntil(processJobs)
    WK->>DB: Fetch last 5 msgs within 3h + reply target + SL expressions
    WK->>AI: Structured JSON translation prompt
    AI-->>WK: Translated text + detected_language + ambiguity flag
    WK->>WK: Deterministic validation (tokens, script checks)
    WK->>DB: Update message_translations (completed)
    DB-->>R: Realtime UPDATE on message_translations
```

### Opt-In E2EE + Zero-Retention Translation Flow

```mermaid
sequenceDiagram
    participant S as Sender Device
    participant DB as Supabase Postgres
    participant R as Recipient Device
    participant TE as translate-ephemeral (Stateless Edge)
    participant AI as Google Gemini

    S->>S: Generate random 256-bit AES-GCM key K<br/>Encrypt plaintext -> ciphertext<br/>Wrap K per member via X25519 ECDH + HKDF-SHA256
    S->>DB: Store opaque "e2ee:v1:..." ciphertext<br/>(Server skips AI & never sees plaintext)
    DB-->>R: Deliver "e2ee:v1:..." ciphertext
    R->>R: Unwrap K with local X25519 private key & decrypt locally
    R->>TE: Send decrypted snippet over TLS (no DB reads/writes)
    TE->>AI: Translate into recipient's preferred language
    AI-->>TE: Translated text
    TE-->>R: Return translation (zero server retention)
    R->>R: Cache translation locally on device
```

---

## Repository Structure

```text
L2L/
├── frontend/                           # Flutter application (Android, iOS, Web)
│   ├── lib/
│   │   ├── core/
│   │   │   ├── constants/              # App languages, strings, limits
│   │   │   ├── router/                 # go_router navigation & invite deep links
│   │   │   ├── theme/                  # Material theme & color palette
│   │   │   └── utils/                  # E2eeService, ChatLocalCache, DeviceContactsService,
│   │   │                               # SystemNotificationService, LocalPreferences, validators
│   │   ├── data/
│   │   │   └── l2l_repository.dart     # Supabase repository (Auth, RPCs, Storage, Realtime, Edge)
│   │   ├── features/
│   │   │   ├── chat/                   # ChatScreen, MessageBubble, TranslatedText, PhotoViewerScreen,
│   │   │   │                           # PhotoTranslationSheet, VoiceSnippetPanel, GroupInfoScreen,
│   │   │   │                           # ContactInfoScreen, MentionText, Composer
│   │   │   ├── contacts/               # Device-matched ContactsScreen & ContactTile
│   │   │   ├── home/                   # HomeScreen, FilterChips, ChatListTile, Search
│   │   │   ├── onboarding/             # Splash, Login/Register, Language & Contacts setup
│   │   │   └── settings/               # Settings, EditProfile, ChangeNumber, ChatHistory (E2EE toggle),
│   │   │                               # Notifications, Storage management
│   │   ├── models/                     # Chat, Message, UserProfile, Contact, AppSettings,
│   │   │                               # VoiceSnippetResult, ImageTranslationResult
│   │   ├── providers/                  # Riverpod providers (chats, messages, profile, settings, contacts)
│   │   └── shared/widgets/             # Reusable UI widgets (AppAvatar, EmptyState, SwitchTile, etc.)
│   └── test/                           # Unit & widget tests (E2EE, local cache, chat, contacts, settings)
├── supabase/
│   ├── migrations/                     # Ordered PostgreSQL schema, RLS, RPCs, Realtime & seed migrations
│   └── functions/                      # Deno Edge Functions + _shared utilities
│       ├── _shared/                    # auth, context-retrieval (3h window), expression-retrieval,
│       │                               # gemini, language-detection, model-router, translation-queue,
│       │                               # translation-validation, firebase, error-handler
│       ├── dev-login/                  # Temporary dev/demo OTP-bypass login
│       ├── send-message/               # Idempotent message save + background translation trigger
│       ├── process-translation-jobs/   # Durable translation queue worker
│       ├── retry-translation/          # On-demand retry for failed translations
│       ├── translate-ephemeral/        # Stateless zero-retention translation for E2EE messages
│       ├── translate-image/            # Stateless Gemini Vision OCR + translation for photos/banners
│       ├── transcribe-voice/           # Multimodal voice snippet transcription + translation
│       └── send-notification/          # Push notification helper (FCM HTTP v1 when configured)
├── model-service/                      # Isolated Python CPU benchmark suite for Tanglish models
├── evaluation/                         # Translation evaluation datasets & scripts
├── docs/                               # Technical reports (e.g. TANGLISH_MODEL_EVALUATION.md)
└── scripts/                            # Utility scripts
```

---

## Supabase Backend Reference

### Database Migrations (`supabase/migrations/`)

| Migration | Purpose |
|---|---|
| `20261204000001_core_schema.sql` | Core tables (`profiles`, `conversations`, `conversation_members`, `messages`, `message_translations`, `translation_jobs`, `message_attachments`, `message_receipts`, `linguistic_expressions`) |
| `20261204000002_rls_rpc_realtime.sql` | Row-Level Security policies, `send_message` / `list_conversations` RPCs, Realtime publication |
| `20261204000003_seed_linguistic_knowledge.sql` | Initial Sri Lankan Sinhala/Singlish/Tamil colloquial expression seeds |
| `20261205000001_phase1_group_management.sql` | Group roles (`owner`, `admin`, `member`), member management RPCs |
| `20261205000001_seed_sl_tamil_expressions.sql` | Sri Lankan & Jaffna Tamil colloquial expressions and Tanglish variants |
| `20261205000002_phase2_group_invite_links.sql` | Group invite link tokens & join-by-link RPCs |
| `20261205000003_phase2_group_events.sql` | Persistent group system events timeline (`group_events`) |
| `20261206000001_contact_profile_blocking.sql` | Direct contact blocking & avatar lookup RPCs |
| `20261206000002_match_device_contacts.sql` | Address-book-only phone matching (`match_contacts_by_phone`) |
| `20261206000002_phone_change_and_group_last_sender.sql` | Phone number change notices & group last-sender previews |
| `20261207000001_e2ee_public_keys.sql` | `profiles.e2ee_public_key` column for client-side X25519 E2EE |

### Edge Function Secrets (Configure in Supabase Dashboard / CLI)

| Secret | Description | Default |
|---|---|---|
| `GEMINI_API_KEY` | Google Gemini API key (**required**, never commit) | — |
| `GEMINI_MODEL` | Primary Gemini model for text/audio translation | `gemini-3.5-flash-lite` |
| `GEMINI_VISION_MODEL` | Gemini multimodal model for Photo OCR (`translate-image`) | Falls back to `GEMINI_MODEL` |
| `CONTEXT_WINDOW` | Max previous messages included in translation context | `5` |
| `CONTEXT_MAX_AGE_HOURS` | Time-decay session boundary in hours (older context dropped) | `3` |
| `GEMINI_TIMEOUT_MS` | Timeout per Gemini API call (ms) | `25000` |
| `TRANSLATION_MAX_ATTEMPTS` | Max retry attempts for queued translation jobs | `3` |
| `FIREBASE_SERVICE_ACCOUNT` | Optional FCM service account JSON for background push | *(optional)* |

---

## Getting Started

### Prerequisites

- **Flutter SDK** (`>= 3.29`, Dart `>= 3.7.0 < 4.0.0`)
- **Android SDK / JDK** (for building Android APKs)
- **Node.js + Supabase CLI** (`npx supabase`) for backend migrations & Edge Functions

### 1. Configure Local Frontend Environment (Git-Ignored)

Create `frontend/dart_defines.json` (used for `--dart-define-from-file`):

```json
{
  "SUPABASE_URL": "https://<your-project-ref>.supabase.co",
  "SUPABASE_ANON_KEY": "<your-public-supabase-anon-key>"
}
```

And create `frontend/.env` with the same public values:

```env
SUPABASE_URL=https://<your-project-ref>.supabase.co
SUPABASE_ANON_KEY=<your-public-supabase-anon-key>
```

> **Security:** Never commit `frontend/dart_defines.json`, `frontend/.env`, `GEMINI_API_KEY`, or Supabase service-role keys.

### 2. Install Flutter Dependencies

```bash
cd frontend
flutter pub get
```

### 3. Run Locally on Web (Chrome)

```bash
cd frontend
flutter run -d chrome --web-port 8080 --dart-define-from-file=dart_defines.json
```

*(Note: On Web, device address-book access is unavailable, so Contacts falls back to directory search for browser testing; strict device-contact matching runs on Android/iOS.)*

### 4. Build Android Release APK

**Universal APK (all Android devices):**

```bash
cd frontend
flutter build apk --release --dart-define-from-file=dart_defines.json
```

Output: `frontend/build/app/outputs/flutter-apk/app-release.apk`

**Smaller per-ABI APKs (~20–25 MB each):**

```bash
cd frontend
flutter build apk --release --split-per-abi --dart-define-from-file=dart_defines.json
```

### 5. Deploy Supabase Edge Functions

```bash
npx supabase functions deploy send-message --no-verify-jwt
npx supabase functions deploy process-translation-jobs --no-verify-jwt
npx supabase functions deploy retry-translation --no-verify-jwt
npx supabase functions deploy translate-ephemeral --no-verify-jwt
npx supabase functions deploy translate-image --no-verify-jwt
npx supabase functions deploy transcribe-voice --no-verify-jwt
npx supabase functions deploy dev-login --no-verify-jwt
```

---

## Testing & Verification

From `frontend/`:

```bash
# Static analysis
dart analyze lib

# Unit & widget tests
flutter test
```

Key test suites:
- `frontend/test/e2ee_service_test.dart` — X25519 + AES-256-GCM encryption/decryption & unauthorized-party rejection
- `frontend/test/chat_local_cache_test.dart` — Offline persistence of chat list and recent messages across app restarts
- `frontend/test/link2lanka_features_test.dart` — Home filters, unread counts, Settings, Edit Profile, Change Number, MessageBubble translation toggle, Storage management
- `frontend/test/contact_info_test.dart` — Contact info, `@mentions`, photo preview, message selection bar
- `frontend/test/group_management_test.dart` — Group roles, invite links, group events timeline

For the Tanglish model research and CPU benchmark results, see [`docs/TANGLISH_MODEL_EVALUATION.md`](docs/TANGLISH_MODEL_EVALUATION.md).

---

## Security, Privacy & Production Roadmap

- **Authentication:** Currently uses `dev-login` (a temporary dev/demo OTP-bypass Edge Function using Name + Phone + Preferred Language) while SMS OTP provider integration is deferred for hackathon demos.
- **Data Isolation:** All database tables enforce **Supabase Row-Level Security (RLS)** so users can only read and write conversations they belong to.
- **End-to-End Encryption:** Opt-in client-side E2EE (`X25519 + HKDF-SHA256 + AES-256-GCM`) is live today for demoing ciphertext-only storage in Supabase paired with stateless zero-retention translation (`translate-ephemeral`). In production, this extends to multi-device key backup, on-device **Gemini Nano** translation for zero-egress privacy, and **FCM** push delivery for killed-app notifications.
