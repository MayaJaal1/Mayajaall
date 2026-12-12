# MayaJaal System Architecture — 2050 roadmap

This is a modular roadmap, not a claim about Android or device availability in 2050.

## Phase 1: device and notification reliability
- Actual OS permission status, consent-aware recovery, app settings links, push connection diagnostics and authenticated account test.
- Acceptance requires physical Android 12/13/14/15/16+ device tests (including an OEM phone), new install, upgrade, denied permission, previously denied permission, opt-out, settings changes, account switch, foreground/background/locked screen and normal process death. Android force-stop is an explicit OS restriction; do not promise delivery through it.
- Verify the VPS key/configuration, provider accepted vs delivered, no-subscriber results, notification tap routing, and rate limits. Never expose keys/tokens.
- Existing Premiere, wallet, referral, MayaGram, and update flows must pass regression tests. Native changes require a new signed APK/OTA base, not a Dart-only patch.

## Phase 2: notification and system capabilities
- Versioned notification channels with user choices for releases, messages, channels, calls, live, transfers, earnings, referrals, payments, security, expiry and updates. Wire each category to an actual authenticated source and validate preferences; do not register misleading inactive categories.
- Provider receipt IDs, delivery outcomes when available, bounded backoff, dedupe, per-device status, private lock-screen content, language, direct replies, legitimate call UI and progress updates.
- Keep the checked-in manifest and CI-generated manifest in sync. Verify merged manifest and real APK. Add only permissions required by released features, and request at time of use.

## Phase 3: playback, transfers and resilience
- Media3 / MediaSessionService with audio focus, controls, subtitle and track handling, adaptive playback, device-appropriate codec support, PiP and safe background service lifecycle.
- User-initiated transfer jobs with progress, resume, retries, network restrictions and storage limits; do not hold unrestricted foreground services.
- Measure startup, frame timing, cache, battery, bandwidth, playback success and error rates with privacy-preserving telemetry.

## Phase 4: security and device platform
- Signed updates, Android developer verification, passkeys, biometrics, session controls, secure storage, privacy and data deletion; independent security reviews.
- Responsive UI, accessibility, localization, verified app links, widgets, shortcuts, TV and casting, then desktop and wearables.
- AI search, translation, captions and moderation with consent, privacy, rights and provider capability checks.
- XR and future hardware are optional modules. Use feature/capability detection rather than hard-coded future OS assumptions.

## Release gates
Each module requires implementation, unit/integration tests, a real device or backend test, regression results and staged rollout with rollback. Do not claim an unimplemented feature works or add unrelated permissions. Preserve existing MayaJaal features and branding. No automated release from this staging branch.
