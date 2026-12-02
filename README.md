# BhashaBridge

BhashaBridge is a UI-only Flutter frontend for multilingual chat. No backend
services or sample conversations are included.

## Frontend folders

- `frontend/lib/core/` - app theme, shared strings and limits, routing, and
  validation utilities.
- `frontend/lib/models/` - plain Dart profile, contact, chat, message, language,
  and settings models.
- `frontend/lib/providers/` - Riverpod state and empty data providers.
- `frontend/lib/features/onboarding/` - splash, account creation, OTP, and
  contacts permission screens.
- `frontend/lib/features/home/` - chat list, search, filters, and home screen.
- `frontend/lib/features/chat/` - chat screen, message bubbles, translations,
  typing indicator, and composer.
- `frontend/lib/features/contacts/` - contacts screen and contact tile.
- `frontend/lib/features/settings/` - settings, account, history, notifications,
  and storage screens.
- `frontend/lib/shared/widgets/` - reusable app widgets.

Run `flutter pub get` and `flutter analyze` from `frontend/`.

## Future repository integration

When you connect Supabase, replace the empty/default repository-backed
Riverpod providers in `frontend/lib/providers/`: `profileProvider`,
`chatsProvider`, `messagesProvider`, `typingProvider`, `contactsProvider`, and
`settingsProvider`. UI-only state providers are `filterProvider` and
`onboardingProvider`.