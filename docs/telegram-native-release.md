# Telegram native integration — staging only

This branch adds a device-local TDLib JSON transport and secure-session initializer.
It deliberately does not enable login or playback in the public application until
all the following checks succeed in the same release:

- Native libraries from the pinned official TDLib workflow have built and passed
  symbol, ABI and device-loading checks (including 16 KB page-size compatibility).
- Android Keystore-backed random encryption keys and account-specific private
  cache directories; credentials never sent to the backend or logged.
- Login UI using Telegram authorization updates, explicit consent for any
  membership changes, and verified channel membership.
- Playback descriptors must be returned only for currently approved,
  rights-cleared records; verify current message identity, media size, and
  Telegram permissions before playback. Owner draft metadata is not approval.
- Ten-second preview, native playback, seek/cancel/background cleanup and bounded
  device cache verified with an original owned test video; never proxy full
  videos through VPS or bypass Telegram access/content protections.
- Existing App build and regression tests pass. No old channel history import.
- Only then merge a complete release and deploy corresponding backend changes.

No production credentials or videos are included. This branch is not an APK
release and the library has not yet been loaded on a device.
