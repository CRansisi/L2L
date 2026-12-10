# Link2Lanka (L2L)

**Link2Lanka** is a real-time Sri Lankan multilingual chat application built with **Flutter**, **Supabase**, and **Google Gemini**. It bridges communication across **English (`en`)**, **Sinhala (`si` / සිංහල)**, **Tamil (`ta` / தமிழ்)**, **Singlish (`si-Latn`)**, and **Tanglish (`ta-Latn`)** — including text chats, voice snippets, documents, and photo translation.

---

## Key Features

### Multilingual AI Translation
- **Per-User Language & Style Delivery:** Every user writes in their preferred language or Romanized script, and each participant reads messages in their own language (global setting or per-chat override) with `natural` / `formal` / `casual` styles, a `Show original` / `Hide original` toggle, and one-tap retry if a translation fails.
- **Context-Aware Translation & Script Bridge (`CONTEXT_MAX_AGE_HOURS = 3`):** Uses up to the last 5 messages in the same chat within a 3-hour session window (plus any replied-to message regardless of age) and a seeded Sri Lankan Sinhala, Singlish, and Sri Lankan/Jaffna Tamil expression dictionary (`linguistic_expressions`), preserves protected tokens (URLs, emails, module codes, numbers), and enforces a native-script bridge + Singlish/Tanglish validation guard.
- **Voice Snippets (`transcribe-voice`):** Record a short Sinhala, Tamil, or English voice snippet, review the detected transcription and intended meaning, and send translated text.
- **Photo Text Translation (`translate-image`):** Tap **Translate photo** on any shared image or full-screen viewer photo to OCR and translate printed/handwritten text (banners, signs, notices, menus) via Gemini Vision with summary, style-aware translation, collapsible original text, and on-device caching (`Re-translate` refresh included).

### Chat, Groups, Media & Privacy
- **Home & Search:** Single-row filter pills (`All`, `Unread`, `Favourites`, `Groups`) with unread chat counts, live search across active chats and Link2Lanka contacts (without promoting unchatted contacts onto Home), and long-press multi-select to **Pin**, **Mute**, or **Delete** chats (with **Also leave group** for groups).
- **Direct & Group Messaging:** Replies, forwarding, starring, copying, deleting, `@mentions` (with `@all` and member picker), pinned message top banner (with photo thumbnails), and non-intrusive phone-number change notices with **Add to contacts** / **Message new number** actions.
- **Group Administration:** Create groups, edit group info/photo, view full-screen profile photos, manage `owner` / `admin` / `member` roles, share and preview invite links, and view group event timelines.
- **Media, Documents & Storage:** Camera capture, multi-photo gallery preview/crop, full-screen viewer with external sharing, Web + native Android document attachments (`ACTION_OPEN_DOCUMENT` + `FileProvider`), and **Manage Storage** breakdown (Messages, Photos, Voice, Documents).
- **Account, Contacts & Notifications:** Email OTP sign-in/registration with strict one-phone-number-per-account enforcement (`check_phone_email_availability`), privacy-preserving device address-book matching on mobile (`match_contacts_by_phone`), exact-phone in-app contact adding (`add_contact_by_phone`), Web-safe saved-contact discovery (`list_saved_contacts` with a dedicated `Link2Lanka Demo` contact), profile editing, 3-step phone number change, blocking, and configurable sound/vibration/LED notifications.
- **Offline Cache & Opt-In E2EE:** Locally caches the chat list and recent messages per chat (`ChatLocalCache`) for fast startup and offline viewing, plus an optional **End-to-End Encrypted Mode** (`Settings → Chat History`) encrypting messages on-device (`X25519 + HKDF-SHA256 + AES-256-GCM`) and translating decrypted snippets statelessly via `translate-ephemeral`.

---

## System Architecture

### Standard Component Overview

```mermaid
flowchart LR
    subgraph Client["1. Flutter App (Android · iOS · Web · Windows)"]
        UI["UI & Riverpod State<br/>(Home, Chat, Contacts, Settings)"]
        Repo["L2LRepository<br/>(Single Data Access Layer)"]
        Local["Local Services<br/>Offline Cache · Device Contacts<br/>Native Share/Docs · E2EE Keys"]
        UI --> Repo
        UI <--> Local
    end

    subgraph Backend["2. Supabase Backend"]
        Auth["Auth<br/>(Email OTP)"]
        DB[("PostgreSQL + RLS + RPCs<br/>profiles, conversations, messages,<br/>translations, jobs, expressions")]
        RT["Realtime<br/>(Live DB Updates)"]
        Files["Storage<br/>(avatars & attachments)"]
        Edge["Edge Functions (Deno)<br/>send-message · queue worker<br/>voice · image · ephemeral"]
        Cron["pg_cron Fallback<br/>(Every 1 min queue check)"]

        DB --- RT
        Cron --> Edge
        Edge <--> DB
    end

    subgraph External["3. AI & Push Services"]
        Gemini["Google Gemini API<br/>(Text, Audio & Vision)"]
        Optional["Optional Integrations<br/>FCM Push · Specialized Model Service"]
    end

    Repo <-->|"Auth, Queries & RPCs"| Auth
    Repo <-->|"Messages & Metadata"| DB
    RT -->|"Push Changes"| Repo
    Repo <-->|"Media & Docs"| Files
    Repo -->|"Invoke"| Edge
    Edge <-->|"JSON Prompts"| Gemini
    Edge -.->|"If configured"| Optional
```

### How It Works

1. **Client Layer (`frontend/`):** All screens use Riverpod providers backed by `L2LRepository`. Recent chats/messages are cached locally (`ChatLocalCache`) so conversations load immediately on startup, while native platform bridges handle device contact matching, document picking/opening, image sharing, and local notifications.
2. **Fast Message Delivery (Non-Blocking Translation):**
   ```mermaid
   flowchart LR
       Send["Sender taps Send"] --> Save["send-message saves original<br/>in Postgres + queues job"]
       Save --> Live["Recipient receives original<br/>immediately via Realtime"]
       Save --> Worker["process-translation-jobs<br/>calls Gemini (3h context + idioms)"]
       Worker --> Update["Saves translation to DB →<br/>pushed live to Recipient"]
   ```
   Sending a chat message never waits for AI translation: the original saves and delivers right away, and the translated text appears automatically once the background job completes (with `pg_cron` retrying missed jobs every minute).
3. **Optional End-to-End Encryption (E2EE) Flow:**
   - When enabled in **Settings → Chat History**, the sender encrypts the message on-device with `AES-256-GCM` and wraps the key per recipient using their public `X25519` key (`e2ee:v1:...`).
   - Supabase stores only ciphertext and skips background server translation jobs.
   - The recipient decrypts locally on-device and can optionally request a stateless, zero-retention translation through `translate-ephemeral`.

---

## Repository Structure

```text
L2L/
├── frontend/                           # Flutter client (Android, iOS, Web, Windows)
│   ├── android/                        # Android project & native Kotlin channels (contacts, share, documents)
│   ├── lib/
│   │   ├── core/
│   │   │   ├── backend/                # Supabase initialization & env config
│   │   │   ├── constants/              # App languages, strings, limits
│   │   │   ├── router/                 # go_router routes & invite link handling
│   │   │   ├── theme/                  # Material theme, typography & colors
│   │   │   └── utils/                  # E2eeService, ChatLocalCache, DeviceContactsService,
│   │   │                               # DocumentService, ExternalShareService, NotificationFeedbackService,
│   │   │                               # SystemNotificationService, LocalPreferences, PhoneCountries, Validators
│   │   ├── data/
│   │   │   └── l2l_repository.dart     # Supabase repository (Auth, RPCs, Storage, Realtime, Edge)
│   │   ├── features/
│   │   │   ├── chat/                   # ChatScreen, MessageBubble, TranslatedText, MentionText,
│   │   │   │                           # PhotoViewerScreen, PhotoTranslationSheet, VoiceSnippetPanel,
│   │   │   │                           # GroupInfoScreen, ContactInfoScreen, Composer
│   │   │   ├── contacts/               # ContactsScreen, ContactTile, CreateGroupScreen
│   │   │   ├── home/                   # HomeScreen, FilterChips, ChatListTile, SearchField, Favourites sheet
│   │   │   ├── onboarding/             # SplashScreen, CreateAccountScreen, OtpScreen, Terms, Contacts setup
│   │   │   └── settings/               # Settings, EditProfile, ChangeNumber (3-step), ChatHistory (E2EE),
│   │   │                               # Notifications, Storage & Manage Storage
│   │   ├── models/                     # Chat, Message, UserProfile, Contact, AppSettings,
│   │   │                               # VoiceSnippetResult, ImageTranslationResult, ChatStorageInfo
│   │   ├── providers/                  # Riverpod state notifiers & backend providers
│   │   └── shared/widgets/             # Shared UI widgets (AppAvatar, EmptyState, LanguageSelector, etc.)
│   └── test/                           # Unit & widget test suites
├── supabase/
│   ├── migrations/                     # Ordered PostgreSQL schema, RLS, RPCs, Realtime & seeds
│   ├── cron_setup.sql                  # pg_cron + pg_net schedule to drain translation_jobs every minute
│   ├── tests/                          # PostgreSQL RLS & reliability SQL tests
│   └── functions/                      # Deno Edge Functions + _shared utilities
│       ├── _shared/                    # auth, context-retrieval (3h window), expression-retrieval,
│       │                               # gemini, language-detection, model-router, normalize,
│       │                               # translation-queue, translation-validation, firebase, error-handler
│       ├── send-message/               # Idempotent message save + translation job enqueue
│       ├── process-translation-jobs/   # Durable translation queue worker
│       ├── retry-translation/          # On-demand retry for failed translations
│       ├── translate-ephemeral/        # Stateless zero-retention translation for decrypted E2EE text
│       ├── translate-image/            # Stateless Gemini Vision OCR + translation
│       ├── transcribe-voice/           # Voice snippet transcription + translation
│       ├── send-notification/          # Optional FCM HTTP v1 push helper
│       └── dev-login/                  # Development/demo login helper
├── model-service/                      # Isolated Python CPU benchmark & evaluation scripts for Tanglish models
└── docs/                               # Technical reports (TANGLISH_MODEL_EVALUATION.md)
```

---

## Supabase Backend Reference

### Database Migrations (`supabase/migrations/`)

| Migration | Purpose |
|---|---|
| `20261204000001_core_schema.sql` | Core tables (`profiles`, `conversations`, `conversation_members`, `messages`, `message_translations`, `translation_jobs`, `message_attachments`, `message_receipts`, `linguistic_expressions`) |
| `20261204000002_rls_rpc_realtime.sql` | Row-Level Security policies, `send_message` / `list_conversations` RPCs, and Realtime publication |
| `20261204000003_seed_linguistic_knowledge.sql` | Initial Sri Lankan Sinhala/Singlish/Tamil colloquial expression seeds |
| `20261205000001_phase1_group_management.sql` | Group roles (`owner`, `admin`, `member`) and member management RPCs |
| `20261205000001_seed_sl_tamil_expressions.sql` | Sri Lankan & Jaffna Tamil colloquial expressions and Tanglish variants |
| `20261205000002_phase2_group_invite_links.sql` | Group invite link tokens and join-by-link RPCs |
| `20261205000003_phase2_group_events.sql` | Persistent group system events timeline (`group_events`) |
| `20261206000001_contact_profile_blocking.sql` | Direct contact blocking, contact overrides, and avatar lookup RPCs |
| `20261206000002_match_device_contacts.sql` | Address-book-only phone matching (`match_contacts_by_phone`) |
| `20261206000002_phone_change_and_group_last_sender.sql` | Phone number change notices & group last-sender chat previews |
| `20261207000001_e2ee_public_keys.sql` | `profiles.e2ee_public_key` column for client-side X25519 E2EE |
| `20261208000001_handle_new_user_phone_metadata.sql` | Populates `profiles.phone` from signup metadata during Email OTP registration |
| `20261208000002_unique_phone_per_account.sql` | Unique phone index across `profiles` and pre-OTP `check_phone_email_availability` RPC |
| `20261210000001_public_avatars_and_storage.sql` | Public `avatars` and private `attachments` Supabase Storage buckets with RLS policies |
| `20261210000002_grant_public_table_permissions.sql` | Explicit PostgreSQL `GRANT` permissions for `authenticated`, `anon`, and `service_role` |
| `20261210000003_saved_contacts_and_web_demo.sql` | `add_contact_by_phone`, `list_saved_contacts`, and locked-down `search_users` RPCs |

### Edge Function Secrets (`supabase/.env.example`)

| Secret | Description | Default |
|---|---|---|
| `GEMINI_API_KEY` | Google Gemini API key (**required**, never commit) | — |
| `GEMINI_MODEL` | Primary Gemini model ID (with `gemini-flash-lite-latest` fallback) | `gemini-3.5-flash-lite` |
| `GEMINI_VISION_MODEL` | Optional vision model override for `translate-image` | Falls back to `GEMINI_MODEL` (`gemini-3.5-flash-lite`) |
| `CONTEXT_WINDOW` | Max previous messages included in translation context | `5` |
| `CONTEXT_MAX_AGE_HOURS` | Session time boundary in hours (older context dropped) | `3` |
| `GEMINI_TIMEOUT_MS` | Timeout per Gemini API call (ms) | `20000` |
| `TRANSLATION_MAX_ATTEMPTS` | Max retry attempts for queued translation jobs | `5` |
| `MODEL_SERVICE_URL` / `MODEL_SERVICE_TOKEN` | Optional specialized Cloud Run translation service | *(empty = Gemini only)* |
| `FIREBASE_SERVICE_ACCOUNT` | Optional FCM service account JSON (single line) for push alerts | *(optional)* |

---

## Getting Started

### Prerequisites
- **Flutter SDK** (`>= 3.29`, Dart `>= 3.7.0 < 4.0.0`)
- **Android SDK / JDK** (for building Android APKs)
- **Node.js + Supabase CLI** (`npx supabase`) for database migrations & Edge Functions

### 1. Configure Local Frontend Environment (Git-Ignored)

Copy `frontend/dart_defines.example.json` to `frontend/dart_defines.json` (used with `--dart-define-from-file`):

```json
{
  "SUPABASE_URL": "https://<your-project-ref>.supabase.co",
  "SUPABASE_PUBLISHABLE_KEY": "<your-public-supabase-anon-or-publishable-key>"
}
```

And copy `frontend/.env.example` to `frontend/.env` (`SupabaseConfig` accepts either `SUPABASE_ANON_KEY` or `SUPABASE_PUBLISHABLE_KEY`):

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

### 3. Run Locally on Web

```bash
cd frontend
flutter run -d chrome --web-port 8080 --dart-define-from-file=dart_defines.json
```

*(Note: On Web, native phone-book access is unavailable, so Contacts shows only explicitly saved contacts added via exact phone number plus the `Link2Lanka Demo` contact—never unrelated registered accounts.)*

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

### 5. Deploy Supabase Edge Functions & Cron

```bash
npx supabase functions deploy send-message --no-verify-jwt
npx supabase functions deploy process-translation-jobs --no-verify-jwt
npx supabase functions deploy retry-translation --no-verify-jwt
npx supabase functions deploy translate-ephemeral --no-verify-jwt
npx supabase functions deploy translate-image --no-verify-jwt
npx supabase functions deploy transcribe-voice --no-verify-jwt
npx supabase functions deploy send-notification --no-verify-jwt
npx supabase functions deploy dev-login --no-verify-jwt
```

Then run `supabase/cron_setup.sql` once in the Supabase SQL editor (with `pg_cron` and `pg_net` enabled) so `process-translation-jobs` drains queued jobs every minute.

---

## Testing & Verification

From `frontend/`:

```bash
# Static analysis
flutter analyze

# Unit & widget tests
flutter test
```

Included test suites in `frontend/test/`:
- `e2ee_service_test.dart` — X25519 + AES-256-GCM encryption/decryption & unauthorized-party rejection
- `chat_local_cache_test.dart` — Offline persistence of chat list and recent messages across app restarts
- `supabase_config_test.dart` — Supabase configuration validation
- `link2lanka_features_test.dart` — Home filters/search, unread counts, Settings, Edit Profile, Change Number, MessageBubble, Storage management
- `contact_info_test.dart` — Contact info, `@mentions`, document attachments, pinned banners, phone-change notices, photo preview & viewer, message selection
- `group_management_test.dart` — Group roles, invite links, group events timeline
- `widget_test.dart` — Splash screen routing, account creation, and voice snippet panel

For the Tanglish pretrained model benchmark & CPU study inside `model-service/`, see [`docs/TANGLISH_MODEL_EVALUATION.md`](docs/TANGLISH_MODEL_EVALUATION.md).

---

## Security, Privacy & Production Roadmap

- **Authentication:** Uses Supabase Auth Email OTP (`signInWithOtp` / `verifyOTP`) paired with pre-OTP `check_phone_email_availability` to enforce one phone number per account (`dev-login` remains available as an optional dev/demo helper alongside Phone OTP config in `supabase/config.toml`).
- **Data Isolation:** All PostgreSQL tables enforce **Row-Level Security (RLS)** so users can only access conversations and media they belong to, and mobile contact discovery reveals only matched address-book numbers (`match_contacts_by_phone`).
- **End-to-End Encryption & Roadmap:** Opt-in client-side E2EE (`X25519 + HKDF-SHA256 + AES-256-GCM`) stores only ciphertext in Supabase while pairing with stateless zero-retention `translate-ephemeral` translation. Planned production extensions include multi-device key backup, on-device Gemini Nano translation for zero-egress privacy, and full FCM push delivery for killed-app notifications.
